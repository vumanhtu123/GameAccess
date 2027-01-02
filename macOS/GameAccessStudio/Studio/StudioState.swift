import SwiftUI
import Combine
import AppKit
import UniformTypeIdentifiers

@MainActor final class StudioState: ObservableObject {
    @Published var catalog = Catalog()
    @Published var section = "games"
    @Published var selectedID: String?
    @Published var editingID: String?
    @Published var ipaPath = ""
    @Published var inputURL = ""
    @Published var outputFileName = ""
    @Published var currentDisplayName = ""
    @Published var isExtensionInput = false
    @Published var signingOptions = SigningOptions()
    @Published var installedProfiles: [ProvisioningProfile] = []
    private var selectedSource: URL?
    private var loadedURL = ""
    private var inputCache: URL?
    private var inputTask: Task<Void,Never>?
    @Published var appVersionInput = ""
    @Published var appBuildInput = ""
    @Published var batchCount = 1
    @Published var readingIPA = false
    @Published var readingProfile = false
    @Published var refreshingIdentities = false
    @Published var refreshingProfiles = false
    private var profileReadID=UUID()
    @Published var sourceVersion = ""
    @Published var sourceBuild = ""
    private var ipaReadID = UUID()
    @Published var gameName = ""
    @Published var profileBundleID = ""
    @Published var injectMode = false
    @Published var manageGame = true
    @Published var files: [InjectedFile] = []
    @Published var identities: [String] = []
    @Published var restoringDraft=false
    var backgroundStatus:()->[String:Any] = {["mode":"background","loginStatus":"unavailable","signing":["stable":false]]}
    var backgroundLogin:(Bool)throws->Void = {_ in throw StudioError("Chưa khởi tạo dịch vụ đăng nhập.")}
    var backgroundLoginSettings:()->Void = {}
    var verifyWebSetup:(BackendSetupInput)async throws->APIClient = {try await $0.verifiedClient()}
    var signingGameKey:(String,Bool)throws->String = {try Secrets.gameKey($0,create:$1)}
    var writeWebAdminSecret:(String)throws->Void = {try Secrets.write("api.admin",$0)}
    @Published var batchWorking=false
    var operationActive:Bool {busy || batchWorking || telegram.uploading || telegram.preparingExport}
    @Published var busy = false
    @Published var status = "Sẵn sàng"
    @Published var logs: [String] = []
    @Published var cleanupMessage=""
    @Published var cleanupWorking=false
    @Published var error: String?
    @Published var apiKey = ""
    @Published var search = ""
    @Published var checkingBackend = false
    @Published var loadingCredentials = false
    @Published var loadFailed = false
    @Published var formID = UUID().uuidString
    @Published var credentialStatus = "Đang đọc Keychain; xác nhận trên Mac nếu được hỏi."
    @Published var webStatus = "Đang mở web local…"
    @Published var webURL = ""
    var remoteControl:RemoteControl?
    @Published var appleCredentials:TransporterCredentials?
    @Published var loadingAppleConnection=false
    @Published var appleConnectionStatus="Chưa lưu kết nối Apple cho Transporter CLI."
    var saveAppleCredentials:(TransporterCredentials)throws->Void = {try $0.save()}
    var transporterAvailable:()->Bool = {TransporterCLI.application != nil && TransporterCLI.validatorURL != nil}
    var transporterMode:()->TransporterMode = {TransporterBridge.mode}
    var transporterVerify:((IPAReview,URL,@escaping (String)->Void) async throws -> TransporterVerification)?
    var transporterDeliver:((IPAReview,URL,@escaping (String)->Void) async throws -> Void)?
    var transporterPreflight:() throws -> Void = {try TransporterCLI.preflight()}
    // Retained only for the unused legacy native view. CLI has no GUI grants.
    var transporterPermissions:()->[String:Any] = {["supported":true,"accessibility":false,"screenRecording":false]}
    var transporterProbe:() async throws -> String = {try await TransporterCLI.probe()}
    var appleStatusQuery:(String,TransporterCredentials) async throws -> TransporterCLI.AppleStatus = {try await TransporterCLI.checkStatus(deliveryID:$0,credentials:$1)}
    let telegram:TelegramService
    private var telegramObserver:AnyCancellable?
    let store: CatalogStore
    let signer: SignerBridge
    var timer: Timer?
    var games: [StudioGame] { catalog.games.filter{$0.visible && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.bundleID.localizedCaseInsensitiveContains(search))}.sorted{$0.createdAt>$1.createdAt} }
    var selected: StudioGame? { catalog.games.first{$0.id==selectedID} }
    var readyAPI: Bool { !catalog.settings.apiURL.isEmpty && !apiKey.isEmpty }
    init(signer: SignerBridge,storeOverride:CatalogStore?=nil,loadKeychain:Bool=true,telegramOverride:TelegramService?=nil) {
        self.signer=signer
        do { store=try storeOverride ?? CatalogStore() } catch { fatalError("Không tạo được thư mục dữ liệu: \(error)") }
        telegram=telegramOverride ?? TelegramService(root:store.directory.appendingPathComponent("Telegram"),loadSecrets:loadKeychain)
        do { catalog=try store.load() } catch { self.error="Không đọc được dữ liệu. App sẽ không ghi đè file cũ: \(error.localizedDescription)";loadFailed=true }
        if let review=catalog.ipaReview,!(catalog.games.first(where:{$0.id==review.gameID}).map{review.matches($0)} ?? false),!loadFailed {
            catalog.ipaReview=nil;try? store.save(catalog)
        }
        if var review=catalog.ipaReview,["verifying","delivering"].contains(review.deliveryState) {
            let delivery=review.deliveryState=="delivering"
            review.deliveryState=delivery ? "delivery_attention":"verify_attention"
            review.deliveryMessage="Phiên trước bị gián đoạn. Kiểm tra Transporter; không tự Verify hoặc gửi lại."
            if !delivery {review.verification?.state="attention"}
            catalog.ipaReview=review
            if !loadFailed {try? store.save(catalog)}
        }
        if !loadFailed,let old=catalog.ipaReview,let recovered=TransporterCLI.reconcileAcknowledgedUpload(old) {
            var next=catalog;next.ipaReview=recovered
            do{try store.save(next);catalog=next}catch{self.error="Chưa lưu được kết quả đọc lại upload: \(error.localizedDescription)"}
        }
        if !loadFailed {
            var next=catalog,changed=false
            for index in next.games.indices {
                guard var batch=next.games[index].deliveryBatch else{continue}
                if batch.operation != nil {batch.operation=nil;changed=true}
                for j in batch.reviews.indices {
                    var review=batch.reviews[j]
                    if let recovered=TransporterCLI.reconcileAcknowledgedUpload(review) {review=recovered;changed=true}
                    if ["verifying","delivering"].contains(review.deliveryState) {
                        let delivering=review.deliveryState=="delivering"
                        review.deliveryState=delivering ? "delivery_attention":"verify_attention"
                        review.deliveryMessage="Lô trước bị gián đoạn. Không tự Verify hoặc upload lại."
                        if !delivering {review.verification?.state="attention"}
                        changed=true
                    }
                    batch.reviews[j]=review
                    if next.ipaReview?.id==review.id {next.ipaReview=review}
                }
                next.games[index].deliveryBatch=batch
            }
            if changed {do{try store.save(next);catalog=next}catch{self.error=error.localizedDescription}}
        }
        if catalog.signingBatch?.state=="running",!loadFailed {
            catalog.signingBatch?.state="interrupted"
            catalog.signingBatch?.message="Lô ký bị gián đoạn. Các IPA hoàn tất vẫn được giữ; không tự ký lại."
            try? store.save(catalog)
        }
        if loadKeychain {loadingCredentials=true;Task {
            defer{loadingCredentials=false}
            do {
                let key=try await Task.detached{try Secrets.read("api.admin") ?? ""}.value
                if apiKey.isEmpty {apiKey=key}
                credentialStatus=apiKey.isEmpty ? "Chưa cấu hình khóa kết nối trên Mac." : "Đã kết nối Keychain."
            } catch {credentialStatus="Chưa đọc được Keychain: \(error.localizedDescription)";self.error=error.localizedDescription}
        }} else {credentialStatus="Keychain không được dùng trong phiên kiểm thử."}
        if loadKeychain {loadingAppleConnection=true;Task {
            defer{loadingAppleConnection=false}
            do {
                appleCredentials=try await Task.detached{try TransporterCredentials.load()}.value
                appleConnectionStatus=appleCredentials==nil ? "Chưa lưu kết nối Apple cho Transporter CLI.":"Đã đọc kết nối Apple từ Keychain. Chưa xác thực với Apple trong phiên này."
            }catch{appleConnectionStatus="Chưa đọc được kết nối Apple từ Keychain. Lưu lại trong Cài đặt web."}
        }}
        telegramObserver=telegram.objectWillChange.sink{[weak self] _ in self?.objectWillChange.send()}
        signingOptions=catalog.settings.defaultSigningOptions ?? SigningOptions()
        signer.progress = { [weak self] line in self?.append(line,writeLog:false) }
        refreshProfilePreview()
        timer=Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in Task { @MainActor in self?.objectWillChange.send() } }
    }
    func append(_ line: String,writeLog:Bool=true) {
        if writeLog {SessionLog.append(line)}
        status=line;logs.append(line);if logs.count>120 { logs.removeFirst(logs.count-120) }
    }
    var maintenanceBlocked:Bool {operationActive || readingIPA || readingProfile || restoringDraft || telegram.blocksCleanup}
    private func isCleanupOutput(_ path:String)->Bool {
        guard path.hasPrefix("/") else{return false}
        let root=cleanupDefaultOutputDirectory.standardizedFileURL
        guard root.path==root.resolvingSymlinksInPath().path else{return false}
        let folder=root.path
        let file=URL(fileURLWithPath:path).standardizedFileURL.resolvingSymlinksInPath().path
        return file.hasPrefix(folder+"/")
    }
    private var cleanupPaths:Set<String> {
        var paths=catalog.games.filter{!$0.deleted && !$0.isExpired}.map(\.outputPath)
        paths += catalog.games.filter{!$0.deleted && !$0.isExpired}.flatMap{($0.signedArtifacts ?? []).map(\.outputPath)}
        paths += [ipaPath,selectedSource?.path ?? "",catalog.ipaReview?.sourcePath ?? ""]
        paths += files.map(\.path)
        paths += [telegram.exportSelection?.path ?? ""]
        // The dedicated Downloads/GameAccess folder is explicitly cleared,
        // including current exports and idle file selections. Frozen delivery
        // copies are stored separately and remain protected below.
        paths=paths.filter{!isCleanupOutput($0)}
        paths += telegram.protectedUploads
        return Set(paths.filter{!$0.isEmpty}.map{URL(fileURLWithPath:$0).standardizedFileURL.resolvingSymlinksInPath().path})
    }
    private var cleanupDirectories:[String] {
        var directories=[inputCache?.path ?? ""]
        directories.append(telegram.cache.path) // Keep resumable TDLib data.
        directories += telegram.protectedUploads.map{URL(fileURLWithPath:$0).deletingLastPathComponent().path}
        // CLI work is serialized by busy. Only the currently reviewed package
        // can still be used; retired snapshots must be eligible for cleanup.
        if let review=catalog.ipaReview {
            let folder=(try? IPAReviewService.directory(store.directory,id:review.id)) ?? store.directory.appendingPathComponent("Transporter Reviews")
            directories.append(folder.path)
        }
        for game in catalog.games {
            guard let batch=game.deliveryBatch,batch.matches(game),batch.uploadedCount<5 else{continue}
            directories += batch.reviews.compactMap{try? IPAReviewService.directory(store.directory,id:$0.id).path}
        }
        return directories.filter{!$0.isEmpty}.map{URL(fileURLWithPath:$0).resolvingSymlinksInPath().path}
    }
    var cleanupDefaultOutputDirectory=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/GameAccess")
    var cleanupTrash:(URL)throws->Void = {try FileManager.default.trashItem(at:$0,resultingItemURL:nil)}
    func autoCleanup() throws {
        guard !maintenanceBlocked else{throw StudioError("Chờ ký, Verify hoặc tải Telegram hoàn tất trước khi dọn.")}
        let paths=cleanupPaths,directories=cleanupDirectories,trash=cleanupTrash
        let work=store.directory.appendingPathComponent("Work").standardizedFileURL.path
        let reviews=store.directory.appendingPathComponent("Transporter Reviews").standardizedFileURL.path
        let candidates=[cleanupDefaultOutputDirectory.path,catalog.settings.outputDirectory,telegram.downloadRoot.path,telegram.outgoingRoot.path,work,reviews].filter{!$0.isEmpty}
        // Always scan the dedicated GameAccess output, even when the user has
        // selected Downloads itself as output. Never recursively sweep Downloads.
        // Other roots are configured output and this app's own cache folders.
        // Reject broad filesystem/browser roots; never scan all of a home/drive.
        let broad=Set(MacFileBrowser.roots.map{$0.standardizedFileURL.resolvingSymlinksInPath().path}+[FileManager.default.homeDirectoryForCurrentUser.path,"/"])
        var folders:[URL]=[],setupErrors:[String]=[],skippedFolders:[String]=[]
        for value in candidates {
            do {
                let requested=URL(fileURLWithPath:value).standardizedFileURL
                if broad.contains(requested.path) || requested.pathComponents.count<=3 {skippedFolders.append(requested.path);continue}
                let url=value==work || value==reviews || value==telegram.downloadRoot.path || value==telegram.outgoingRoot.path || value==cleanupDefaultOutputDirectory.path ? requested:try MacFileBrowser.resolve(value)
                guard !broad.contains(url.path),url.pathComponents.count>3 else{throw StudioError("Bỏ qua thư mục quá rộng: \(url.path)")}
                var directory:ObjCBool=false
                guard FileManager.default.fileExists(atPath:url.path,isDirectory:&directory) else{continue}
                guard directory.boolValue else{throw StudioError("Không phải thư mục: \(url.path)")}
                if !folders.contains(where:{url.path==$0.path || url.path.hasPrefix($0.path+"/")}) {
                    folders.removeAll{$0.path.hasPrefix(url.path+"/")};folders.append(url)
                }
            }catch{setupErrors.append(error.localizedDescription)}
        }
        busy=true;cleanupWorking=true;cleanupMessage="Đang tự quét IPA cũ trên Mac…";status=cleanupMessage;error=nil
        let roots=folders,initialErrors=setupErrors,skipped=skippedFolders
        let dedicated=cleanupDefaultOutputDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        Task {
            defer{busy=false;cleanupWorking=false}
            let result=await Task.detached{()->IPACleanupResult in
                var result=IPACleanupResult();result.errors=initialErrors
                var plans:[IPACleanupPlan]=[]
                // Finish scanning all roots before the first filesystem move.
                for root in roots {
                    do{plans.append(try IPACleanup.scan(root,recursive:true,paths:paths,directories:directories,includeHidden:root.path==dedicated))}
                    catch{result.errors.append("\(root.path): \(error.localizedDescription)")}
                }
                guard plans.reduce(0,{$0+$1.items.count})<=1000 else{result.errors.append("Có hơn 1.000 IPA; chưa dọn file nào.");return result}
                for plan in plans {
                    do{let done=try IPACleanup.execute(plan,paths:paths,directories:directories,trash:trash);result.moved += done.moved;result.bytes += done.bytes;result.errors += done.errors}
                    catch{result.errors.append("\(plan.folder): \(error.localizedDescription)")}
                }
                return result
            }.value
            var issues=result.errors
            let moved=Set(result.moved)
            let cleanedInput=[ipaPath,selectedSource?.path ?? ""].contains{path in
                isCleanupOutput(path) && (moved.contains(URL(fileURLWithPath:path).standardizedFileURL.resolvingSymlinksInPath().path) || !FileManager.default.fileExists(atPath:path))
            }
            if cleanedInput {
                clearIPA();inputURL="";formID=UUID().uuidString
                do {
                    let draft=try JSONEncoder().encode(SigningDraft.capture(self))
                    let file=store.directory.appendingPathComponent("signing-draft.json")
                    try draft.write(to:file,options:.atomic)
                    try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
                }catch{issues.append("Chưa xóa được đầu vào trong bản nháp ký: \(error.localizedDescription)")}
            }
            if let selection=telegram.exportSelection,isCleanupOutput(selection.path),!FileManager.default.fileExists(atPath:selection.path) {telegram.exportSelection=nil}
            var clearedDownloads=0,clearedUploads=0
            do{clearedDownloads=try telegram.clearFinishedDownloads(cleanedPaths:Set(result.moved))}catch{issues.append("Chưa dọn được tiến độ Telegram: \(error.localizedDescription)")}
            do{clearedUploads=try telegram.clearFinishedUploads()}catch{issues.append("Chưa dọn được tiến độ gửi Telegram: \(error.localizedDescription)")}
            logs=[]
            if catalog.signingBatch != nil {
                catalog.signingBatch=nil
                do{try persist()}catch{issues.append("Chưa lưu được việc xóa tiến độ: \(error.localizedDescription)")}
            }
            cleanupMessage="Đã chuyển \(result.moved.count) IPA cũ vào Thùng rác (\(ByteCountFormatter.string(fromByteCount:result.bytes,countStyle:.file))) và xóa tiến độ hiển thị cùng \(clearedDownloads) mục tải xong trên Telegram, \(clearedUploads) mục gửi đã kết thúc."
            cleanupMessage += "\nĐã quét: "+roots.map(\.path).joined(separator:"; ")+"."
            cleanupMessage += "\nDownloads/GameAccess: dọn cả IPA đầu vào và đầu ra mới nhất. Giữ history/key, bản IPA riêng để Verify/Upload và dữ liệu Telegram còn chờ. Ngoài thư mục này vẫn giữ IPA mới nhất và đầu vào đang dùng."
            if !skipped.isEmpty {cleanupMessage += "\nKhông quét toàn bộ thư mục quá rộng: "+skipped.joined(separator:"; ")+". Thư mục GameAccess riêng vẫn được quét."}
            if !issues.isEmpty {cleanupMessage += "\nChưa dọn được: "+issues.joined(separator:"\n");error=cleanupMessage}
            status=cleanupMessage;SessionLog.append(cleanupMessage)
        }
    }
    var signingSourcePath:String {selectedSource?.path ?? (ipaPath.hasPrefix("/") ? ipaPath:"")}
    func restoreSigningDraft(_ draft:SigningDraft) async throws {
        guard !busy,!readingIPA else{throw StudioError("Đang xử lý đầu vào; giữ bản nháp để chọn lại.")}
        restoringDraft=true;readingIPA=true
        defer{restoringDraft=false;readingIPA=false}
        let source=try draft.validateSource()
        if let id=draft.gameID {guard catalog.games.contains(where:{$0.id==id && !$0.deleted && !$0.isExpired}) else{throw StudioError("Game trong bản nháp đã xóa hoặc hết hạn.")}}
        let metadata=try await Task.detached{try InputArchive.metadata(source)}.value
        _ = try draft.validateSource()
        guard clearReviewForNewSession() else{throw StudioError(error ?? "Chưa đóng được bản duyệt cũ.")}
        clearIPA();formID=UUID().uuidString;acceptInput(source,info:metadata,displayPath:source.path)
        editingID=draft.gameID;selectedID=draft.gameID;gameName=draft.name
        appVersionInput=draft.version;appBuildInput=draft.build;batchCount=draft.batchCount==5 ? 5:1;signingOptions=draft.options
        catalog.settings.identity=draft.identity;catalog.settings.outputDirectory=draft.outputDirectory
        outputFileName=draft.outputFileName;files=draft.files;injectMode=draft.inject;manageGame=draft.manage
        selectProfilePath(draft.profile);section="sign"
        status="Đã khôi phục bản nháp ký. Kiểm tra thông tin trên web trước khi bắt đầu."
    }
    func persist() throws { guard !loadFailed else { throw StudioError("Dữ liệu chưa đọc được; không ghi đè danh sách cũ.") };try store.save(catalog) }
    func saveSettings() {
        do {
            if !catalog.settings.apiURL.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !apiKey.isEmpty {
                let client=try APIClient(origin:catalog.settings.apiURL,secret:apiKey)
                catalog.settings.apiURL=client.base.absoluteString
            }
            catalog.settings.defaultSigningOptions=signingOptions;try Secrets.write("api.admin",apiKey);try persist();append("Đã lưu cài đặt. Khóa kết nối được giữ trong Keychain.")
        } catch { self.error=error.localizedDescription }
    }
    func saveWebConnection(origin:String,newSecret:String,confirmed:Bool)throws {
        guard !maintenanceBlocked,!loadingCredentials else{throw StudioError("Chờ dịch vụ hoàn tất tác vụ/đọc Keychain trước khi lưu kết nối.")}
        let normalized=try APIClient(origin:origin,secret:newSecret.isEmpty ? apiKey:newSecret).base.absoluteString
        guard confirmed else{throw StudioError("Xác nhận địa chỉ nhận khóa kết nối trước khi lưu.")}
        guard normalized==catalog.settings.apiURL || !newSecret.isEmpty else{throw StudioError("Khi đổi địa chỉ backend, nhập khóa của backend mới; app không gửi khóa cũ sang địa chỉ khác.")}
        let secret=newSecret.isEmpty ? apiKey:newSecret
        guard !secret.isEmpty,secret.utf8.count<=4096 else{throw StudioError("Nhập khóa kết nối backend hợp lệ.")}
        busy=true;error=nil
        Task {
            defer{busy=false}
            let oldSecret=apiKey,oldOrigin=catalog.settings.apiURL
            var wrote=false
            do {
                _ = try await verifyWebSetup(BackendSetupInput(origin:normalized,adminKey:secret))
                if !newSecret.isEmpty {let writer=writeWebAdminSecret;try await Task.detached{try writer(secret)}.value;wrote=true}
                catalog.settings.apiURL=normalized;try persist();apiKey=secret
                credentialStatus="Đã kết nối Keychain.";append("Đã kiểm tra và lưu kết nối GameAccess trên Mac.")
            }catch{
                catalog.settings.apiURL=oldOrigin
                if wrote {let writer=writeWebAdminSecret;try? await Task.detached{try writer(oldSecret)}.value}
                self.error="Chưa lưu được kết nối backend: \(error.localizedDescription)"
            }
        }
    }
    func verifyBackend() {
        guard !checkingBackend,!busy else{return}
        checkingBackend=true
        let input=BackendSetupInput(origin:catalog.settings.apiURL,adminKey:apiKey)
        Task {
            defer{checkingBackend=false}
            do {
                _ = try await input.verifiedClient()
                guard catalog.settings.apiURL==input.origin,apiKey==input.adminKey else{return}
                append("Kết nối backend thành công. Sẵn sàng quản lý game; không cần đăng nhập.")
            }catch{self.error=error.localizedDescription;append("Chưa kết nối được backend: \(error.localizedDescription)")}
        }
    }
    func client(for game: StudioGame? = nil) throws -> APIClient {
        let origin = game?.apiOrigin.isEmpty == false ? game!.apiOrigin : catalog.settings.apiURL
        return try APIClient(origin:origin,secret:apiKey)
    }
    func useTelegramFile(_ id:String) throws {
        guard !busy,!readingIPA,!telegram.pending else{throw StudioError("Chờ tác vụ IPA hoặc tạm dừng tải Telegram trước khi chọn file để ký.")}
        let file=try telegram.completedFile(id)
        selectIPA(file);section="sign"
        // Keep editingID; selectIPA renews formID to reject stale forms while retaining the original game/key.
    }
    func chooseIPA() {
        let panel=NSOpenPanel();panel.allowedContentTypes=InputArchive.extensions.compactMap{UTType(filenameExtension:$0)}
        panel.canChooseDirectories=true;panel.treatsFilePackagesAsDirectories=false
        if panel.runModal() == .OK,let url=panel.url {selectIPA(url)}
    }
    func clearIPA() {
        inputTask?.cancel();inputTask=nil
        if let cache=inputCache {try? FileManager.default.removeItem(at:cache)}
        inputCache=nil;selectedSource=nil;loadedURL=""
        ipaReadID=UUID();ipaPath="";appVersionInput="";appBuildInput="";sourceVersion="";sourceBuild="";currentDisplayName="";readingIPA=false;isExtensionInput=false;outputFileName=""
    }
    func acceptInput(_ source:URL,info:IPAMetadata,displayPath:String) {
        selectedSource=source;ipaPath=displayPath
        sourceVersion=info.version;sourceBuild=info.build;appVersionInput=info.version;appBuildInput=info.build
        currentDisplayName=info.displayName;isExtensionInput=info.isExtension;readingIPA=false
        if gameName.isEmpty {gameName=info.displayName.isEmpty ? source.deletingPathExtension().lastPathComponent : info.displayName}
        let base=gameName.isEmpty ? "Signed" : gameName.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:"\\",with:"-")
        outputFileName=base+"-signed."+(info.isExtension ? "appex" : "ipa")
    }
    func selectIPA(_ url:URL) {
        guard !busy else{return}
        guard clearReviewForNewSession() else{return}
        formID=UUID().uuidString
        if url.pathExtension.lowercased()=="mobileprovision" {selectProfilePath(url.path);return}
        section="sign"
        clearIPA();inputURL="";ipaPath=url.path;readingIPA=true
        let requestID=ipaReadID
        inputTask=Task {
            do {
                let info=try await Task.detached {try InputArchive.metadata(url)}.value
                guard ipaReadID==requestID,!Task.isCancelled else{return}
                acceptInput(url,info:info,displayPath:url.path)
            }catch {guard ipaReadID==requestID else{return};readingIPA=false;self.error=error.localizedDescription}
        }
    }
    func loadURL(startSigning:Bool=false) {
        guard !busy else{return}
        let location=inputURL.trimmingCharacters(in:.whitespacesAndNewlines)
        guard clearReviewForNewSession() else{return}
        clearIPA();inputURL=location;ipaPath="Đang tải đầu vào…";readingIPA=true
        let requestID=ipaReadID,cache=store.directory.appendingPathComponent("Downloads/"+UUID().uuidString)
        inputCache=cache
        inputTask=Task {
            do {
                let source=try await InputArchive.download(location,into:cache)
                let info=try await Task.detached {try InputArchive.metadata(source)}.value
                guard ipaReadID==requestID,!Task.isCancelled else{try? FileManager.default.removeItem(at:cache);return}
                guard inputURL.trimmingCharacters(in:.whitespacesAndNewlines)==location else{readingIPA=false;return}
                loadedURL=location;acceptInput(source,info:info,displayPath:"Đã tải: "+source.lastPathComponent)
                if startSigning {runJob()}
            }catch {guard ipaReadID==requestID else{return};readingIPA=false;ipaPath="";self.error=error.localizedDescription}
        }
    }
    func selectProfilePath(_ path:String) {catalog.settings.profilePath=path;refreshProfilePreview(showError:!path.isEmpty)}
    func refreshProfiles() {
        guard !refreshingProfiles else{return}
        refreshingProfiles=true
        Task {
            defer{refreshingProfiles=false}
            installedProfiles=await Task.detached {ProvisioningProfile.getProfiles().filter{$0.expires>Date()}}.value
        }
    }
    func chooseEntitlements() {
        let panel=NSOpenPanel();panel.allowedContentTypes=[UTType(filenameExtension:"entitlements") ?? .propertyList,.propertyList]
        if panel.runModal() == .OK,let url=panel.url {signingOptions.entitlementsPath=url.path}
    }
    func chooseDestination() {
        let panel=NSSavePanel();panel.allowedContentTypes=[UTType(filenameExtension:isExtensionInput ? "appex" : "ipa")!]
        panel.canCreateDirectories=true;panel.directoryURL=URL(fileURLWithPath:catalog.settings.outputDirectory)
        panel.nameFieldStringValue=outputFileName.isEmpty ? "Signed.ipa" : outputFileName
        if panel.runModal() == .OK,let url=panel.url {catalog.settings.outputDirectory=url.deletingLastPathComponent().path;outputFileName=url.lastPathComponent}
    }
    func openFullLog() {
        guard let url=SessionLog.url,FileManager.default.fileExists(atPath:url.path) else{error="Chưa có nhật ký trong phiên này.";return}
        NSWorkspace.shared.open(url)
    }
    func exportLog() {
        guard let url=SessionLog.url,FileManager.default.fileExists(atPath:url.path) else{error="Chưa có nhật ký để xuất.";return}
        let panel=NSSavePanel();panel.allowedContentTypes=[.plainText];panel.nameFieldStringValue="GameAccess-Signing.log"
        if panel.runModal() == .OK,let target=panel.url {do{try Data(contentsOf:url).write(to:target,options:.atomic)}catch{self.error=error.localizedDescription}}
    }
    func repairCertificates() {
        guard !busy else{return}
        if let folder=signer.makeTempFolder() {
            append("Mở công cụ cập nhật Apple WWDR của iOS App Signer…")
            iASShared.fixSigning(folder);try? FileManager.default.removeItem(atPath:folder);refreshIdentities();refreshProfiles()
            append("Đã đóng công cụ WWDR. Kiểm tra lại chứng chỉ và nhật ký trước khi ký.")
        }
    }
    func chooseProfile() {
        let panel=NSOpenPanel();panel.allowedContentTypes=[UTType(filenameExtension:"mobileprovision")!]
        if panel.runModal() == .OK,let url=panel.url {selectProfilePath(url.path)}
    }
    func refreshProfilePreview(showError: Bool = false) {
        let path=catalog.settings.profilePath;profileBundleID=""
        profileReadID=UUID();let readID=profileReadID
        readingProfile = !path.isEmpty
        guard !path.isEmpty else {return}
        Task {
            defer{if profileReadID==readID {readingProfile=false}}
            do {
                let value=try await Task.detached {try ProfileGuard.pattern(applicationIdentifier:ProfileGuard.identifier(in:ProfileGuard.read(path:path)))}.value
                guard profileReadID==readID,catalog.settings.profilePath==path else {return}
                profileBundleID=value
            } catch {if showError && profileReadID==readID && catalog.settings.profilePath==path {self.error=error.localizedDescription}}
        }
    }
    func chooseOutput() {
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false
        if panel.runModal() == .OK {catalog.settings.outputDirectory=panel.url?.path ?? ""}
    }
    func addFiles(resource: Bool) {
        let panel=NSOpenPanel();panel.allowsMultipleSelection=true;panel.canChooseDirectories=true
        if !resource {panel.allowedContentTypes=[UTType(filenameExtension:"dylib")!,UTType(filenameExtension:"framework")!]}
        if panel.runModal() == .OK { for url in panel.urls where !files.contains(where:{$0.path==url.path}) {files.append(InjectedFile(path:url.path,resource:resource))} }
    }
    func refreshIdentities() {
        guard !refreshingIdentities else{return}
        refreshingIdentities=true
        Task {
            defer{refreshingIdentities=false}
            do {
                let output=try await Task.detached {try Command.require("/usr/bin/security",["find-identity","-v","-p","codesigning"]).text}.value
                let regex=try NSRegularExpression(pattern:"[0-9A-Fa-f]{40} \\\"[^\\\"]+\\\"")
                identities=regex.matches(in:output,range:NSRange(output.startIndex...,in:output)).compactMap{Range($0.range,in:output).map{String(output[$0])}}
                if !identities.contains(catalog.settings.identity) {catalog.settings.identity=identities.first ?? ""}
            } catch {self.error=error.localizedDescription}
        }
    }
    func newJob() {guard !busy,clearReviewForNewSession() else{return};formID=UUID().uuidString;clearIPA();inputURL="";signingOptions=catalog.settings.defaultSigningOptions ?? SigningOptions();editingID=nil;batchCount=1;gameName="";files=[];injectMode=false;manageGame=true;section="sign"}
    func updateJob(_ game: StudioGame) {
        guard !busy else{return}
        guard !game.deleted,!game.isExpired else {error="Game đã xóa hoặc hết hạn.";return}
        guard clearReviewForNewSession() else{return}
        formID=UUID().uuidString
        clearIPA();inputURL=""
        selectedID=game.id;editingID=game.id;gameName=game.name;files=game.files
        injectMode=game.managed || !files.isEmpty;manageGame=game.managed
        if !game.identity.isEmpty {catalog.settings.identity=game.identity}
        // Older unfinished drafts did not save a preset. Keep the last selected
        // profile for recovery; completed jobs and new drafts restore even an empty profile.
        let legacyDraft = !game.hasSuccessfulBuild && game.identity.isEmpty && game.signingOptions==nil
        if !legacyDraft {catalog.settings.profilePath=game.profilePath}
        signingOptions=game.signingOptions ?? catalog.settings.defaultSigningOptions ?? SigningOptions()
        refreshProfilePreview()
        section="sign"
    }
    func runJob(remote:Bool=false,replaceExisting:Bool=false) {
        guard !busy else{return}
        guard !telegram.pending else{error="Tạm dừng hoặc chờ tải Telegram hoàn tất trước khi ký IPA.";return}
        if !inputURL.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,inputURL.trimmingCharacters(in:.whitespacesAndNewlines) != loadedURL {loadURL(startSigning:true);return}
        guard !readingIPA else {error="Đang đọc thông tin IPA. Vui lòng đợi một chút.";return}
        let requestedName: String
        do {
            requestedName=try StudioGame.historyName(gameName)
            if let id=editingID {try renameGame(id:id,to:requestedName)}
            gameName=requestedName
        } catch {self.error=error.localizedDescription;return}
        let requestedBuilds:[String]
        do {requestedBuilds=try SigningPlan.builds(count:batchCount,first:appBuildInput.trimmingCharacters(in:.whitespacesAndNewlines))}
        catch {self.error=error.localizedDescription;return}
        guard clearReviewForNewSession() else{return}
        let requestedVersion=appVersionInput.trimmingCharacters(in:.whitespacesAndNewlines)
        let requestedOptions=signingOptions
        busy=true;logs=[]
        catalog.signingBatch=requestedBuilds.count==5 ? SigningBatch(builds:requestedBuilds):nil
        Task {
            var staging: URL?
            let activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"GameAccess đang tiêm và ký IPA")
            defer { ProcessInfo.processInfo.endActivity(activity);busy=false; if let staging=staging {try? FileManager.default.removeItem(at:staging)} }
            do {
                guard let source=selectedSource else{throw StudioError("Chọn đầu vào hoặc nhập URL trước.")}
                guard !catalog.settings.identity.isEmpty else{throw StudioError("Chọn chứng chỉ ký trong Keychain. Có thể bấm tải lại danh sách.")}
                guard !gameName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw StudioError("Nhập tên game để lưu history.")}
                if injectMode && files.isEmpty && !manageGame {throw StudioError("Thêm ít nhất một file cần tiêm hoặc bật quản lý GameAccess.")}
                if !requestedOptions.entitlementsPath.isEmpty {
                    guard let _=try PropertyListSerialization.propertyList(from:Data(contentsOf:URL(fileURLWithPath:requestedOptions.entitlementsPath)),format:nil) as? [String:Any] else{throw StudioError("File entitlements phải là plist dạng dictionary.")}
                }
                if let existing=catalog.games.first(where:{$0.id==editingID}),existing.managed && (!injectMode || !manageGame) {
                    throw StudioError("Game đang quản lý cần giữ chế độ Tiêm file + ký và Nhúng GameAccess khi Update.")
                }
                if injectMode && manageGame {
                    _ = try client(for:catalog.games.first(where:{$0.id==editingID}))
                }
                let work=store.directory.appendingPathComponent("Work/"+UUID().uuidString)
                staging=work;try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                append("Đang chuẩn bị bản sao đầu vào…")
                let package=try await Task.detached{try InputArchive.prepare(source,into:work.appendingPathComponent("Input"))}.value
                append("Kiểm tra cấu trúc framework và SwiftSupport…")
                try await Task.detached {try DistributionAudit.repairAndValidate(package)}.value
                let standalone=package.app.pathExtension.lowercased()=="appex"
                if standalone && (injectMode || catalog.games.first(where:{$0.id==editingID})?.managed==true) {throw StudioError("Extension độc lập chỉ dùng chế độ Chỉ ký. Game đang quản lý cần app chính khi Update.")}
                guard !standalone || requestedBuilds.count==1 else{throw StudioError("Ký 5 bản chỉ hỗ trợ IPA của app chính.")}
                let fixedVersion=requestedBuilds.count==5 && requestedVersion.isEmpty ? package.version:requestedVersion
                let suffix=standalone ? "appex" : "ipa"
                let rawName=outputFileName.trimmingCharacters(in:.whitespacesAndNewlines)
                let filename=rawName.isEmpty ? "Signed-"+UUID().uuidString.prefix(8)+"."+suffix : (URL(fileURLWithPath:rawName).pathExtension.isEmpty ? rawName+"."+suffix : rawName)
                guard !filename.contains("/"),!filename.contains("\\"),URL(fileURLWithPath:filename).pathExtension.lowercased()==suffix else{throw StudioError("Tên đầu ra phải là file .\(suffix), không kèm đường dẫn thư mục.")}
                let directory=URL(fileURLWithPath:catalog.settings.outputDirectory)
                let outputs=SigningPlan.filenames(filename,builds:requestedBuilds).map{directory.appendingPathComponent($0)}
                for output in outputs {
                    guard output.standardizedFileURL.resolvingSymlinksInPath() != source.standardizedFileURL.resolvingSymlinksInPath() else{throw StudioError("Chọn tên hoặc thư mục đầu ra khác để giữ nguyên nguồn.")}
                    if FileManager.default.fileExists(atPath:output.path) {
                        if remote && !replaceExisting {throw StudioError("File đầu ra đã tồn tại: \(output.lastPathComponent). Bật Cho phép thay file đầu ra hoặc đổi tên file.")}
                        if !remote {
                            let alert=NSAlert();alert.messageText="Thay thế \(output.lastPathComponent)?";alert.informativeText="Chỉ thay sau khi ký và kiểm tra thành công.";alert.addButton(withTitle:"Thay thế");alert.addButton(withTitle:"Hủy")
                            guard alert.runModal() == .alertFirstButtonReturn else{throw StudioError("Đã hủy trước khi ký.")}
                        }
                    }
                }
                let embeddedProfile = package.app.appendingPathComponent("embedded.mobileprovision").path
                let profile = catalog.settings.profilePath.isEmpty && FileManager.default.fileExists(atPath:embeddedProfile) ? embeddedProfile : catalog.settings.profilePath
                let selectedIdentity = String(catalog.settings.identity.prefix(40))
                let bundle=try await Task.detached {try ProfileGuard.resolve(path:profile,inputBundle:package.bundle,identity:selectedIdentity)}.value
                guard bundle.range(of:"^[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+$",options:.regularExpression) != nil else{throw StudioError("Bundle ID trong profile hoặc IPA không hợp lệ.")}
                if bundle != package.bundle {append("Dùng Bundle ID theo profile: \(bundle)")}
                var game: StudioGame
                let isNew=editingID==nil
                if let id=editingID {
                    guard let existing=catalog.games.first(where:{$0.id==id}),!existing.deleted && !existing.isExpired else{throw StudioError("Không tìm thấy game gốc để Update.")}
                    game=existing
                } else {
                    game=StudioGame.make(name:requestedName,bundleID:bundle)
                    game.profilePath=catalog.settings.profilePath;game.identity=catalog.settings.identity
                    game.files=files;game.signingOptions=requestedOptions
                    let newID=game.id
                    let lookup=signingGameKey
                    _ = try await Task.detached{try lookup(newID,true)}.value
                    catalog.games.append(game);editingID=game.id;selectedID=game.id
                    try persist()
                }
                guard !game.managed || !game.apiOrigin.isEmpty else {throw StudioError("Thiếu địa chỉ API gốc của game.")}
                var input=source.pathExtension.lowercased()=="ipa" ? source : package.app
                if injectMode {
                    var injecting=files
                    if manageGame {
                        let api=try client(for:game)
                        let gameID=game.id
                        let lookup=signingGameKey
                        let key=try await Task.detached{try lookup(gameID,isNew)}.value
                        append("Lấy cấu hình bằng key gốc của game…")
                        let config=try await api.register(game,key:key,bundle:bundle)
                        guard config["GameID"] as? String == game.id,config["GameToken"] as? String == key else{throw StudioError("API trả Game ID hoặc key khác; đã dừng để bảo vệ key gốc.")}
                        try package.writeConfiguration(config)
                        guard let runtime=Bundle.main.url(forResource:"GameAccess",withExtension:"framework",subdirectory:"Runtime") else{throw StudioError("Bản app thiếu GameAccess.framework.")}
                        injecting.append(InjectedFile(path:runtime.path))
                        game.managed=true;game.apiOrigin=api.base.absoluteString
                        replace(game);try persist()
                    }
                    append("Đang tiêm \(injecting.count) file vào bản sao IPA…")
                    try await Task.detached {try package.inject(injecting)}.value
                }
                try await Task.detached {try DistributionAudit.validate(package)}.value
                if !standalone {
                    input=work.appendingPathComponent("prepared.ipa")
                    let prepared=input
                    try await Task.detached {try package.export(prepared)}.value
                }
                if requestedBuilds.count>1 {
                    let preparedArchive=try ZIPGuard.inspect(input)
                    let (budget,overflow)=preparedArchive.expandedBytes.multipliedReportingOverflow(by:8)
                    guard !overflow else{throw StudioError("Lô ký vượt giới hạn dung lượng.")}
                    // Budget for all exports, a signing tree and independent inspection.
                    try DiskSpace.require(bytes:budget,at:directory)
                    try DiskSpace.require(bytes:budget,at:work)
                }
                var artifacts:[SignedArtifact]=[]
                catalog.signingBatch?.gameID=game.id
                for (index,build) in requestedBuilds.enumerated() {
                    let output=outputs[index]
                    catalog.signingBatch?.current=index+1
                    catalog.signingBatch?.message="Đang ký \(index+1)/5 · Build \(build)"
                    try persist()
                    let result=work.appendingPathComponent("signed."+suffix)
                    let identity=String(catalog.settings.identity.prefix(40))
                    signer.configure(input:input,output:result,identity:identity,profile:catalog.settings.profilePath,bundle:bundle==package.bundle ? "" : bundle,version:fixedVersion,build:build,options:requestedOptions)
                    append("Ký bản \(index+1)/\(requestedBuilds.count) · Build \(build) bằng mã gốc iOS App Signer…")
                    let bridge=signer
                    try await bridge.runOriginalInBackground()
                    append("Kiểm tra độc lập IPA đã ký…")
                    let verified=try await Task.detached {()->IPAPackage in
                        let p=try standalone ? IPAPackage.inspect(bundle:result,root:work) : IPAPackage.extract(result,into:work.appendingPathComponent("Verified"))
                        let flags=requestedOptions.ignorePlugIns ? ["--verify","--strict",p.app.path] : ["--verify","--deep","--strict",p.app.path]
                        _ = try Command.require("/usr/bin/codesign",flags)
                        try DistributionAudit.validate(p)
                        return p
                    }.value
                    guard verified.bundle==bundle else{throw StudioError("Bundle ID đầu ra không đúng lựa chọn.")}
                    guard fixedVersion.isEmpty || verified.version==fixedVersion else {throw StudioError("Version trong IPA đầu ra không đúng giá trị đã chọn.")}
                    guard build.isEmpty || verified.build==build else {throw StudioError("Build trong IPA đầu ra không đúng giá trị đã chọn.")}
                    if !requestedOptions.displayName.isEmpty,verified.info["CFBundleDisplayName"] as? String != requestedOptions.displayName {throw StudioError("Tên hiển thị trong đầu ra chưa đúng lựa chọn.")}
                    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                    let staged=directory.appendingPathComponent(".GameAccess-export-"+UUID().uuidString+"."+suffix)
                    defer{try? FileManager.default.removeItem(at:staged)}
                    try FileManager.default.copyItem(at:result,to:staged)
                    if FileManager.default.fileExists(atPath:output.path) {
                        let backup=directory.appendingPathComponent(".GameAccess-previous-"+UUID().uuidString)
                        try FileManager.default.moveItem(at:output,to:backup)
                        do{try FileManager.default.moveItem(at:staged,to:output);try? FileManager.default.removeItem(at:backup)}catch{try? FileManager.default.moveItem(at:backup,to:output);throw error}
                    }else{try FileManager.default.moveItem(at:staged,to:output)}
                    game.bundleID=bundle;game.recordSuccessfulBuild(version:verified.version,build:verified.build,output:output.path)
                    game.signingOptions=requestedOptions;catalog.settings.defaultSigningOptions=requestedOptions
                    game.files=files;game.profilePath=catalog.settings.profilePath;game.identity=catalog.settings.identity
                    if requestedBuilds.count>1,let builtAt=game.builtAt {
                        artifacts.append(SignedArtifact(id:game.pendingBuild?.id ?? game.releaseID ?? "",version:verified.version,build:verified.build,bundleID:bundle,outputPath:output.path,builtAt:builtAt))
                        game.signedArtifacts=artifacts
                        catalog.signingBatch?.completed=index+1
                        catalog.signingBatch?.message="Đã lưu \(index+1)/5 IPA · Build \(verified.build)"
                    }
                    replace(game);try persist();selectedID=game.id
                    append("Đã lưu \(output.lastPathComponent)")
                    if !standalone {try FileManager.default.removeItem(at:work.appendingPathComponent("Verified"));try FileManager.default.removeItem(at:result)}
                    if game.managed {
                        do {try await confirmPendingBuild(game)}catch {
                            throw StudioError("IPA đã lưu. Lô ký dừng để giữ bản chờ đồng bộ hạn 90 ngày: \(error.localizedDescription). Bấm Đồng bộ trước khi ký tiếp.")
                        }
                        game=catalog.games.first(where:{$0.id==game.id}) ?? game
                    }
                }
                if requestedBuilds.count>1 {
                    catalog.signingBatch?.state="completed"
                    catalog.signingBatch?.message="Hoàn tất 5/5 IPA. Chuẩn bị duyệt và Verify cả lô trước khi xác nhận upload."
                    try persist()
                }
                // Metadata/output/history are committed. Release this job's
                // intermediate archives and expanded trees before expanding a
                // second copy for review; keep the exported IPA and input.
                do {
                    try await Task.detached{try FileManager.default.removeItem(at:work)}.value
                    staging=nil
                    append("Đã dọn thư mục tạm của lượt ký trước khi kiểm tra IPA.")
                }catch {append("Chưa dọn hết thư mục tạm của lượt ký: \(error.localizedDescription)")}
                if !standalone {
                    append("IPA đã ký. Đang đọc lại Version, Build và Bundle ID để duyệt trước upload…")
                    do {if requestedBuilds.count==5 {try await prepareDeliveryBatch(game)}else{try await prepareReview(game)}}catch{self.error="IPA đã ký và lưu, nhưng chưa chuẩn bị được bước upload: \(error.localizedDescription)"}
                } else {append("Hoàn tất ký extension. Transporter chỉ nhận IPA của app chính.")}
                section="games"
            } catch {
                self.error=error.localizedDescription
                if catalog.signingBatch?.state=="running" {
                    catalog.signingBatch?.state="failed";catalog.signingBatch?.message=error.localizedDescription;try? persist()
                }
                append("Đã dừng: \(error.localizedDescription)")
            }
        }
    }
    // Retire the old confirmation atomically before changing signing sessions.
    // Keep its frozen file: Transporter may still reference it. Never change games/keys.
    @discardableResult private func clearReviewForNewSession()->Bool {
        guard catalog.ipaReview != nil || catalog.deliveryBatchGameID != nil else{return true}
        do {
            guard !loadFailed else{throw StudioError("Dữ liệu chưa đọc được; không mở phiên ký mới.")}
            var next=catalog;next.ipaReview=nil;next.deliveryBatchGameID=nil
            try store.save(next);catalog=next;return true
        }catch{self.error=error.localizedDescription;return false}
    }
    private func saveReview(_ ticket:IPAReview) throws {
        guard !loadFailed else{throw StudioError("Dữ liệu chưa đọc được; không ghi đè catalog.")}
        var next=catalog;next.ipaReview=ticket;next.deliveryBatchGameID=ticket.gameID
        if let i=next.games.firstIndex(where:{$0.id==ticket.gameID}),let j=next.games[i].deliveryBatch?.reviews.firstIndex(where:{$0.id==ticket.id}) {
            next.games[i].deliveryBatch?.reviews[j]=ticket
        }
        try store.save(next);catalog=next
    }
    private func prepareReview(_ game:StudioGame,artifact:SignedArtifact?=nil) async throws {
        if let batch=game.deliveryBatch,batch.matches(game),let retained=batch.reviews.first(where:{$0.buildID==(artifact?.id ?? game.pendingBuild?.id ?? game.releaseID ?? "")}) {
            try saveReview(retained);append("Đã mở kết quả đã lưu của Build \(retained.build); không tạo lượt gửi mới.");return
        }
        if let retained=catalog.ipaReview,retained.matches(game),retained.buildID==(artifact?.id ?? game.pendingBuild?.id ?? game.releaseID ?? "") {
            if !retained.hasDeliveryAttempt {
                let root=store.directory
                _ = try await Task.detached{try IPAReviewService.validate(retained,game:game,root:root)}.value
            }
            try saveReview(retained);append("Đã mở bản IPA duyệt đã lưu, kể cả khi file đầu ra trong Downloads/GameAccess đã dọn.");return
        }
        let root=store.directory
        let ticket=try await Task.detached{try IPAReviewService.prepare(game,root:root,artifact:artifact)}.value
        guard let current=catalog.games.first(where:{$0.id==game.id}),ticket.matches(current) else{throw StudioError("Bản build đã thay đổi trong lúc kiểm tra. Hãy kiểm tra lại IPA.")}
        try saveReview(ticket)
        append("Đã kiểm tra IPA: \(ticket.version) (\(ticket.build)) · \(ticket.bundleID). Chờ bạn xác nhận Verify bằng Transporter.")
    }
    func reviewIPA(_ game:StudioGame,artifactID:String?=nil) {
        guard !busy,!readingIPA else{return}
        if game.signedArtifacts?.count==5 {
            busy=true;error=nil
            Task {
                defer{busy=false}
                do {
                    try await prepareDeliveryBatch(game)
                    if let artifactID=artifactID,let ticket=catalog.games.first(where:{$0.id==game.id})?.deliveryBatch?.reviews.first(where:{$0.buildID==artifactID}) {try saveReview(ticket)}
                }catch{self.error=error.localizedDescription;append("Chưa duyệt được lô: \(error.localizedDescription)")}
            }
            return
        }
        let artifact=game.signedArtifacts?.first(where:{$0.id==artifactID})
        if artifactID != nil && artifact==nil {error="Không tìm thấy Build trong lô ký của game.";return}
        busy=true;error=nil
        Task {
            defer{busy=false}
            append("Đang kiểm tra IPA đã ký và chuẩn bị bản gửi Transporter…")
            do {try await prepareReview(game,artifact:artifact)}catch{self.error=error.localizedDescription;append("Chưa chuẩn bị được bước upload: \(error.localizedDescription)")}
        }
    }
    private func deliveryGame(_ gameID:String,batchID:String?=nil)throws->StudioGame {
        guard let game=catalog.games.first(where:{$0.id==gameID}),!game.deleted,!game.isExpired,
              let batch=game.deliveryBatch,batch.matches(game),batchID==nil || batch.id==batchID else{throw StudioError("Lô IPA đã thay đổi. Mở lại lô trong history.")}
        return game
    }
    private func saveDeliveryOperation(gameID:String,operation:String?)throws {
        var next=catalog
        guard let index=next.games.firstIndex(where:{$0.id==gameID}),next.games[index].deliveryBatch != nil else{throw StudioError("Không còn lô IPA.")}
        next.games[index].deliveryBatch?.operation=operation
        next.deliveryBatchGameID=gameID
        try store.save(next);catalog=next
    }
    private func prepareDeliveryBatch(_ original:StudioGame) async throws {
        guard let game=catalog.games.first(where:{$0.id==original.id}),!game.deleted,!game.isExpired,
              let artifacts=game.signedArtifacts,artifacts.count==5,Set(artifacts.map(\.id)).count==5 else{throw StudioError("Cần đủ 5 IPA đã ký thành công để duyệt lô.")}
        if let batch=game.deliveryBatch,batch.matches(game) {
            var next=catalog;next.deliveryBatchGameID=game.id
            if let last=batch.reviews.last {next.ipaReview=last}
            try store.save(next);catalog=next;append("Đã mở lô 5 IPA đã lưu; giữ nguyên kết quả Verify/Upload.");return
        }
        let retained=catalog.ipaReview.flatMap{ticket in ticket.gameID==game.id && ticket.matches(game) ? ticket:nil}
        let root=store.directory
        let needed=artifacts.filter{$0.id != retained?.buildID}
        try await Task.detached {
            var total:UInt64=0,expanded:UInt64=0
            for artifact in needed {
                let source=URL(fileURLWithPath:artifact.outputPath)
                let size=(try FileManager.default.attributesOfItem(atPath:source.path)[.size] as? NSNumber)?.uint64Value ?? 0
                let (sum,overflow)=total.addingReportingOverflow(size)
                guard !overflow else{throw StudioError("Lô IPA vượt giới hạn dung lượng.")};total=sum
                expanded=max(expanded,try ZIPGuard.inspect(source).expandedBytes)
            }
            let (required,overflow)=total.addingReportingOverflow(expanded)
            guard !overflow else{throw StudioError("Lô IPA vượt giới hạn dung lượng.")}
            try DiskSpace.require(bytes:required,at:root)
        }.value
        var reviews:[IPAReview]=[],created:[String]=[],committed=false
        defer{if !committed {for id in created {if let folder=try? IPAReviewService.directory(root,id:id) {try? FileManager.default.removeItem(at:folder)}}}}
        for (index,artifact) in artifacts.enumerated() {
            if let old=retained,old.buildID==artifact.id {reviews.append(old);continue}
            append("Duyệt lô \(index+1)/5 · Build \(artifact.build)…")
            let ticket=try await Task.detached{try IPAReviewService.prepare(game,root:root,artifact:artifact)}.value
            created.append(ticket.id);reviews.append(ticket)
        }
        let batch=IPADeliveryBatch(gameID:game.id,artifactIDs:artifacts.map(\.id),reviews:reviews)
        guard let current=catalog.games.first(where:{$0.id==game.id}),batch.matches(current) else{throw StudioError("Game thay đổi trong lúc duyệt lô. Chưa Verify hoặc upload.")}
        var next=catalog
        guard let index=next.games.firstIndex(where:{$0.id==game.id}) else{throw StudioError("Không còn game.")}
        next.games[index].deliveryBatch=batch;next.deliveryBatchGameID=game.id;next.ipaReview=reviews.last
        try store.save(next);catalog=next;committed=true
        append("Đã duyệt đủ 5 IPA · \(batch.uploadedCount) bản đã được CLI báo gửi. Verify 1 IPA đại diện trước khi xác nhận upload lô.")
    }
    func reviewDeliveryBatch(_ game:StudioGame) {
        guard !operationActive,!readingIPA else{return}
        busy=true;error=nil
        Task {
            defer{busy=false}
            do{try await prepareDeliveryBatch(game)}catch{self.error=error.localizedDescription;append("Chưa duyệt được lô: \(error.localizedDescription)")}
        }
    }
    func selectDeliveryReview(gameID:String,batchID:String,reviewID:String)throws {
        guard !operationActive,!readingIPA else{throw StudioError("Chờ lô đang chạy hoàn tất.")}
        let game=try deliveryGame(gameID,batchID:batchID)
        guard let ticket=game.deliveryBatch?.reviews.first(where:{$0.id==reviewID}) else{throw StudioError("Không tìm thấy Build trong lô.")}
        try saveReview(ticket)
    }
    func verifyDeliveryBatch(gameID:String,batchID:String,confirmed:Bool)throws {
        guard confirmed else{throw StudioError("Xác nhận Verify các IPA trong lô trước.")}
        guard !operationActive,!readingIPA,!loadingAppleConnection,let credentials=appleCredentials else{throw StudioError("Chờ tác vụ hoặc kết nối Apple sẵn sàng.")}
        let game=try deliveryGame(gameID,batchID:batchID)
        guard let batch=game.deliveryBatch else{throw StudioError("Không có lô IPA.")}
        let pending=batch.needsVerification(credentialID:credentials.id)
        guard pending.count==1,let representative=pending.first,
              (representative.verification?.allowsUpload==true && representative.verification?.credentialID==credentials.id && representative.verification?.artifactSHA256==representative.sha256) ||
              (!representative.hasDeliveryAttempt && ["ready","verify_failed","verify_attention","verified","in_transporter"].contains(representative.deliveryState)) else{throw StudioError("Không có IPA đại diện phù hợp để Verify hoặc dùng lại kết quả.")}
        try transporterPreflight();try saveDeliveryOperation(gameID:gameID,operation:"verifying")
        batchWorking=true;error=nil
        Task {
            let activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"GameAccess Verify lô IPA")
            defer{ProcessInfo.processInfo.endActivity(activity);try? saveDeliveryOperation(gameID:gameID,operation:nil);batchWorking=false}
            do {
                let root=store.directory
                append("Đang đối chiếu nội dung 5 IPA trên Mac; chỉ cho phép khác Build và dữ liệu chữ ký…")
                let fingerprint=try await Task.detached {
                    var expected:String?
                    for ticket in batch.reviews {
                        let value=try IPAReviewService.clonePayload(ticket,game:game,root:root)
                        if let expected=expected,value != expected {throw StudioError("Build \(ticket.build) có nội dung khác các bản còn lại. Không thể dùng chung Verify; hãy ký lại lô từ cùng IPA.")}
                        expected=value
                    }
                    return expected!
                }.value
                let item=pending[0]
                if item.verification?.allowsUpload != true || item.verification?.credentialID != credentials.id || item.verification?.artifactSHA256 != item.sha256 {
                    guard !item.hasDeliveryAttempt else{throw StudioError("Bản đại diện đã có lượt gửi; không Verify lại.")}
                    append("Verify 1 IPA đại diện · Build \(item.build)…")
                    try saveReview(item);try verifyReviewedIPA(id:item.id,confirmed:true)
                    while busy {try await Task.sleep(nanoseconds:50_000_000)}
                }
                let updated=try deliveryGame(gameID,batchID:batchID)
                guard let current=updated.deliveryBatch,appleCredentials?.id==credentials.id,
                      let representative=current.reviews.first(where:{$0.id==item.id}),
                      let receipt=representative.verification,receipt.allowsUpload,receipt.credentialID==credentials.id,
                      receipt.artifactSHA256==representative.sha256 else{throw StudioError("IPA đại diện Verify chưa đạt. Đã dừng; xem lỗi/cảnh báo của Build \(item.build).")}
                var next=catalog
                guard let index=next.games.firstIndex(where:{$0.id==gameID}) else{throw StudioError("Không còn game.")}
                next.games[index].deliveryBatch?.approval=IPABatchApproval(batchID:batchID,representativeReviewID:representative.id,verificationID:receipt.id,credentialID:credentials.id,payloadSHA256:fingerprint,members:current.reviews.map{IPABatchApproval.Member(reviewID:$0.id,sha256:$0.sha256)})
                try store.save(next);catalog=next
                append("Build \(item.build) Verify thành công; 5 IPA đã đối chiếu nhân bản trên Mac. Đọc cảnh báo rồi xác nhận upload riêng. Apple vẫn kiểm tra từng Build khi nhận.")
            }catch{self.error=error.localizedDescription;append("Đã dừng Verify lô: \(error.localizedDescription)")}
        }
    }
    func deliverDeliveryBatch(gameID:String,batchID:String,manifest:[[String:Any]],confirmed:Bool,warningsAccepted:Bool)throws {
        guard confirmed else{throw StudioError("Chỉ upload lô sau khi bạn xác nhận danh sách IPA.")}
        guard !operationActive,!readingIPA,!loadingAppleConnection,let credentials=appleCredentials else{throw StudioError("Chờ tác vụ hoặc kết nối Apple sẵn sàng.")}
        let game=try deliveryGame(gameID,batchID:batchID)
        guard let batch=game.deliveryBatch else{throw StudioError("Không có lô IPA.")}
        let pending=batch.deliverable(credentialID:credentials.id)
        guard !pending.isEmpty,manifest.count==pending.count else{throw StudioError("Cần Verify IPA đại diện và xác nhận toàn bộ danh sách hiện tại.")}
        for (item,entry) in zip(pending,manifest) {
            guard entry["reviewID"] as? String==item.id,entry["verificationID"] as? String==batch.authorizationID(item,credentialID:credentials.id),
                  entry["sha256"] as? String==item.sha256 else{throw StudioError("Danh sách, hash hoặc kết quả Verify của lô đã thay đổi. Xác nhận lại.")}
        }
        guard warningsAccepted || pending.allSatisfy({batch.warnings($0,credentialID:credentials.id).isEmpty}) else{throw StudioError("Đọc và chấp nhận cảnh báo của tất cả Build trước khi gửi.")}
        try transporterPreflight();try saveDeliveryOperation(gameID:gameID,operation:"delivering")
        batchWorking=true;error=nil
        Task {
            let activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"GameAccess upload lô IPA")
            defer{ProcessInfo.processInfo.endActivity(activity);try? saveDeliveryOperation(gameID:gameID,operation:nil);batchWorking=false}
            do {
                for (index,item) in pending.enumerated() {
                    let current=try deliveryGame(gameID,batchID:batchID)
                    guard appleCredentials?.id==credentials.id,let ticket=current.deliveryBatch?.reviews.first(where:{$0.id==item.id}),
                          !ticket.hasDeliveryAttempt,current.deliveryBatch?.authorizationID(ticket,credentialID:credentials.id)==batch.authorizationID(item,credentialID:credentials.id),ticket.sha256==item.sha256 else{throw StudioError("IPA/kết nối Apple đã thay đổi hoặc đã có lượt gửi. Đã dừng để tránh gửi trùng.")}
                    append("Upload lô \(index+1)/\(pending.count) · Build \(ticket.build)…")
                    try saveReview(ticket)
                    try deliverReviewedIPA(id:ticket.id,verificationID:batch.authorizationID(item,credentialID:credentials.id) ?? "",sha256:item.sha256,confirmed:true,warningsAccepted:warningsAccepted,batchID:batchID)
                    while busy {try await Task.sleep(nanoseconds:50_000_000)}
                    let updated=try deliveryGame(gameID,batchID:batchID)
                    guard updated.deliveryBatch?.reviews.first(where:{$0.id==ticket.id})?.deliveryState=="delivery_requested" else{throw StudioError("Build \(ticket.build) upload chưa xác nhận hoàn tất. Đã dừng; không tự gửi lại Build này.")}
                }
                let updated=try deliveryGame(gameID,batchID:batchID)
                append("Lô đã có \(updated.deliveryBatch?.uploadedCount ?? 0)/5 IPA được CLI báo gửi. Apple còn xử lý build; không tự upload lại.")
            }catch{self.error=error.localizedDescription;append("Đã dừng upload lô: \(error.localizedDescription)")}
        }
    }
    func chooseTransporterCapture() {
        guard !busy,!readingIPA else{return}
        guard #available(macOS 15.2,*) else{error="Bộ chọn chia sẻ riêng cần macOS 15.2 trở lên. Dùng quyền Ghi màn hình trên bản macOS cũ hơn.";return}
        TransporterCapture.shared.report = {[weak self] in self?.append($0)}
        TransporterCapture.shared.present()
    }
    func probeTransporter() {
        guard !busy,!readingIPA else{return}
        do{try transporterPreflight()}catch{self.error=error.localizedDescription;return}
        busy=true;error=nil;append("Đang kiểm tra Transporter CLI trên Mac; không Verify hoặc gửi IPA…")
        Task {
            defer{busy=false}
            do {
                append(try await transporterProbe())
            }catch{self.error=error.localizedDescription;append("Kiểm tra CLI chưa xong: \(error.localizedDescription)")}
        }
    }
    func saveAppleConnection(username:String,password:String,provider:String,confirmed:Bool) throws {
        guard confirmed else{throw StudioError("Xác nhận lưu kết nối Apple vào Keychain trước.")}
        guard !busy,!loadingAppleConnection else{throw StudioError("Chờ tác vụ hoặc đọc Keychain hoàn tất.")}
        let credentials=try TransporterCredentials.validated(username:username,password:password,provider:provider)
        try saveAppleCredentials(credentials)
        appleCredentials=credentials
        appleConnectionStatus="Đã lưu kết nối Apple vào Keychain. Chưa xác thực với Apple; hãy Verify khi sẵn sàng."
        append("Đã lưu kết nối cho Transporter CLI. Kết quả Verify cũ không cho phép upload bằng kết nối mới.")
    }
    func verifyReviewedIPA(id:String,confirmed:Bool) throws {
        guard confirmed else{throw StudioError("Xác nhận đúng Version, Build và Bundle ID trước khi Verify.")}
        guard !busy,!readingIPA else{throw StudioError("Chờ tác vụ trên Mac hoàn tất.")}
        guard var ticket=catalog.ipaReview,ticket.id==id else{throw StudioError("Bản duyệt đã thay đổi. Mở lại kiểm tra IPA.")}
        guard ["ready","verify_failed","verify_attention","verified","in_transporter"].contains(ticket.deliveryState) else{throw StudioError("Gói đang xử lý hoặc đã có yêu cầu gửi; kiểm tra Transporter trước.")}
        guard let game=catalog.games.first(where:{$0.id==ticket.gameID}),ticket.matches(game) else{throw StudioError("Bản build không còn hiện hành.")}
        guard !loadingAppleConnection,let credentials=appleCredentials else{throw StudioError("Lưu Apple ID và app-specific password trong Cài đặt web trước khi Verify.")}
        try transporterPreflight()
        var result=TransporterVerification(artifactSHA256:ticket.sha256);result.driver=TransporterCLI.driver;result.credentialID=credentials.id
        ticket.verification=result;ticket.deliveryState="verifying";ticket.deliveryMessage="Đang Verify bằng Apple altool ở nền. Chưa upload IPA…"
        try saveReview(ticket);busy=true;error=nil
        Task {
            let activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"GameAccess xác minh IPA bằng Apple altool")
            defer{ProcessInfo.processInfo.endActivity(activity);busy=false}
            do {
                let frozen=ticket,root=store.directory
                let file=try await Task.detached{try IPAReviewService.validate(frozen,game:game,root:root)}.value
                let verified:TransporterVerification
                if let driver=transporterVerify {verified=try await driver(ticket,file,{[weak self] in self?.append($0)})}
                else {verified=try await TransporterCLI.verify(ticket,file:file,credentials:credentials)}
                guard verified.driver==TransporterCLI.driver,verified.id==result.id,verified.credentialID==credentials.id,
                      verified.artifactSHA256==ticket.sha256,verified.packagePath==file.path,verified.completedAt != nil,["passed","failed"].contains(verified.state) else{throw StudioError("Kết quả Verify không khớp IPA hoặc kết nối Apple đã duyệt.")}
                ticket.verification=verified;ticket.deliveryState=verified.allowsUpload ? "verified":"verify_failed";ticket.deliveryMessage=verified.summary
                try saveReview(ticket)
                appleConnectionStatus=verified.allowsUpload ? "Đã xác thực Apple qua lượt Verify thành công trong phiên này.":"Verify chưa đạt. Xem lỗi/cảnh báo tại tab Kiểm tra IPA."
                append(ticket.deliveryMessage)
            }catch{
                ticket.verification?.state="attention";ticket.verification?.completedAt=Date();ticket.verification?.summary=error.localizedDescription
                ticket.deliveryState="verify_attention";ticket.deliveryMessage=error.localizedDescription
                try? saveReview(ticket);self.error=error.localizedDescription;append("Đã dừng Verify: \(error.localizedDescription)")
            }
        }
    }
    func deliverReviewedIPA(id:String,verificationID:String,sha256:String,confirmed:Bool,warningsAccepted:Bool,batchID:String?=nil) throws {
        guard confirmed else{throw StudioError("Chỉ gửi sau khi bạn xác nhận rõ trên web hoặc Mac.")}
        guard !busy,!readingIPA else{throw StudioError("Chờ tác vụ trên Mac hoàn tất.")}
        guard var ticket=catalog.ipaReview,ticket.id==id else{throw StudioError("Bản duyệt IPA đã thay đổi.")}
        // Never retry a click whose outcome may already have caused an upload.
        if ["delivery_requested","delivering","delivery_attention"].contains(ticket.deliveryState){throw StudioError("Đã có yêu cầu gửi gói này. Kiểm tra kết quả trong Transporter; không tự gửi lại.")}
        guard !loadingAppleConnection,let credentials=appleCredentials else{throw StudioError("Kết nối Apple chưa sẵn sàng.")}
        guard let game=catalog.games.first(where:{$0.id==ticket.gameID}),ticket.matches(game),sha256==ticket.sha256 else{throw StudioError("Game hoặc IPA đã thay đổi, xóa hoặc hết hạn.")}
        let batchAuthorization:IPADeliveryBatch?
        let warnings:[String]
        if let batchID=batchID {
            guard let batch=game.deliveryBatch,batch.id==batchID,batch.matches(game),
                  let authorization=batch.authorizationID(ticket,credentialID:credentials.id),authorization==verificationID,
                  !ticket.hasDeliveryAttempt else{throw StudioError("Kết quả Verify đại diện hoặc danh sách IPA đã thay đổi. Kiểm tra lại lô.")}
            batchAuthorization=batch;warnings=batch.warnings(ticket,credentialID:credentials.id)
        }else {
            guard ticket.deliveryState=="verified",let verified=ticket.verification,verified.id==verificationID,
                  verified.allowsUpload,verified.artifactSHA256==ticket.sha256,verified.credentialID==credentials.id else{throw StudioError("Chỉ gửi đúng IPA đã Verify thành công; kết quả cũ hoặc lỗi đều bị chặn.")}
            batchAuthorization=nil;warnings=verified.warnings
        }
        guard warnings.isEmpty || warningsAccepted else{throw StudioError("Đọc và xác nhận các cảnh báo trước khi gửi.")}
        try transporterPreflight()
        ticket.deliveryState="delivering";ticket.deliveryReport=nil;ticket.deliveryMessage="Đã xác nhận upload. Transporter CLI đang đối chiếu và gửi đúng IPA đã Verify…"
        try saveReview(ticket);busy=true;error=nil
        Task {
            let activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"GameAccess upload IPA bằng Transporter CLI")
            defer{ProcessInfo.processInfo.endActivity(activity);busy=false}
            do {
                let frozen=ticket,root=store.directory
                let file=try await Task.detached{try IPAReviewService.validate(frozen,game:game,root:root)}.value
                if let driver=transporterDeliver {try await driver(ticket,file,{[weak self] in self?.append($0)})}
                else if let batch=batchAuthorization {ticket.deliveryReport=try await TransporterCLI.deliverBatchMember(ticket,file:file,credentials:credentials,batch:batch,root:root)}
                else {ticket.deliveryReport=try await TransporterCLI.deliver(ticket,file:file,credentials:credentials)}
                ticket.deliveryState="delivery_requested";ticket.handedOffAt=Date();ticket.deliveryMessage="Transporter CLI báo upload hoàn tất. Apple còn xử lý build; kiểm tra kết quả trong App Store Connect/TestFlight. Không tự upload lại."
                try saveReview(ticket);append(ticket.deliveryMessage)
            }catch{
                ticket.deliveryReport=(error as? TransporterDeliveryFailure)?.report ?? TransporterDeliveryReport(errors:[error.localizedDescription])
                ticket.deliveryState="delivery_attention";ticket.deliveryMessage="Upload gặp lỗi, chưa xác nhận hoàn tất: \(error.localizedDescription) Kiểm tra App Store Connect trước khi thử lại."
                try? saveReview(ticket);self.error=error.localizedDescription;append(ticket.deliveryMessage)
            }
        }
    }
    func checkUploadStatus(id:String,deliveryID:String) throws {
        guard !busy,!readingIPA,let credentials=appleCredentials else{throw StudioError("Chờ tác vụ hoàn tất và kết nối Apple sẵn sàng.")}
        guard var ticket=catalog.ipaReview,ticket.id==id,["delivery_attention","delivery_requested"].contains(ticket.deliveryState),
              let game=catalog.games.first(where:{$0.id==ticket.gameID}),ticket.matches(game) else{throw StudioError("Không còn lượt gửi hiện hành để đối chiếu.")}
        let identifier=deliveryID.isEmpty ? ticket.deliveryReport?.deliveryID ?? "":deliveryID
        guard UUID(uuidString:identifier) != nil else{throw StudioError("Chưa có mã lượt gửi Apple để tra cứu.")}
        busy=true;error=nil;append("Đang đọc trạng thái lượt gửi từ Apple; không upload lại IPA…")
        Task {
            defer{busy=false}
            do {
                let result=try await appleStatusQuery(identifier,credentials)
                var report=ticket.deliveryReport ?? TransporterDeliveryReport()
                report.deliveryID=identifier;report.appleStatus=result.state
                report.context=Array(((report.context ?? [])+result.details).suffix(60))
                ticket.deliveryReport=report
                if result.accepted {
                    ticket.deliveryState="delivery_requested"
                    ticket.deliveryReport?.errors.removeAll(where:{$0.hasPrefix("CLI chưa xác nhận upload hoàn tất (mã thoát 0)")})
                    ticket.deliveryMessage="Apple báo trạng thái \(result.state ?? ""). IPA đã được tiếp nhận; kiểm tra tiến độ xử lý trong App Store Connect. Không gửi lại."
                    if ticket.handedOffAt==nil {ticket.handedOffAt=report.recordedAt}
                }else {ticket.deliveryMessage="Trạng thái Apple: \(result.state ?? "chưa xác định"). Xem chi tiết, không tự upload lại."}
                try saveReview(ticket);append(ticket.deliveryMessage)
            }catch{self.error=error.localizedDescription;append("Chưa đối chiếu được trạng thái Apple: \(error.localizedDescription)")}
        }
    }
    func replace(_ game: StudioGame) {if let i=catalog.games.firstIndex(where:{$0.id==game.id}){catalog.games[i]=game}else{catalog.games.append(game)}}
    func saveHistoryName() {
        guard let id=editingID else{return}
        do {try renameGame(id:id,to:gameName)}catch {self.error=error.localizedDescription}
    }
    func renameGame(id: String, to proposedName: String) throws {
        guard !busy else {throw StudioError("Chờ thao tác hiện tại hoàn tất rồi đổi tên.")}
        guard !loadFailed else {throw StudioError("Dữ liệu chưa đọc được; không ghi đè danh sách cũ.")}
        let name=try StudioGame.historyName(proposedName)
        guard let index=catalog.games.firstIndex(where:{$0.id==id && !$0.deleted && !$0.isExpired}) else {
            throw StudioError("Game đã xóa hoặc hết hạn. Hãy chọn lại game trong history.")
        }
        guard catalog.games[index].name != name else {return}
        var next=catalog
        next.games[index].name=name
        if next.games[index].deliveryBatch != nil {for j in next.games[index].deliveryBatch!.reviews.indices {next.games[index].deliveryBatch?.reviews[j].gameName=name}}
        if next.ipaReview?.gameID==id {next.ipaReview?.gameName=name}
        // Save first so a write failure leaves the current history untouched.
        try store.save(next)
        catalog=next
        if editingID==id {gameName=name}
        append("Đã lưu tên mới trong history.")
    }
    func remoteAction(_ action: String, game: StudioGame) {
        guard !busy else{return};busy=true
        Task {
            defer{busy=false}
            do {
                if game.managed {_ = try await client(for:game).call("api/admin/studio/games/\(game.id)/\(action)",body:[:])}
                var next=game
                if action=="delete" {next.deleted=true;next.locked=true}
                if action=="lock" {next.locked=true}
                if action=="unlock" {next.locked=false}
                replace(next);try persist();append(action=="delete" ? "Đã khóa game và xóa khỏi history." : "Đã đồng bộ trạng thái game.")
            } catch {self.error=error.localizedDescription}
        }
    }
    func refreshRemote() {
        guard !busy else{return};busy=true
        Task {
            defer{busy=false}
            do {
                let pending=catalog.games.filter{$0.managed && !$0.deleted && $0.pendingBuild != nil}
                for game in pending {try await confirmPendingBuild(game)}
                let result=try await client().call("api/admin/studio/state")
                let rows=result["games"] as? [[String:Any]] ?? []
                let ids=Set(rows.compactMap{$0["id"] as? String})
                for i in catalog.games.indices where catalog.games[i].managed && !catalog.games[i].deleted && catalog.games[i].apiOrigin.trimmingCharacters(in:CharacterSet(charactersIn:"/"))==catalog.settings.apiURL.trimmingCharacters(in:CharacterSet(charactersIn:"/")) {
                    let id=catalog.games[i].id
                    if let row=rows.first(where:{$0["id"] as? String==id}) {
                        try catalog.games[i].applyServerRow(row)
                    } else if !ids.contains(id) {catalog.games[i].deleted=true}
                }
                try persist();append("Đã đồng bộ trạng thái GameAccess.")
            } catch {self.error=error.localizedDescription}
        }
    }
    func confirmPendingBuild(_ game:StudioGame) async throws {
        guard let pending=game.pendingBuild,game.managed else{return}
        let result=try await client(for:game).call("api/admin/studio/games/\(game.id)/build",body:pending.request)
        guard let rows=result["games"] as? [[String:Any]],let row=rows.first(where:{$0["id"] as? String==game.id}),row["active_release_id"] as? String==pending.id else{throw StudioError("Server chưa xác nhận đúng bản build vừa ký.")}
        guard var current=catalog.games.first(where:{$0.id==game.id}),current.pendingBuild?.id==pending.id else{return}
        try current.applyServerRow(row);replace(current);try persist()
    }
}
