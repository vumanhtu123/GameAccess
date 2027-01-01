import Foundation
import AppKit

enum TransporterMode:String {
    case wait,verify,automatic,unknown
    var allowsHandoff:Bool {self == .wait || self == .verify}
    var message:String {
        switch self {
        case .wait:return "Transporter đang ở chế độ Chờ lựa chọn. GameAccess sẽ Verify trước khi cho phép xác nhận gửi."
        case .verify:return "Transporter đang ở chế độ Xác minh. GameAccess đợi kết quả rồi mới cho phép xác nhận gửi."
        case .automatic:return "Trong Transporter → Cài đặt → Khi gói được thêm, chọn Chờ lựa chọn hoặc Xác minh để tránh tự gửi lên Apple."
        case .unknown:return "GameAccess sẽ đọc trực tiếp chế độ Transporter khi Verify; cần quyền Trợ năng và Ghi màn hình."
        }
    }
}

enum TransporterBridge {
    static var application:URL? {NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.TransporterApp")}
    static func mode(from value:Any?)->TransporterMode {
        guard let value=value as? NSNumber,CFGetTypeID(value) != CFBooleanGetTypeID() else{return .unknown}
        switch value.intValue {
        case 0:return value==NSNumber(value:0) ? .wait:.unknown
        case 1:return value==NSNumber(value:1) ? .automatic:.unknown
        case 2:return value==NSNumber(value:2) ? .verify:.unknown
        default:return .unknown
        }
    }
    static var mode:TransporterMode {
        let file=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Group Containers/group.com.apple.contentdelivery/Library/Preferences/group.com.apple.contentdelivery.plist")
        guard let data=try? Data(contentsOf:file),let prefs=(try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any] else{return .unknown}
        return mode(from:prefs["TKAutoStartMode"])
    }
    static func validate(_ mode:TransporterMode,safeModeConfirmed:Bool=false) throws {
        guard mode.allowsHandoff || (mode == .unknown && safeModeConfirmed) else{throw StudioError(mode.message)}
    }
    @MainActor static func open(_ file:URL,safeModeConfirmed:Bool) async throws {
        guard let app=application else{throw StudioError("Cài Transporter từ Mac App Store và đăng nhập trực tiếp trong Transporter trước.")}
        // Check immediately before the file-open event. If macOS hides preferences,
        // require the user to confirm the non-delivery mode in the handoff dialog.
        // A known automatic-delivery mode always blocks, even with confirmation.
        try validate(mode,safeModeConfirmed:safeModeConfirmed)
        let configuration=NSWorkspace.OpenConfiguration();configuration.activates=true
        try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Void,Error>) in
            let gate=TransporterOpenGate(continuation)
            gate.timeout=Task {
                do{try await Task.sleep(nanoseconds:30_000_000_000)}catch{return}
                gate.finish(StudioError("Quá thời gian chờ Transporter. Kiểm tra gói trong Transporter trước khi chuyển lại."))
            }
            NSWorkspace.shared.open([file],withApplicationAt:app,configuration:configuration){running,error in
                let failure=error ?? (running==nil ? StudioError("Transporter chưa xác nhận mở IPA."):nil)
                Task {@MainActor in gate.finish(failure)}
            }
        }
    }
    @MainActor static func openApplication() {
        guard let app=application else{return}
        NSWorkspace.shared.openApplication(at:app,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
    }
}

@MainActor private final class TransporterOpenGate {
    private var continuation:CheckedContinuation<Void,Error>?
    var timeout:Task<Void,Never>?
    init(_ continuation:CheckedContinuation<Void,Error>) {self.continuation=continuation}
    func finish(_ error:Error?) {
        guard let continuation=continuation else{return};self.continuation=nil;timeout?.cancel();timeout=nil
        if let error=error {continuation.resume(throwing:error)}else{continuation.resume()}
    }
}
