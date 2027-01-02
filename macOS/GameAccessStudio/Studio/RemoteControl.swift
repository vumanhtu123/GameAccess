import Foundation
import AppKit

@MainActor final class RemoteControl {
    weak var state:StudioState?
    let server:RemoteHTTPServer
    static let uiRevision=20
    static var appVersion:String {Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""}
    private let csrf=UUID().uuidString+UUID().uuidString
    private var commands:[String]=[]
    private var tailscaleTask:Task<Void,Never>?
    var tailscalePollNanoseconds:UInt64=15_000_000_000
    var readTailscaleStatus:() async throws -> Data = {try await RemoteControl.currentTailscaleStatus()}
    init(state:StudioState,port:UInt16=8793) {self.state=state;server=RemoteHTTPServer(port:port)}
    func start() {
        server.statusChanged = {[weak self] message in Task {@MainActor in self?.state?.webStatus=message}}
        server.handle = {[weak self] request in
            guard let self=self else{return .json(["error":"Ứng dụng đang đóng."],status:503)}
            return await self.respond(request)
        }
        do {try server.start()}catch {state?.webStatus="Không mở được web: \(error.localizedDescription)"}
        tailscaleTask?.cancel()
        let interval=tailscalePollNanoseconds
        tailscaleTask=Task {[weak self] in
            while !Task.isCancelled {
                if let self=self {await self.refreshTailscaleOrigin()}else{return}
                do {try await Task.sleep(nanoseconds:interval)}catch{return}
            }
        }
    }
    func stop() {tailscaleTask?.cancel();tailscaleTask=nil;server.stop()}
    static func tailscaleOrigin(from data:Data)->String? {
        guard let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
              json["BackendState"] as? String=="Running",let node=json["Self"] as? [String:Any],
              let name=node["DNSName"] as? String else{return nil}
        let host=name.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:"."))
        guard host.count<=253,host.split(separator:".").count>=4,
              host.range(of:#"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+ts\.net$"#,options:.regularExpression) != nil else{return nil}
        return "https://"+host+":8443"
    }
    static func currentTailscaleStatus() async throws -> Data {
        guard let executable=tailscale else{throw StudioError("Chưa tìm thấy Tailscale.")}
        // Reuse the bounded subprocess reader, with no credentials and only
        // the local status command. This does not run any Apple operation.
        return try await Task.detached {
            let result=try TransporterCLI.run(executable:URL(fileURLWithPath:executable),args:["status","--json"],credentials:nil,directory:FileManager.default.temporaryDirectory,timeout:8,captureOutput:true)
            guard result.exitCode==0,!result.timedOut,!result.incomplete,let data=result.payload else{throw StudioError("Tailscale chưa sẵn sàng.")}
            return data
        }.value
    }
    func refreshTailscaleOrigin() async {
        guard let data=try? await readTailscaleStatus(),!Task.isCancelled,
              let origin=Self.tailscaleOrigin(from:data),let state=state,state.webURL != origin else{return}
        state.webURL=origin
        state.append("Đã nhận địa chỉ web Tailscale: \(origin)")
    }
    static var tailscale:String? {
        ["/usr/local/bin/tailscale","/opt/homebrew/bin/tailscale","/Applications/Tailscale.app/Contents/MacOS/Tailscale"].first{FileManager.default.isExecutableFile(atPath:$0)}
    }
    func configureTailscale() {
        guard let executable=Self.tailscale else{state?.error="Cài và kết nối Tailscale trên Mac trước.";return}
        Task {
            do {
                await refreshTailscaleOrigin()
                // A separate port preserves the user's existing Serve route on 443.
                let existing=try await Task.detached{try Command.require(executable,["serve","status","--json"]).data}.value
                if let config=(try? JSONSerialization.jsonObject(with:existing)) as? [String:Any],
                   let tcp=config["TCP"] as? [String:Any],tcp["8443"] != nil {
                    let web=config["Web"] as? [String:[String:Any]] ?? [:]
                    let hostname=URL(string:state?.webURL ?? "")?.host ?? ""
                    let handlers=web[hostname+":8443"]?["Handlers"] as? [String:[String:Any]]
                    guard handlers?["/"]?["Proxy"] as? String=="http://127.0.0.1:8793" else{
                        throw StudioError("Cổng Tailscale 8443 đang phục vụ ứng dụng khác; giữ nguyên cấu hình đó.")
                    }
                } else {
                    _ = try await Task.detached{try Command.require(executable,["serve","--bg","--https=8443","--yes","http://127.0.0.1:8793"])}.value
                }
                state?.append("Web điều khiển đã kết nối Tailscale. Mở địa chỉ trong Cài đặt trên điện thoại.")
            }catch {state?.error=error.localizedDescription}
        }
    }
    func respond(_ request:RemoteRequest) async -> RemoteResponse {
        guard let state=state else{return .json(["error":"Ứng dụng đang đóng."],status:503)}
        do {try RemoteAccessPolicy(port:server.port,tailOrigin:state.webURL,csrf:csrf).validate(request)}
        catch{return .json(["error":"Yêu cầu phải đến từ web GameAccess trên Mac hoặc Tailscale."],status:403)}
        do {
            if request.method=="GET" {
                switch request.path {
                case "/api/state":return .json(snapshot())
                case "/api/files":
                    let path=request.query("path"),kind=request.query("kind") ?? "input"
                    let listing=try await Task.detached{try MacFileBrowser.listing(path,kind:kind)}.value
                    return .json(listing)
                case "/","/app.js","/loading.js","/review-status.js","/style.css":
                    let filename=request.path=="/" ? "index.html" : String(request.path.dropFirst())
                    guard let root=Bundle.main.resourceURL?.appendingPathComponent("RemoteWeb"),
                          let data=try? Data(contentsOf:root.appendingPathComponent(filename)) else{
                        return .json(["error":"Thiếu giao diện web trong app. Hãy build lại bản đầy đủ."],status:503)
                    }
                    let body:Data
                    if filename=="index.html" {
                        let version=Self.appVersion.filter{$0.isNumber || $0=="."}
                        body=Data(String(decoding:data,as:UTF8.self).replacingOccurrences(of:"{{APP_VERSION}}",with:version).utf8)
                    }else{body=data}
                    return RemoteResponse(type:filename.hasSuffix(".html") ? "text/html; charset=utf-8" : filename.hasSuffix(".js") ? "application/javascript; charset=utf-8" : "text/css; charset=utf-8",body:body)
                default:return .json(["error":"Không tìm thấy địa chỉ này."],status:404)
                }
            }
            guard request.path=="/api/action",let body=try JSONSerialization.jsonObject(with:request.body) as? [String:Any],
                  let action=body["action"] as? String,let command=body["commandID"] as? String,UUID(uuidString:command) != nil else{
                return .json(["error":"Thiếu hoặc sai nội dung thao tác."],status:400)
            }
            // Older pages only opened an IPA; they cannot enter the new Verify/
            // explicit-delivery flow. Reject before any external side effect.
            if ["handoff_review","upload_review"].contains(action) {
                return .json(["error":"Giao diện web cũ không còn dùng để chuyển IPA. Hãy tải lại trang để dùng Verify → xem kết quả → xác nhận gửi.","reloadRequired":true,"uiRevision":Self.uiRevision],status:409)
            }
            if !["telegram_pause","clear_error"].contains(action),body["uiRevision"] as? Int != Self.uiRevision {
                return .json(["error":"App Mac đã cập nhật. Hãy tải lại trang web trước khi thao tác tiếp; yêu cầu này chưa được thực hiện.","reloadRequired":true,"uiRevision":Self.uiRevision],status:409)
            }
            if commands.contains(command) {return .json(snapshot())}
            guard !state.operationActive || action=="telegram_pause" else{return .json(["error":"Mac đang xử lý tác vụ. Chờ hoàn tất trước khi thao tác tiếp."],status:409)}
            if ["select_input","select_profile","sign","save_name","save_form","telegram_use"].contains(action),body["formID"] as? String != state.formID {
                return .json(["error":"Phiên ký đã thay đổi trên Mac hoặc thiết bị khác. Tải lại biểu mẫu trước."],status:409)
            }
            if state.readingIPA && !["new","clear_error","telegram_pause"].contains(action) {
                return .json(["error":"Mac đang đọc IPA. Chờ thông tin đầu vào xuất hiện."],status:409)
            }
            guard !state.restoringDraft else{return .json(["error":"Đang khôi phục bản nháp ký trên Mac. Chờ hoàn tất."],status:409)}
            state.error=nil
            switch action {
            case "background_login":try state.backgroundLogin(body["enabled"] as? Bool==true)
            case "open_mac_permission":
                switch body["permission"] as? String {
                case "login":state.backgroundLoginSettings()
                case "accessibility":TransporterGUI.requestPermissions()
                case "screen":NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                case "files":NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                default:throw StudioError("Mục quyền không hợp lệ.")
                }
            case "settings_verify":state.verifyBackend()
            case "apple_connection_save":try state.saveAppleConnection(username:body["username"] as? String ?? "",password:body["password"] as? String ?? "",provider:body["provider"] as? String ?? "",confirmed:body["confirmed"] as? Bool==true)
            case "settings_save":try state.saveWebConnection(origin:body["origin"] as? String ?? "",newSecret:body["secret"] as? String ?? "",confirmed:body["confirmed"] as? Bool==true)
            case "telegram_connect":try state.telegram.connectFromWeb(apiID:body["apiID"] as? String ?? "",apiHash:body["apiHash"] as? String ?? "")
            case "telegram_reconnect":try state.telegram.reconnectSaved()
            case "telegram_auth":try state.telegram.authenticateFromWeb(value:body["value"] as? String ?? "",expectedPhase:body["phase"] as? String ?? "")
            case "telegram_disconnect":
                guard !state.telegram.pending else{throw StudioError("Tạm dừng/chờ Telegram trước khi đóng kết nối.")}
                state.telegram.disconnect()
            case "telegram_saved":
                guard state.telegram.ready else{throw StudioError("Liên kết Telegram một lần trên Mac trước.")}
                state.telegram.refreshSaved()
            case "telegram_select_ipa":
                let file=try MacFileBrowser.resolve(body["path"] as? String ?? "")
                guard file.pathExtension.lowercased()=="ipa" else{throw StudioError("Chỉ chọn một file IPA trên Mac để gửi Telegram.")}
                try state.telegram.selectExportFile(file,inspect:{url in
                    let metadata=try IPAMetadata.read(url)
                    guard !metadata.isExtension else{throw StudioError("Chọn IPA của app chính.")}
                    return (metadata.version,metadata.build)
                })
            case "telegram_resolve_recipient":try state.telegram.resolveRecipient(body["username"] as? String ?? "")
            case "telegram_send_ipa":try state.telegram.sendSelectedIPA(selectionID:body["selectionID"] as? String ?? "",sha256:body["sha256"] as? String ?? "",recipientID:body["recipientID"] as? String ?? "",username:body["username"] as? String ?? "",confirmed:body["confirmed"] as? Bool==true)
            case "telegram_link":try state.telegram.downloadLink(body["link"] as? String ?? "")
            case "telegram_download":try state.telegram.downloadCandidate(body["id"] as? String ?? "")
            case "telegram_pause":try state.telegram.pause(body["id"] as? String ?? "")
            case "telegram_resume":try state.telegram.resume(body["id"] as? String ?? "")
            case "telegram_use":try state.useTelegramFile(body["id"] as? String ?? "")
            case "new":state.newJob()
            case "edit":state.updateJob(try game(body))
            case "select_input":
                let source=try MacFileBrowser.resolve(body["path"] as? String ?? "")
                guard InputArchive.extensions.contains(source.pathExtension.lowercased()) else{throw StudioError("Chọn IPA, app, appex, xcarchive hoặc deb trên Mac.")}
                state.error=nil;state.selectIPA(source)
            case "select_profile":
                let path=body["path"] as? String ?? ""
                if !path.isEmpty && !state.installedProfiles.contains(where:{$0.filename==path}) {
                    let selected=try MacFileBrowser.resolve(path)
                    guard selected.pathExtension.lowercased()=="mobileprovision" else{throw StudioError("Chọn file mobileprovision.")}
                }
                state.selectProfilePath(path)
            case "save_form":try applyForm(body)
            case "sign":
                guard !state.ipaPath.isEmpty else{throw StudioError("Chọn đầu vào trên Mac trước khi ký.")}
                try applyForm(body)
                state.error=nil;state.runJob(remote:true,replaceExisting:body["replaceExisting"] as? Bool==true)
            case "save_name":try state.renameGame(id:state.editingID ?? "",to:body["name"] as? String ?? "")
            case "rename":try state.renameGame(id:try game(body).id,to:body["name"] as? String ?? "")
            case "verify_review":try requireSingleReview();try state.verifyReviewedIPA(id:body["reviewID"] as? String ?? "",confirmed:body["confirmed"] as? Bool==true)
            case "deliver_review":try requireSingleReview();try state.deliverReviewedIPA(id:body["reviewID"] as? String ?? "",verificationID:body["verificationID"] as? String ?? "",sha256:body["sha256"] as? String ?? "",confirmed:body["confirmed"] as? Bool==true,warningsAccepted:body["warningsAccepted"] as? Bool==true)
            case "check_upload_status":try state.checkUploadStatus(id:body["reviewID"] as? String ?? "",deliveryID:body["deliveryID"] as? String ?? "")
            case "transporter_probe":state.probeTransporter()
            case "transporter_setup","transporter_cancel_setup":throw StudioError("Đã chuyển sang Transporter CLI. Không cần chọn chia sẻ màn hình; tải lại web.")
            case "prepare_delivery_batch":state.reviewDeliveryBatch(try game(body))
            case "select_delivery_review":try state.selectDeliveryReview(gameID:try game(body).id,batchID:body["batchID"] as? String ?? "",reviewID:body["reviewID"] as? String ?? "")
            case "verify_delivery_batch":try state.verifyDeliveryBatch(gameID:try game(body).id,batchID:body["batchID"] as? String ?? "",confirmed:body["confirmed"] as? Bool==true)
            case "deliver_delivery_batch":try state.deliverDeliveryBatch(gameID:try game(body).id,batchID:body["batchID"] as? String ?? "",manifest:body["manifest"] as? [[String:Any]] ?? [],confirmed:body["confirmed"] as? Bool==true,warningsAccepted:body["warningsAccepted"] as? Bool==true)
            case "review_ipa":state.reviewIPA(try game(body),artifactID:body["artifactID"] as? String)
            case "lock","unlock","delete":
                let selected=try game(body)
                if action=="unlock" && selected.releaseID==nil {throw StudioError("Game chưa có bản build được xác nhận.")}
                if action=="delete",body["confirmed"] as? Bool != true {throw StudioError("Xác nhận xóa và khóa game trước.")}
                state.remoteAction(action,game:selected)
            case "sync":state.refreshRemote()
            case "refresh":state.refreshIdentities();state.refreshProfiles()
            case "cleanup_auto":try state.autoCleanup()
            case "clear_error":state.error=nil
            default:throw StudioError("Thao tác chưa được hỗ trợ.")
            }
            commands.append(command);if commands.count>256 {commands.removeFirst(commands.count-256)}
            return .json(snapshot(),status:state.operationActive || state.readingIPA || state.readingProfile || state.refreshingIdentities || state.refreshingProfiles || state.telegram.working ? 202 : 200)
        }catch {return .json(["error":error.localizedDescription],status:400)}
    }
    private func requireSingleReview()throws {
        guard let state=state,let review=state.catalog.ipaReview else{return}
        if state.catalog.games.first(where:{$0.id==review.gameID})?.signedArtifacts?.count==5 {throw StudioError("IPA thuộc lô 5 bản. Dùng Verify lô và xác nhận gửi các bản còn lại để không bỏ sót Build.")}
    }
    private func game(_ body:[String:Any]) throws -> StudioGame {
        guard let id=body["gameID"] as? String,let game=state?.catalog.games.first(where:{$0.id==id && !$0.deleted && !$0.isExpired}) else{throw StudioError("Game đã xóa, hết hạn hoặc không có trên Mac này.")}
        return game
    }
    private func applyForm(_ body:[String:Any]) throws {
        guard let state=state,let form=body["form"] as? [String:Any] else{throw StudioError("Thiếu biểu mẫu ký.")}
        let name=try StudioGame.historyName(form["name"] as? String ?? "")
        let identity=form["identity"] as? String ?? ""
        guard state.identities.contains(identity),!identity.isEmpty else{throw StudioError("Chọn chứng chỉ ký có trên Mac.")}
        let profile=form["profile"] as? String ?? ""
        if !profile.isEmpty && !state.installedProfiles.contains(where:{$0.filename==profile}) {_ = try MacFileBrowser.resolve(profile)}
        let output=try MacFileBrowser.resolve(form["outputDirectory"] as? String ?? "")
        let entitlements=form["entitlements"] as? String ?? ""
        if !entitlements.isEmpty {_ = try MacFileBrowser.resolve(entitlements)}
        let items=form["files"] as? [[String:Any]] ?? []
        guard items.count<=64 else{throw StudioError("Tối đa 64 file trong một tác vụ.")}
        var files:[InjectedFile]=[]
        for item in items {
            let url=try MacFileBrowser.resolve(item["path"] as? String ?? ""),resource=item["resource"] as? Bool ?? false
            guard resource || ["dylib","framework"].contains(url.pathExtension.lowercased()) else{throw StudioError("File tiêm cần là dylib hoặc framework.")}
            guard !files.contains(where:{$0.path==url.path}) else{throw StudioError("Danh sách có file bị trùng.")}
            files.append(InjectedFile(path:url.path,resource:resource))
        }
        let inject=form["inject"] as? Bool ?? false,manage=form["manage"] as? Bool ?? false
        if let id=state.editingID,let existing=state.catalog.games.first(where:{$0.id==id}),existing.managed && (!inject || !manage) {
            throw StudioError("Update game đang quản lý cần giữ Tiêm file + ký và Nhúng GameAccess.")
        }
        let count=form["batchCount"] as? Int ?? 1
        _ = try SigningPlan.builds(count:count,first:(form["build"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines))
        // Commit only after the complete form has passed validation.
        state.gameName=name;state.catalog.settings.identity=identity;state.selectProfilePath(profile)
        state.catalog.settings.outputDirectory=output.path;state.outputFileName=form["outputFileName"] as? String ?? ""
        state.batchCount=count
        state.appVersionInput=form["version"] as? String ?? "";state.appBuildInput=form["build"] as? String ?? ""
        state.signingOptions.displayName=form["displayName"] as? String ?? "";state.signingOptions.entitlementsPath=entitlements
        state.signingOptions.ignorePlugIns=form["ignorePlugIns"] as? Bool ?? false
        state.signingOptions.noGetTaskAllow=form["noGetTaskAllow"] as? Bool ?? true
        state.files=files;state.injectMode=inject;state.manageGame=manage
    }
    private func deliveryBatchDTO(_ s:StudioState)->[String:Any] {
        guard let id=s.catalog.deliveryBatchGameID ?? s.catalog.ipaReview?.gameID,
              let game=s.catalog.games.first(where:{$0.id==id}),!game.deleted,!game.isExpired,let artifacts=game.signedArtifacts,artifacts.count==5 else{return [:]}
        let idle = !s.operationActive && !s.readingIPA && !s.restoringDraft
        let ready=s.transporterAvailable() && s.appleCredentials != nil && !s.loadingAppleConnection
        guard let batch=game.deliveryBatch,batch.matches(game) else {
            let already=s.catalog.ipaReview.map{$0.gameID==game.id && $0.matches(game) && $0.deliveryState=="delivery_requested" ? 1:0} ?? 0
            return ["available":true,"prepared":false,"gameID":game.id,"name":game.name,"uploaded":already,"uncertain":0,"total":5,"canPrepare":idle,"canVerify":false,"canDeliver":false,"items":artifacts.map{["build":$0.build,"version":$0.version,"state":"unprepared"]}]
        }
        let credential=s.appleCredentials?.id ?? ""
        let pending=batch.needsVerification(credentialID:credential)
        let deliverable=batch.deliverable(credentialID:credential)
        let items:[[String:Any]]=batch.reviews.map {ticket in
            let verification=ticket.verification,report=ticket.deliveryReport
            return ["id":ticket.id,"version":ticket.version,"build":ticket.build,"bundleID":ticket.bundleID,"fileName":ticket.fileName,"sha256":ticket.sha256,"state":ticket.deliveryState,"message":ticket.deliveryMessage,
                    "verificationID":batch.authorizationID(ticket,credentialID:credential) ?? "","needsVerify":pending.contains(where:{$0.id==ticket.id}),"canDeliver": !ticket.hasDeliveryAttempt && batch.authorizationID(ticket,credentialID:credential) != nil,
                    "sharedVerify":verification?.allowsUpload != true && batch.sharedVerification(credentialID:credential) != nil,
                    "errors":report?.errors ?? verification?.errors ?? [],"warnings":report?.warnings ?? (batch.sharedVerification(credentialID:credential) != nil ? batch.warnings(ticket,credentialID:credential):verification?.warnings ?? []),"canSelect":idle]
        }
        return ["available":true,"prepared":true,"id":batch.id,"gameID":game.id,"name":game.name,"total":5,"uploaded":batch.uploadedCount,"uncertain":batch.uncertainCount,"operation":batch.operation ?? "","items":items,
                "canPrepare":false,"canVerify":idle && ready && !pending.isEmpty,"verifyCount":pending.count,
                "representativeBuild":batch.representative(credentialID:credential)?.build ?? "","sharedVerified":batch.sharedVerification(credentialID:credential) != nil,
                "reuseVerification":pending.first?.verification?.allowsUpload==true,
                "canDeliver":idle && ready && !deliverable.isEmpty,"deliverCount":deliverable.count]
    }
    func snapshot()->[String:Any] {
        guard let s=state else{return [:]}
        let games:[[String:Any]]=s.catalog.games.filter{!$0.deleted && !$0.isExpired}.sorted{$0.createdAt>$1.createdAt}.map {game in
            ["id":game.id,"name":game.name,"bundleID":game.bundleID,"version":game.version.isEmpty ? game.signedVersion : game.version,
             "build":game.build.isEmpty ? game.signedBuild : game.build,"status":game.status,"locked":game.locked,"managed":game.managed,
             "draft": !game.hasSuccessfulBuild,"canUnlock":game.releaseID != nil,"pending":game.pendingBuild != nil,
             "builtAt":game.builtAt?.timeIntervalSince1970 ?? 0,"expiresAt":game.expiresAt?.timeIntervalSince1970 ?? 0,"outputPath":game.outputPath,"artifacts":(game.signedArtifacts ?? []).filter{!$0.isExpired}.map{["id":$0.id,"version":$0.version,"build":$0.build,"fileName":URL(fileURLWithPath:$0.outputPath).lastPathComponent,"outputPath":$0.outputPath]}]
        }

        let transporterInstalled=s.transporterAvailable()
        let controlReady=transporterInstalled && s.appleCredentials != nil && !s.loadingAppleConnection
        var review:[String:Any]=[:]
        if let item=s.catalog.ipaReview,let game=s.catalog.games.first(where:{$0.id==item.gameID}),item.matches(game) {
            let valid=s.catalog.games.first(where:{$0.id==item.gameID}).map{item.matches($0)} ?? false
            let verified=item.verification
            let staleVerification=verified != nil && (verified?.driver != TransporterCLI.driver || verified?.credentialID != s.appleCredentials?.id)
            review=["id":item.id,"gameID":item.gameID,"name":item.gameName,"fileName":item.fileName,"version":item.version,"build":item.build,
                    "bundleID":item.bundleID,"sha256":item.sha256,"bytes":item.bytes,"reviewedAt":item.reviewedAt.timeIntervalSince1970,
                    "state":item.deliveryState,"message":staleVerification && item.deliveryState=="verified" ? "Kết quả Verify thuộc cách gửi hoặc kết nối Apple cũ. Verify lại bằng CLI trước khi upload.":item.deliveryMessage,"current":valid,
                    "verification":verified.map{["id":$0.id,"state":$0.state,"summary":$0.summary,"errors":$0.errors,"warnings":$0.warnings,"completedAt":$0.completedAt?.timeIntervalSince1970 ?? 0] as [String:Any]} ?? [:],
                    "deliveryReport":item.deliveryReport.map{["errors":$0.errors,"warnings":$0.warnings,"context":$0.context ?? [],"deliveryID":$0.deliveryID ?? "","appleStatus":$0.appleStatus ?? "","exitCode":$0.exitCode.map{Int($0)} as Any? ?? NSNull(),"timedOut":$0.timedOut,"incomplete":$0.incomplete,"recordedAt":$0.recordedAt.timeIntervalSince1970] as [String:Any]} ?? [:],
                    "canVerify":valid && ["ready","verify_failed","verify_attention","verified","in_transporter"].contains(item.deliveryState) && transporterInstalled && controlReady && !s.operationActive && !s.readingIPA,
                    "canDeliver":valid && item.deliveryState=="verified" && verified?.allowsUpload==true && verified?.artifactSHA256==item.sha256 && verified?.credentialID==s.appleCredentials?.id && controlReady && !s.operationActive && !s.readingIPA,
                    "needsModeConfirmation":false,
                    "canHandoff":false]

        }
        return ["version":Self.appVersion,"uiRevision":Self.uiRevision,
                "csrf":csrf,"formID":s.formID,"webURL":s.webURL,"busy":s.operationActive,"readingIPA":s.readingIPA,"readingProfile":s.readingProfile,"refreshingIdentities":s.refreshingIdentities,"refreshingProfiles":s.refreshingProfiles,"checkingBackend":s.checkingBackend,"restoringDraft":s.restoringDraft,"loadingCredentials":s.loadingCredentials,"status":s.status,
                "error":s.error ?? "","credentialStatus":s.credentialStatus,"apiReady":s.readyAPI,"games":games,"logs":Array(s.logs.suffix(80)),
                "signingBatch":s.catalog.signingBatch.map{["state":$0.state,"gameID":$0.gameID ?? "","current":$0.current,"completed":$0.completed,"builds":$0.builds,"message":$0.message] as [String:Any]} ?? [:],
                "cleanup":["working":s.cleanupWorking,"blocked":s.maintenanceBlocked,"message":s.cleanupMessage],
                "service":s.backgroundStatus(),"connection":["origin":s.catalog.settings.apiURL],
                "telegram":s.telegram.snapshot,"review":review,"deliveryBatch":deliveryBatchDTO(s),"transporter":["driver":TransporterCLI.driver,"installed":transporterInstalled,"mode":"cli","message":"Apple altool Verify trước; sau xác nhận riêng, Xcode khởi tạo lượt gửi bằng Transporter/Aspera. Tất cả chạy nền.","controlReady":controlReady,"connectionSaved":s.appleCredentials != nil,"loadingConnection":s.loadingAppleConnection,"connectionStatus":s.appleConnectionStatus],
                "identities":s.identities,"profiles":s.installedProfiles.map{["path":$0.filename,"name":$0.name,"bundleID":$0.appID]},
                "form":["gameID":s.editingID ?? "","name":s.gameName,"inputPath":s.ipaPath,"identity":s.catalog.settings.identity,
                        "profile":s.catalog.settings.profilePath,"bundleID":s.profileBundleID,"version":s.appVersionInput,"build":s.appBuildInput,"batchCount":s.batchCount,
                        "displayName":s.signingOptions.displayName,"entitlements":s.signingOptions.entitlementsPath,
                        "ignorePlugIns":s.signingOptions.ignorePlugIns,"noGetTaskAllow":s.signingOptions.noGetTaskAllow,
                        "outputDirectory":s.catalog.settings.outputDirectory,"outputFileName":s.outputFileName,"inject":s.injectMode,"manage":s.manageGame,
                        "files":s.files.map{["path":$0.path,"resource":$0.resource]}]]
    }
}
