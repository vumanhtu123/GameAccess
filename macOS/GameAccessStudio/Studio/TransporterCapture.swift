import AppKit
import ScreenCaptureKit
import CoreMedia

enum TransporterCapturePolicy {
    static func permits(applicationStyle:Bool,bundleIDs:[String])->Bool {
        applicationStyle && bundleIDs==["com.apple.TransporterApp"]
    }
}

/// Explicit system-picker consent for this session, scoped to Transporter only.
/// Does not grant global Screen Recording access or reuse another app's grant.
@available(macOS 15.2,*)
@MainActor final class TransporterCapture:NSObject,SCContentSharingPickerObserver,SCStreamDelegate,SCStreamOutput {
    static let shared=TransporterCapture()
    private(set) var filter:SCContentFilter?
    private(set) var phase="not_shared"
    private(set) var message="Chưa chia sẻ Transporter cho phiên app hiện tại."
    private func update(_ phase:String,_ message:String) {
        self.phase=phase;self.message=message;report?(message)
    }
    private var stream:SCStream?
    private var generation=UUID()
    var report:((String)->Void)?
    override init(){super.init();SCContentSharingPicker.shared.add(self)}
    func present() {
        TransporterBridge.openApplication()
        var configuration=SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = .singleApplication
        configuration.allowsChangingSelectedContent=false
        configuration.excludedBundleIDs=NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter{$0 != "com.apple.TransporterApp"}
        let picker=SCContentSharingPicker.shared
        picker.defaultConfiguration=configuration;picker.maximumStreamCount=1;picker.isActive=true
        if let stream=stream {picker.present(for:stream,using:.application)}else{picker.present(using:.application)}
        update("selecting","Đang chờ chọn trên Mac: bấm vào cửa sổ Transporter trong bộ chọn macOS rồi xác nhận Chia sẻ ứng dụng. Mở bộ chọn chưa phải đã chia sẻ.")
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        Task{@MainActor in self.finishSelectionCancellation()}
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error:Error) {
        Task{@MainActor in self.update("error","Chưa mở được bộ chọn chia sẻ: \(error.localizedDescription)")}
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?) {
        Task{@MainActor in await self.accept(filter)}
    }
    private func accept(_ selected:SCContentFilter) async {
        guard TransporterCapturePolicy.permits(applicationStyle:selected.style == .application,bundleIDs:selected.includedApplications.map(\.bundleIdentifier)) else {
            update("rejected","Chỉ chọn ứng dụng Transporter. Lựa chọn khác bị từ chối; không đọc hình ảnh.");return
        }
        update("connecting","Đã chọn Transporter; đang mở phiên đọc cửa sổ trên Mac…")
        let token=UUID();generation=token
        let previous=stream;stream=nil;filter=nil
        if let previous=previous {try? await previous.stopCapture()}
        let configuration=SCStreamConfiguration()
        configuration.width=16;configuration.height=16;configuration.minimumFrameInterval=CMTime(seconds:1,preferredTimescale:60);configuration.capturesAudio=false;configuration.showsCursor=false;configuration.queueDepth=3
        let active=SCStream(filter:selected,configuration:configuration,delegate:self)
        do {
            // Keep the user-authorized session alive. Tiny frames are discarded;
            // OCR requests separate still images of the same approved content.
            try active.addStreamOutput(self,type:.screen,sampleHandlerQueue:DispatchQueue(label:"vn.gameaccess.transporter-consent"))
            stream=active;try await active.startCapture()
            guard generation==token else{try? await active.stopCapture();return}
            filter=selected
            update("active","Đã chia sẻ riêng Transporter. Giữ GameAccess chạy; thoát app sẽ kết thúc phiên chia sẻ. Chưa mở IPA hoặc gửi file.")
        }catch{if generation==token {stream=nil;filter=nil};update("error","Chưa nhận được quyền chia sẻ Transporter: \(error.localizedDescription)")}
    }
    private func finishSelectionCancellation() {
        if filter==nil {SCContentSharingPicker.shared.isActive=false}
        update(filter==nil ? "cancelled":"active",filter==nil ? "Đã hủy bộ chọn; chưa có quyền đọc Transporter.":"Đã hủy chọn lại; phiên Transporter hiện tại được giữ nguyên.")
    }
    func cancelSelection() {
        guard phase=="selecting" else{return}
        SCContentSharingPicker.shared.isActive=false
        if filter != nil {SCContentSharingPicker.shared.isActive=true}
        finishSelectionCancellation()
    }
    func shutdown() {
        generation=UUID();let previous=stream;stream=nil;filter=nil
        SCContentSharingPicker.shared.isActive=false
        phase="not_shared";message="Phiên chia sẻ kết thúc khi thoát app."
        if let previous=previous {Task{try? await previous.stopCapture()}}
    }
    nonisolated func stream(_ stream:SCStream,didOutputSampleBuffer sampleBuffer:CMSampleBuffer,of outputType:SCStreamOutputType) {
        // Deliberately discard; no screenshot/audio is sent to the browser or disk.
    }
    nonisolated func stream(_ stopped:SCStream,didStopWithError error:Error) {
        Task{@MainActor in
            guard self.stream === stopped else{return}
            self.stream=nil;self.filter=nil;self.generation=UUID()
            self.update("stopped","Chia sẻ Transporter đã dừng. Chọn lại Transporter trên Mac trước khi điều khiển từ web.")
        }
    }
}
