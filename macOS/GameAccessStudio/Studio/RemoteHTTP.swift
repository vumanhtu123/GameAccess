import Foundation
import Network

struct RemoteRequest {
    let method: String
    let target: String
    let headers: [String:String]
    let body: Data
    var components: URLComponents? {URLComponents(string:"http://localhost"+target)}
    var path: String {components?.path ?? ""}
    func query(_ name:String)->String? {components?.queryItems?.first{$0.name==name}?.value}
}
struct RemoteResponse {
    var status=200
    var type="application/json; charset=utf-8"
    var body=Data()
    static func json(_ value:[String:Any],status:Int=200)->RemoteResponse {
        RemoteResponse(status:status,body:(try? JSONSerialization.data(withJSONObject:value,options:[.sortedKeys])) ?? Data("{}".utf8))
    }
}
enum RemoteHTTPError: Error {case invalid}

/// One bounded HTTP/1.1 request per connection. The listener accepts loopback only;
/// Tailscale Serve terminates HTTPS and forwards to this private port.
final class RemoteHTTPServer {
    let port: UInt16
    private let queue=DispatchQueue(label:"vn.gameaccess.studio.remote",qos:.userInitiated)
    private var listener: NWListener?
    private var connections: [UUID:RemoteConnection]=[:]
    var handle: ((RemoteRequest) async -> RemoteResponse)?
    var statusChanged: ((String)->Void)?
    init(port:UInt16=8793) {self.port=port}
    func start() throws {
        guard listener==nil else{return}
        let parameters=NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:NWEndpoint.Port(rawValue:port)!)
        let value=try NWListener(using:parameters)
        listener=value
        value.stateUpdateHandler = {[weak self] status in
            switch status {
            case .ready:self?.statusChanged?("Web local đang chạy · 127.0.0.1:\(self?.port ?? 8793)")
            case .failed(let error):self?.statusChanged?("Web chưa chạy: \(error.localizedDescription)")
            default:break
            }
        }
        value.newConnectionHandler = {[weak self] connection in
            guard let self=self,self.connections.count<32 else{connection.cancel();return}
            let id=UUID()
            let client=RemoteConnection(connection:connection,queue:self.queue,handle:{[weak self] request in
                guard let handler=self?.handle else{return .json(["error":"Ứng dụng đang đóng."],status:503)}
                return await handler(request)
            },finished:{[weak self] in self?.connections.removeValue(forKey:id)})
            self.connections[id]=client;client.start()
        }
        value.start(queue:queue)
    }
    func stop() {listener?.cancel();listener=nil;queue.async{Array(self.connections.values).forEach{$0.cancel()};self.connections.removeAll()}}
}

// Mutable connection state is confined to queue; async handlers return via queue.
private final class RemoteConnection: @unchecked Sendable {
    let connection:NWConnection
    let queue:DispatchQueue
    let handle:(RemoteRequest) async -> RemoteResponse
    let finished:()->Void
    var buffer=Data()
    var timer:DispatchWorkItem?
    var done=false
    init(connection:NWConnection,queue:DispatchQueue,handle:@escaping (RemoteRequest) async -> RemoteResponse,finished:@escaping ()->Void) {
        self.connection=connection;self.queue=queue;self.handle=handle;self.finished=finished
    }
    func start() {
        connection.start(queue:queue)
        let timeout=DispatchWorkItem{[weak self] in self?.cancel()};timer=timeout
        queue.asyncAfter(deadline:.now()+15,execute:timeout)
        receive()
    }
    func cancel() {guard !done else{return};done=true;timer?.cancel();connection.cancel();finished()}
    func receive() {
        connection.receive(minimumIncompleteLength:1,maximumLength:65536){[weak self] data,_,complete,error in
            guard let self=self,!self.done else{return}
            if let data=data {self.buffer.append(data)}
            do {
                if let request=try Self.parse(self.buffer) {
                    self.timer?.cancel()
                    let timeout=DispatchWorkItem{[weak self] in self?.cancel()};self.timer=timeout
                    self.queue.asyncAfter(deadline:.now()+60,execute:timeout)
                    Task {let response=await self.handle(request);self.queue.async{self.send(response)}}
                } else if complete || error != nil {self.cancel()}
                else {self.receive()}
            }catch {self.send(.json(["error":"HTTP request không hợp lệ hoặc quá lớn."],status:400))}
        }
    }
    static func parse(_ data:Data) throws -> RemoteRequest? {
        guard data.count<=540672 else{throw RemoteHTTPError.invalid}
        guard let boundary=data.range(of:Data("\r\n\r\n".utf8)) else {
            guard data.count<=16384 else{throw RemoteHTTPError.invalid};return nil
        }
        guard boundary.lowerBound<=16384,let header=String(data:data[..<boundary.lowerBound],encoding:.utf8) else{throw RemoteHTTPError.invalid}
        let lines=header.components(separatedBy:"\r\n")
        let first=lines[0].split(separator:" ",omittingEmptySubsequences:false)
        guard first.count==3,["GET","POST"].contains(String(first[0])),first[2]=="HTTP/1.1",
              first[1].hasPrefix("/"),!first[1].hasPrefix("//"),!first[1].contains("#") else{throw RemoteHTTPError.invalid}
        var headers:[String:String]=[:]
        for line in lines.dropFirst() {
            guard let colon=line.firstIndex(of:":"),!line.hasPrefix(" "),!line.hasPrefix("\t") else{throw RemoteHTTPError.invalid}
            let key=line[..<colon].lowercased(),value=line[line.index(after:colon)...].trimmingCharacters(in:.whitespaces)
            guard !key.isEmpty,headers[key]==nil else{throw RemoteHTTPError.invalid};headers[key]=value
        }
        guard headers["host"] != nil,headers["transfer-encoding"]==nil,headers["expect"]==nil else{throw RemoteHTTPError.invalid}
        let rawLength=headers["content-length"] ?? "0"
        guard !rawLength.isEmpty,rawLength.allSatisfy({$0.isASCII && $0.isNumber}),let length=Int(rawLength),length<=524288 else{throw RemoteHTTPError.invalid}
        let start=boundary.upperBound
        guard data.count>=start+length else{return nil}
        guard data.count==start+length else{throw RemoteHTTPError.invalid}
        return RemoteRequest(method:String(first[0]),target:String(first[1]),headers:headers,body:data.subdata(in:start..<start+length))
    }
    func send(_ response:RemoteResponse) {
        guard !done else{return}
        let reason=[200:"OK",202:"Accepted",400:"Bad Request",403:"Forbidden",404:"Not Found",409:"Conflict",500:"Internal Server Error",503:"Service Unavailable"][response.status] ?? "Error"
        let headers="HTTP/1.1 \(response.status) \(reason)\r\nContent-Type: \(response.type)\r\nContent-Length: \(response.body.count)\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; frame-ancestors 'none'; form-action 'self'; base-uri 'none'\r\n\r\n"
        var data=Data(headers.utf8);data.append(response.body)
        connection.send(content:data,completion:.contentProcessed{[weak self] _ in self?.cancel()})
    }
}

struct RemoteAccessPolicy {
    let port:UInt16
    let tailOrigin:String
    let csrf:String
    var origins:Set<String> {Set(["http://127.0.0.1:\(port)","http://localhost:\(port)",tailOrigin].filter{!$0.isEmpty})}
    func validate(_ request:RemoteRequest) throws {
        let hosts=Set(origins.compactMap {origin -> String? in
            guard let parts=URLComponents(string:origin),let host=parts.host else{return nil}
            return host+(parts.port.map{":\($0)"} ?? "")
        })
        guard let host=request.headers["host"],hosts.contains(host.lowercased()),request.headers["sec-fetch-site"] != "cross-site" else{throw RemoteHTTPError.invalid}
        if let origin=request.headers["origin"],!origins.contains(origin){throw RemoteHTTPError.invalid}
        if request.method=="POST" {
            guard let origin=request.headers["origin"],origins.contains(origin),request.headers["x-gameaccess-csrf"]==csrf,
                  request.headers["content-type"]?.split(separator:";").first=="application/json" else{throw RemoteHTTPError.invalid}
        }
    }
}

enum MacFileBrowser {
    static var roots:[URL] {
        let home=FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Desktop"),home.appendingPathComponent("Downloads"),home.appendingPathComponent("Documents"),URL(fileURLWithPath:"/Volumes")]
    }
    static func resolve(_ path:String) throws -> URL {
        guard path.hasPrefix("/"),!path.contains("\0") else{throw StudioError("Chọn đường dẫn tuyệt đối trên Mac.")}
        let value=URL(fileURLWithPath:path).standardizedFileURL.resolvingSymlinksInPath()
        guard roots.contains(where:{root in let base=root.resolvingSymlinksInPath().path;return value.path==base || value.path.hasPrefix(base+"/")}) else{
            throw StudioError("Chọn file trong Desktop, Downloads, Documents hoặc ổ đĩa ngoài trên Mac.")
        }
        // Mounted system volumes must not turn /Volumes into access to the whole disk.
        let home=FileManager.default.homeDirectoryForCurrentUser.path
        guard !value.path.hasPrefix(home+"/Library/"),value.path != home+"/Library" else{throw StudioError("Thư mục hệ thống không dùng làm đầu vào ký.")}
        return value
    }
    static func listing(_ path:String?,kind:String) throws -> [String:Any] {
        guard let path=path,!path.isEmpty else{return ["path":"","parent":"","entries":roots.map{["name":$0.lastPathComponent,"path":$0.path,"directory":true,"package":false,"selectable":kind=="directory"]}]}
        let url=try resolve(path)
        let values=try url.resourceValues(forKeys:[.isDirectoryKey])
        guard values.isDirectory==true else{throw StudioError("Đường dẫn này không phải thư mục.")}
        let children=try FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:[.isDirectoryKey,.isPackageKey,.fileSizeKey],options:[.skipsHiddenFiles])
        guard children.count<=5000 else{throw StudioError("Thư mục quá nhiều mục. Hãy nhập đường dẫn thư mục con.")}
        let entries:[[String:Any]]=children.compactMap {child in
            guard (try? resolve(child.path)) != nil,let info=try? child.resourceValues(forKeys:[.isDirectoryKey,.isPackageKey,.fileSizeKey]) else{return nil}
            let ext=child.pathExtension.lowercased(),directory=info.isDirectory==true
            let package=["app","appex","xcarchive","framework"].contains(ext)
            let selectable:Bool
            switch kind {
            case "input":selectable=InputArchive.extensions.contains(ext)
            case "telegramIPA":selectable=ext=="ipa"
            case "profile":selectable=ext=="mobileprovision"
            case "inject":selectable=["dylib","framework"].contains(ext)
            case "entitlements":selectable=["entitlements","plist"].contains(ext)
            case "directory":selectable=directory && !package
            default:selectable=true
            }
            guard directory || selectable else{return nil}
            return ["name":child.lastPathComponent,"path":child.path,"directory":directory,"package":package,"selectable":selectable,"size":info.fileSize ?? 0]
        }.sorted {a,b in
            let ad=a["directory"] as? Bool ?? false,bd=b["directory"] as? Bool ?? false
            if ad != bd {return ad};return (a["name"] as? String ?? "").localizedStandardCompare(b["name"] as? String ?? "") == .orderedAscending
        }
        let parent=url.deletingLastPathComponent().path
        return ["path":url.path,"parent":(try? resolve(parent)) != nil ? parent : "","entries":entries]
    }
}
