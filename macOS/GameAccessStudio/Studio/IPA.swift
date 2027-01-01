import Foundation
import CryptoKit

extension Data {
    func integer(_ offset: Int, _ bytes: Int = 4, big: Bool = false) throws -> UInt64 {
        guard offset >= 0, bytes > 0, offset <= count-bytes else { throw StudioError("File bị cắt hoặc cấu trúc không hợp lệ.") }
        var n: UInt64 = 0
        for i in 0..<bytes { n |= UInt64(self[offset+i]) << ((big ? bytes-1-i : i)*8) }
        return n
    }
    mutating func put32(_ offset: Int, _ value: UInt32) {
        for i in 0..<4 { self[offset+i] = UInt8(truncatingIfNeeded: value >> (i*8)) }
    }
}
enum ZIPGuard {
    struct Inspection {let names:[String];let expandedBytes:UInt64}
    @discardableResult static func validate(_ url:URL)throws->[String] {try inspect(url).names}
    static func inspect(_ url: URL) throws -> Inspection {
        let data=try Data(contentsOf:url, options:.mappedIfSafe)
        guard data.count >= 22 else { throw StudioError("IPA không phải ZIP hợp lệ.") }
        var end: Int?
        for i in stride(from:data.count-22,through:max(0,data.count-65557),by:-1) {
            if try data.integer(i)==0x06054b50, i+22+Int(try data.integer(i+20,2))==data.count { end=i; break }
        }
        guard let end=end else { throw StudioError("Không tìm thấy thư mục ZIP.") }
        let count=Int(try data.integer(end+10,2)), size=Int(try data.integer(end+12)), start=Int(try data.integer(end+16))
        guard count>0,count<65535,start>=0,start+size==end,try data.integer(end+4,2)==0,try data.integer(end+6,2)==0,try data.integer(end+8,2)==UInt64(count) else { throw StudioError("ZIP64 hoặc ZIP nhiều phần chưa được hỗ trợ.") }
        var cursor=start, total: UInt64=0; var seen=Set<String>();var names:[String]=[]
        for _ in 0..<count {
            guard try data.integer(cursor)==0x02014b50 else { throw StudioError("Thư mục ZIP không hợp lệ.") }
            let flags=try data.integer(cursor+8,2), method=try data.integer(cursor+10,2)
            let unpacked=try data.integer(cursor+24), nameCount=Int(try data.integer(cursor+28,2)), extra=Int(try data.integer(cursor+30,2)), comment=Int(try data.integer(cursor+32,2)), local=Int(try data.integer(cursor+42))
            let nameStart=cursor+46, next=nameStart+nameCount+extra+comment
            guard next<=end, nameCount>0, let name=String(data:data.subdata(in:nameStart..<nameStart+nameCount),encoding:.utf8), !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0"), !name.split(separator:"/").contains(".."), !name.split(separator:"/").contains("."), seen.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted else { throw StudioError("ZIP chứa đường dẫn không an toàn hoặc trùng tên.") }
            names.append(name)
            let components=name.split(separator:"/")
            if components.count==3,components[0]=="Payload",(components[1].hasSuffix(".app") || components[1].hasSuffix(".appex")),components[2]=="Info.plist",unpacked>4*1024*1024 {throw StudioError("Info.plist trong IPA vượt giới hạn 4 MiB.")}
            let fileType=(try data.integer(cursor+38) >> 16) & 0xf000
            guard [UInt64(0),0x8000,0x4000].contains(fileType), flags&1==0, method==0||method==8 else { throw StudioError("ZIP có symlink, mã hóa hoặc định dạng nén chưa hỗ trợ.") }
            guard local<start,try data.integer(local)==0x04034b50,try data.integer(local+26,2)==UInt64(nameCount) else { throw StudioError("Local header ZIP không hợp lệ.") }
            let localName=local+30, localExtra=Int(try data.integer(local+28,2))
            guard localName+nameCount+localExtra<=start, data.subdata(in:localName..<localName+nameCount)==data.subdata(in:nameStart..<nameStart+nameCount) else { throw StudioError("Tên file ZIP không nhất quán.") }
            total += unpacked; guard total <= 20*1024*1024*1024 else { throw StudioError("IPA vượt giới hạn giải nén 20 GiB.") }
            cursor=next
        }
        guard cursor==end else { throw StudioError("Kích thước thư mục ZIP không đúng.") }
        return Inspection(names:names,expandedBytes:total)
    }
}
enum DiskSpace {
    static let reserve:UInt64=512*1024*1024
    static func validate(available:UInt64,bytes:UInt64)throws {
        let (required,overflow)=bytes.addingReportingOverflow(reserve)
        guard !overflow,available>=required else {
            func gib(_ value:UInt64)->String {String(format:"%.1f GiB",Double(value)/1073741824)}
            throw StudioError("Không đủ dung lượng trống để chuẩn bị IPA. Cần khoảng \(overflow ? "quá lớn":gib(required)) (gồm vùng dự phòng), hiện còn \(gib(available)). Giải phóng dung lượng rồi bấm Kiểm tra IPA để thử lại; nếu IPA đã ký và lưu thì không cần ký lại.")
        }
    }
    static func require(bytes:UInt64,at directory:URL)throws {
        var existing=directory
        while !FileManager.default.fileExists(atPath:existing.path) {
            let parent=existing.deletingLastPathComponent()
            guard parent.path != existing.path else{throw StudioError("Không xác định được ổ đĩa lưu IPA.")}
            existing=parent
        }
        let info=try FileManager.default.attributesOfFileSystem(forPath:existing.path)
        guard let available=info[.systemFreeSize] as? NSNumber else{throw StudioError("Không đọc được dung lượng trống của ổ đĩa lưu IPA.")}
        try validate(available:available.uint64Value,bytes:bytes)
    }
}
struct IPAMetadata {
    let version: String
    let build: String
    var displayName = ""
    var isExtension = false
    static func read(_ url: URL) throws -> IPAMetadata {
        let entries=try ZIPGuard.validate(url)
        let matches=entries.filter { name in
            let parts=name.split(separator:"/",omittingEmptySubsequences:false)
            return parts.count==3 && parts[0]=="Payload" && (parts[1].hasSuffix(".app") || parts[1].hasSuffix(".appex")) && parts[2]=="Info.plist"
        }
        guard matches.count==1 else {throw StudioError("IPA phải chứa đúng một Info.plist của app chính.")}
        // unzip treats member arguments as patterns; escape them without invoking a shell.
        var member=""
        for character in matches[0] {
            if "[]*?".contains(character) {member.append("\\")}
            member.append(character)
        }
        let data=try Command.require("/usr/bin/unzip",["-p",url.path,member]).data
        guard let info=try PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any] else {throw StudioError("Info.plist của IPA không hợp lệ.")}
        return from(info:info,isExtension:matches[0].split(separator:"/")[1].hasSuffix(".appex"))
    }
    static func from(info:[String:Any],isExtension:Bool)->IPAMetadata {
        IPAMetadata(version:info["CFBundleShortVersionString"] as? String ?? "",build:info["CFBundleVersion"] as? String ?? "",displayName:info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? "",isExtension:isExtension)
    }
}
struct IPAPackage {
    let root: URL; let app: URL; let executable: URL; let info: [String:Any]
    var bundle: String { info["CFBundleIdentifier"] as? String ?? "" }
    var version: String { info["CFBundleShortVersionString"] as? String ?? "" }
    var build: String { info["CFBundleVersion"] as? String ?? "" }
    static func extract(_ ipa: URL, into root: URL) throws -> IPAPackage {
        let archive=try ZIPGuard.inspect(ipa)
        try DiskSpace.require(bytes:archive.expandedBytes,at:root)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        do {_ = try Command.require("/usr/bin/ditto",["-x","-k",ipa.path,root.path])}
        catch {
            if error.localizedDescription.localizedCaseInsensitiveContains("No space left on device") {
                throw StudioError("Ổ đĩa vừa hết dung lượng khi giải nén IPA. Giải phóng dung lượng rồi thử lại bước kiểm tra; file IPA đã lưu vẫn được giữ. Chi tiết: \(error.localizedDescription)")
            }
            throw error
        }
        return try open(root:root)
    }
    static func open(root:URL) throws -> IPAPackage {
        let apps=try FileManager.default.contentsOfDirectory(at:root.appendingPathComponent("Payload"),includingPropertiesForKeys:nil).filter{["app","appex"].contains($0.pathExtension.lowercased())}
        guard apps.count==1 else {throw StudioError("Đầu vào phải chứa đúng một app hoặc extension chính.")}
        return try inspect(bundle:apps[0],root:root)
    }
    static func inspect(bundle:URL,root:URL) throws -> IPAPackage {
        let info=try PropertyListSerialization.propertyList(from:Data(contentsOf:bundle.appendingPathComponent("Info.plist")),format:nil) as? [String:Any] ?? [:]
        guard let name=info["CFBundleExecutable"] as? String,!name.isEmpty,URL(fileURLWithPath:name).lastPathComponent==name,!name.contains("\\"),name != ".",name != "..",let identifier=info["CFBundleIdentifier"] as? String,!identifier.isEmpty else {throw StudioError("Info.plist thiếu executable hoặc Bundle ID hợp lệ.")}
        let exe=bundle.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath:exe.path) else {throw StudioError("Thiếu executable của app.")}
        return IPAPackage(root:root,app:bundle,executable:exe,info:info)
    }
    func inject(_ files: [InjectedFile]) throws {
        var binary=try Data(contentsOf:executable),targets=Set<String>()
        var embedded:[EmbeddedCode]=[],minimum="0"
        for file in files {
            let source=URL(fileURLWithPath:file.path)
            guard FileManager.default.fileExists(atPath:source.path) else{throw StudioError("Không tìm thấy \(file.name).")}
            try InputArchive.validateTree(source)
            if file.resource {
                guard !["info.plist","embedded.mobileprovision","_codesignature"].contains(file.name.lowercased()),file.name != executable.lastPathComponent else{throw StudioError("Resource không được ghi đè thành phần hệ thống của app.")}
                let target=app.appendingPathComponent(file.name)
                guard targets.insert(target.path.lowercased()).inserted,!FileManager.default.fileExists(atPath:target.path) else{throw StudioError("App đã có \(file.name). Hãy dùng đầu vào gốc.")}
                try FileManager.default.copyItem(at:source,to:target)
                continue
            }
            guard ["dylib","framework"].contains(source.pathExtension.lowercased()) else{throw StudioError("Chọn dylib hoặc framework; file dữ liệu cần đánh dấu Resource.")}
            let name=source.deletingPathExtension().lastPathComponent
            guard !name.isEmpty,!name.contains("\\"),name != ".",name != ".." else{throw StudioError("Tên thư viện không hợp lệ.")}
            let target=app.appendingPathComponent("Frameworks/"+name+".framework")
            guard targets.insert(target.path.lowercased()).inserted,!FileManager.default.fileExists(atPath:target.path) else{throw StudioError("App đã có \(name).framework. Hãy dùng đầu vào gốc để tránh tiêm trùng.")}
            let original:URL
            if source.pathExtension.lowercased()=="framework" {
                let info=try EmbeddedCode.readInfo(source)
                guard info["CFBundleExecutable"] as? String==name else{throw StudioError("Framework \(source.lastPathComponent) phải có executable cùng tên framework.")}
                original=source.appendingPathComponent(name)
            }else{original=source}
            let library=try Data(contentsOf:original);try MachO.validateLibrary(library)
            let minOS=try MachO.minimumOSVersion(library)
            if minimum.compare(minOS,options:.numeric) == .orderedAscending {minimum=minOS}
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            if source.pathExtension.lowercased()=="framework" {try FileManager.default.copyItem(at:source,to:target)}
            else {
                try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
                try FileManager.default.copyItem(at:source,to:target.appendingPathComponent(name))
            }
            let code=EmbeddedCode(source:source,framework:target,name:name,minimumOS:minOS)
            try code.completeMetadata()
            try MachO.addLoad("@executable_path/Frameworks/"+name+".framework/"+name,to:&binary)
            embedded.append(code)
        }
        // Only edit copies. Resolve dependencies between libraries selected in this job.
        for code in embedded {
            var arguments=["install_name_tool","-id","@rpath/"+code.name+".framework/"+code.name]
            let data=try Data(contentsOf:code.executable)
            var dependencies=Set<String>()
            for (offset,size) in try MachO.slices(data) {
                for path in try MachO.layout(data,offset:offset,size:size,type:6).3 {dependencies.insert(path)}
            }
            for path in dependencies where !path.hasPrefix("/usr/lib/") && !path.hasPrefix("/System/Library/") {
                if let dependency=embedded.first(where:{
                    ($0.source.pathExtension.lowercased()=="dylib" && URL(fileURLWithPath:path).lastPathComponent==$0.source.lastPathComponent) || path.hasSuffix("/"+$0.name+".framework/"+$0.name)
                }) {
                    arguments += ["-change",path,"@loader_path/../"+dependency.name+".framework/"+dependency.name]
                }
            }
            arguments.append(code.executable.path)
            do {_ = try Command.require("/usr/bin/xcrun",arguments)}catch{throw StudioError("Không chỉnh được install name của \(code.name) trên bản sao. Thư viện cần header padding phù hợp. \(error.localizedDescription)")}
        }
        try binary.write(to:executable)
        try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:executable.path)
        if minimum != "0" {
            var current=try EmbeddedCode.readInfo(app)
            if (current["MinimumOSVersion"] as? String ?? "0").compare(minimum,options:.numeric) == .orderedAscending {
                current["MinimumOSVersion"]=minimum
                try PropertyListSerialization.data(fromPropertyList:current,format:.xml,options:0).write(to:app.appendingPathComponent("Info.plist"),options:.atomic)
            }
        }
    }
    func writeConfiguration(_ config: [String:Any]) throws {
        let allowed=["APIBaseURL","CustomerID","GameID","BundleID","GameToken","SupportText"]
        var values: [String:String]=[:]
        for name in allowed { guard let value=config[name] as? String else { throw StudioError("Cấu hình GameAccess thiếu \(name).") }; values[name]=value }
        // The deployed backend may still supply the older generic support text.
        values["SupportText"]="Game đã bị khóa. Vui lòng liên hệ Telegram @atus176."
        try PropertyListSerialization.data(fromPropertyList:values,format:.xml,options:0).write(to:app.appendingPathComponent("GameAccess.plist"),options:.atomic)
        var supportedInfo=info
        if (info["MinimumOSVersion"] as? String ?? "0").compare("15.0",options:.numeric) == .orderedAscending {
            supportedInfo["MinimumOSVersion"]="15.0"
            try PropertyListSerialization.data(fromPropertyList:supportedInfo,format:.xml,options:0).write(to:app.appendingPathComponent("Info.plist"),options:.atomic)
        }
    }
    func export(_ output: URL) throws {
        guard !FileManager.default.fileExists(atPath:output.path) else { throw StudioError("IPA trung gian đã tồn tại.") }
        _ = try Command.require("/usr/bin/zip",["-qry",output.path,"."],directory:root)
        try ZIPGuard.validate(output)
    }
}
enum MachO {
    static func slices(_ data: Data) throws -> [(Int,Int)] {
        let magic=try data.integer(0)
        if magic==0xfeedfacf { return [(0,data.count)] }
        guard magic==0xbebafeca else { throw StudioError("Chỉ hỗ trợ Mach-O 64-bit arm64 hoặc universal chứa arm64.") }
        let count=Int(try data.integer(4,big:true)); guard count>0,count<=16 else { throw StudioError("Fat Mach-O không hợp lệ.") }
        var result: [(Int,Int)] = []
        for i in 0..<count {
            let offset=Int(try data.integer(8+i*20+8,big:true)), size=Int(try data.integer(8+i*20+12,big:true))
            guard offset>=8+count*20,size>=32,offset<=data.count-size,result.allSatisfy({offset >= $0.0+$0.1 || offset+size <= $0.0}) else { throw StudioError("Fat Mach-O có slice không hợp lệ.") }
            result.append((offset,size))
        }
        return result
    }
    static func layout(_ data: Data, offset: Int, size: Int, type: UInt64) throws -> (Int,Int,Int,[String]) {
        guard try data.integer(offset)==0xfeedfacf,try data.integer(offset+4)==0x100000c,try data.integer(offset+12)==type else { throw StudioError("Kiến trúc chưa hỗ trợ. Bản này yêu cầu iPhoneOS arm64.") }
        let count=Int(try data.integer(offset+16)), commands=Int(try data.integer(offset+20)), end=offset+32+commands
        guard count<=commands/8,end<=offset+size else { throw StudioError("Header Mach-O không hợp lệ.") }
        var cursor=offset+32,first=offset+size,platform: UInt64=0,names:[String]=[]
        for _ in 0..<count {
            let cmd=try data.integer(cursor), length=Int(try data.integer(cursor+4))
            guard length>=8,length%8==0,cursor+length<=end else { throw StudioError("Load command bị lỗi.") }
            if cmd==0x19 {
                guard length>=72 else { throw StudioError("Segment Mach-O bị lỗi.") }
                let sections=Int(try data.integer(cursor+64)); guard 72+sections*80<=length else { throw StudioError("Section Mach-O bị lỗi.") }
                for i in 0..<sections {
                    let p=cursor+72+i*80, sizeOfSection=try data.integer(p+40,8), fileOffset=Int(try data.integer(p+48)), flags=(try data.integer(p+64))&255
                    if sizeOfSection>0,fileOffset>0,![UInt64(1),12,18].contains(flags) {
                        guard offset+fileOffset>=end,UInt64(fileOffset)+sizeOfSection<=UInt64(size) else { throw StudioError("Section nằm ngoài binary.") }
                        first=min(first,offset+fileOffset)
                    }
                }
            }
            if cmd==0x2c||cmd==0x21 { guard length>=24,try data.integer(cursor+16)==0 else { throw StudioError("IPA còn mã hóa; không thể tiêm file vào gói này.") } }
            if cmd==0x32 { guard length>=24 else { throw StudioError("Platform command bị lỗi.") }; platform=try data.integer(cursor+8) }
            if cmd==0x25 && platform==0 { platform=2 }
            if [UInt64(0xc),0x80000018,0x8000001f,0x80000023].contains(cmd) {
                guard length>=24 else { throw StudioError("Dylib command bị lỗi.") }
                let nameOffset=Int(try data.integer(cursor+8)); guard nameOffset>=24,nameOffset<length else { throw StudioError("Dylib name bị lỗi.") }
                names.append(String(decoding:data[(cursor+nameOffset)..<(cursor+length)].prefix(while:{$0 != 0}),as:UTF8.self))
            }
            cursor+=length
        }
        guard cursor==end,platform==2 else { throw StudioError("Yêu cầu binary dành cho thiết bị iPhoneOS.") }
        return (count,commands,first-end,names)
    }
    static func minimumOSVersion(_ data:Data) throws -> String {
        var maximum:UInt64=0
        for (offset,size) in try slices(data) {
            let (count,_,_,_)=try layout(data,offset:offset,size:size,type:6)
            var cursor=offset+32
            for _ in 0..<count {
                let cmd=try data.integer(cursor),length=Int(try data.integer(cursor+4))
                if cmd==0x32 {maximum=max(maximum,try data.integer(cursor+12))}
                if cmd==0x25 {maximum=max(maximum,try data.integer(cursor+8))}
                cursor+=length
            }
        }
        let base="\((maximum>>16)&65535).\((maximum>>8)&255)"
        return maximum&255==0 ? base : base+".\(maximum&255)"
    }
    static func validateLibrary(_ data: Data) throws {
        for (offset,size) in try slices(data) { _ = try layout(data,offset:offset,size:size,type:6) }
    }
    static func addLoad(_ name: String,to data: inout Data) throws {
        guard !name.contains("\0") else { throw StudioError("Tên thư viện không hợp lệ.") }
        let bytes=Array(name.utf8)+[UInt8(0)], length=(24+bytes.count+7)/8*8
        for (offset,size) in try slices(data) {
            let (count,commands,slack,names)=try layout(data,offset:offset,size:size,type:2)
            guard !names.contains(name) else { throw StudioError("Thư viện đã được tiêm: \(URL(fileURLWithPath:name).lastPathComponent).") }
            let cursor=offset+32+commands
            guard slack>=length,data[cursor..<cursor+length].allSatisfy({$0==0}) else { throw StudioError("Binary không đủ header padding để tiêm an toàn.") }
            data.put32(cursor,0xc);data.put32(cursor+4,UInt32(length));data.put32(cursor+8,24);data.put32(cursor+12,0);data.put32(cursor+16,0x10000);data.put32(cursor+20,0x10000)
            data.replaceSubrange(cursor+24..<cursor+24+bytes.count,with:bytes)
            data.put32(offset+16,UInt32(count+1));data.put32(offset+20,UInt32(commands+length))
        }
    }
}

// Normalize supported upstream input formats on private copies, before invoking its signer.
enum InputArchive {
    static let extensions=["ipa","app","appex","xcarchive","deb"]
    static func metadata(_ source:URL) throws -> IPAMetadata {
        let kind=source.pathExtension.lowercased()
        if kind=="ipa" {return try IPAMetadata.read(source)}
        if kind=="app" || kind=="appex" {
            let package=try IPAPackage.inspect(bundle:source,root:source.deletingLastPathComponent())
            return .from(info:package.info,isExtension:kind=="appex")
        }
        if kind=="xcarchive" {
            let app=try archiveApp(source)
            return try metadata(app)
        }
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("gameaccess-preview-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let package=try prepare(source,into:root)
        return .from(info:package.info,isExtension:package.app.pathExtension=="appex")
    }
    private static func archiveApp(_ source:URL) throws -> URL {
        let directory=source.appendingPathComponent("Products/Applications")
        let apps=try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil).filter{$0.pathExtension.lowercased()=="app"}
        guard apps.count==1 else{throw StudioError("xcarchive phải có đúng một app trong Products/Applications.")}
        return apps[0]
    }
    static func validateTree(_ source:URL) throws {
        guard try source.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else{throw StudioError("Không dùng đường dẫn symlink làm đầu vào.")}
        if let nodes=FileManager.default.enumerator(at:source,includingPropertiesForKeys:[.isSymbolicLinkKey]) {
            for case let node as URL in nodes {
                if try node.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink==true {throw StudioError("Gói đầu vào có symlink chưa được hỗ trợ: \(node.lastPathComponent).")}
            }
        }
    }
    static func prepare(_ source:URL,into root:URL) throws -> IPAPackage {
        let kind=source.pathExtension.lowercased()
        guard extensions.contains(kind) else{throw StudioError("Chọn IPA, app, appex, xcarchive hoặc deb.")}
        if kind=="ipa" {return try IPAPackage.extract(source,into:root)}
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        var app=source
        if kind=="xcarchive" {app=try archiveApp(source)}
        if kind=="deb" {
            let folder=root.appendingPathComponent("Deb");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let members=try Command.require("/usr/bin/tar",["-tf",source.path]).text.split(whereSeparator:\.isNewline).map{String($0).trimmingCharacters(in:.whitespacesAndNewlines)}
            let valid=["data.tar","data.tar.gz","data.tar.bz2","data.tar.lzma","data.tar.xz"]
            let archives=members.filter{valid.contains($0)}
            guard archives.count==1 else{throw StudioError("Không tìm thấy data.tar hợp lệ trong deb.")}
            _ = try Command.require("/usr/bin/tar",["--no-same-owner","--no-same-permissions","--safe-writes","-xf",source.path,"-C",folder.path,archives[0]])
            let payload=folder.appendingPathComponent(archives[0])
            let names=try Command.require("/usr/bin/tar",["-tf",payload.path]).text.split(whereSeparator:\.isNewline)
            guard !names.isEmpty,names.count<=200000,names.allSatisfy({!$0.hasPrefix("/") && !$0.contains("\\") && !$0.split(separator:"/").contains("..")}) else{throw StudioError("data.tar có đường dẫn không an toàn.")}
            let details=try Command.require("/usr/bin/tar",["-tvf",payload.path]).text.split(whereSeparator:\.isNewline)
            guard details.allSatisfy({$0.first != "l" && $0.first != "h"}) else{throw StudioError("deb có liên kết file chưa hỗ trợ.")}
            let extracted=folder.appendingPathComponent("Unpacked");try FileManager.default.createDirectory(at:extracted,withIntermediateDirectories:true)
            _ = try Command.require("/usr/bin/tar",["--no-same-owner","--no-same-permissions","--safe-writes","-xf",payload.path,"-C",extracted.path])
            let candidates=[extracted.appendingPathComponent("Applications"),extracted.appendingPathComponent("var/mobile/Applications")]
            let bundles=try candidates.flatMap{path -> [URL] in
                guard FileManager.default.fileExists(atPath:path.path) else{return []}
                return try FileManager.default.contentsOfDirectory(at:path,includingPropertiesForKeys:nil).filter{$0.pathExtension=="app"}
            }
            guard bundles.count==1 else{throw StudioError("deb phải có đúng một app trong Applications hoặc var/mobile/Applications.")}
            app=bundles[0]
        }
        try validateTree(app)
        let payload=root.appendingPathComponent("Payload");try FileManager.default.createDirectory(at:payload,withIntermediateDirectories:true)
        let target=payload.appendingPathComponent(app.lastPathComponent)
        guard !root.standardizedFileURL.path.hasPrefix(app.standardizedFileURL.path+"/") else{throw StudioError("Thư mục xử lý không được nằm trong app nguồn.")}
        try FileManager.default.copyItem(at:app,to:target)
        var supportSource:URL?
        if kind=="xcarchive" {supportSource=source.appendingPathComponent("SwiftSupport")}
        if kind=="app" {
            let parent=source.deletingLastPathComponent()
            if parent.lastPathComponent=="Payload" {supportSource=parent.deletingLastPathComponent().appendingPathComponent("SwiftSupport")}
            else if parent.lastPathComponent=="Applications",parent.deletingLastPathComponent().lastPathComponent=="Products",parent.deletingLastPathComponent().deletingLastPathComponent().pathExtension=="xcarchive" {supportSource=parent.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SwiftSupport")}
            else {supportSource=parent.appendingPathComponent("SwiftSupport")}
        }
        if let support=supportSource,FileManager.default.fileExists(atPath:support.path) {
            try validateTree(support);try FileManager.default.copyItem(at:support,to:root.appendingPathComponent("SwiftSupport"))
        }
        if kind=="deb" {try FileManager.default.removeItem(at:root.appendingPathComponent("Deb"))}
        return try IPAPackage.open(root:root)
    }
    static func download(_ location:String,into directory:URL) async throws -> URL {
        guard let url=URL(string:location),["http","https"].contains(url.scheme?.lowercased() ?? ""),url.host != nil else{throw StudioError("URL đầu vào phải bắt đầu bằng http:// hoặc https://.")}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let configuration=URLSessionConfiguration.ephemeral;configuration.timeoutIntervalForResource=3600
        let session=URLSession(configuration:configuration);defer{session.finishTasksAndInvalidate()}
        let (temporary,response)=try await session.download(for:URLRequest(url:url,timeoutInterval:120))
        defer{try? FileManager.default.removeItem(at:temporary)}
        guard let response=response as? HTTPURLResponse,(200..<300).contains(response.statusCode) else{throw StudioError("Không tải được đầu vào từ URL.")}
        let suggested=URL(fileURLWithPath:response.suggestedFilename ?? url.lastPathComponent).lastPathComponent
        let suffix=URL(fileURLWithPath:suggested).pathExtension.lowercased()
        let kind=["ipa","deb"].contains(suffix) ? suffix : "ipa"
        let target=directory.appendingPathComponent("download-"+UUID().uuidString+"."+kind)
        try FileManager.default.moveItem(at:temporary,to:target)
        return target
    }
}

private struct EmbeddedCode {
    let source:URL
    let framework:URL
    let name:String
    let minimumOS:String
    var executable:URL {framework.appendingPathComponent(name)}
    static func readInfo(_ bundle:URL) throws -> [String:Any] {
        guard let value=try PropertyListSerialization.propertyList(from:Data(contentsOf:bundle.appendingPathComponent("Info.plist")),format:nil) as? [String:Any] else{throw StudioError("Info.plist không hợp lệ: \(bundle.lastPathComponent).")}
        return value
    }
    func completeMetadata() throws {
        var info=source.pathExtension.lowercased()=="framework" ? try Self.readInfo(framework) : [:]
        let digest=SHA256.hash(data:Data(name.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
        info["CFBundleExecutable"]=name;info["CFBundleName"]=name;info["CFBundlePackageType"]="FMWK";info["CFBundleInfoDictionaryVersion"]="6.0"
        if (info["CFBundleIdentifier"] as? String ?? "").isEmpty {info["CFBundleIdentifier"]="vn.gameaccess.library.lib"+digest}
        if (info["CFBundleShortVersionString"] as? String ?? "").isEmpty {info["CFBundleShortVersionString"]="1.0.0"}
        if (info["CFBundleVersion"] as? String ?? "").isEmpty {info["CFBundleVersion"]="1"}
        info["CFBundleSupportedPlatforms"]=["iPhoneOS"];info["MinimumOSVersion"]=minimumOS
        try PropertyListSerialization.data(fromPropertyList:info,format:.xml,options:0).write(to:framework.appendingPathComponent("Info.plist"),options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:executable.path)
    }
}

// Checks known distribution packaging failures; this is not Apple's server-side validation.
enum DistributionAudit {
    static func repairAndValidate(_ package:IPAPackage,swiftDirectories:[URL]?=nil) throws {
        let fm=FileManager.default
        if package.app.pathExtension.lowercased() != "appex",let nodes=fm.enumerator(at:package.app,includingPropertiesForKeys:nil) {
            for case let library as URL in nodes where library.pathExtension=="dylib" && library.lastPathComponent.hasPrefix("libswift") {
                let parent=library.deletingLastPathComponent(),owner=parent.deletingLastPathComponent()
                guard parent.lastPathComponent=="Frameworks",["app","appex"].contains(owner.pathExtension.lowercased()) else{continue}
                let info=try EmbeddedCode.readInfo(owner),platforms=info["CFBundleSupportedPlatforms"] as? [String] ?? ["iPhoneOS"]
                let platform=platforms.contains("WatchOS") ? "watchos" : platforms.contains("AppleTVOS") ? "appletvos" : "iphoneos"
                let support=package.root.appendingPathComponent("SwiftSupport/"+platform+"/"+library.lastPathComponent)
                if fm.fileExists(atPath:support.path) {continue}
                let expected=try uuids(library)
                let directories: [URL]
                if let supplied=swiftDirectories {directories=supplied}
                else {directories=try installedSwiftDirectories(platform:platform)}
                var match:URL?
                for directory in directories {
                    let candidate=directory.appendingPathComponent(library.lastPathComponent)
                    if fm.fileExists(atPath:candidate.path),let found=try? uuids(candidate),!expected.isEmpty,expected.allSatisfy({found[$0.key]==$0.value}) {match=candidate;break}
                }
                if let match=match {
                    try fm.createDirectory(at:support.deletingLastPathComponent(),withIntermediateDirectories:true)
                    try fm.copyItem(at:match,to:support)
                }
            }
        }
        try validate(package)
    }
    private static func installedSwiftDirectories(platform:String) throws -> [URL] {
        let developer=try Command.require("/usr/bin/xcode-select",["-p"]).text.trimmingCharacters(in:.whitespacesAndNewlines)
        let library=URL(fileURLWithPath:developer).appendingPathComponent("Toolchains/XcodeDefault.xctoolchain/usr/lib")
        guard let directories=try? FileManager.default.contentsOfDirectory(at:library,includingPropertiesForKeys:nil) else{return []}
        return directories.filter{$0.lastPathComponent.hasPrefix("swift")}.map{$0.appendingPathComponent(platform)}
    }
    static func validate(_ package:IPAPackage) throws {
        let fm=FileManager.default
        var swift:[(URL,String)]=[]
        if let nodes=fm.enumerator(at:package.app,includingPropertiesForKeys:[.isSymbolicLinkKey]) {
            for case let path as URL in nodes {
                if try path.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink==true {throw StudioError("Gói có symlink chưa hỗ trợ: \(path.lastPathComponent).")}
                if path.pathExtension.lowercased()=="framework" {
                    let info=try EmbeddedCode.readInfo(path),name=path.deletingPathExtension().lastPathComponent
                    guard info["CFBundlePackageType"] as? String=="FMWK",info["CFBundleExecutable"] as? String==name,fm.fileExists(atPath:path.appendingPathComponent(name).path),!(info["CFBundleIdentifier"] as? String ?? "").isEmpty,!(info["CFBundleVersion"] as? String ?? "").isEmpty,!(info["CFBundleShortVersionString"] as? String ?? "").isEmpty else{throw StudioError("Framework \(path.lastPathComponent) thiếu metadata chuẩn hoặc executable. Cần bản framework được build đúng từ SDK/source.")}
                }
                if path.pathExtension.lowercased()=="dylib" {
                    let parent=path.deletingLastPathComponent(),owner=parent.deletingLastPathComponent()
                    guard path.lastPathComponent.hasPrefix("libswift"),parent.lastPathComponent=="Frameworks",["app","appex"].contains(owner.pathExtension.lowercased()) else{throw StudioError("IPA còn dylib rời \(path.lastPathComponent), có thể gây ITMS-90426 trên TestFlight. Dùng app nguồn và tiêm thư viện qua GameAccess Studio để đóng gói thành framework.")}
                    let info=try EmbeddedCode.readInfo(owner),platforms=info["CFBundleSupportedPlatforms"] as? [String] ?? ["iPhoneOS"]
                    let platform=platforms.contains("WatchOS") ? "watchos" : platforms.contains("AppleTVOS") ? "appletvos" : "iphoneos"
                    swift.append((path,platform))
                }
            }
        }
        if package.app.pathExtension.lowercased()=="appex" {return}
        for (library,platform) in swift {
            let support=package.root.appendingPathComponent("SwiftSupport/"+platform+"/"+library.lastPathComponent)
            guard fm.fileExists(atPath:support.path) else{throw StudioError("Thiếu SwiftSupport/\(platform)/\(library.lastPathComponent). Chọn IPA xuất theo App Store Connect hoặc xcarchive gốc có SwiftSupport. App sẽ không đoán/copy thư viện Swift khác phiên bản.")}
            let embedded=try uuids(library),original=try uuids(support)
            guard !embedded.isEmpty,embedded.allSatisfy({original[$0.key]==$0.value}) else{throw StudioError("SwiftSupport không khớp binary \(library.lastPathComponent). Cần IPA/xcarchive xuất cùng bản build.")}
        }
        let support=package.root.appendingPathComponent("SwiftSupport")
        if fm.fileExists(atPath:support.path),let files=fm.enumerator(at:support,includingPropertiesForKeys:[.isRegularFileKey]) {
            for case let path as URL in files {
                if try path.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true,!path.lastPathComponent.hasPrefix("libswift") || path.pathExtension != "dylib" {throw StudioError("SwiftSupport chứa file không phù hợp: \(path.lastPathComponent). Cần gói xuất sạch từ Xcode.")}
            }
        }
    }
    private static func uuids(_ binary:URL) throws -> [String:String] {
        let output=try Command.require("/usr/bin/xcrun",["dwarfdump","--uuid",binary.path]).text
        let regex=try NSRegularExpression(pattern:"UUID: ([0-9A-Fa-f-]+) \\(([^)]+)\\)")
        var result:[String:String]=[:]
        for match in regex.matches(in:output,range:NSRange(output.startIndex...,in:output)) {
            if let id=Range(match.range(at:1),in:output),let arch=Range(match.range(at:2),in:output) {result[String(output[arch])]=String(output[id]).uppercased()}
        }
        return result
    }
}
