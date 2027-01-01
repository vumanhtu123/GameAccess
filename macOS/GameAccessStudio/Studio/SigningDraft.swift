import Foundation
import Combine

struct SigningDraft:Codable {
    var schema=1
    var active:Bool
    var gameID:String?
    var name:String
    var inputPath:String
    var inputBytes:Int64
    var inputModified:Double
    var version:String
    var build:String
    var batchCount:Int?
    var identity:String
    var profile:String
    var outputDirectory:String
    var outputFileName:String
    var options:SigningOptions
    var files:[InjectedFile]
    var inject:Bool
    var manage:Bool
    static func stamp(_ url:URL)throws->(Int64,Double) {
        let attributes=try FileManager.default.attributesOfItem(atPath:url.path)
        guard let bytes=attributes[.size] as? NSNumber,let modified=attributes[.modificationDate] as? Date else{throw StudioError("Không đọc được trạng thái đầu vào của bản nháp.")}
        return (bytes.int64Value,modified.timeIntervalSince1970)
    }
    func validateSource()throws->URL {
        guard schema==1,active,inputPath.hasPrefix("/"),!inputPath.contains("\0"),InputArchive.extensions.contains(URL(fileURLWithPath:inputPath).pathExtension.lowercased()) else{throw StudioError("Bản nháp ký không hợp lệ.")}
        let source=URL(fileURLWithPath:inputPath),stamp=try Self.stamp(source)
        guard stamp.0==inputBytes,abs(stamp.1-inputModified)<0.001 else{throw StudioError("Đầu vào đã đổi sau khi lưu bản nháp. Chọn lại đúng file trên web trước khi ký.")}
        return source
    }
    @MainActor static func capture(_ state:StudioState)throws->Self {
        let path=state.signingSourcePath
        let active=state.section=="sign" && !path.isEmpty
        let stamp=active ? try Self.stamp(URL(fileURLWithPath:path)):(0,0)
        return Self(active:active,gameID:state.editingID,name:state.gameName,inputPath:path,inputBytes:stamp.0,inputModified:stamp.1,version:state.appVersionInput,build:state.appBuildInput,batchCount:state.batchCount,identity:state.catalog.settings.identity,profile:state.catalog.settings.profilePath,outputDirectory:state.catalog.settings.outputDirectory,outputFileName:state.outputFileName,options:state.signingOptions,files:state.files,inject:state.injectMode,manage:state.manageGame)
    }
}

/// Persists only paths and signing form fields. Never includes keys, CSRF,
/// Telegram credentials, passwords or an IPA's contents.
@MainActor final class SigningDraftStore {
    private weak var state:StudioState?
    private let file:URL
    private var observer:AnyCancellable?
    private var loading=true
    init(state:StudioState) {
        self.state=state;file=state.store.directory.appendingPathComponent("signing-draft.json")
        Task {
            defer{loading=false;observe();flush()}
            guard FileManager.default.fileExists(atPath:file.path) else{return}
            do {
                let attrs=try FileManager.default.attributesOfItem(atPath:file.path)
                guard attrs[.type] as? FileAttributeType == .typeRegular,(attrs[.size] as? NSNumber)?.intValue ?? 999999<=256*1024 else{throw StudioError("Bản nháp ký không phải file dữ liệu hợp lệ.")}
                let draft=try JSONDecoder().decode(SigningDraft.self,from:Data(contentsOf:file))
                if draft.active {try await state.restoreSigningDraft(draft)}
            }catch{state.error="Chưa khôi phục được bản nháp: \(error.localizedDescription)"}
        }
    }
    private func observe() {
        observer=state?.objectWillChange.debounce(for:.milliseconds(700),scheduler:RunLoop.main).sink{[weak self] _ in self?.flush()}
    }
    func flush() {
        guard !loading,let state=state,!state.busy,!state.readingIPA,!state.readingProfile,!state.restoringDraft,!state.loadFailed else{return}
        do {
            let data=try JSONEncoder().encode(SigningDraft.capture(state))
            try data.write(to:file,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        }catch{SessionLog.append("Chưa lưu được bản nháp ký: \(error.localizedDescription)")}
    }
}
