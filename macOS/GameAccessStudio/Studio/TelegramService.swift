import Foundation
import Combine
import Security

@MainActor final class TelegramService:ObservableObject {
    @Published var apiID=""
    @Published var apiHash=""
    @Published var phone=""
    @Published var code=""
    @Published var password=""
    @Published var email=""
    @Published var qrLink="" // Native view only. Never included in HTTP DTO or logs.
    @Published var phase="setup"
    @Published var status="Kết nối Telegram một lần trên Mac để tải IPA trực tiếp."
    @Published var error=""
    @Published var working=false
    @Published var loadingSavedConnection=false
    @Published var candidates:[TelegramIPA]=[]
    @Published var downloads:[TelegramDownload]=[]
    @Published var connection=""
    @Published var recipient:TelegramRecipient?
    @Published var exportSelection:TelegramFileSelection?
    @Published var uploads:[TelegramUpload]=[]
    @Published var preparingExport=false
    @Published var uploading=false
    private var uploadsLoaded=true
    private var sendWaiter:(String,CheckedContinuation<Void,Error>)?
    private var sendTimeout:Task<Void,Never>?
    private var earlySendUpdates:[[String:Any]]=[]
    var sendTimeoutNanoseconds:UInt64=6*60*60*1_000_000_000
    let root:URL
    let downloadRoot:URL
    var makeTransport:()throws->TelegramTransport = {try TelegramClient()}
    var writeConnectionSecret:(String)throws->Void = {try Secrets.write("telegram.connection",$0)}
    private var credentials:TelegramCredentials?
    private var client:TelegramTransport?
    private var activity:NSObjectProtocol?
    private var lastSave=Date.distantPast
    private var finalizing=Set<String>()
    private var loaded=true
    private var fileRequestActive=false
    private var sample:(bytes:Int64,time:Date)?
    @Published var bytesPerSecond:Double=0
    var ready:Bool {phase=="ready"}
    var hasSavedConnection:Bool {credentials != nil}
    var isDownloading:Bool {downloads.contains{["downloading","finalizing"].contains($0.state)}}
    var pending:Bool {isDownloading || working || uploading || preparingExport}
    var blocksCleanup:Bool {isDownloading || uploading || preparingExport || (working && !loadingSavedConnection)}
    var outgoingRoot:URL {root.appendingPathComponent("Outgoing",isDirectory:true)}
    var uploadManifest:URL {root.appendingPathComponent("uploads.json")}
    var protectedUploads:[String] {uploads.filter{["preparing","submitting","uploading","attention"].contains($0.state)}.map(\.path)}
    @discardableResult func clearFinishedDownloads(cleanedPaths:Set<String>)throws->Int {
        guard !blocksCleanup else{throw StudioError("Chờ Telegram hoàn tất hoặc tạm dừng tải trước khi dọn tiến độ.")}
        guard loaded else{throw StudioError("Lịch sử Telegram chưa đọc được; không ghi đè file cũ.")}
        let previous=downloads
        downloads.removeAll {job in
            job.state=="complete" || (!job.path.isEmpty && cleanedPaths.contains(job.path)) ||
            (job.state=="failed" && job.path.isEmpty && job.message.hasPrefix("IPA đã được chuyển vào Thùng rác khi dọn file."))
        }
        let count=previous.count-downloads.count
        guard count>0 else{return 0}
        do{try save()}catch{downloads=previous;throw error}
        status="Đã xóa \(count) mục tải đã hoàn tất khỏi tiến độ Telegram."
        return count
    }
    var cache:URL {downloadRoot.appendingPathComponent(".telegram-cache")}
    var manifest:URL {root.appendingPathComponent("downloads.json")}
    init(root:URL,downloadRoot:URL?=nil,loadSecrets:Bool=true,transportOverride:TelegramTransport?=nil) {
        self.root=root.resolvingSymlinksInPath()
        self.downloadRoot=(downloadRoot ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/GameAccess/Telegram")).resolvingSymlinksInPath()
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            if FileManager.default.fileExists(atPath:manifest.path) {
                downloads=try JSONDecoder().decode([TelegramDownload].self,from:Data(contentsOf:manifest))
                for i in downloads.indices where ["downloading","finalizing"].contains(downloads[i].state) {
                    if downloads[i].state=="finalizing",!downloads[i].path.isEmpty,(try? TelegramRules.validateFile(URL(fileURLWithPath:downloads[i].path),in:self.downloadRoot,bytes:downloads[i].bytes)) != nil {
                        downloads[i].state="complete";downloads[i].received=downloads[i].bytes;downloads[i].message="Đã khôi phục IPA tải xong trên Mac."
                    }else{downloads[i].state="paused";downloads[i].message="Phiên tải trước đã dừng. Bấm Tiếp tục để tải phần còn lại trên Mac."}
                }
            }
        }catch{loaded=false;self.error="Không đọc được lịch sử tải Telegram; giữ nguyên dữ liệu cũ."}
        do {
            if FileManager.default.fileExists(atPath:uploadManifest.path) {
                uploads=try JSONDecoder().decode([TelegramUpload].self,from:Data(contentsOf:uploadManifest))
                for i in uploads.indices where ["queued","preparing","submitting","uploading"].contains(uploads[i].state) {
                    uploads[i].state="attention";uploads[i].message="Dịch vụ đã khởi động lại. Kiểm tra tin nhắn Telegram trước khi gửi lại; không tự gửi lại IPA."
                }
            }
        }catch{uploadsLoaded=false;self.error="Không đọc được tiến độ gửi Telegram; giữ nguyên dữ liệu cũ."}
        if let transport=transportOverride {client=transport;transport.update={[weak self] in self?.handle($0)};phase="ready"}
        if loadSecrets {working=true;loadingSavedConnection=true;Task {
            defer{working=false;loadingSavedConnection=false}
            do {
                let storedText=try await Task.detached{try Secrets.read("telegram.connection")}.value
                loadingSavedConnection=false
                guard let text=storedText else{return}
                let stored=try JSONDecoder().decode(TelegramCredentials.self,from:Data(text.utf8));try stored.validate()
                credentials=stored;apiID=String(stored.apiID);apiHash=stored.apiHash
                try start()
            }catch{self.error="Chưa đọc được kết nối Telegram từ Keychain. Kết nối lại trong mục Telegram trên Mac."}
        }}
    }
    private func save() throws {
        guard loaded else{throw StudioError("Lịch sử Telegram chưa đọc được; không ghi đè file cũ.")}
        try JSONEncoder().encode(downloads).write(to:manifest,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:manifest.path)
        lastSave=Date()
    }
    private func secureFolders() throws {
        let fm=FileManager.default
        for folder in [downloadRoot,cache,root.appendingPathComponent("Database")] {
            try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            guard folder.standardizedFileURL.path==folder.resolvingSymlinksInPath().path else{throw StudioError("Thư mục Telegram không được là liên kết.")}
            try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:folder.path)
        }
    }
    func connect() {
        guard !working,client==nil else{return}
        working=true;error=""
        let id=Int(apiID) ?? 0,hash=apiHash.trimmingCharacters(in:.whitespacesAndNewlines)
        Task {
            defer{working=false}
            do {
                var bytes=[UInt8](repeating:0,count:32)
                guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes)==errSecSuccess else{throw StudioError("Không tạo được khóa dữ liệu Telegram.")}
                let key=credentials?.databaseKey ?? Data(bytes).base64EncodedString()
                let value=TelegramCredentials(apiID:id,apiHash:hash,databaseKey:key);try value.validate()
                let text=String(decoding:try JSONEncoder().encode(value),as:UTF8.self)
                let writer=writeConnectionSecret
                try await Task.detached{try writer(text)}.value
                credentials=value;try start()
            }catch{self.error=error.localizedDescription}
        }
    }
    func connectFromWeb(apiID:String,apiHash:String)throws {
        guard !pending,client==nil else{throw StudioError("Kết nối Telegram đang mở hoặc đang xử lý. Đóng kết nối trước khi đổi cấu hình.")}
        let value=TelegramCredentials(apiID:Int(apiID) ?? 0,apiHash:apiHash.trimmingCharacters(in:.whitespacesAndNewlines),databaseKey:Data(repeating:0,count:32).base64EncodedString())
        try value.validate()
        self.apiID=apiID;self.apiHash=value.apiHash;connect()
    }
    func reconnectSaved()throws {
        guard !pending,client==nil,credentials != nil else{throw StudioError("Chưa có cấu hình Telegram đã lưu hoặc kết nối đang mở.")}
        try start()
    }
    func authenticateFromWeb(value:String,expectedPhase:String)throws {
        guard !working,expectedPhase==phase,["phone","code","password","email","emailCode"].contains(phase),!value.isEmpty,value.utf8.count<=1024 else{throw StudioError("Bước xác nhận Telegram đã đổi hoặc dữ liệu không hợp lệ. Xem lại trạng thái trên web.")}
        switch phase {
        case "phone":guard value.range(of:#"^\+[0-9]{6,18}$"#,options:.regularExpression) != nil else{throw StudioError("Nhập số điện thoại kèm mã quốc gia, ví dụ +84…")};phone=value
        case "code","emailCode":guard value.range(of:"^[0-9A-Za-z-]{3,16}$",options:.regularExpression) != nil else{throw StudioError("Mã xác nhận không hợp lệ.")};code=value
        case "email":guard value.count<=320,value.contains("@"),!value.contains("\n") else{throw StudioError("Email không hợp lệ.")};email=value
        default:password=value
        }
        authenticate()
    }
    func disconnect() {
        guard !pending else{error="Tạm dừng tải và chờ tác vụ Telegram trước khi đóng kết nối.";return}
        client?.close();phase="closing";status="Đang đóng kết nối để sửa cấu hình…"
    }
    private func start() throws {
        guard client==nil,let credentials=credentials else{return}
        try credentials.validate();try secureFolders()
        let value=try makeTransport();client=value
        phase="connecting";status="Đang kết nối Telegram trên Mac…"
        value.update={[weak self] in self?.handle($0)}
        Task {
            do {let state=try await value.request(["@type":"getAuthorizationState"]);handleAuth(state)}
            catch{self.error=error.localizedDescription}
        }
    }
    private func handle(_ update:[String:Any]) {
        switch update["@type"] as? String {
        case "updateAuthorizationState":if let auth=update["authorization_state"] as? [String:Any] {handleAuth(auth)}
        case "updateFile":if let file=update["file"] as? [String:Any] {handleFile(file);handleUploadFile(file)}
        case "updateMessageSendSucceeded","updateMessageSendFailed":handleSendUpdate(update)
        case "updateConnectionState":
            let state=(update["state"] as? [String:Any])?["@type"] as? String ?? ""
            connection=state=="connectionStateReady" ? "Đã kết nối Telegram" : "Đang chờ kết nối Telegram; dữ liệu tải vẫn ở trên Mac."
        default:break
        }
    }
    private var settingParameters=false
    private func handleAuth(_ auth:[String:Any]) {
        guard let type=auth["@type"] as? String else{return}
        qrLink=""
        switch type {
        case "authorizationStateWaitTdlibParameters":
            guard !settingParameters,let credentials=credentials,let client=client else{return}
            settingParameters=true
            Task {
                defer{settingParameters=false}
                do {
                    _ = try await client.request(["@type":"setTdlibParameters","use_test_dc":false,"database_directory":root.appendingPathComponent("Database").path,"files_directory":cache.path,"database_encryption_key":credentials.databaseKey,"use_file_database":true,"use_chat_info_database":false,"use_message_database":false,"use_secret_chats":false,"api_id":credentials.apiID,"api_hash":credentials.apiHash,"system_language_code":"vi","device_model":"GameAccess Studio Mac","system_version":ProcessInfo.processInfo.operatingSystemVersionString,"application_version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.9.6"])
                }catch{phase="setup";self.error=error.localizedDescription}
            }
        case "authorizationStateWaitPhoneNumber":phase="phone";status="Nhập số điện thoại Telegram hoặc quét QR để liên kết tài khoản trên Mac."
        case "authorizationStateWaitCode":phase="code";status="Nhập mã Telegram gửi cho bạn. Nhập trong trang kết nối Telegram, không gửi trong chat."
        case "authorizationStateWaitPassword":phase="password";status="Telegram yêu cầu mật khẩu xác minh hai bước của bạn."
        case "authorizationStateWaitEmailAddress":phase="email";status="Telegram yêu cầu địa chỉ email xác minh."
        case "authorizationStateWaitEmailCode":phase="emailCode";status="Nhập mã xác minh gửi qua email."
        case "authorizationStateWaitOtherDeviceConfirmation":phase="qr";qrLink=auth["link"] as? String ?? "";status="Trên điện thoại: Telegram → Cài đặt → Thiết bị → Liên kết thiết bị, rồi quét QR trên Mac."
        case "authorizationStateReady":phase="ready";status="Sẵn sàng. Điện thoại chỉ ra lệnh; Mac tải trực tiếp từ Telegram.";code="";password="";phone="";email=""
        case "authorizationStateClosed":phase="setup";client=nil;recipient=nil;status="Kết nối Telegram đã đóng.";finishSendWaiter(error:StudioError("Kết nối Telegram đã đóng. Kiểm tra tin nhắn trước khi gửi lại."))
        case "authorizationStateClosing","authorizationStateLoggingOut":phase="closing";status="Đang đóng kết nối Telegram…"
        case "authorizationStateWaitRegistration":phase="unsupported";status="Dùng tài khoản Telegram đã có. Hoàn tất đăng ký/điều khoản trong ứng dụng Telegram chính thức."
        case "authorizationStateWaitPremiumPurchase":phase="unsupported";status="Telegram đang yêu cầu bước bổ sung. Xem và xử lý trong ứng dụng Telegram chính thức."
        default:phase="unsupported";status="Telegram yêu cầu bước đăng nhập chưa hỗ trợ. Mở Telegram chính thức để kiểm tra tài khoản."
        }
    }
    func authenticate(qr:Bool=false) {
        guard !working,let client=client else{return}
        var request:[String:Any]
        if qr {request=["@type":"requestQrCodeAuthentication","other_user_ids":[]]}
        else {
            switch phase {
            case "phone":request=["@type":"setAuthenticationPhoneNumber","phone_number":phone]
            case "code":request=["@type":"checkAuthenticationCode","code":code]
            case "password":request=["@type":"checkAuthenticationPassword","password":password]
            case "email":request=["@type":"setAuthenticationEmailAddress","email_address":email]
            case "emailCode":request=["@type":"checkAuthenticationEmailCode","code":["@type":"emailAddressAuthenticationCode","code":code]]
            default:return
            }
        }
        working=true;error=""
        Task {
            defer{working=false;code="";password=""}
            do{_ = try await client.request(request)}catch{self.error=error.localizedDescription}
        }
    }
    func refreshSaved() {
        guard ready,!working,let client=client else{return}
        working=true;error=""
        Task {
            defer{working=false}
            do {
                let me=try await client.request(["@type":"getMe"])
                let chat=try await client.request(["@type":"createPrivateChat","user_id":me["id"] ?? 0,"force":false])
                var result=try await client.request(["@type":"getChatHistory","chat_id":chat["id"] ?? 0,"from_message_id":0,"offset":0,"limit":100,"only_local":false])
                // TDLib can initially return a partial local page while fetching the cloud page.
                if (result["messages"] as? [[String:Any]] ?? []).isEmpty {result=try await client.request(["@type":"getChatHistory","chat_id":chat["id"] ?? 0,"from_message_id":0,"offset":0,"limit":100,"only_local":false])}
                candidates=(result["messages"] as? [[String:Any]] ?? []).compactMap{try? TelegramRules.candidate($0)}
                status=candidates.isEmpty ? "Chưa thấy IPA trong các tin nhắn đã lưu mới nhất. Có thể chuyển tiếp IPA vào Tin nhắn đã lưu trên điện thoại, không cần tải file." : "Chọn IPA để Mac tải trực tiếp từ Telegram."
            }catch{self.error=error.localizedDescription}
        }
    }
    func downloadLink(_ link:String) throws {
        let safe=try TelegramRules.link(link)
        try startRequest {client in
            let value=try await client.request(["@type":"getMessageLinkInfo","url":safe])
            guard let message=value["message"] as? [String:Any] else{throw StudioError("Không truy cập được tin nhắn Telegram này.")}
            return try TelegramRules.candidate(message)
        }
    }
    func downloadCandidate(_ id:String) throws {
        guard let candidate=candidates.first(where:{$0.id==id}) else{throw StudioError("Danh sách Telegram đã đổi. Tải lại Tin nhắn đã lưu.")}
        try startRequest {client in
            let current=try TelegramRules.candidate(try await client.request(["@type":"getMessage","chat_id":candidate.chatID,"message_id":candidate.messageID]))
            guard current.remoteID==candidate.remoteID,current.bytes==candidate.bytes else{throw StudioError("Tin nhắn đã đổi file. Tải lại danh sách trước khi chọn.")}
            return current
        }
    }
    func resume(_ id:String) throws {
        guard let item=downloads.first(where:{$0.id==id}),["paused","failed"].contains(item.state) else{throw StudioError("Chọn file đang tạm dừng hoặc lỗi để tiếp tục.")}
        try startRequest {client in
            let current=try TelegramRules.candidate(try await client.request(["@type":"getMessage","chat_id":item.chatID,"message_id":item.messageID]))
            guard current.remoteID==item.remoteID,current.bytes==item.bytes else{throw StudioError("Tin nhắn đã thay file; không tiếp tục nhầm IPA. Chọn lại file mới nếu cần.")}
            return current
        }
    }
    private func startRequest(_ resolve:@escaping (TelegramTransport) async throws ->TelegramIPA) throws {
        guard loaded,ready,let client=client else{throw StudioError("Kết nối Telegram một lần trong app Mac trước.")}
        guard !pending,!fileRequestActive else{throw StudioError("Chờ tác vụ Telegram hiện tại hoặc tạm dừng file đang tải.")}
        working=true;fileRequestActive=true;error=""
        Task {
            defer{working=false;fileRequestActive=false}
            do {
                let file=try await resolve(client)
                let properties=try await client.request(["@type":"getMessageProperties","chat_id":file.chatID,"message_id":file.messageID])
                guard properties["can_be_saved"] as? Bool==true else{throw StudioError("Nhóm/kênh không cho phép lưu file từ tin nhắn này.")}
                if downloads.contains(where:{$0.remoteID==file.remoteID && $0.state=="complete" && FileManager.default.fileExists(atPath:$0.path)}) {status="IPA này đã có trên Mac. Chọn Dùng để ký ở danh sách tải.";return}
                try secureFolders()
                let existing=downloads.firstIndex{$0.remoteID==file.remoteID && $0.state != "complete"}
                let current=try await client.request(["@type":"getFile","file_id":file.fileID])
                let local=current["local"] as? [String:Any] ?? [:]
                var received=(local["downloaded_size"] as? NSNumber)?.int64Value ?? 0
                if let path=local["path"] as? String,let attributes=try? FileManager.default.attributesOfItem(atPath:path),let size=attributes[.size] as? NSNumber,size.int64Value>=received {} else{received=0}
                let available=(try FileManager.default.attributesOfFileSystem(forPath:cache.path)[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
                try TelegramRules.checkSpace(total:file.bytes,received:received,available:available)
                var item=existing.map{downloads[$0]} ?? TelegramDownload(chatID:file.chatID,messageID:file.messageID,remoteID:file.remoteID,fileID:file.fileID,name:file.name,bytes:file.bytes)
                item.fileID=file.fileID;item.received=received;item.state="downloading";item.message="Mac đang tải trực tiếp từ Telegram…";item.updatedAt=Date()
                if let existing=existing {downloads[existing]=item}else{downloads.insert(item,at:0)}
                try save();updateActivity();sample=nil;bytesPerSecond=0
                do {
                    let response=try await client.request(["@type":"downloadFile","file_id":file.fileID,"priority":32,"offset":0,"limit":0,"synchronous":false])
                    handleFile(response)
                }catch{fail(item.id,error:error)}
            }catch{self.error=error.localizedDescription}
        }
    }
    func pause(_ id:String) throws {
        guard let i=downloads.firstIndex(where:{$0.id==id && $0.state=="downloading"}),let client=client else{throw StudioError("File không ở trạng thái đang tải.")}
        downloads[i].state="paused";downloads[i].message="Đã tạm dừng. Phần đã tải được giữ trên Mac.";try save();updateActivity()
        let fileID=downloads[i].fileID
        Task {do{_ = try await client.request(["@type":"cancelDownloadFile","file_id":fileID,"only_if_pending":false])}catch{self.error=error.localizedDescription}}
    }
    private func handleFile(_ file:[String:Any]) {
        guard let fileID=file["id"] as? Int,let i=downloads.firstIndex(where:{$0.fileID==fileID && $0.state=="downloading"}),let local=file["local"] as? [String:Any] else{return}
        let received=(local["downloaded_size"] as? NSNumber)?.int64Value ?? 0,total=downloads[i].bytes
        guard received>=0,received<=total else{fail(downloads[i].id,error:StudioError("Tiến độ Telegram không hợp lệ."));return}
        let now=Date()
        if local["is_downloading_completed"] as? Bool != true,now.timeIntervalSince(lastSave)>1,
           let space=try? FileManager.default.attributesOfFileSystem(forPath:cache.path)[.systemFreeSize] as? NSNumber,space.int64Value<128*1024*1024 {
            let id=downloads[i].id
            do{try pause(id);self.error="Mac còn dưới 128 MiB trống. Đã tạm dừng Telegram để tránh đầy ổ; dọn dung lượng rồi bấm Tiếp tục."}catch{fail(id,error:error)}
            return
        }
        if let sample=sample,now.timeIntervalSince(sample.time)>=0.5 {bytesPerSecond=max(0,Double(received-sample.bytes)/now.timeIntervalSince(sample.time));self.sample=(received,now)}
        else if sample==nil {sample=(received,now)}
        downloads[i].received=received;downloads[i].updatedAt=now
        if local["is_downloading_completed"] as? Bool==true {
            let job=downloads[i];guard finalizing.insert(job.id).inserted else{return}
            let source=URL(fileURLWithPath:local["path"] as? String ?? ""),root=downloadRoot,cache=cache
            let destination=root.appendingPathComponent(String(job.id.prefix(8))+"-"+job.name)
            downloads[i].state="finalizing";downloads[i].path=destination.path;downloads[i].message="Đang kiểm tra và lưu IPA trên Mac…"
            do{try save()}catch{finalizing.remove(job.id);fail(job.id,error:error);return}
            Task {
                defer{finalizing.remove(job.id);updateActivity()}
                do {
                    try await Task.detached{try TelegramRules.finish(source:source,cache:cache,destination:destination,bytes:job.bytes)}.value
                    guard let index=downloads.firstIndex(where:{$0.id==job.id}) else{return}
                    downloads[index].state="complete";downloads[index].path=destination.path;downloads[index].received=job.bytes;downloads[index].message="Đã lưu IPA trên Mac. Có thể chọn Dùng để ký.";try save();status="Đã tải xong \(job.name) trên Mac."
                }catch{fail(job.id,error:error)}
            }
        }else if now.timeIntervalSince(lastSave)>1 {do{try save()}catch{self.error=error.localizedDescription}}
    }
    private func fail(_ id:String,error:Error) {
        if let i=downloads.firstIndex(where:{$0.id==id}) {downloads[i].state="failed";downloads[i].message=error.localizedDescription;try? save()}
        self.error=error.localizedDescription;updateActivity()
    }
    private func updateActivity() {
        if (isDownloading || uploading) && activity==nil {activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"GameAccess đang chuyển IPA trực tiếp giữa Mac và Telegram")}
        if !isDownloading && !uploading,let value=activity {ProcessInfo.processInfo.endActivity(value);activity=nil;bytesPerSecond=0}
    }
    func completedFile(_ id:String) throws ->URL {
        guard let job=downloads.first(where:{$0.id==id && $0.state=="complete"}) else{throw StudioError("Chỉ chọn IPA đã tải xong trên Mac.")}
        let url=try TelegramRules.safeFile(URL(fileURLWithPath:job.path),in:downloadRoot)
        guard (try FileManager.default.attributesOfItem(atPath:url.path)[.size] as? NSNumber)?.int64Value==job.bytes else{throw StudioError("IPA tải về đã bị thay đổi hoặc xóa. Tải lại trước khi ký.")}
        return url
    }
    var snapshot:[String:Any] {
        ["ready":ready,"phase":phase,"hasSavedConnection":hasSavedConnection,"status":status,"error":error,"working":working,"loadingConnection":loadingSavedConnection,"downloading":isDownloading,"connection":connection,"bytesPerSecond":bytesPerSecond,"folder":downloadRoot.path,"files":candidates.map(\.dto),"downloads":downloads.map(\.dto),"recipient":recipient?.dto ?? [:],"selection":exportSelection?.dto ?? [:],"preparingExport":preparingExport,"uploading":uploading,"uploads":uploads.suffix(30).reversed().map(\.dto)]
    }
}

extension TelegramService {
    private func saveUploads()throws {
        guard uploadsLoaded else{throw StudioError("Tiến độ gửi Telegram chưa đọc được; không ghi đè dữ liệu cũ.")}
        try JSONEncoder().encode(uploads).write(to:uploadManifest,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:uploadManifest.path)
    }
    func selectExportFile(_ url:URL,inspect:@escaping(URL)throws->(String,String))throws {
        guard !pending else{throw StudioError("Chờ tác vụ Telegram hoàn tất trước khi chọn IPA.")}
        _ = try TelegramRules.name(url.lastPathComponent)
        exportSelection=nil;preparingExport=true;error="";status="Đang đọc IPA được chọn trên Mac…"
        Task {
            defer{preparingExport=false}
            do {
                let selection=try await Task.detached {()->TelegramFileSelection in
                    guard url.standardizedFileURL.path==url.resolvingSymlinksInPath().path,
                          try url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else{throw StudioError("Chọn file IPA thông thường trên Mac, không dùng liên kết.")}
                    let before=try FileManager.default.attributesOfItem(atPath:url.path)
                    let bytes=(before[.size] as? NSNumber)?.int64Value ?? 0
                    guard bytes>0,bytes<=TelegramRules.maximumBytes else{throw StudioError("IPA gửi Telegram phải có kích thước tối đa 4 GiB.")}
                    let metadata=try inspect(url),hash=try TelegramExportRules.digest(url)
                    let after=try FileManager.default.attributesOfItem(atPath:url.path)
                    guard (before[.size] as? NSNumber)==(after[.size] as? NSNumber),
                          (before[.modificationDate] as? Date)==(after[.modificationDate] as? Date),
                          (before[.systemFileNumber] as? NSNumber)==(after[.systemFileNumber] as? NSNumber) else{throw StudioError("IPA đã thay đổi khi đang đọc. Chọn lại file.")}
                    return TelegramFileSelection(path:url.path,fileName:url.lastPathComponent,bytes:bytes,sha256:hash,version:metadata.0,build:metadata.1)
                }.value
                exportSelection=selection;status="Đã chọn \(selection.fileName). Kiểm tra người nhận rồi xác nhận gửi đúng 1 IPA."
            }catch{self.error=error.localizedDescription;status="Chưa chọn được IPA gửi Telegram."}
        }
    }
    private func resolve(_ username:String,client:TelegramTransport) async throws->TelegramRecipient {
        let me=try await client.request(["@type":"getMe"])
        let chat=try await client.request(["@type":"searchPublicChat","username":username])
        guard let chatID=(chat["id"] as? NSNumber)?.int64Value,
              let type=chat["type"] as? [String:Any],type["@type"] as? String=="chatTypePrivate",
              let userID=(type["user_id"] as? NSNumber)?.int64Value,
              let accountID=(me["id"] as? NSNumber)?.int64Value else{throw StudioError("Username phải thuộc một tài khoản Telegram cá nhân hoặc bot; không gửi tới nhóm/kênh trong chế độ này.")}
        let user=try await client.request(["@type":"getUser","user_id":userID])
        let usernames=(user["usernames"] as? [String:Any])?["active_usernames"] as? [String] ?? []
        guard usernames.contains(where:{$0.lowercased()==username}) else{throw StudioError("Không xác nhận được username của người nhận. Kiểm tra lại trước khi gửi.")}
        return TelegramRecipient(username:username,title:chat["title"] as? String ?? "@"+username,chatID:chatID,userID:userID,accountID:accountID)
    }
    func resolveRecipient(_ raw:String)throws {
        guard ready,!pending,let client=client else{throw StudioError("Kết nối Telegram và chờ tác vụ hiện tại hoàn tất.")}
        let name=try TelegramExportRules.username(raw)
        recipient=nil;working=true;error="";status="Đang kiểm tra @\(name) trên Telegram…"
        Task {
            defer{working=false}
            do{recipient=try await resolve(name,client:client);status="Người nhận: \(recipient!.title) (@\(name)). Chưa gửi IPA."}
            catch{self.error=error.localizedDescription;status="Chưa xác nhận được người nhận Telegram."}
        }
    }
    func sendSelectedIPA(selectionID:String,sha256:String,recipientID:String,username:String,confirmed:Bool)throws {
        guard confirmed else{throw StudioError("Xác nhận đúng IPA và người nhận trước khi gửi Telegram.")}
        guard ready,!pending,let client=client,uploadsLoaded else{throw StudioError("Chờ kết nối hoặc tác vụ Telegram hoàn tất.")}
        guard let selected=exportSelection,selected.id==selectionID,selected.sha256==sha256,
              let recipient=recipient,recipient.id==recipientID,try TelegramExportRules.username(username)==recipient.username else{throw StudioError("IPA hoặc người nhận đã thay đổi. Kiểm tra và xác nhận lại.")}
        // One explicit click sends exactly one immutable IPA. A new click cannot
        // repeat an acknowledged or ambiguous request with the same bytes/chat.
        guard !uploads.contains(where:{$0.sha256==sha256 && $0.recipient.chatID==recipient.chatID && $0.recipient.accountID==recipient.accountID && ["preparing","submitting","uploading","sent","attention"].contains($0.state)}) else{throw StudioError("IPA này đã có lượt gửi tới người nhận đó. Kiểm tra tin nhắn Telegram; không tự gửi trùng.")}
        let id=UUID().uuidString,folder=outgoingRoot.appendingPathComponent(id,isDirectory:true),file=folder.appendingPathComponent(selected.fileName)
        var job=TelegramUpload(batchID:id,gameID:"",artifactID:selected.id,path:file.path,fileName:selected.fileName,bytes:selected.bytes,sha256:selected.sha256,caption:"\(selected.fileName)\nVersion \(selected.version) · Build \(selected.build)\nGameAccess \(id)",recipient:recipient)
        job.id=id;job.state="preparing";job.message="Mac đang chuẩn bị bản IPA cố định để gửi…"
        uploads.append(job)
        do{try saveUploads()}catch{uploads.removeLast();throw error}
        uploading=true;error="";earlySendUpdates=[];updateActivity()
        Task {
            defer{uploading=false;sendTimeout?.cancel();sendTimeout=nil;earlySendUpdates=[];updateActivity()}
            do {
                let resolved=try await resolve(recipient.username,client:client)
                guard resolved.accountID==recipient.accountID,resolved.chatID==recipient.chatID,resolved.userID==recipient.userID else{throw StudioError("Tài khoản Telegram hoặc người nhận đã thay đổi; chưa gửi IPA.")}
                let me=try await client.request(["@type":"getMe"])
                let limit:Int64=(me["is_premium"] as? Bool==true ? 4:2)*1024*1024*1024
                guard selected.bytes<=limit else{throw StudioError("IPA vượt giới hạn gửi của tài khoản Telegram (2 GB thường / 4 GB Premium). Chưa gửi file.")}
                let destination=file,source=URL(fileURLWithPath:selected.path),base=outgoingRoot
                try await Task.detached {
                    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                    guard base.standardizedFileURL.path==base.resolvingSymlinksInPath().path else{throw StudioError("Thư mục gửi Telegram không được là liên kết.")}
                    let available=(try FileManager.default.attributesOfFileSystem(forPath:base.path)[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
                    try TelegramRules.checkSpace(total:selected.bytes,received:0,available:available)
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                    guard source.standardizedFileURL.path==source.resolvingSymlinksInPath().path,try source.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else{throw StudioError("Đầu vào đã đổi thành liên kết hoặc không còn là file.")}
                    try FileManager.default.copyItem(at:source,to:destination)
                    _ = try TelegramExportRules.validate(TelegramExportFile(gameID:"",artifactID:selected.id,path:destination.path,fileName:selected.fileName,bytes:selected.bytes,sha256:selected.sha256,caption:""),in:base)
                    try FileManager.default.setAttributes([.posixPermissions:0o400],ofItemAtPath:destination.path)
                }.value
                try setUpload(id,state:"submitting",message:"Đang gửi đúng 1 IPA tới @\(recipient.username)…")
                let result=try await client.request(["@type":"sendMessage","chat_id":recipient.chatID,"options":["@type":"messageSendOptions","paid_message_star_count":0],"input_message_content":["@type":"inputMessageDocument","document":["@type":"inputFileLocal","path":file.path],"disable_content_type_detection":true,"caption":["@type":"formattedText","text":job.caption,"entities":[]]]])
                try acceptSendMessage(result,jobID:id)
                let early=earlySendUpdates;earlySendUpdates=[];for event in early {handleSendUpdate(event)}
                try await waitForSend(id)
                status="Telegram đã xác nhận gửi \(selected.fileName) tới @\(recipient.username)."
            }catch {
                if let i=uploads.firstIndex(where:{$0.id==id}),uploads[i].state != "sent" {
                    let ambiguous=["submitting","uploading","attention"].contains(uploads[i].state)
                    try? setUpload(id,state:ambiguous ? "attention":"failed",message:error.localizedDescription+(ambiguous ? " Kiểm tra Telegram trước khi gửi lại; không tự gửi lại.":" IPA gốc trên Mac vẫn được giữ."))
                    self.error=uploads[i].message;status="Gửi Telegram chưa hoàn tất. Xem chi tiết tiến độ."
                }
            }
        }
    }
    private func setUpload(_ id:String,state:String,message:String)throws {
        guard let i=uploads.firstIndex(where:{$0.id==id}) else{throw StudioError("Không còn lượt gửi Telegram.")}
        uploads[i].state=state;uploads[i].message=message;uploads[i].updatedAt=Date();try saveUploads()
    }
    private func acceptSendMessage(_ result:[String:Any],jobID:String)throws {
        guard let i=uploads.firstIndex(where:{$0.id==jobID}),
              (result["chat_id"] as? NSNumber)?.int64Value==uploads[i].recipient.chatID,
              let messageID=(result["id"] as? NSNumber)?.int64Value else{throw StudioError("Telegram chưa trả về mã tin nhắn phù hợp.")}
        uploads[i].messageID=messageID
        uploads[i].fileID=(((result["content"] as? [String:Any])?["document"] as? [String:Any])?["document"] as? [String:Any])?["id"] as? Int
        let state=(result["sending_state"] as? [String:Any])?["@type"] as? String
        if state==nil {try setUpload(jobID,state:"sent",message:"Telegram đã xác nhận gửi IPA.");uploads[i].transferred=uploads[i].bytes;try saveUploads()}
        else if state=="messageSendingStateFailed" {try setUpload(jobID,state:"failed",message:"Telegram báo gửi thất bại. Kiểm tra quyền nhắn tin của người nhận.");throw StudioError("Telegram báo gửi thất bại.")}
        else{try setUpload(jobID,state:"uploading",message:"Mac đang upload IPA trực tiếp tới Telegram…")}
    }
    private func waitForSend(_ id:String)async throws {
        guard let job=uploads.first(where:{$0.id==id}) else{throw StudioError("Không còn tiến độ gửi.")}
        if job.state=="sent" {return}
        if ["failed","attention"].contains(job.state) {throw StudioError(job.message)}
        try await withCheckedThrowingContinuation{continuation in
            sendWaiter=(id,continuation)
            sendTimeout=Task{[weak self] in
                guard let self=self else{return}
                do{try await Task.sleep(nanoseconds:self.sendTimeoutNanoseconds)}catch{return}
                self.finishSendWaiter(id:id,error:StudioError("Quá thời gian chờ Telegram xác nhận. Chưa xác nhận gửi thành công."))
            }
        }
    }
    private func finishSendWaiter(id:String?=nil,error:Error?=nil) {
        guard let waiter=sendWaiter,id==nil || waiter.0==id else{return}
        sendTimeout?.cancel();sendTimeout=nil;sendWaiter=nil
        if let error=error {waiter.1.resume(throwing:error)}else{waiter.1.resume()}
    }
    private func handleSendUpdate(_ update:[String:Any]) {
        guard let message=update["message"] as? [String:Any],let old=(update["old_message_id"] as? NSNumber)?.int64Value,
              let chat=(message["chat_id"] as? NSNumber)?.int64Value else{return}
        guard let i=uploads.firstIndex(where:{$0.messageID==old && $0.recipient.chatID==chat && ["submitting","uploading","attention"].contains($0.state)}) else {
            if uploading && earlySendUpdates.count<20 {earlySendUpdates.append(update)};return
        }
        let id=uploads[i].id
        if update["@type"] as? String=="updateMessageSendSucceeded" {
            uploads[i].messageID=(message["id"] as? NSNumber)?.int64Value;uploads[i].transferred=uploads[i].bytes
            do{try setUpload(id,state:"sent",message:"Telegram đã xác nhận gửi IPA tới @\(uploads[i].recipient.username).");finishSendWaiter(id:id)}catch{finishSendWaiter(id:id,error:error)}
        }else {
            let code=(update["error"] as? [String:Any])?["code"] as? Int ?? 0
            do{try setUpload(id,state:"failed",message:"Telegram báo gửi thất bại (mã \(code)). Kiểm tra quyền nhận tin nhắn và tài khoản Telegram.")}catch{self.error=error.localizedDescription}
            finishSendWaiter(id:id,error:StudioError(uploads[i].message))
        }
    }
    private func handleUploadFile(_ file:[String:Any]) {
        guard let fileID=file["id"] as? Int,let remote=file["remote"] as? [String:Any],
              let i=uploads.firstIndex(where:{$0.fileID==fileID && $0.state=="uploading"}) else{return}
        let bytes=(remote["uploaded_size"] as? NSNumber)?.int64Value ?? 0
        uploads[i].transferred=min(uploads[i].bytes,max(0,bytes));uploads[i].updatedAt=Date()
        if Date().timeIntervalSince(lastSave)>1 {try? saveUploads();lastSave=Date()}
    }
    @discardableResult func clearFinishedUploads()throws->Int {
        guard !blocksCleanup else{throw StudioError("Chờ Telegram gửi xong trước khi dọn tiến độ.")}
        let previous=uploads;uploads.removeAll{["sent","failed"].contains($0.state)}
        let count=previous.count-uploads.count
        if count>0 {do{try saveUploads()}catch{uploads=previous;throw error}}
        return count
    }
}
