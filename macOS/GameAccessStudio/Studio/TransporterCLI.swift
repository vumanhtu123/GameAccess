import Foundation
import Security
import Darwin

struct TransporterCredentials:Codable {
    var id=UUID().uuidString
    var username:String
    var password:String
    var provider:String
    static let key="transporter.cli.connection.v1"
    static func validated(username:String,password:String,provider:String) throws -> Self {
        let user=username.trimmingCharacters(in:.whitespacesAndNewlines)
        let team=provider.trimmingCharacters(in:.whitespacesAndNewlines)
        guard user.contains("@"),user.count<=254,user.range(of:#"^[A-Za-z0-9._%+@-]+$"#,options:.regularExpression) != nil,
              !password.isEmpty,password.count<=256,password.rangeOfCharacter(from:.controlCharacters)==nil,
              team.count<=120,(team.isEmpty || team.range(of:#"^[A-Za-z0-9._-]+$"#,options:.regularExpression) != nil) else {
            throw StudioError("Nhập Apple ID, app-specific password và provider short name hợp lệ (provider có thể để trống).")
        }
        return Self(username:user,password:password,provider:team)
    }
    static func load() throws -> Self? {
        guard let value=try Secrets.read(key) else{return nil}
        guard let data=value.data(using:.utf8),let result=try? JSONDecoder().decode(Self.self,from:data),UUID(uuidString:result.id) != nil else {
            throw StudioError("Kết nối Apple đã lưu không hợp lệ. Lưu lại trong Cài đặt web.")
        }
        _ = try validated(username:result.username,password:result.password,provider:result.provider)
        return result
    }
    func save() throws {try Secrets.write(Self.key,String(decoding:JSONEncoder().encode(self),as:UTF8.self))}
}

enum TransporterCLIMode:String {case verify,upload}
struct TransporterCLIResult {
    var exitCode:Int32
    var timedOut=false
    var errors:[String]=[]
    var warnings:[String]=[]
    var verified=false
    var uploaded=false
    var incomplete=false
    var context:[String]=[]
    var payload:Data?
    var succeeded:Bool {exitCode==0 && !timedOut && errors.isEmpty && !incomplete}
}

// Keep only classified issues and explicit final package summaries. Never expose
// Transporter's raw output, arguments, environment, debug logs or auth tokens.
struct TransporterCLIOutput {
    var result=TransporterCLIResult(exitCode:-1)
    let secrets:[String]
    private var issueKind:String?
    private var total=0
    init(secrets:[String]) {self.secrets=secrets.filter{!$0.isEmpty}}
    func clean(_ text:String)->String {
        var line=text
        for secret in secrets.sorted(by:{$0.count>$1.count}) {line=line.replacingOccurrences(of:secret,with:"[đã ẩn]")}
        // Entire fields are suppressed even when the secret value was not known.
        if line.range(of:#"(?i)(?:session(?:id)?|cookie|authorization|sharedsecret|cputoken|jwt|access[_ -]?token|refresh[_ -]?token)\s*[=:]"#,options:.regularExpression) != nil {return "[Đã ẩn thông tin phiên kết nối]"}
        line=line.replacingOccurrences(of:#"(?i)(password|api[_ -]?key|api[_ -]?hash)\s*[=:]\s*\S+"#,with:"$1=[đã ẩn]",options:.regularExpression)
        line=line.replacingOccurrences(of:#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#,with:"[Apple ID]",options:[.regularExpression,.caseInsensitive])
        line=line.replacingOccurrences(of:#"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b"#,with:"[đã ẩn JWT]",options:.regularExpression)
        return String(line.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0) || $0=="\t"}.map(String.init).joined().prefix(3000))
    }
    mutating func diagnostic(_ raw:String) {
        guard raw.range(of:#"(?i)(token|secret|password|authorization|cookie|session|jwt|headers?|TransporterArguments|private.?key|request.?body|response.?body)"#,options:.regularExpression)==nil,
              raw.range(of:#"(?i)(client configuration|configuration failed|asset description|AppStoreInfo|Caused by:|Exception|HTTP.{0,24}(?:status|code)|response.{0,24}(?:code|status)|No value present|\bAspera\b|\bSigniant\b|upload succeeded|validation succeeded|unable to|could not|cannot )"#,options:.regularExpression) != nil else{return}
        let value=String(clean(raw).prefix(1000))
        guard !result.context.contains(value) else{return}
        result.context.append(value);if result.context.count>30 {result.context.removeFirst()}
    }
    mutating func line(_ raw:String) {
        total += raw.utf8.count
        guard total<=8*1024*1024,raw.utf8.count<=32768,result.errors.count+result.warnings.count<200 else{result.incomplete=true;return}
        diagnostic(raw)
        // Current altool UDP delivery ends with this archive acknowledgement.
        // Its one-package summary may be wrapped in DEBUG; accept only these
        // exact terminal forms, never general debug output or part progress.
        let terminal=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d+)?\s+"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"^DEBUG:\s*\[altool\.[A-Za-z0-9]+\]\s*"#,with:"",options:.regularExpression)
        // altool emits the same terminal summary for validation and upload,
        // including warning-only results. Never treat it as WARNING continuation.
        let archiveSummary=try! NSRegularExpression(pattern:#"^No errors(?:,\s*([0-9]+)\s+warnings?)?,?\s+(validating|uploading) archive at ['\"].+['\"]\.$"#,options:.caseInsensitive)
        if let match=archiveSummary.firstMatch(in:terminal,range:NSRange(terminal.startIndex...,in:terminal)),let operation=Range(match.range(at:2),in:terminal) {
            let upload=terminal[operation].lowercased()=="uploading"
            if upload {result.uploaded=true}else{result.verified=true}
            issueKind=nil
            if let range=Range(match.range(at:1),in:terminal) {
                if let count=Int(terminal[range]),count<=200 {
                    if count>0 && result.warnings.isEmpty {result.warnings.append("Apple báo \(count) cảnh báo khi \(upload ? "Upload":"Verify"); CLI chưa cung cấp chi tiết cảnh báo.")}
                }else{result.incomplete=true}
            }
            if upload {
                let acknowledgement="Apple CLI: No errors uploading archive / package uploaded successfully."
                if !result.context.contains(acknowledgement){result.context.append(acknowledgement)}
            }
            return
        }
        if terminal.range(of:#"^No errors uploading archive at .+\.$"#,options:[.regularExpression,.caseInsensitive]) != nil ||
            terminal.range(of:#"^1 package(?:\(s\)|s)? (?:was|were) uploaded successfully:\s*$"#,options:[.regularExpression,.caseInsensitive]) != nil {
            result.uploaded=true;issueKind=nil
            let acknowledgement="Apple CLI: No errors uploading archive / package uploaded successfully."
            if !result.context.contains(acknowledgement){result.context.append(acknowledgement)}
        }
        if raw.contains(" DEBUG:") || raw.contains(" DBG-X:") {issueKind=nil;return}
        var text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if let range=text.range(of:#"\b(INFO|ERROR|WARN|WARNING):\s*"#,options:.regularExpression) {
            let prefix=String(text[range]);text=String(text[range.upperBound...])
            issueKind=prefix.contains("ERROR") ? "error":prefix.contains("WARN") ? "warning":nil
        }else if text.hasPrefix("ERROR ") || text.hasPrefix("ERROR:") {issueKind="error"}
        else if text.hasPrefix("WARNING ") || text.hasPrefix("WARNING:") {issueKind="warning"}
        else if text.hasPrefix("[") || text.hasPrefix("Package Summary:") || text.isEmpty {issueKind=nil}
        text=text.replacingOccurrences(of:#"^\[[^\]]+\]\s*"#,with:"",options:.regularExpression)
        let lower=text.lowercased()
        let bare=raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if bare.hasPrefix("validation succeeded") || bare.hasPrefix("no errors validating archive") || bare.hasPrefix("upload succeeded") {issueKind=nil}
        if raw.range(of:#"^1 package(?:\(s\)|s)? (?:was|were) (?:verified|uploaded) successfully:?\s*$"#,options:[.regularExpression,.caseInsensitive]) != nil {issueKind=nil}
        if issueKind==nil {
            if lower.hasPrefix("validation succeeded") || lower.hasPrefix("no errors validating archive") {result.verified=true}
            if lower.hasPrefix("upload succeeded") {result.uploaded=true}
            if lower.range(of:#"^1 package(?:\(s\)|s)? (?:was|were) verified successfully:?$"#,options:.regularExpression) != nil ||
                (lower.hasPrefix("the package:") && lower.hasSuffix("has been successfully verified.")) {result.verified=true}
            if lower.range(of:#"^1 package(?:\(s\)|s)? (?:was|were) uploaded successfully:?$"#,options:.regularExpression) != nil ||
                (lower.hasPrefix("the package:") && lower.hasSuffix("has been successfully uploaded.")) {result.uploaded=true}
        }
        guard let kind=issueKind,!text.isEmpty else{return}
        if text.count>3000 {result.incomplete=true}
        let value=clean(text)
        if kind=="error" {if !result.errors.contains(value) {result.errors.append(value)}}
        else if !result.warnings.contains(value) {result.warnings.append(value)}
        if result.errors.count+result.warnings.count>200 {result.incomplete=true;issueKind=nil}
    }
}

enum TransporterCLI {
    static let driver="apple_validate_transporter_v2"
    static var application:URL? {
        [URL(fileURLWithPath:"/Applications/Transporter.app"),FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Transporter.app")].first {
            FileManager.default.isExecutableFile(atPath:$0.appendingPathComponent("Contents/itms/bin/iTMSTransporter").path)
        }
    }
    static func executable() throws -> URL {
        guard let app=application else{throw StudioError("Cài Transporter chính thức từ Mac App Store để có Transporter CLI.")}
        var code:SecStaticCode?,requirement:SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL,[],&code)==errSecSuccess,let code=code,
              SecRequirementCreateWithString("anchor apple generic and identifier \"com.apple.TransporterApp\"" as CFString,[],&requirement)==errSecSuccess,
              SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSStrictValidate),requirement)==errSecSuccess else {
            throw StudioError("Không xác thực được chữ ký Apple của Transporter. Cài lại bản chính thức trước khi chạy CLI.")
        }
        return app.appendingPathComponent("Contents/itms/bin/iTMSTransporter")
    }
    static let validatorURL:URL? = {
        guard let result=try? Command.require("/usr/bin/xcrun",["--find","altool"]),result.status==0 else{return nil}
        let path=result.text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard path.hasPrefix("/"),FileManager.default.isExecutableFile(atPath:path) else{return nil}
        return URL(fileURLWithPath:path)
    }()
    static func validatorExecutable() throws -> URL {
        guard let url=validatorURL else{throw StudioError("Cần cài và chọn Xcode có altool để Verify IPA trước khi upload.")}
        var code:SecStaticCode?,requirement:SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL,[],&code)==errSecSuccess,let code=code,
              SecRequirementCreateWithString(#"anchor apple and (identifier "com.apple.itunes.altoolShim" or identifier "com.apple.itunes.altool")"# as CFString,[],&requirement)==errSecSuccess,
              SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSStrictValidate),requirement)==errSecSuccess else {
            throw StudioError("Không xác thực được chữ ký Apple của altool trong Xcode.")
        }
        return url
    }
    static func preflight() throws {_ = try executable();_ = try validatorExecutable()}
    static func arguments(mode:TransporterCLIMode,credentials:TransporterCredentials)->[String] {
        if mode == .verify {
            // Validate only. Never invoke an upload command as a dry run.
            return ["--validate-app","./input.ipa","-u",credentials.username,"-p","@env:GAMEACCESS_TRANSPORTER_PASSWORD","--output-format","normal"]
        }
        // Xcode prepares the current Apple delivery session, then delegates the
        // Aspera transport to the installed Transporter. No bare legacy RPC
        // initialization and no credentials/tokens copied from its GUI session.
        var args=["--upload-package","./input.ipa","--transport","Aspera","--throttle","100000","-u",credentials.username,"-p","@env:GAMEACCESS_TRANSPORTER_PASSWORD","--output-format","normal"]
        if !credentials.provider.isEmpty {args += ["--asc-provider",credentials.provider]}
        return args
    }
    // Run a fixed executable directly. No shell interpolation or password argv.
    // Drain both pipes into one bounded parser, close stdin to forbid prompts,
    // and never retry a process (especially an ambiguous upload).
    static func run(executable:URL,args:[String],credentials:TransporterCredentials?,directory:URL,timeout:TimeInterval,captureOutput:Bool=false) throws -> TransporterCLIResult {
        let process=Process(),pipe=Pipe()
        process.executableURL=executable;process.arguments=args;process.currentDirectoryURL=directory
        var env=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":FileManager.default.homeDirectoryForCurrentUser.path,"LANG":"en_US.UTF-8","LC_ALL":"en_US.UTF-8","TMPDIR":NSTemporaryDirectory()]
        if let credentials=credentials {env["GAMEACCESS_TRANSPORTER_PASSWORD"]=credentials.password}
        process.environment=env;process.standardInput=FileHandle.nullDevice
        process.standardOutput=pipe;process.standardError=pipe
        do{try process.run()}catch{throw StudioError("Không khởi động được Transporter CLI. Kiểm tra bản cài Transporter trên Mac.")}
        let deadline=Date().addingTimeInterval(timeout)
        let timedOut=CLITimeoutFlag()
        let watchdog=DispatchWorkItem {
            if process.isRunning {timedOut.mark();process.terminate()
                DispatchQueue.global().asyncAfter(deadline:.now()+3) {if process.isRunning {kill(process.processIdentifier,SIGKILL)}}
            }
        }
        DispatchQueue.global().asyncAfter(deadline:.now()+max(0,deadline.timeIntervalSinceNow),execute:watchdog)
        defer{watchdog.cancel();try? pipe.fileHandleForReading.close();if process.isRunning {kill(process.processIdentifier,SIGKILL);process.waitUntilExit()}}
        var parser=TransporterCLIOutput(secrets:[credentials?.password ?? "",credentials?.username ?? ""]),pending=Data(),captured=Data()
        while let chunk=try pipe.fileHandleForReading.read(upToCount:65536),!chunk.isEmpty {
            if captureOutput {if captured.count+chunk.count<=2*1024*1024 {captured.append(chunk)}else{parser.result.incomplete=true}}
            pending.append(chunk)
            while let newline=pending.firstIndex(of:10) {
                parser.line(String(decoding:pending[..<newline],as:UTF8.self));pending.removeSubrange(...newline)
            }
            if pending.count>32768 {parser.result.incomplete=true;pending.removeAll(keepingCapacity:true)}
        }
        if !pending.isEmpty {parser.line(String(decoding:pending,as:UTF8.self))}
        process.waitUntilExit();watchdog.cancel()
        parser.result.exitCode=process.terminationStatus;parser.result.timedOut=timedOut.value
        if captureOutput {parser.result.payload=captured}
        return parser.result
    }
    struct AppleStatus {
        var state:String?
        var details:[String]
        var accepted:Bool {state.map{["COMPLETE","COMPLETED","PROCESSING","VALID","READY_FOR_TESTING","UPLOAD_COMPLETE","UPLOADED"].contains($0.uppercased())} ?? false}
    }
    static func parseAppleStatus(_ payload:Data,credentials:TransporterCredentials)throws -> AppleStatus {
        let string=String(decoding:payload,as:UTF8.self)
        guard let start=string.firstIndex(of:"{"),let end=string.lastIndex(of:"}"),start<=end,
              let data=String(string[start...end]).data(using:.utf8),let object=try? JSONSerialization.jsonObject(with:data) else {
            throw StudioError("Apple chưa trả trạng thái dạng JSON hợp lệ. Không gửi lại IPA khi chưa đối chiếu được kết quả.")
        }
        let filter=TransporterCLIOutput(secrets:[credentials.username,credentials.password])
        let allowed:Set<String>=["status","state","processingstate","uploadstate","bundleid","bundleidentifier","bundleversion","cfbundleversion","version","versionstring","shortversionstring","message","detail","title","code","deliveryid","deliveryuuid","appleid"]
        var details:[String]=[],states:[String]=[]
        func walk(_ node:Any,path:String="") {
            if let dictionary=node as? [String:Any] {
                for key in dictionary.keys.sorted() {
                    guard key.range(of:"(?i)token|secret|password|authorization|cookie|session|jwt|header",options:.regularExpression)==nil else{continue}
                    let normalized=key.lowercased().filter{$0.isLetter || $0.isNumber},value=dictionary[key]!
                    if allowed.contains(normalized),let text=value as? String {
                        let safe=filter.clean(text);if ["status","state","processingstate","uploadstate"].contains(normalized){states.append(safe)}
                        if details.count<40 {details.append(String((path+key+": "+safe).prefix(800)))}
                    }else if let _=value as? [String:Any] {walk(value,path:path+key+".")}
                    else if value is [Any] {walk(value,path:path+key+".")}
                }
            }else if let array=node as? [Any] {for item in array.prefix(30){walk(item,path:path)}}
        }
        walk(object)
        let known=["FAILED","INVALID","PROCESSING","VALID","READY_FOR_TESTING","COMPLETE","COMPLETED","UPLOAD_COMPLETE","UPLOADED"]
        let state=known.first{candidate in states.contains{$0.uppercased()==candidate}}
        return AppleStatus(state:state,details:details)
    }
    static func checkStatus(deliveryID:String,credentials:TransporterCredentials) async throws -> AppleStatus {
        guard UUID(uuidString:deliveryID) != nil else{throw StudioError("Mã lượt gửi Apple không hợp lệ.")}
        return try await Task.detached {
            let result=try run(executable:validatorExecutable(),args:["--build-status","--delivery-id",deliveryID,"-u",credentials.username,"-p","@env:GAMEACCESS_TRANSPORTER_PASSWORD","--output-format","json"],credentials:credentials,directory:FileManager.default.temporaryDirectory,timeout:180,captureOutput:true)
            guard result.succeeded,let payload=result.payload else{
                let details=result.payload.flatMap{try? parseAppleStatus($0,credentials:credentials)}?.details ?? []
                throw StudioError(result.errors.first ?? (details.isEmpty ? "Chưa đọc được trạng thái từ Apple; chưa gửi lại IPA.":details.prefix(4).joined(separator:"\n")))
            }
            return try parseAppleStatus(payload,credentials:credentials)
        }.value
    }
    static func probe() async throws -> String {
        try await Task.detached {
            let executable=try Self.executable()
            let result=try run(executable:executable,args:["-version","-v","critical"],credentials:nil,directory:FileManager.default.temporaryDirectory,timeout:60)
            guard result.exitCode==0,!result.timedOut else{throw StudioError("Transporter CLI chưa phản hồi. Không có IPA hoặc thông tin Apple nào được gửi trong kiểm tra này.")}
            return "Transporter CLI đã chạy nền. Không mở cửa sổ, không Verify hoặc upload IPA."
        }.value
    }
    static func execute(_ ticket:IPAReview,file:URL,credentials:TransporterCredentials,mode:TransporterCLIMode) async throws -> TransporterCLIResult {
        try await Task.detached {
            let executable=try Self.validatorExecutable()
            if mode == .upload {_ = try Self.executable()}
            guard try IPAReviewService.digest(file)==ticket.sha256 else{throw StudioError("IPA đã thay đổi trước khi chạy CLI.")}
            let job=file.deletingLastPathComponent().appendingPathComponent("CLI-"+UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:job,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            defer{try? FileManager.default.removeItem(at:job)}
            let input=job.appendingPathComponent("input.ipa")
            try FileManager.default.linkItem(at:file,to:input)
            guard try IPAReviewService.digest(input)==ticket.sha256 else{throw StudioError("Bản IPA dành cho CLI không khớp.")}
            let result=try run(executable:executable,args:arguments(mode:mode,credentials:credentials),credentials:credentials,directory:job,timeout:mode == .verify ? 3600:6*3600)
            guard try IPAReviewService.digest(file)==ticket.sha256,try IPAReviewService.digest(input)==ticket.sha256 else{throw StudioError("IPA đã thay đổi trong lúc CLI chạy. Dừng xác nhận kết quả.")}
            return result
        }.value
    }
    static func verify(_ ticket:IPAReview,file:URL,credentials:TransporterCredentials) async throws -> TransporterVerification {
        let result=try await execute(ticket,file:file,credentials:credentials,mode:.verify)
        return verificationResult(ticket,file:file,credentials:credentials,result:result)
    }
    static func verificationResult(_ ticket:IPAReview,file:URL,credentials:TransporterCredentials,result:TransporterCLIResult)->TransporterVerification {
        var verified=ticket.verification ?? TransporterVerification(artifactSHA256:ticket.sha256)
        verified.driver=driver;verified.credentialID=credentials.id;verified.packagePath=file.path;verified.completedAt=Date()
        verified.errors=result.errors;verified.warnings=result.warnings
        if result.timedOut {verified.errors.append("Verify quá thời gian chờ; chưa cho phép upload.")}
        if result.incomplete {verified.errors.append("Kết quả CLI không đầy đủ; chưa cho phép upload.")}
        if result.exitCode != 0 && verified.errors.isEmpty {verified.errors.append("Công cụ Verify của Apple kết thúc với mã \(result.exitCode). Kiểm tra kết nối Apple rồi Verify lại.")}
        if !result.verified && verified.errors.isEmpty {verified.errors.append("CLI chưa trả về xác nhận Verify thành công rõ ràng. Chưa cho phép upload.")}
        verified.state=verified.errors.isEmpty && result.succeeded && result.verified ? "passed":"failed"
        verified.summary=verified.state=="passed" ? (verified.warnings.isEmpty ? "Verify thành công bằng Apple altool. Xác nhận riêng để upload.":"Verify thành công, có cảnh báo. Có thể upload sau khi bạn đọc và chấp nhận cảnh báo."):"Verify chưa thành công. Xem lỗi bên dưới; IPA chưa được upload."
        return verified
    }
    static func deliveryReport(_ result:TransporterCLIResult)->TransporterDeliveryReport {
        var report=TransporterDeliveryReport(errors:result.errors,warnings:result.warnings,exitCode:result.exitCode,timedOut:result.timedOut,incomplete:result.incomplete,context:result.context)
        if result.timedOut {report.errors.append("Upload quá thời gian chờ.")}
        if result.incomplete {report.errors.append("Kết quả từ Transporter CLI không đầy đủ.")}
        if (!result.succeeded || !result.uploaded) && report.errors.isEmpty {report.errors.append("CLI chưa xác nhận upload hoàn tất (mã thoát \(result.exitCode)).")}
        return report
    }
    // Repair only the old parser's known false-negative from persisted output.
    // No Apple request, retry, credential change or new upload is performed.
    static func reconcileAcknowledgedUpload(_ original:IPAReview)->IPAReview? {
        guard original.deliveryState=="delivery_attention",var report=original.deliveryReport,
              report.exitCode==0,!report.timedOut,!report.incomplete,
              report.errors==["CLI chưa xác nhận upload hoàn tất (mã thoát 0)."],
              let verification=original.verification,verification.allowsUpload,
              verification.driver==driver,verification.artifactSHA256==original.sha256 else{return nil}
        var parser=TransporterCLIOutput(secrets:[])
        var summaries:Set<String>=[]
        for warning in report.warnings {
            // Only the exact stored terminal form that the old parser wrongly
            // classified as a warning is eligible. Quoted/ERROR lines cannot match.
            guard warning.range(of:#"^No errors,\s*[0-9]+\s+warnings?,?\s+uploading archive at ['\"].+['\"]\.$"#,options:[.regularExpression,.caseInsensitive]) != nil else{continue}
            parser.line(warning)
            summaries.insert(warning)
        }
        parser.result.exitCode=0
        guard parser.result.uploaded,parser.result.succeeded else{return nil}
        report.errors=[];report.warnings.removeAll{summaries.contains($0)}
        if report.warnings.isEmpty {report.warnings=parser.result.warnings}
        for line in parser.result.context where !(report.context ?? []).contains(line) {report.context=(report.context ?? [])+[line]}
        var recovered=original;recovered.deliveryReport=report
        recovered.deliveryState="delivery_requested";recovered.handedOffAt=report.recordedAt
        recovered.deliveryMessage="Đã đọc lại kết quả đã lưu: Apple CLI báo upload kết thúc không có error, có cảnh báo. Kiểm tra xử lý build trên App Store Connect; chưa xác nhận sẵn sàng TestFlight. Không tự upload lại."
        return recovered
    }
    static func deliver(_ ticket:IPAReview,file:URL,credentials:TransporterCredentials) async throws -> TransporterDeliveryReport {
        guard let verification=ticket.verification,verification.allowsUpload,verification.credentialID==credentials.id,
              verification.packagePath==file.path,verification.artifactSHA256==ticket.sha256 else {throw StudioError("Kết nối Apple hoặc IPA khác lần Verify. Xác minh lại trước khi upload.")}
        let result=try await execute(ticket,file:file,credentials:credentials,mode:.upload)
        let report=deliveryReport(result)
        guard result.succeeded,result.uploaded else {
            throw TransporterDeliveryFailure(report:report)
        }
        return report
    }
    static func deliverBatchMember(_ ticket:IPAReview,file:URL,credentials:TransporterCredentials,batch:IPADeliveryBatch,root:URL) async throws -> TransporterDeliveryReport {
        // Keep the single-IPA receipt check above strict. Batch authorization is
        // explicit and never fabricates Apple Verify results for other members.
        guard batch.authorizationID(ticket,credentialID:credentials.id) != nil,
              batch.reviews.contains(where:{$0.id==ticket.id && $0.sha256==ticket.sha256}),
              try IPAReviewService.digest(file)==ticket.sha256 else{throw StudioError("IPA không thuộc lô đã đối chiếu và Verify.")}
        if batch.reviews.first(where:{$0.id==ticket.id})?.verifiedForDelivery(credentialID:credentials.id)==true {
            guard ticket.verification?.packagePath==file.path else{throw StudioError("Đường dẫn IPA khác lần Verify.")}
        }else {
            guard let proof=batch.approval,let representative=batch.reviews.first(where:{$0.id==proof.representativeReviewID}),
                  let receipt=batch.sharedVerification(credentialID:credentials.id),
                  receipt.packagePath == (try IPAReviewService.file(representative,root:root)).path,
                  try IPAReviewService.digest(IPAReviewService.file(representative,root:root))==representative.sha256 else{throw StudioError("Không còn IPA đại diện đã Verify.")}
        }
        let result=try await execute(ticket,file:file,credentials:credentials,mode:.upload)
        let report=deliveryReport(result)
        guard result.succeeded,result.uploaded else{throw TransporterDeliveryFailure(report:report)}
        return report
    }
}

private final class CLITimeoutFlag:@unchecked Sendable {
    private let lock=NSLock();private var flagged=false
    func mark(){lock.lock();flagged=true;lock.unlock()}
    var value:Bool {lock.lock();defer{lock.unlock()};return flagged}
}
