#if STUDIO_TEST
import Foundation
import AppKit

// Test failures exit normally instead of triggering macOS Crash Reporter.
private func precondition(_ value:@autoclosure()->Bool,_ message:@autoclosure()->String="",file:StaticString=#fileID,line:UInt=#line) {
    if !value(){fputs("TEST FAILED: \(file):\(line) \(message())\n",stderr);exit(1)}
}
private func fatalError(_ message:String,file:StaticString=#fileID,line:UInt=#line)->Never {
    fputs("TEST FAILED: \(file):\(line) \(message)\n",stderr);exit(1)
}

private func auditTransporterCLI(directory:URL) throws {
    let credentials=try TransporterCredentials.validated(username:"test@example.invalid",password:"private-fixture-password",provider:"FixtureTeam")
    let verify=TransporterCLI.arguments(mode:.verify,credentials:credentials)
    let upload=TransporterCLI.arguments(mode:.upload,credentials:credentials)
    precondition(verify.first=="--validate-app" && !verify.contains("-m") && !verify.contains("-assetFile") && !verify.joined().contains(".itmsp") && !verify.joined().contains("upload") && upload.first=="--upload-package" && upload.contains("Aspera") && upload.contains("--throttle") && upload.contains("./input.ipa"))
    do{_=try TransporterCredentials.validated(username:"bad$(id)@example.invalid",password:"fixture",provider:"");fatalError("shell metacharacters accepted")}catch{}
    precondition(!verify.joined().contains(credentials.password) && verify.contains("@env:GAMEACCESS_TRANSPORTER_PASSWORD") && !verify.contains("-disableAssetVerification"))
    var modern=TransporterCLIOutput(secrets:[])
    modern.line("2026-12-31 17:00:00.123 WARNING: [altool.fixture] fixture warning")
    modern.line("2026-12-31 17:00:00.124 INFO: [altool.fixture] VALIDATION SUCCEEDED")
    modern.result.exitCode=0
    precondition(modern.result.verified && modern.result.succeeded && modern.result.warnings.count==1)
    var warningOnly=TransporterCLIOutput(secrets:[])
    warningOnly.line("WARNING: SDK version issue. Starting April 2027, iOS 27 SDK is required. (90725)")
    warningOnly.line("No errors, 1 warnings, validating archive at './input.ipa'.")
    warningOnly.result.exitCode=0
    precondition(warningOnly.result.verified && warningOnly.result.succeeded && warningOnly.result.warnings.count==1 && warningOnly.result.errors.isEmpty)
    precondition(!warningOnly.result.warnings.contains(where:{$0.contains("No errors")}))
    for summary in ["No errors, 1 warning, validating archive at './input.ipa'.","2027-01-01 03:04:11.600 No errors, 2 warnings, validating archive at './input.ipa'."] {
        var value=TransporterCLIOutput(secrets:[]);value.line(summary);value.result.exitCode=0
        precondition(value.result.succeeded && value.result.verified && !value.result.warnings.isEmpty)
    }
    var warningWithoutSummary=TransporterCLIOutput(secrets:[])
    warningWithoutSummary.line("WARNING: SDK version issue (90725)");warningWithoutSummary.result.exitCode=0
    precondition(!warningWithoutSummary.result.verified)
    var quotedValidation=TransporterCLIOutput(secrets:[])
    quotedValidation.line("ERROR: No errors, 1 warnings, validating archive at './input.ipa'.")
    precondition(!quotedValidation.result.verified)
    var realFailure=warningOnly
    realFailure.line("ERROR: Invalid binary (90125)");precondition(!realFailure.result.succeeded)
    var nonzero=warningOnly;nonzero.result.exitCode=1;precondition(!nonzero.result.succeeded)
    var timedout=warningOnly;timedout.result.timedOut=true;precondition(!timedout.result.succeeded)
    modern.line("2026-12-31 17:00:01.000 ERROR: [altool.fixture] Invalid Swift Support (90426)")
    precondition(!modern.result.succeeded && modern.result.errors.contains(where:{$0.contains("90426")}))
    var modernUpload=TransporterCLIOutput(secrets:[credentials.password,credentials.username])
    modernUpload.line("2026-12-31 17:00:00.100 INFO: [altool.fixture] Using Aspera transfer")
    modernUpload.line("2026-12-31 17:00:00.101 DEBUG: Client configuration SessionId=fixture-sensitive-session")
    modernUpload.line("2026-12-31 17:00:00.102 INFO: [altool.fixture] UPLOAD SUCCEEDED with no errors")
    modernUpload.result.exitCode=0
    precondition(modernUpload.result.uploaded && modernUpload.result.succeeded && !modernUpload.result.context.joined().contains("fixture-sensitive-session"))
    precondition(modernUpload.result.context.contains(where:{$0.contains("Aspera")}))
    var udpUpload=TransporterCLIOutput(secrets:[])
    udpUpload.line("2026-12-31 17:36:15.299 DEBUG: [altool.76D089E40] <RLT-003> INFO: Finished upload for reservation: (fixture) file: (input.ipa)")
    udpUpload.result.exitCode=0
    precondition(!udpUpload.result.uploaded,"100%/finished transfer alone is not delivery acknowledgement")
    udpUpload.line("2026-12-31 17:36:17.335 DEBUG: [altool.76D089E40] 1 package was uploaded successfully:")
    udpUpload.line("2026-12-31 17:36:17.872 No errors uploading archive at './input.ipa'.")
    precondition(udpUpload.result.succeeded && udpUpload.result.uploaded && TransporterCLI.deliveryReport(udpUpload.result).errors.isEmpty)
    var archiveAck=TransporterCLIOutput(secrets:[])
    archiveAck.line("No errors uploading archive at './input.ipa'.");archiveAck.result.exitCode=0
    precondition(archiveAck.result.uploaded && archiveAck.result.succeeded)
    archiveAck.line("ERROR: later failure");precondition(!archiveAck.result.succeeded)
    var quotedAck=TransporterCLIOutput(secrets:[])
    quotedAck.line("ERROR: No errors uploading archive at './input.ipa'.")
    precondition(!quotedAck.result.uploaded)
    let etagWarning="java.lang.RuntimeException: java.util.concurrent.ExecutionException: java.lang.IllegalArgumentException: eTags cannot be empty. (-18000)"
    let warningSummary="No errors, 1 warnings, uploading archive at './input.ipa'."
    var uploadWarning=TransporterCLIOutput(secrets:[])
    uploadWarning.line("2027-01-01 19:38:59.925  WARN: [altool.fixture] "+etagWarning)
    uploadWarning.line(warningSummary);uploadWarning.result.exitCode=0
    precondition(uploadWarning.result.uploaded && !uploadWarning.result.verified && uploadWarning.result.succeeded && uploadWarning.result.warnings==[etagWarning])
    precondition(TransporterCLI.deliveryReport(uploadWarning.result).errors.isEmpty)
    for summary in ["No errors, 1 warning, uploading archive at './input.ipa'.","2027-01-01 19:39:00.100 No errors, 2 warnings, uploading archive at './input.ipa'."] {
        var output=TransporterCLIOutput(secrets:[]);output.line(summary);output.result.exitCode=0
        precondition(output.result.uploaded && output.result.succeeded && output.result.warnings.count==1)
    }
    var warningAlone=TransporterCLIOutput(secrets:[]);warningAlone.line("WARN: "+etagWarning);warningAlone.result.exitCode=0
    precondition(!warningAlone.result.uploaded)
    for prefix in ["ERROR: ","WARNING: ","Quoted: "] {
        var quoted=TransporterCLIOutput(secrets:[]);quoted.line(prefix+warningSummary);quoted.result.exitCode=0
        precondition(!quoted.result.uploaded)
    }
    var failedUpload=uploadWarning;failedUpload.line("ERROR: actual delivery failure")
    precondition(!failedUpload.result.succeeded && !TransporterCLI.deliveryReport(failedUpload.result).errors.isEmpty)
    for variant in 0..<3 {
        var failed=uploadWarning.result
        if variant==0 {failed.exitCode=1};if variant==1 {failed.timedOut=true};if variant==2 {failed.incomplete=true}
        precondition(!failed.succeeded && !TransporterCLI.deliveryReport(failed).errors.isEmpty)
    }
    var legacy=IPAReview(gameID:"fixture",gameName:"Fixture",sourcePath:"/fixture.ipa",fileName:"fixture.ipa",version:"1.0",build:"1",bundleID:"vn.fixture.app",buildID:"fixture-build",bytes:100,sha256:String(repeating:"a",count:64))
    var receipt=TransporterVerification(artifactSHA256:legacy.sha256);receipt.driver=TransporterCLI.driver;receipt.credentialID=credentials.id;receipt.packagePath="/fixture.ipa";receipt.state="passed";receipt.completedAt=Date()
    legacy.verification=receipt;legacy.deliveryState="delivery_attention"
    legacy.deliveryReport=TransporterDeliveryReport(errors:["CLI chưa xác nhận upload hoàn tất (mã thoát 0)."],warnings:[etagWarning,warningSummary],exitCode:0)
    guard let recovered=TransporterCLI.reconcileAcknowledgedUpload(legacy) else{fatalError("known warning-only upload was not recovered")}
    precondition(recovered.deliveryState=="delivery_requested" && recovered.deliveryReport?.warnings==[etagWarning] && recovered.deliveryReport?.errors.isEmpty==true)
    precondition(recovered.gameID==legacy.gameID && recovered.sha256==legacy.sha256 && recovered.verification==legacy.verification && recovered.handedOffAt==legacy.deliveryReport?.recordedAt)
    precondition(TransporterCLI.reconcileAcknowledgedUpload(recovered)==nil)
    for variant in 0..<7 {
        var unsafe=legacy
        if variant==0 {unsafe.deliveryReport?.exitCode=1}
        if variant==1 {unsafe.deliveryReport?.timedOut=true}
        if variant==2 {unsafe.deliveryReport?.incomplete=true}
        if variant==3 {unsafe.deliveryReport?.errors.append("real error")}
        if variant==4 {unsafe.deliveryReport?.warnings=[etagWarning]}
        if variant==5 {unsafe.verification?.artifactSHA256=String(repeating:"b",count:64)}
        if variant==6 {unsafe.deliveryReport?.warnings=["ERROR: "+warningSummary]}
        precondition(TransporterCLI.reconcileAcknowledgedUpload(unsafe)==nil)
    }
    print("PASS: warning-only Upload terminal summary is acknowledged, eTags remains visible, real errors/unknown outcomes stay blocked; exact old false-negative is repaired from stored results without Apple calls")
    let appleStatus=try TransporterCLI.parseAppleStatus(Data("""
    {"delivery":{"state":"PROCESSING","bundleId":"vn.gameaccess.fixture"},"sessionToken":"must-never-appear"}
    """.utf8),credentials:credentials)
    precondition(appleStatus.accepted && appleStatus.state=="PROCESSING" && !appleStatus.details.joined().contains("must-never-appear"))
    let failedStatus=try TransporterCLI.parseAppleStatus(Data("{\"status\":\"FAILED\",\"message\":\"fixture failed\"}".utf8),credentials:credentials)
    precondition(!failedStatus.accepted && failedStatus.details.contains(where:{$0.contains("fixture failed")}))
    var deliveryResult=TransporterCLIResult(exitCode:1)
    deliveryResult.errors=["Client configuration failed","Fixture configuration detail"]
    deliveryResult.warnings=["Fixture upload warning"]
    let deliveryReport=TransporterCLI.deliveryReport(deliveryResult)
    precondition(deliveryReport.exitCode==1 && deliveryReport.errors==deliveryResult.errors && deliveryReport.warnings==deliveryResult.warnings)
    var parsed=TransporterCLIOutput(secrets:[credentials.username,credentials.password])
    parsed.line("[date] <main> WARNING: ITMS-90000: fixture warning")
    parsed.line("[date] <main> INFO: Done verifying")
    parsed.line("1 package(s) were verified successfully:")
    parsed.result.exitCode=0
    precondition(parsed.result.verified && parsed.result.succeeded && parsed.result.warnings.count==1 && !parsed.result.uploaded)
    parsed.line("[date] <main> ERROR: ITMS-90426: SwiftSupport missing")
    precondition(!parsed.result.succeeded && parsed.result.errors.count==1)
    var secretOutput=TransporterCLIOutput(secrets:[credentials.username,credentials.password])
    secretOutput.line("[date] <main> DEBUG: Password = \(credentials.password)")
    secretOutput.line("[date] <main> ERROR: Account \(credentials.username) password=\(credentials.password)")
    secretOutput.line("[date] <main> WARNING: SessionId=unexpected-secret")
    let safe=(secretOutput.result.errors+secretOutput.result.warnings).joined()
    precondition(!safe.contains(credentials.password) && !safe.contains(credentials.username) && !safe.contains("unexpected-secret"))
    var unknown=TransporterCLIOutput(secrets:[])
    unknown.line("usage: iTMSTransporter -help");unknown.result.exitCode=0
    precondition(!unknown.result.verified && !unknown.result.uploaded)
    unknown.line(String(repeating:"x",count:32769));precondition(unknown.result.incomplete)
    print("PASS: CLI argv separates Verify/upload, no password argv, full asset checks, bounded/redacted issues and explicit success markers")

    let script=directory.appendingPathComponent("fake-transporter.sh")
    try Data("""
    #!/bin/sh
    if [ "$GAMEACCESS_TRANSPORTER_PASSWORD" != "private-fixture-password" ]; then exit 7; fi
    if [ "$1" = "timeout" ]; then exec /bin/sleep 5; fi
    printf '%s\\n' '[fixture] <main> WARNING: ITMS-FIXTURE: warning' '1 package(s) were verified successfully:'
    if [ "$1" = "success" ]; then exit 0; fi
    printf '%s\\n' '[fixture] <main> ERROR: ITMS-FAIL: deliberate failure' >&2
    exit 1
    """.utf8).write(to:script)
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
    let result=try TransporterCLI.run(executable:script,args:["verify"],credentials:credentials,directory:directory,timeout:5)
    precondition(result.exitCode==1 && result.warnings.count==1 && result.errors.count==1 && !result.succeeded,"exit=\(result.exitCode), warnings=\(result.warnings.count), errors=\(result.errors.count)")
    let success=try TransporterCLI.run(executable:script,args:["success"],credentials:credentials,directory:directory,timeout:5)
    precondition(success.succeeded && success.verified && success.warnings.count==1 && !success.uploaded)
    let start=Date()
    let timeout=try TransporterCLI.run(executable:script,args:["timeout"],credentials:credentials,directory:directory,timeout:0.1)
    precondition(timeout.timedOut && !timeout.succeeded && Date().timeIntervalSince(start)<4)
    print("PASS: real child process drains stdout/stderr, reads password only from environment and times out without retries; no Apple network")
}

extension AppDelegate {
    @MainActor func runRemoteSmoke(_ bridge:SignerBridge,directory:URL) {
        Task { @MainActor in
            let fileRoot=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/.GameAccessRemoteTests-"+UUID().uuidString)
            defer{try? FileManager.default.removeItem(at:fileRoot)}
            do {
                try await Task.detached{try auditTransporterCLI(directory:directory)}.value
                let store=try CatalogStore(directory:directory.appendingPathComponent("RemoteCatalog").resolvingSymlinksInPath())
                var fixture=StudioGame.make(name:"Original",bundleID:"vn.gameaccess.fixture")
                fixture.recordSuccessfulBuild(version:"1.2",build:"12",output:"fixture.ipa")
                fixture.locked=true
                var catalog=Catalog();catalog.games=[fixture];try store.save(catalog)
                let telegram=TelegramService(root:store.directory.appendingPathComponent("Telegram"),downloadRoot:fileRoot.appendingPathComponent("TelegramDownloads"),loadSecrets:false)
                let state=StudioState(signer:bridge,storeOverride:store,loadKeychain:false,telegramOverride:telegram)
                state.cleanupDefaultOutputDirectory=fileRoot.appendingPathComponent("DefaultGameAccess")
                let control=RemoteControl(state:state,port:18893)
                var tailscaleReady=false,tailscaleReads=0
                control.tailscalePollNanoseconds=20_000_000
                control.readTailscaleStatus={
                    tailscaleReads+=1
                    guard tailscaleReady else{throw StudioError("fixture Tailscale starts later than GameAccess")}
                    return Data(#"{"BackendState":"Running","Self":{"DNSName":"fixture.tailtest.ts.net."}}"#.utf8)
                }
                state.remoteControl=control
                control.start()
                defer{control.stop()}
                let base="http://127.0.0.1:18893"
                func fetch(_ path:String,body:[String:Any]?=nil,origin:String?=nil,token:String?=nil,host:String?=nil) async throws -> (Int,[String:Any],Data) {
                    var request=URLRequest(url:URL(string:base+path)!);request.timeoutInterval=10
                    if let body=body {request.httpMethod="POST";request.httpBody=try JSONSerialization.data(withJSONObject:body);request.setValue("application/json",forHTTPHeaderField:"Content-Type")}
                    if let origin=origin {request.setValue(origin,forHTTPHeaderField:"Origin")}
                    if let token=token {request.setValue(token,forHTTPHeaderField:"X-GameAccess-CSRF")}
                    if let host=host {request.setValue(host,forHTTPHeaderField:"Host")}
                    let (data,response)=try await URLSession.shared.data(for:request)
                    return ((response as! HTTPURLResponse).statusCode,(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] ?? [:],data)
                }
                var snapshot:[String:Any]=[:]
                for _ in 0..<30 {
                    if let result=try? await fetch("/api/state"),result.0==200 {snapshot=result.1;break}
                    try await Task.sleep(nanoseconds:100_000_000)
                }
                guard let csrf=snapshot["csrf"] as? String else{throw StudioError("Remote listener did not start")}
                @MainActor func command(_ action:String,_ extra:[String:Any]=[:],id:String=UUID().uuidString) async throws -> (Int,[String:Any],Data) {
                    var body=extra;body["action"]=action;body["commandID"]=id;body["formID"]=state.formID;body["uiRevision"]=RemoteControl.uiRevision
                    return try await fetch("/api/action",body:body,origin:base,token:csrf)
                }
                precondition((snapshot["games"] as! [[String:Any]]).count==1)
                precondition(snapshot["apiKey"]==nil && snapshot["gameKey"]==nil && snapshot["settings"]==nil)
                let root=try await fetch("/");precondition(root.0==200 && String(decoding:root.2,as:UTF8.self).contains("data-ui-revision=\"\(RemoteControl.uiRevision)\""))
                precondition(!String(decoding:root.2,as:UTF8.self).contains("{{APP_VERSION}}"))
                precondition(snapshot["uiRevision"] as? Int==RemoteControl.uiRevision)
                let loadingScript=try await fetch("/loading.js")
                precondition(loadingScript.0==200 && String(decoding:loadingScript.2,as:UTF8.self).contains("freshPoll"))
                let outcomeScript=try await fetch("/review-status.js")
                precondition(outcomeScript.0==200 && String(decoding:outcomeScript.2,as:UTF8.self).contains("GameAccessReviewStatus"))
                for key in ["readingProfile","refreshingIdentities","refreshingProfiles","loadingCredentials"] {precondition(snapshot[key] as? Bool==false)}
                print("PASS: real loopback HTTP serves mobile/loading assets and work flags with shared history without exposing credentials")
                let malicious=try await fetch("/api/state",origin:"https://evil.example");precondition(malicious.0==403)
                let rebinding=try await fetch("/api/state",host:"evil.example");precondition(rebinding.0==403)
                let missingToken=try await fetch("/api/action",body:["action":"new","commandID":UUID().uuidString],origin:base)
                precondition(missingToken.0==403 && state.catalog.games.count==1)
                print("PASS: cross-origin requests, DNS rebinding and missing CSRF token are rejected")
                let unavailableTail=try await fetch("/api/state",host:"fixture.tailtest.ts.net:8443")
                precondition(unavailableTail.0==403 && state.webURL.isEmpty)
                tailscaleReady=true
                for _ in 0..<100 where state.webURL.isEmpty {try await Task.sleep(nanoseconds:20_000_000)}
                precondition(tailscaleReads>=2 && state.webURL=="https://fixture.tailtest.ts.net:8443")
                let recoveredTail=try await fetch("/api/state",host:"fixture.tailtest.ts.net:8443")
                precondition(recoveredTail.0==200)
                let unrelatedTail=try await fetch("/api/state",host:"other.tailtest.ts.net:8443");precondition(unrelatedTail.0==403)
                let unsafeNames=["evil.example","fixture.tailtest.ts.net:4443","user@fixture.tailtest.ts.net","fixture.tailtest.ts.net/extra"]
                for name in unsafeNames {
                    let data=try JSONSerialization.data(withJSONObject:["BackendState":"Running","Self":["DNSName":name]])
                    precondition(RemoteControl.tailscaleOrigin(from:data)==nil)
                }
                let originBeforeFailure=state.webURL
                tailscaleReady=false;try await Task.sleep(nanoseconds:60_000_000)
                precondition(state.webURL==originBeforeFailure)
                tailscaleReady=true
                print("PASS: late Tailscale startup recovers the exact HTTPS origin without restart; unrelated hosts stay blocked and temporary status failure retains only the known origin")
                let commandID=UUID().uuidString
                let renamed=try await command("rename",["gameID":fixture.id,"name":"  Remote Đổi Tên  "],id:commandID)
                precondition(renamed.0==200)
                let repeated=try await command("rename",["gameID":fixture.id,"name":"Must not apply twice"],id:commandID)
                precondition(repeated.0==200)
                let saved=try store.load();precondition(saved.games.count==1 && saved.games[0].name=="Remote Đổi Tên")
                precondition(saved.games[0].id==fixture.id && saved.games[0].expiresAt==fixture.expiresAt && saved.games[0].locked && saved.games[0].builtAt==fixture.builtAt && saved.games[0].releaseID==fixture.releaseID)
                print("PASS: remote rename persists one history row and preserves Game ID, lock, build and expiry; duplicate command has no second effect")
                let edit=try await command("edit",["gameID":fixture.id]);precondition(edit.0==200 && state.editingID==fixture.id)
                let renamedForm=try await command("save_name",["name":"From signing screen"]);precondition(renamedForm.0==200 && state.catalog.games[0].name=="From signing screen")
                let oldForm=state.formID
                _ = try await command("new")
                let stale=try await fetch("/api/action",body:["action":"save_name","name":"Stale","formID":oldForm,"commandID":UUID().uuidString],origin:base,token:csrf)
                precondition(stale.0==409 && state.catalog.games[0].name=="From signing screen")
                state.busy=true
                let busy=try await command("new");precondition(busy.0==409);state.busy=false
                print("PASS: signing-screen rename shares the catalog; stale forms and concurrent signing commands are blocked")
                try FileManager.default.createDirectory(at:fileRoot,withIntermediateDirectories:true)
                try Data("fixture".utf8).write(to:fileRoot.appendingPathComponent("fixture.ipa"))
                try Data("not input".utf8).write(to:fileRoot.appendingPathComponent("secret.txt"))
                try FileManager.default.createSymbolicLink(at:fileRoot.appendingPathComponent("escape"),withDestinationURL:URL(fileURLWithPath:"/tmp"))
                var components=URLComponents();components.path="/api/files";components.queryItems=[URLQueryItem(name:"path",value:fileRoot.path),URLQueryItem(name:"kind",value:"input")]
                let files=try await fetch(components.string!)
                let entries=files.1["entries"] as! [[String:Any]]
                precondition(entries.count==1 && entries[0]["name"] as? String=="fixture.ipa")
                do {_ = try MacFileBrowser.resolve(fileRoot.appendingPathComponent("escape").path);fatalError("symlink escaped browser roots")}catch{}
                let denied=try await fetch("/api/files?path=/etc&kind=resource");precondition(denied.0==400)
                print("PASS: Mac file browser filters IPA input and rejects symlink escapes and system directories")
                let priorIdentity=state.catalog.settings.identity,priorIdentities=state.identities
                state.identities=["Fixture certificate"]
                var batchForm=state.remoteControl!.snapshot()["form"] as! [String:Any]
                batchForm["identity"]="Fixture certificate";batchForm["profile"]="";batchForm["name"]="Batch draft"
                batchForm["outputDirectory"]=fileRoot.path;batchForm["files"]=[] as [[String:Any]]
                batchForm["batchCount"]=5;batchForm["build"]="100";batchForm["version"]="2.5.0"
                let batchDraft=try await command("save_form",["form":batchForm]);precondition(batchDraft.0==200 && state.batchCount==5 && state.appBuildInput=="100" && !state.busy)
                for invalid in [2,0,6] {batchForm["batchCount"]=invalid;let rejected=try await command("save_form",["form":batchForm]);precondition(rejected.0==400 && state.batchCount==5)}
                batchForm["batchCount"]=5;batchForm["build"]="1.2";let badBuild=try await command("save_form",["form":batchForm]);precondition(badBuild.0==400 && state.appBuildInput=="100" && !state.busy)
                state.batchCount=1;state.catalog.settings.identity=priorIdentity;state.identities=priorIdentities
                print("PASS: HTTP batch form accepts five numeric builds, rejects unsupported count/dotted Build atomically without starting a job")
                let invalid=try await command("sign",["form":[:]]);precondition(invalid.0==400 && !state.busy)
                let illegalName=try await command("rename",["gameID":fixture.id,"name":"   "]);precondition(illegalName.0==400)
                let finalCatalog=try store.load();precondition(finalCatalog.games.count==1)
                print("PASS: invalid sign and rename requests do not start jobs or create history rows")
                let telegramDTO=(try await fetch("/api/state")).1["telegram"] as! [String:Any]
                precondition(telegramDTO["ready"] as? Bool==false && telegramDTO["apiHash"]==nil && telegramDTO["qrLink"]==nil && telegramDTO["phone"]==nil)
                for (action,extra) in [("telegram_saved",[String:Any]()),("telegram_link",["link":"https://t.me/fixture/123"]),("telegram_link",["link":"https://evil.example/file.ipa"]),("telegram_download",["id":"unknown"]),("telegram_resume",["id":"unknown"]),("telegram_use",["id":"unknown"]),("telegram_login",["password":"never-accepted-fixture"]) ] {
                    let rejected=try await command(action,extra);precondition(rejected.0==400 && state.catalog.games.count==1)
                }
                print("PASS: Telegram controls require native connection, reject arbitrary URLs/unknown files, expose no credentials and preserve game history")
                try FileManager.default.createDirectory(at:telegram.downloadRoot,withIntermediateDirectories:true)
                let tgIPA=telegram.downloadRoot.appendingPathComponent("selected-telegram.ipa")
                try FileManager.default.copyItem(at:directory.appendingPathComponent("telegram-fixture.ipa"),to:tgIPA)
                let tgSize=(try FileManager.default.attributesOfItem(atPath:tgIPA.path)[.size] as! NSNumber).int64Value
                var downloaded=TelegramDownload(chatID:1,messageID:2,remoteID:"fixture",fileID:3,name:"selected-telegram.ipa",bytes:tgSize)
                downloaded.state="complete";downloaded.received=tgSize;downloaded.path=tgIPA.path
                telegram.downloads=[downloaded]
                state.updateJob(state.catalog.games[0]);let updateForm=state.formID
                let selectedTelegram=try await command("telegram_use",["id":downloaded.id])
                precondition(selectedTelegram.0==202)
                for _ in 0..<100 where state.readingIPA {try await Task.sleep(nanoseconds:30_000_000)}
                precondition(!state.readingIPA && state.error==nil && state.sourceVersion=="1.0" && state.sourceBuild=="1")
                precondition(state.editingID==fixture.id && state.formID != updateForm && state.catalog.games.count==1)
                precondition(state.catalog.games[0].locked && state.catalog.games[0].expiresAt==fixture.expiresAt)
                print("PASS: real downloaded IPA can be selected over HTTP for Update without replacing Game ID, lock, expiry or adding history")
                let catalogBeforeTelegramExport=try Data(contentsOf:store.file)
                let selectionResponse=try await command("telegram_select_ipa",["path":tgIPA.path]);precondition(selectionResponse.0==202)
                for _ in 0..<150 where telegram.preparingExport {try await Task.sleep(nanoseconds:20_000_000)}
                precondition(telegram.exportSelection?.version=="1.0" && telegram.exportSelection?.build=="1" && telegram.exportSelection?.path==tgIPA.path)
                let exportDTO=(try await fetch("/api/state")).1["telegram"] as! [String:Any]
                precondition((exportDTO["selection"] as? [String:Any])?["sha256"] as? String==telegram.exportSelection?.sha256)
                try await expectStatus("telegram_select_ipa",["path":"/etc/passwd"],400)
                try await expectStatus("telegram_send_ipa",["selectionID":telegram.exportSelection!.id,"sha256":telegram.exportSelection!.sha256,"confirmed":true],400)
                let catalogAfterTelegramExport=try Data(contentsOf:store.file)
                precondition(!telegram.uploading && telegram.uploads.isEmpty && catalogAfterTelegramExport==catalogBeforeTelegramExport)
                telegram.exportSelection=nil
                print("PASS: HTTP selects exactly one real Mac IPA for Telegram with Version/Build/hash, rejects unauthorized paths or unresolved sends, and preserves signing history and keys")
                let originalGame=state.catalog.games[0]
                var review=IPAReview(gameID:originalGame.id,gameName:originalGame.name,sourcePath:originalGame.outputPath,fileName:"mock-handoff.ipa",
                                     version:originalGame.signedVersion,build:originalGame.signedBuild,bundleID:originalGame.bundleID,buildID:originalGame.releaseID ?? "",bytes:16,sha256:"",builtAt:originalGame.builtAt)
                let folder=try IPAReviewService.directory(store.directory,id:review.id)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let mock=folder.appendingPathComponent(review.fileName)
                let mockData=Data("mock-handoff-only".utf8);try mockData.write(to:mock)
                review.sha256=try IPAReviewService.digest(mock)
                state.catalog.ipaReview=review;try state.persist()
                @MainActor func idle(_ target:StudioState) async throws {
                    for _ in 0..<100 where target.busy {try await Task.sleep(nanoseconds:20_000_000)}
                    precondition(!target.busy)
                }
                state.transporterAvailable={true};state.transporterMode={.verify}
                let permissionState:[String:Any]=["supported":true,"accessibility":false,"screenRecording":false,"capturePhase":"selecting","pickerSupported":true]
                state.transporterPermissions={permissionState}
                let notReady=control.snapshot()["review"] as! [String:Any]
                precondition(notReady["canVerify"] as? Bool==false && notReady["canDeliver"] as? Bool==false && notReady["canHandoff"] as? Bool==false)
                for action in ["new","sign","verify_review","deliver_review","transporter_setup"] {
                    let result=try await fetch("/api/action",body:["action":action,"commandID":UUID().uuidString,"reviewID":review.id,"formID":state.formID,"confirmed":true],origin:base,token:csrf)
                    precondition(result.0==409 && result.1["reloadRequired"] as? Bool==true && !state.busy && state.catalog.ipaReview?.id==review.id)
                }
                for revision in (2...RemoteControl.uiRevision+1) where revision != RemoteControl.uiRevision {
                    let result=try await fetch("/api/action",body:["action":"verify_review","uiRevision":revision,"commandID":UUID().uuidString,"reviewID":review.id,"confirmed":true],origin:base,token:csrf)
                    precondition(result.0==409 && !state.busy)
                }
                for action in ["handoff_review","upload_review"] {
                    let rejected=try await command(action,["reviewID":review.id,"confirmed":true,"safeModeConfirmed":true]);precondition(rejected.0==409)
                }
                precondition(state.catalog.games.count==1 && state.catalog.games[0].id==originalGame.id && state.catalog.ipaReview?.deliveryState=="ready")
                print("PASS: old/mismatched web revisions and legacy handoff/upload commands are rejected before changing state or opening Transporter")
                precondition(TransporterBridge.mode(from:NSNumber(value:0)) == .wait)
                precondition(TransporterBridge.mode(from:NSNumber(value:1)) == .automatic)
                precondition(TransporterBridge.mode(from:NSNumber(value:2)) == .verify)
                precondition(TransporterBridge.mode(from:true) == .unknown && TransporterBridge.mode(from:"2") == .unknown)
                do {try TransporterBridge.validate(.automatic,safeModeConfirmed:true);fatalError("automatic delivery allowed")}catch{}
                try Data("tampered".utf8).write(to:mock)
                do{_=try IPAReviewService.validate(review,game:originalGame,root:store.directory);fatalError("tampered review accepted")}catch{}
                try mockData.write(to:mock)
                let frozen=try IPAReviewService.validate(review,game:originalGame,root:store.directory);precondition(frozen==mock)
                print("PASS: automatic delivery mode is rejected; altered frozen IPA is rejected without any external application event")
                func expectStatus(_ action:String,_ body:[String:Any],_ expected:Int) async throws {
                    let result=try await command(action,body);precondition(result.0==expected)
                }
                // Fake driver: all HTTP/state/persistence guards run, no GUI or Apple network.
                state.transporterPreflight={}
                var probes=0
                state.transporterProbe={probes+=1;return "fixture probe succeeded without IPA"}
                try await expectStatus("verify_review",["reviewID":review.id,"confirmed":true],400)
                precondition(!state.busy && state.catalog.ipaReview?.deliveryState=="ready")
                var savedApple:TransporterCredentials?
                state.saveAppleCredentials={savedApple=$0}
                let appleBody:[String:Any]=["username":"fixture@example.invalid","password":"fixture-private-password","provider":"FixtureTeam","confirmed":true]
                var missingConsent=appleBody;missingConsent["confirmed"]=false
                try await expectStatus("apple_connection_save",missingConsent,400);precondition(savedApple==nil)
                try await expectStatus("apple_connection_save",appleBody,200)
                precondition(savedApple?.username=="fixture@example.invalid")
                let appleJSON=String(decoding:try JSONSerialization.data(withJSONObject:control.snapshot()),as:UTF8.self)
                precondition(!appleJSON.contains("fixture@example.invalid") && !appleJSON.contains("fixture-private-password"))
                precondition((control.snapshot()["review"] as! [String:Any])["canVerify"] as? Bool==true)
                try await expectStatus("transporter_probe",[:],202);try await idle(state)
                precondition(probes==1 && state.catalog.games.count==1 && state.catalog.ipaReview?.verification==nil)
                try await expectStatus("transporter_setup",[:],400)
                print("PASS: CLI requires explicit Apple connection consent, excludes credentials from snapshots and needs no GUI grants; version probe does not Verify/upload IPA")
                var verifications=0,deliveries=0
                state.transporterVerify={ticket,file,progress in
                    precondition(file==mock && ticket.sha256==review.sha256);verifications+=1;progress("fake verifying")
                    var output=TransporterCLIOutput(secrets:[])
                    output.line("WARNING: SDK version issue. Starting April 2027, iOS 27 SDK is required. (90725)")
                    output.line("No errors, 1 warnings, validating archive at './input.ipa'.");output.result.exitCode=0
                    return TransporterCLI.verificationResult(ticket,file:file,credentials:state.appleCredentials!,result:output.result)
                }
                state.transporterDeliver={ticket,file,_ in precondition(file==mock && ticket.verification?.allowsUpload==true);deliveries+=1}
                review.deliveryState="ready";state.catalog.ipaReview=review;try state.persist()
                let verifyUnconfirmed=try await command("verify_review",["reviewID":review.id]);precondition(verifyUnconfirmed.0==400 && verifications==0)
                let deliverBeforeVerify=try await command("deliver_review",["reviewID":review.id,"confirmed":true]);precondition(deliverBeforeVerify.0==400 && deliveries==0)
                let verifying=try await command("verify_review",["reviewID":review.id,"confirmed":true]);precondition(verifying.0==202);try await idle(state)
                precondition(verifications==1 && deliveries==0 && state.catalog.ipaReview?.deliveryState=="verified")
                let verified=state.catalog.ipaReview!.verification!
                let verifiedDTO=control.snapshot()["review"] as! [String:Any]
                precondition(verifiedDTO["canDeliver"] as? Bool==true && (verifiedDTO["verification"] as? [String:Any])?["warnings"] as? [String]==verified.warnings)
                let sameConnection=state.appleCredentials
                state.appleCredentials=try TransporterCredentials.validated(username:"changed@example.invalid",password:"changed-fixture",provider:"")
                precondition((control.snapshot()["review"] as! [String:Any])["canDeliver"] as? Bool==false)
                try await expectStatus("deliver_review",["reviewID":review.id,"verificationID":verified.id,"sha256":review.sha256,"confirmed":true,"warningsAccepted":true],400)
                state.appleCredentials=sameConnection
                let deliveryBody:[String:Any]=["reviewID":review.id,"verificationID":verified.id,"sha256":review.sha256,"confirmed":true,"warningsAccepted":true]
                var bad=deliveryBody;bad["warningsAccepted"]=false
                try await expectStatus("deliver_review",bad,400)
                bad=deliveryBody;bad["verificationID"]=UUID().uuidString;try await expectStatus("deliver_review",bad,400)
                bad=deliveryBody;bad["sha256"]="wrong";try await expectStatus("deliver_review",bad,400)
                bad=deliveryBody;bad["confirmed"]=false;try await expectStatus("deliver_review",bad,400)
                precondition(deliveries==0)
                try Data("tampered".utf8).write(to:mock)
                try await expectStatus("deliver_review",deliveryBody,202);try await idle(state)
                precondition(deliveries==0 && state.catalog.ipaReview?.deliveryState=="delivery_attention")
                try await expectStatus("deliver_review",deliveryBody,400)
                try mockData.write(to:mock)
                var approved=review;approved.verification=verified;approved.deliveryState="verified";state.catalog.ipaReview=approved;try state.persist()
                try await expectStatus("deliver_review",deliveryBody,202);try await idle(state)
                precondition(deliveries==1 && state.catalog.ipaReview?.deliveryState=="delivery_requested")
                try await expectStatus("deliver_review",deliveryBody,400);precondition(deliveries==1)
                print("PASS: Verify returns warnings without delivery; separate confirmation, warning acknowledgement, exact hash and verification ID required; ambiguous/repeated delivery blocked")
                var failureAttempts=0
                let uploadReport=TransporterDeliveryReport(errors:["Client configuration failed","fixture secondary detail"],warnings:["fixture warning"],exitCode:1)
                state.transporterDeliver={_,_,_ in failureAttempts+=1;throw TransporterDeliveryFailure(report:uploadReport)}
                state.catalog.ipaReview=approved;try state.persist()
                try await expectStatus("deliver_review",deliveryBody,202);try await idle(state)
                precondition(failureAttempts==1 && state.catalog.ipaReview?.deliveryReport==uploadReport && state.catalog.ipaReview?.deliveryState=="delivery_attention")
                let uploadDTO=(control.snapshot()["review"] as! [String:Any])["deliveryReport"] as! [String:Any]
                precondition(uploadDTO["errors"] as? [String]==uploadReport.errors && uploadDTO["warnings"] as? [String]==uploadReport.warnings && uploadDTO["exitCode"] as? Int==1)
                let failedReload=StudioState(signer:bridge,storeOverride:store,loadKeychain:false)
                precondition(failedReload.catalog.ipaReview?.deliveryReport==uploadReport)
                try await expectStatus("deliver_review",deliveryBody,400);precondition(failureAttempts==1)
                print("PASS: upload errors/warnings/exit code persist across restart and are exposed separately from passed Verify; ambiguous failure never retries")
                var statusQueries=0
                state.appleStatusQuery={_,_ in statusQueries+=1;return TransporterCLI.AppleStatus(state:"PROCESSING",details:["state: PROCESSING"])}
                try await expectStatus("check_upload_status",["reviewID":review.id,"deliveryID":"invalid"],400)
                precondition(statusQueries==0)
                let deliveryLookup=UUID().uuidString
                try await expectStatus("check_upload_status",["reviewID":review.id,"deliveryID":deliveryLookup],202);try await idle(state)
                precondition(statusQueries==1 && failureAttempts==1 && state.catalog.ipaReview?.deliveryState=="delivery_requested" && state.catalog.ipaReview?.deliveryReport?.appleStatus=="PROCESSING")
                precondition(state.catalog.ipaReview?.deliveryReport?.deliveryID==deliveryLookup)
                try await expectStatus("deliver_review",deliveryBody,400);precondition(failureAttempts==1)
                print("PASS: Apple status lookup is read-only, validates identifiers, preserves errors and never calls/retries upload; positive server status can reconcile an ambiguous CLI result")
                state.transporterVerify={ticket,file,_ in
                    var value=ticket.verification!;value.artifactSHA256=ticket.sha256;value.packagePath=file.path;value.state="failed";value.errors=["ERROR ITMS-TEST"];value.completedAt=Date();return value
                }
                state.catalog.ipaReview=review;try state.persist()
                try await expectStatus("verify_review",["reviewID":review.id,"confirmed":true],202);try await idle(state)
                precondition(state.catalog.ipaReview?.deliveryState=="verify_failed" && (control.snapshot()["review"] as! [String:Any])["canDeliver"] as? Bool==false)
                try await expectStatus("deliver_review",deliveryBody,400);precondition(deliveries==1)
                var legacy=verified;legacy.driver=nil;precondition(!legacy.allowsUpload)
                legacy.driver="transporter_gui_v1";precondition(!legacy.allowsUpload)
                legacy.driver="transporter_cli_v1";precondition(!legacy.allowsUpload)
                approved.deliveryState="delivering";state.catalog.ipaReview=approved;try state.persist()
                let interrupted=StudioState(signer:bridge,storeOverride:store,loadKeychain:false)
                precondition(interrupted.catalog.ipaReview?.deliveryState=="delivery_attention")
                print("PASS: failed/legacy verification cannot unlock delivery; restart never resumes an interrupted upload")
                let snapshotBeforeSession=state.catalog.games[0]
                for action in ["new","edit","select_input"] {
                    state.catalog.ipaReview=approved;try state.persist()
                    let body:[String:Any]=action=="edit" ? ["gameID":originalGame.id]:action=="select_input" ? ["path":downloaded.path]:[:]
                    let response=try await command(action,body);precondition([200,202].contains(response.0))
                    for _ in 0..<100 where state.readingIPA {try await Task.sleep(nanoseconds:20_000_000)}
                    precondition(state.catalog.ipaReview==nil && (try? store.load().ipaReview)==nil && FileManager.default.fileExists(atPath:mock.path))
                    try await expectStatus("deliver_review",deliveryBody,400)
                }
                state.catalog.ipaReview=approved;state.gameName="fixture";state.catalog.settings.identity="";state.runJob(remote:true)
                precondition(state.catalog.ipaReview==nil);try await idle(state)
                let afterSession=state.catalog.games[0]
                precondition(afterSession.id==snapshotBeforeSession.id && afterSession.locked==snapshotBeforeSession.locked && afterSession.expiresAt==snapshotBeforeSession.expiresAt && deliveries==1)
                print("PASS: new/update/input/signing clear stale IPA review on disk immediately, reject old confirmations, keep frozen file, game ID/key/expiry unchanged even when signing fails")
                let unconfirmedDelete=try await command("delete",["gameID":originalGame.id]);precondition(unconfirmedDelete.0==400 && !state.catalog.games[0].deleted)
                let confirmedDelete=try await command("delete",["gameID":originalGame.id,"confirmed":true]);precondition([200,202].contains(confirmedDelete.0));try await idle(state)
                let tombstone=try store.load().games[0]
                precondition(tombstone.id==originalGame.id && tombstone.deleted && tombstone.locked && tombstone.expiresAt==originalGame.expiresAt)
                state.catalog.ipaReview?.deliveryState="ready";try state.persist()
                let revoked=try await command("handoff_review",["reviewID":review.id,"confirmed":true]);precondition(revoked.0==409)
                print("PASS: confirmed deletion hides and locks fixture game, preserves its ID, and blocks its old Transporter review")
                let cleanupRoot=fileRoot.appendingPathComponent("Cleanup")
                try FileManager.default.createDirectory(at:cleanupRoot,withIntermediateDirectories:true)
                let oldIPA=cleanupRoot.appendingPathComponent("old.ipa"),latestIPA=cleanupRoot.appendingPathComponent("latest.ipa")
                try Data("old".utf8).write(to:oldIPA);try Data("latest".utf8).write(to:latestIPA)
                var kept=StudioGame.make(name:"Cleanup retained",bundleID:"vn.cleanup.fixture");kept.recordSuccessfulBuild(version:"1",build:"1",output:latestIPA.path);state.catalog.games.append(kept)
                state.catalog.settings.outputDirectory=cleanupRoot.path
                let retainedIDs=state.catalog.games.map(\.id),retainedReview=state.catalog.ipaReview?.id
                let catalogBytes=try Data(contentsOf:store.directory.appendingPathComponent("catalog.json"))
                let fixtureTrash=fileRoot.appendingPathComponent("FixtureTrash");try FileManager.default.createDirectory(at:fixtureTrash,withIntermediateDirectories:true)
                var moved:[String]=[]
                state.cleanupTrash={file in
                    precondition(file.path.hasPrefix(fileRoot.path+"/") || file.path.hasPrefix(store.directory.path+"/"),"Only disposable fixture paths may be moved by this test")
                    try FileManager.default.moveItem(at:file,to:fixtureTrash.appendingPathComponent(UUID().uuidString+"-"+file.lastPathComponent));moved.append(file.path)
                }
                state.telegram.working=true;let downloading=try await command("cleanup_auto");precondition(downloading.0==400);state.telegram.working=false
                state.busy=true;let busyCleanup=try await command("cleanup_auto");precondition(busyCleanup.0==409);state.busy=false
                var oldDownload=TelegramDownload(chatID:1,messageID:1,remoteID:"old-fixture",fileID:1,name:"old.ipa",bytes:3);oldDownload.path=oldIPA.path;oldDownload.state="complete"
                var retainedDownload=TelegramDownload(chatID:1,messageID:2,remoteID:"retained-fixture",fileID:2,name:"latest.ipa",bytes:6);retainedDownload.path=latestIPA.path;retainedDownload.state="complete"
                var pausedDownload=TelegramDownload(chatID:1,messageID:3,remoteID:"paused-fixture",fileID:3,name:"paused.ipa",bytes:9);pausedDownload.state="paused";telegram.downloads=[oldDownload,retainedDownload,pausedDownload]
                state.append("Disposable progress fixture");state.error="Disposable error"
                let cleanupID=UUID().uuidString
                let cleaned=try await command("cleanup_auto",id:cleanupID);precondition(cleaned.0==202)
                for _ in 0..<80 {if !state.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
                precondition(!state.busy && state.error==nil && state.logs.isEmpty)
                precondition(telegram.downloads.map(\.id)==[pausedDownload.id])
                let downloadRestart=TelegramService(root:telegram.root,downloadRoot:telegram.downloadRoot,loadSecrets:false)
                precondition(downloadRestart.downloads.map(\.id)==[pausedDownload.id])
                let telegramAfter=(try await fetch("/api/state")).1["telegram"] as! [String:Any]
                precondition((telegramAfter["downloads"] as! [[String:Any]]).count==1)

                precondition(moved.contains(oldIPA.path) && !moved.contains(latestIPA.path) && FileManager.default.fileExists(atPath:latestIPA.path))
                let moves=moved.count;_=try await command("cleanup_auto",id:cleanupID);precondition(moved.count==moves)
                precondition(state.catalog.games.map(\.id)==retainedIDs && state.catalog.ipaReview?.id==retainedReview)
                let afterCleanup=try Data(contentsOf:store.directory.appendingPathComponent("catalog.json"));precondition(afterCleanup==catalogBytes)
                print("PASS: one automatic cleanup command moves only stale fixture IPAs, preserves latest/history/review, clears displayed progress and completed Telegram rows persistently (including protected files), blocks active work and ignores command replay")
                var download=TelegramDownload(chatID:1,messageID:1,remoteID:"fixture",fileID:1,name:"old.ipa",bytes:3);download.path=oldIPA.path;download.state="complete";telegram.downloads=[download]
                let removedDownload=try telegram.clearFinishedDownloads(cleanedPaths:[oldIPA.path]);precondition(removedDownload==1 && telegram.downloads.isEmpty)
                state.catalog.settings.outputDirectory="/"
                _=try await command("cleanup_auto")
                for _ in 0..<80 {if !state.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
                precondition(state.error==nil && state.cleanupMessage.contains("quá rộng") && moved.count==moves)
                print("PASS: broad filesystem roots are skipped and reported; completed Telegram rows disappear from both HTTP snapshots and persisted download history")
                // The configured output can be a broad Downloads folder. Its
                // dedicated GameAccess child must still be cleaned independently.
                let defaultOutput=state.cleanupDefaultOutputDirectory
                try FileManager.default.createDirectory(at:defaultOutput,withIntermediateDirectories:true)
                let defaultOld=defaultOutput.appendingPathComponent("old-in-gameaccess.ipa")
                try Data("old GameAccess output".utf8).write(to:defaultOld)
                let defaultLatest=defaultOutput.appendingPathComponent("latest-in-gameaccess.ipa")
                try FileManager.default.copyItem(at:directory.appendingPathComponent("telegram-fixture.ipa"),to:defaultLatest)
                var defaultGame=StudioGame.make(name:"Default output retained",bundleID:"vn.gameaccess.fixture")
                defaultGame.recordSuccessfulBuild(version:"1.0",build:"1",output:defaultLatest.path)
                state.catalog.games.append(defaultGame)
                let retiredFolder=try IPAReviewService.directory(store.directory,id:UUID().uuidString)
                try FileManager.default.createDirectory(at:retiredFolder,withIntermediateDirectories:true)
                let retired=retiredFolder.appendingPathComponent("retired.ipa")
                try Data("old snapshot".utf8).write(to:retired)
                let activeReview=try IPAReviewService.prepare(defaultGame,root:store.directory)
                let active=try IPAReviewService.file(activeReview,root:store.directory)
                state.catalog.ipaReview=activeReview
                let defaultInput=defaultOutput.appendingPathComponent("input-in-gameaccess.ipa")
                try Data("idle signing input".utf8).write(to:defaultInput)
                let hiddenFolder=defaultOutput.appendingPathComponent(".previous")
                try FileManager.default.createDirectory(at:hiddenFolder,withIntermediateDirectories:true)
                let hiddenIPA=hiddenFolder.appendingPathComponent("stale.ipa")
                try Data("stale hidden export".utf8).write(to:hiddenIPA)
                state.acceptInput(defaultInput,info:IPAMetadata(version:"1.0",build:"1"),displayPath:defaultInput.path)
                state.section="sign";let preCleanupForm=state.formID
                telegram.exportSelection=TelegramFileSelection(path:defaultInput.path,fileName:defaultInput.lastPathComponent,bytes:18,sha256:"fixture",version:"1.0",build:"1")
                state.catalog.settings.outputDirectory=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
                try state.persist()
                let beforeDefaultCleanup=try Data(contentsOf:store.file)
                telegram.working=true;telegram.loadingSavedConnection=true
                precondition(telegram.pending && !state.maintenanceBlocked)
                _ = try await command("cleanup_auto");try await idle(state)
                telegram.working=false;telegram.loadingSavedConnection=false
                precondition(state.error==nil && moved.contains(defaultOld.path) && moved.contains(retired.path))
                precondition(!FileManager.default.fileExists(atPath:defaultOld.path) && !FileManager.default.fileExists(atPath:retired.path))
                precondition(!FileManager.default.fileExists(atPath:defaultLatest.path) && moved.contains(defaultLatest.path))
                precondition(moved.contains(defaultInput.path) && moved.contains(hiddenIPA.path) && state.ipaPath.isEmpty && state.formID != preCleanupForm && telegram.exportSelection==nil)
                let cleanedDraft=try JSONDecoder().decode(SigningDraft.self,from:Data(contentsOf:store.directory.appendingPathComponent("signing-draft.json")))
                precondition(!cleanedDraft.active && cleanedDraft.inputPath.isEmpty)
                precondition(FileManager.default.fileExists(atPath:active.path) && !moved.contains(active.path))
                precondition(state.catalog.ipaReview?.id==activeReview.id && (try? Data(contentsOf:store.file))==beforeDefaultCleanup)
                precondition(state.cleanupMessage.contains(defaultOutput.path) && state.cleanupMessage.contains("quá rộng"))
                _ = try await command("review_ipa",["gameID":defaultGame.id]);try await idle(state)
                precondition(state.catalog.ipaReview?.id==activeReview.id && state.error==nil && FileManager.default.fileExists(atPath:active.path))
                print("PASS: dedicated GameAccess folder clears latest exports, idle input and hidden IPA; signing draft/Telegram selection reset, frozen ready review reopens after source removal, outside latest/history/key metadata remain unchanged")
                precondition(NSApplication.shared.activationPolicy() == .accessory && NSApplication.shared.windows.isEmpty)
                var loginEnabled=false;state.backgroundLogin={loginEnabled=$0};state.backgroundStatus={["mode":"background","loginStatus":loginEnabled ? "enabled":"disabled","signing":["stable":true,"name":"Fixture certificate"]]}
                let login=try await command("background_login",["enabled":true]);precondition(login.0==200 && loginEnabled)
                let serviceDTO=(try await fetch("/api/state")).1["service"] as! [String:Any];precondition(serviceDTO["mode"] as? String=="background" && serviceDTO["loginStatus"] as? String=="enabled")
                let unknownPermission=try await command("open_mac_permission",["permission":"arbitrary"]);precondition(unknownPermission.0==400)
                for (action,extra) in [("telegram_auth",["phase":"code","value":"fixture-only"]),("telegram_connect",["apiID":"0","apiHash":"invalid"])] {
                    let rejectedAuth=try await command(action,extra);precondition(rejectedAuth.0==400)
                }
                print("PASS: service stays accessory with no app windows; web controls injected login item and rejects unknown permission/auth requests")
                var verificationCalls=0,writtenSecret=""
                state.catalog.settings.apiURL="http://127.0.0.1:8792";state.apiKey="fixture-existing-admin-secret-123456789"
                state.verifyWebSetup={input in verificationCalls+=1;return try APIClient(origin:input.origin,secret:input.adminKey)};state.writeWebAdminSecret={writtenSecret=$0}
                let noConsent=try await command("settings_save",["origin":"http://127.0.0.1:8792","secret":"fixture-new-admin-secret-123456789"]);precondition(noConsent.0==400 && verificationCalls==0 && writtenSecret.isEmpty)
                let exfil=try await command("settings_save",["origin":"https://other.example","confirmed":true]);precondition(exfil.0==400 && verificationCalls==0)
                let configured=try await command("settings_save",["origin":"http://127.0.0.1:8792","secret":"fixture-new-admin-secret-123456789","confirmed":true]);precondition(configured.0==202)
                for _ in 0..<80 {if !state.busy{break};try await Task.sleep(nanoseconds:50_000_000)}
                precondition(verificationCalls==1 && writtenSecret=="fixture-new-admin-secret-123456789" && state.apiKey==writtenSecret)
                let configSnapshot=String(decoding:try await fetch("/api/state").2,as:UTF8.self);precondition(!configSnapshot.contains("fixture-new-admin-secret-123456789") && !configSnapshot.contains("fixture-existing-admin-secret-123456789"))
                print("PASS: backend settings require explicit destination consent and a fresh key on origin changes, verify before saving, and never expose the key")
                let draftStore=try CatalogStore(directory:directory.appendingPathComponent("DraftFixture"))
                let draftState=StudioState(signer:bridge,storeOverride:draftStore,loadKeychain:false)
                let source=directory.appendingPathComponent("telegram-fixture.ipa"),stamp=try SigningDraft.stamp(source)
                let originalDraftGame=StudioGame.make(name:"Draft game",bundleID:"vn.gameaccess.fixture");draftState.catalog.games=[originalDraftGame]
                let draft=SigningDraft(active:true,gameID:originalDraftGame.id,name:"Draft restored",inputPath:source.path,inputBytes:stamp.0,inputModified:stamp.1,version:"3.1",build:"310",identity:"-",profile:"",outputDirectory:fileRoot.path,outputFileName:"Restored.ipa",options:SigningOptions(),files:[],inject:false,manage:true)
                try await draftState.restoreSigningDraft(draft)
                precondition(draftState.editingID==originalDraftGame.id && draftState.catalog.games.count==1 && draftState.appVersionInput=="3.1" && draftState.appBuildInput=="310" && draftState.outputFileName=="Restored.ipa")
                let encodedDraft=try JSONEncoder().encode(SigningDraft.capture(draftState));precondition(!String(decoding:encodedDraft,as:UTF8.self).contains("fixture-new-admin-secret-123456789"))
                var staleDraft=draft;staleDraft.inputBytes+=1
                do{try await draftState.restoreSigningDraft(staleDraft);precondition(false,"Changed source accepted")}catch{}
                precondition(draftState.catalog.games.map(\.id)==[originalDraftGame.id] && !draftState.restoringDraft)
                print("PASS: unfinished signing form restores source/Version/Build/preset and same game ID; changed inputs reject, draft excludes credentials")
                // Every IPA here is synthetic, signed ad-hoc and kept inside the
                // disposable test roots. No Apple request or Keychain access.
                @MainActor func makeDeliveryFixture(_ name:String,_ first:Int)throws->StudioGame {
                    var game=StudioGame.make(name:name,bundleID:"vn.gameaccess.fixture")
                    let folder=fileRoot.appendingPathComponent("Batch-"+String(first))
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    var artifacts:[SignedArtifact]=[]
                    for offset in 0..<5 {
                        let build=String(first+offset),output=folder.appendingPathComponent("Fixture-b"+build+".ipa")
                        let package=try IPAPackage.extract(directory.appendingPathComponent("telegram-fixture.ipa"),into:folder.appendingPathComponent("Expanded-"+build))
                        var info=package.info;info["CFBundleVersion"]=build;info["CFBundleShortVersionString"]="1.0"
                        try PropertyListSerialization.data(fromPropertyList:info,format:.xml,options:0).write(to:package.app.appendingPathComponent("Info.plist"))
                        _ = try Command.require("/usr/bin/codesign",["--force","--sign","-",package.app.path])
                        try package.export(output)
                        game.recordSuccessfulBuild(version:"1.0",build:build,output:output.path)
                        artifacts.append(SignedArtifact(id:game.releaseID!,version:"1.0",build:build,bundleID:game.bundleID,outputPath:output.path,builtAt:game.builtAt!))
                    }
                    game.signedArtifacts=artifacts;game.locked=true
                    return game
                }
                @MainActor func waitDelivery() async throws {
                    for _ in 0..<1000 where state.operationActive {try await Task.sleep(nanoseconds:20_000_000)}
                    precondition(!state.operationActive,"Batch did not settle")
                }
                @MainActor func uploadManifest(_ batch:IPADeliveryBatch)->[[String:Any]] {
                    batch.deliverable(credentialID:state.appleCredentials!.id).map{["reviewID":$0.id,"verificationID":batch.authorizationID($0,credentialID:state.appleCredentials!.id)!,"sha256":$0.sha256]}
                }
                let batchCredentials=try TransporterCredentials.validated(username:"batch@example.batchInvalid",password:"batch-fixture-app-password",provider:"")
                state.appleCredentials=batchCredentials;state.loadingAppleConnection=false
                state.transporterPreflight={};state.transporterAvailable={true}
                state.signingGameKey={_,_ in fatalError("Delivery must not read/create/change game keys")}
                var verifiedBuilds:[String]=[],deliveredBuilds:[String]=[],failedBuild:String?,failedVerifyBuild:String?
                state.transporterVerify={ticket,file,_ in
                    verifiedBuilds.append(ticket.build)
                    precondition((try? IPAReviewService.digest(file))==ticket.sha256)
                    var verified=ticket.verification!;verified.state="passed";verified.completedAt=Date();verified.packagePath=file.path
                    verified.driver=TransporterCLI.driver;verified.credentialID=batchCredentials.id;verified.warnings=["Fixture warning for Build "+ticket.build]
                    if ticket.build==failedVerifyBuild {verified.state="failed";verified.errors=["Fixture Verify failed"]}
                    return verified
                }
                state.transporterDeliver={ticket,file,_ in
                    deliveredBuilds.append(ticket.build)
                    precondition((try? IPAReviewService.digest(file))==ticket.sha256)
                    if ticket.build==failedBuild {throw TransporterDeliveryFailure(report:TransporterDeliveryReport(errors:["Fixture delivery failed"],exitCode:1))}
                }
                let deliveryGame=try makeDeliveryFixture("Five build delivery",100)
                state.catalog.games.append(deliveryGame)
                var already=try IPAReviewService.prepare(deliveryGame,root:store.directory)
                already.deliveryState="delivery_requested";already.handedOffAt=Date();already.deliveryReport=TransporterDeliveryReport(exitCode:0)
                state.catalog.ipaReview=already;try state.persist()
                let immutableBefore=state.catalog.games.map{($0.id,$0.builtAt,$0.expiresAt,$0.locked)}
                _ = try await command("prepare_delivery_batch",["gameID":deliveryGame.id]);try await waitDelivery()
                var queue=state.catalog.games.first(where:{$0.id==deliveryGame.id})!.deliveryBatch!
                let queueID=queue.id
                precondition(queue.matches(deliveryGame) && queue.uploadedCount==1 && queue.reviews.last?.id==already.id)
                let lastArtifact=deliveryGame.signedArtifacts!.last!
                _ = try await command("review_ipa",["gameID":deliveryGame.id,"artifactID":lastArtifact.id]);try await waitDelivery()
                precondition(state.catalog.ipaReview?.id==already.id && state.catalog.ipaReview?.deliveryState=="delivery_requested")
                _ = try await command("select_delivery_review",["gameID":deliveryGame.id,"batchID":queueID,"reviewID":queue.reviews[0].id])
                try await expectStatus("verify_review",["reviewID":queue.reviews[0].id,"confirmed":true],400)
                try await expectStatus("verify_delivery_batch",["gameID":deliveryGame.id,"batchID":queueID],400)
                let verifyBatch=try await command("verify_delivery_batch",["gameID":deliveryGame.id,"batchID":queueID,"confirmed":true]);precondition(verifyBatch.0==202)
                let concurrent=try await command("new");precondition(concurrent.0==409)
                try await waitDelivery()
                precondition(verifiedBuilds==["103"] && deliveredBuilds.isEmpty,"Representative calls=\(verifiedBuilds), failure=\(state.error ?? "none")")
                queue=state.catalog.games.first(where:{$0.id==deliveryGame.id})!.deliveryBatch!
                let manifest=uploadManifest(queue)
                precondition(manifest.count==4 && queue.reviews.last?.deliveryState=="delivery_requested")
                let payload:[String:Any]=["gameID":deliveryGame.id,"batchID":queueID,"manifest":manifest,"confirmed":true,"warningsAccepted":true]
                var batchInvalid=payload;batchInvalid["confirmed"]=false;try await expectStatus("deliver_delivery_batch",batchInvalid,400)
                batchInvalid=payload;batchInvalid["warningsAccepted"]=false;try await expectStatus("deliver_delivery_batch",batchInvalid,400)
                batchInvalid=payload;batchInvalid["manifest"]=Array(manifest.dropLast());try await expectStatus("deliver_delivery_batch",batchInvalid,400)
                var changed=manifest;changed[0]["sha256"]=String(repeating:"0",count:64);batchInvalid=payload;batchInvalid["manifest"]=changed;try await expectStatus("deliver_delivery_batch",batchInvalid,400)
                let batchCommand=UUID().uuidString
                _ = try await command("deliver_delivery_batch",payload,id:batchCommand);try await waitDelivery()
                precondition(deliveredBuilds==["100","101","102","103"])
                queue=state.catalog.games.first(where:{$0.id==deliveryGame.id})!.deliveryBatch!
                precondition(queue.uploadedCount==5 && queue.unattempted.isEmpty)
                _ = try await command("deliver_delivery_batch",payload,id:batchCommand)
                try await expectStatus("deliver_delivery_batch",payload,400)
                precondition(deliveredBuilds.count==4)
                let restoredDelivery=StudioState(signer:bridge,storeOverride:store,loadKeychain:false)
                precondition(restoredDelivery.catalog.games.first(where:{$0.id==deliveryGame.id})?.deliveryBatch?.uploadedCount==5)
                _ = try await command("new")
                _ = try await command("prepare_delivery_batch",["gameID":deliveryGame.id]);try await waitDelivery()
                precondition(state.catalog.games.first(where:{$0.id==deliveryGame.id})?.deliveryBatch?.id==queueID)
                let immutableAfter=state.catalog.games.map{($0.id,$0.builtAt,$0.expiresAt,$0.locked)}
                precondition(immutableBefore.count==immutableAfter.count && zip(immutableBefore,immutableAfter).allSatisfy{a,b in a.0==b.0 && a.1==b.1 && a.2==b.2 && a.3==b.3})
                print("PASS: batch preparation keeps the already-uploaded last Build; one representative Verify covers four pending clones; exact four-item confirmation, warning acceptance, hash/receipt guards, replay protection and persistent per-game results; no key/history changes")
                let partialGame=try makeDeliveryFixture("Partial batch delivery",200)
                state.catalog.games.append(partialGame);try state.persist()
                _ = try await command("prepare_delivery_batch",["gameID":partialGame.id]);try await waitDelivery()
                var partialQueue=state.catalog.games.first(where:{$0.id==partialGame.id})!.deliveryBatch!
                _ = try await command("verify_delivery_batch",["gameID":partialGame.id,"batchID":partialQueue.id,"confirmed":true]);try await waitDelivery()
                failedBuild="201"
                _ = try await command("deliver_delivery_batch",["gameID":partialGame.id,"batchID":partialQueue.id,"manifest":uploadManifest(state.catalog.games.first(where:{$0.id==partialGame.id})!.deliveryBatch!),"confirmed":true,"warningsAccepted":true]);try await waitDelivery()
                partialQueue=state.catalog.games.first(where:{$0.id==partialGame.id})!.deliveryBatch!
                precondition(partialQueue.uploadedCount==1 && partialQueue.uncertainCount==1 && partialQueue.deliverable(credentialID:batchCredentials.id).map(\.build)==["202","203","204"])
                precondition(deliveredBuilds.suffix(2)==["200","201"] && !deliveredBuilds.contains("202"))
                failedBuild=nil
                _ = try await command("deliver_delivery_batch",["gameID":partialGame.id,"batchID":partialQueue.id,"manifest":uploadManifest(partialQueue),"confirmed":true,"warningsAccepted":true]);try await waitDelivery()
                partialQueue=state.catalog.games.first(where:{$0.id==partialGame.id})!.deliveryBatch!
                precondition(partialQueue.uploadedCount==4 && partialQueue.uncertainCount==1 && deliveredBuilds.filter{$0=="200"}.count==1 && deliveredBuilds.filter{$0=="201"}.count==1 && deliveredBuilds.suffix(3)==["202","203","204"])
                let retainedFrozen=try partialQueue.reviews.map{try IPAReviewService.file($0,root:store.directory)}
                _ = try await command("cleanup_auto");try await waitDelivery()
                precondition(retainedFrozen.allSatisfy{FileManager.default.fileExists(atPath:$0.path)})
                let partialIndex=state.catalog.games.firstIndex(where:{$0.id==partialGame.id})!
                state.catalog.games[partialIndex].deliveryBatch?.operation="delivering"
                state.catalog.games[partialIndex].deliveryBatch?.reviews[1].deliveryState="delivering"
                state.catalog.ipaReview=state.catalog.games[partialIndex].deliveryBatch?.reviews[1];try state.persist()
                let interruptedBatch=StudioState(signer:bridge,storeOverride:store,loadKeychain:false)
                let restoredPartial=interruptedBatch.catalog.games.first(where:{$0.id==partialGame.id})!.deliveryBatch!
                precondition(restoredPartial.operation==nil && restoredPartial.reviews[1].deliveryState=="delivery_attention" && restoredPartial.uploadedCount==4 && !interruptedBatch.operationActive)
                print("PASS: upload failure stops the batch, later explicit confirmation sends only never-attempted items; uncertain/sent Builds never retry, pending frozen files survive cleanup and restart does not resume")
                let fullGame=try makeDeliveryFixture("Complete batch delivery",300)
                state.catalog.games.append(fullGame);try state.persist()
                _ = try await command("prepare_delivery_batch",["gameID":fullGame.id]);try await waitDelivery()
                let fullQueue=state.catalog.games.first(where:{$0.id==fullGame.id})!.deliveryBatch!
                failedVerifyBuild="304"
                _ = try await command("verify_delivery_batch",["gameID":fullGame.id,"batchID":fullQueue.id,"confirmed":true]);try await waitDelivery()
                let failedFull=state.catalog.games.first(where:{$0.id==fullGame.id})!.deliveryBatch!
                precondition(failedFull.reviews[4].deliveryState=="verify_failed" && failedFull.deliverable(credentialID:batchCredentials.id).isEmpty)
                precondition(!verifiedBuilds.contains("303") && !deliveredBuilds.contains("300"))
                failedVerifyBuild=nil
                _ = try await command("verify_delivery_batch",["gameID":fullGame.id,"batchID":fullQueue.id,"confirmed":true]);try await waitDelivery()
                let verifiedFull=state.catalog.games.first(where:{$0.id==fullGame.id})!.deliveryBatch!
                precondition(verifiedFull.deliverable(credentialID:batchCredentials.id).count==5)
                precondition(verifiedFull.reviews.filter{$0.verification != nil}.count==1 && verifiedFull.sharedVerification(credentialID:batchCredentials.id) != nil)
                var tampered=verifiedFull;tampered.reviews[0].sha256=String(repeating:"0",count:64)
                precondition(tampered.sharedVerification(credentialID:batchCredentials.id)==nil && tampered.deliverable(credentialID:batchCredentials.id).isEmpty)
                tampered=verifiedFull;tampered.approval?.verificationID=UUID().uuidString
                precondition(tampered.sharedVerification(credentialID:batchCredentials.id)==nil)
                precondition(verifiedFull.deliverable(credentialID:"different-account").isEmpty)
                let restoredProof=StudioState(signer:bridge,storeOverride:store,loadKeychain:false).catalog.games.first(where:{$0.id==fullGame.id})!.deliveryBatch!
                precondition(restoredProof.sharedVerification(credentialID:batchCredentials.id) != nil)
                _ = try await command("deliver_delivery_batch",["gameID":fullGame.id,"batchID":fullQueue.id,"manifest":uploadManifest(verifiedFull),"confirmed":true,"warningsAccepted":true]);try await waitDelivery()
                precondition(deliveredBuilds.suffix(5)==["300","301","302","303","304"] && verifiedBuilds.filter{$0=="300"}.isEmpty && verifiedBuilds.filter{$0=="304"}.count==2 && verifiedBuilds.suffix(2)==["304","304"])
                precondition(state.catalog.games.filter{$0.id==fullGame.id}.count==1 && state.catalog.games.first(where:{$0.id==fullGame.id})?.deliveryBatch?.uploadedCount==5)
                print("PASS: fresh five-IPA batch Verifies exactly one representative, waits for one separate confirmed manifest, and sends all five in ascending Build order with one game identity")
                let mismatchGame=try makeDeliveryFixture("Changed content must reject shared Verify",400)
                let changedArtifact=mismatchGame.signedArtifacts![1]
                let changedPackage=try IPAPackage.extract(URL(fileURLWithPath:changedArtifact.outputPath),into:fileRoot.appendingPathComponent("Changed-clone"))
                try Data("different content".utf8).write(to:changedPackage.app.appendingPathComponent("Changed.txt"))
                _ = try Command.require("/usr/bin/codesign",["--force","--sign","-",changedPackage.app.path])
                try FileManager.default.removeItem(atPath:changedArtifact.outputPath)
                try changedPackage.export(URL(fileURLWithPath:changedArtifact.outputPath))
                state.catalog.games.append(mismatchGame);try state.persist()
                _ = try await command("prepare_delivery_batch",["gameID":mismatchGame.id]);try await waitDelivery()
                let mismatchQueue=state.catalog.games.first(where:{$0.id==mismatchGame.id})!.deliveryBatch!
                let callsBeforeMismatch=verifiedBuilds.count,uploadsBeforeMismatch=deliveredBuilds.count
                _ = try await command("verify_delivery_batch",["gameID":mismatchGame.id,"batchID":mismatchQueue.id,"confirmed":true]);try await waitDelivery()
                precondition(verifiedBuilds.count==callsBeforeMismatch && deliveredBuilds.count==uploadsBeforeMismatch && state.error?.contains("nội dung khác")==true)
                precondition(state.catalog.games.first(where:{$0.id==mismatchGame.id})!.deliveryBatch!.approval==nil)
                // Reuse a real successful representative receipt without another
                // Apple call; no per-member receipts are invented.
                let reuseGame=try makeDeliveryFixture("Reuse verified representative",500)
                state.catalog.games.append(reuseGame);try state.persist()
                _ = try await command("prepare_delivery_batch",["gameID":reuseGame.id]);try await waitDelivery()
                let reuseIndex=state.catalog.games.firstIndex(where:{$0.id==reuseGame.id})!
                var reuseTicket=state.catalog.games[reuseIndex].deliveryBatch!.reviews[4]
                var reuseReceipt=TransporterVerification(artifactSHA256:reuseTicket.sha256)
                reuseReceipt.state="passed";reuseReceipt.completedAt=Date();reuseReceipt.driver=TransporterCLI.driver;reuseReceipt.credentialID=batchCredentials.id
                reuseReceipt.packagePath=try IPAReviewService.file(reuseTicket,root:store.directory).path
                reuseTicket.verification=reuseReceipt;reuseTicket.deliveryState="delivery_requested";reuseTicket.handedOffAt=Date();reuseTicket.deliveryReport=TransporterDeliveryReport(exitCode:0)
                state.catalog.games[reuseIndex].deliveryBatch!.reviews[4]=reuseTicket;try state.persist()
                let callsBeforeReuse=verifiedBuilds.count
                _ = try await command("verify_delivery_batch",["gameID":reuseGame.id,"batchID":state.catalog.games[reuseIndex].deliveryBatch!.id,"confirmed":true]);try await waitDelivery()
                precondition(verifiedBuilds.count==callsBeforeReuse && state.catalog.games[reuseIndex].deliveryBatch!.deliverable(credentialID:batchCredentials.id).count==4)
                print("PASS: representative proof persists and binds exact hashes/account/receipt; altered clone rejected before Apple; successful receipt reused without a new Verify")
                print("Remote workflow: 32 integration groups passed; no real games, Apple uploads, Keychain, login items or user files changed")
                try? FileManager.default.removeItem(at:fileRoot)
                exit(0)
            }catch{try? FileManager.default.removeItem(at:fileRoot);fputs("Remote workflow failed: \(error.localizedDescription)\n",stderr);exit(1)}
        }
    }
}
#endif
