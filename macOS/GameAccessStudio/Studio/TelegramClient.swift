import Foundation
import Darwin

// Public TDLib JSON API only. No Telegram Desktop/session extraction or custom crypto.
private final class TDLibrary:@unchecked Sendable {
    typealias Create=@convention(c) ()->UnsafeMutableRawPointer?
    typealias Send=@convention(c) (UnsafeMutableRawPointer?,UnsafePointer<CChar>?)->Void
    typealias Receive=@convention(c) (UnsafeMutableRawPointer?,Double)->UnsafePointer<CChar>?
    typealias Execute=@convention(c) (UnsafeMutableRawPointer?,UnsafePointer<CChar>?)->UnsafePointer<CChar>?
    typealias Destroy=@convention(c) (UnsafeMutableRawPointer?)->Void
    let handle:UnsafeMutableRawPointer
    let client:UnsafeMutableRawPointer
    let send:Send,receive:Receive,execute:Execute,destroy:Destroy
    init(url:URL) throws {
        guard let handle=dlopen(url.path,RTLD_NOW|RTLD_LOCAL) else{throw StudioError("Không nạp được thư viện Telegram. Dùng bản app đầy đủ dành cho Mac này.")}
        func symbol<T>(_ name:String,_ type:T.Type) throws ->T {
            guard let pointer=dlsym(handle,name) else{throw StudioError("Thư viện Telegram thiếu API cần thiết.")}
            return unsafeBitCast(pointer,to:type)
        }
        do {
            let create=try symbol("td_json_client_create",Create.self)
            let exec=try symbol("td_json_client_execute",Execute.self)
            send=try symbol("td_json_client_send",Send.self);receive=try symbol("td_json_client_receive",Receive.self)
            execute=exec;destroy=try symbol("td_json_client_destroy",Destroy.self)
            // Keep Telegram request/auth/session data out of stdout, session log and crash breadcrumbs.
            _ = "{\"@type\":\"setLogStream\",\"log_stream\":{\"@type\":\"logStreamEmpty\"}}".withCString{exec(nil,$0)}
            _ = "{\"@type\":\"setLogVerbosityLevel\",\"new_verbosity_level\":0}".withCString{exec(nil,$0)}
            guard let client=create() else{throw StudioError("Không tạo được kết nối Telegram.")}
            self.handle=handle;self.client=client
        }catch{dlclose(handle);throw error}
    }
    // Library/client live until authorizationStateClosed is received on the receive queue.
    func dispose(){destroy(client);dlclose(handle)}
}
@MainActor protocol TelegramTransport:AnyObject {
    var update:(([String:Any])->Void)? {get set}
    func request(_ input:[String:Any]) async throws ->[String:Any]
    func close()
}
@MainActor final class TelegramClient:TelegramTransport {
    private let library:TDLibrary
    private var closing=false
    private var pending:[String:CheckedContinuation<[String:Any],Error>]=[:]
    private var timeouts:[String:Task<Void,Never>]=[:]
    var update:(([String:Any])->Void)?
    init(libraryURL:URL?=nil) throws {
        if !ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion:26,minorVersion:0,patchVersion:0)) {throw StudioError("Tính năng Telegram trong bản app này cần macOS 26 trở lên. Các chức năng ký IPA vẫn dùng được trên macOS 13 trở lên.")}
        let url=libraryURL ?? Bundle.main.privateFrameworksURL!.appendingPathComponent("Telegram/libtdjson.dylib")
        library=try TDLibrary(url:url)
        let lib=library
        DispatchQueue(label:"vn.gameaccess.telegram.receive",qos:.utility).async {[weak self] in
            var closed=false
            while !closed {
                autoreleasepool {
                    guard let pointer=lib.receive(lib.client,0.5) else{return}
                    let data=Data(bytes:pointer,count:strlen(pointer))
                    guard let value=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else{return}
                    if value["@type"] as? String=="updateAuthorizationState",let auth=value["authorization_state"] as? [String:Any],auth["@type"] as? String=="authorizationStateClosed" {closed=true}
                    Task {@MainActor [weak self] in self?.receive(value)}
                }
            }
            lib.dispose()
        }
    }
    private func receive(_ value:[String:Any]) {
        if value["@type"] as? String=="updateAuthorizationState",let auth=value["authorization_state"] as? [String:Any],auth["@type"] as? String=="authorizationStateClosed" {
            closing=true
            let waiting=pending;pending.removeAll();timeouts.values.forEach{$0.cancel()};timeouts.removeAll()
            waiting.values.forEach{$0.resume(throwing:StudioError("Kết nối Telegram đã đóng."))}
        }
        if let extra=value["@extra"] as? String,let continuation=pending.removeValue(forKey:extra) {
            timeouts.removeValue(forKey:extra)?.cancel()
            if value["@type"] as? String=="error" {
                let code=value["code"] as? Int ?? 0,message=value["message"] as? String ?? ""
                let reason:String
                if message.hasPrefix("FLOOD_WAIT") || code==429 {reason="Telegram giới hạn tần suất. Chờ một lúc rồi thử lại."}
                else if message.contains("PHONE_CODE") {reason="Mã đăng nhập Telegram không đúng hoặc đã hết hạn."}
                else if message.contains("PASSWORD_HASH_INVALID") {reason="Mật khẩu xác minh hai bước Telegram không đúng."}
                else if message.contains("API_ID") {reason="API ID/API hash Telegram không được chấp nhận."}
                else if message.contains("USERNAME") {reason="Không tìm thấy username Telegram này hoặc username không hợp lệ."}
                else if message.contains("PRIVACY") || message.contains("BLOCKED") || message.contains("WRITE_FORBIDDEN") {reason="Không gửi được tới người nhận do quyền riêng tư, chặn tin nhắn hoặc thiếu quyền gửi."}
                else if message.contains("FILE_TOO_BIG") || message.contains("FILE_PARTS_INVALID") {reason="IPA vượt giới hạn file của tài khoản Telegram."}
                else if message.contains("PAYMENT") || message.contains("STARS") {reason="Người nhận yêu cầu điều kiện nhắn tin có phí. GameAccess không tự chi Telegram Stars."}
                else if message.contains("MESSAGE") || message.contains("CHANNEL") {reason="Không đọc được tin nhắn. Kiểm tra liên kết và quyền truy cập nhóm/kênh của tài khoản Telegram."}
                else {reason="Telegram trả lỗi \(code). Kiểm tra kết nối hoặc thông tin nhập rồi thử lại."}
                continuation.resume(throwing:StudioError(reason))
            }else{continuation.resume(returning:value)}
        }else{update?(value)}
    }
    func request(_ input:[String:Any]) async throws ->[String:Any] {
        guard !closing else{throw StudioError("Kết nối Telegram đang đóng.")}
        let extra=UUID().uuidString
        var value=input;value["@extra"]=extra
        let data=try JSONSerialization.data(withJSONObject:value),text=String(decoding:data,as:UTF8.self)
        return try await withCheckedThrowingContinuation{continuation in
            pending[extra]=continuation
            timeouts[extra]=Task {[weak self] in
                do{try await Task.sleep(nanoseconds:60_000_000_000)}catch{return}
                guard let self=self,let pending=self.pending.removeValue(forKey:extra) else{return}
                self.timeouts.removeValue(forKey:extra)
                pending.resume(throwing:StudioError("Telegram chưa phản hồi sau 60 giây. Không tự gửi lại yêu cầu."))
            }
            text.withCString{library.send(library.client,$0)}
        }
    }
    func close(){closing=true;let lib=library;"{\"@type\":\"close\"}".withCString{lib.send(lib.client,$0)}}
}
