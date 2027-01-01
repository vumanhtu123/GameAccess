import Foundation

// Test failures exit normally instead of triggering macOS Crash Reporter.
private func precondition(_ value:@autoclosure()->Bool,_ message:@autoclosure()->String="",file:StaticString=#fileID,line:UInt=#line) {
    if !value(){fputs("TEST FAILED: \(file):\(line) \(message())\n",stderr);exit(1)}
}
private func fatalError(_ message:String,file:StaticString=#fileID,line:UInt=#line)->Never {
    fputs("TEST FAILED: \(file):\(line) \(message)\n",stderr);exit(1)
}


@MainActor final class FakeTelegram:TelegramTransport {
    var update:(([String:Any])->Void)?
    var message:[String:Any]=[:]
    var file:[String:Any]=[:]
    var targetID:Int64=456
    var senderID:Int64=123
    var resolvedName="fixtureuser"
    var sendThrows=false
    var protected=false
    var calls:[[String:Any]]=[]
    func request(_ input:[String:Any]) async throws ->[String:Any] {
        calls.append(input)
        switch input["@type"] as? String {
        case "getMessageLinkInfo":return ["message":message]
        case "getMessage":return message
        case "getMessageProperties":return ["can_be_saved": !protected]
        case "getFile","downloadFile":return file
        case "getAuthorizationState":return ["@type":"authorizationStateWaitPhoneNumber"]
        case "setAuthenticationPhoneNumber","checkAuthenticationCode","checkAuthenticationPassword","setAuthenticationEmailAddress","checkAuthenticationEmailCode":return ["@type":"ok"]
        case "cancelDownloadFile":return ["@type":"ok"]
        case "getMe":return ["id":senderID,"is_premium":false]
        case "searchPublicChat":resolvedName=input["username"] as? String ?? "";return ["id":targetID,"title":"Fixture Recipient","type":["@type":"chatTypePrivate","user_id":targetID]]
        case "getUser":return ["id":targetID,"usernames":["active_usernames":[resolvedName]]]
        case "sendMessage":
            if sendThrows {throw StudioError("Fixture connection lost after submitting")}
            return ["id":Int64(-999),"chat_id":targetID,"sending_state":["@type":"messageSendingStatePending"],"content":["@type":"messageDocument","document":["document":["id":77]]]]
        case "createPrivateChat":return ["id":123]
        case "getChatHistory":return ["messages":[message]]
        default:throw StudioError("Unexpected test Telegram request")
        }
    }
    func close(){}
}
@main struct TelegramTests {
    @MainActor static func main() async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1]).resolvingSymlinksInPath()
        let download=root.appendingPathComponent("Downloads"),fake=FakeTelegram()
        let service=TelegramService(root:root.appendingPathComponent("Telegram"),downloadRoot:download,loadSecrets:false,transportOverride:fake)
        @MainActor func settle(_ predicate:()->Bool) async throws {
            for _ in 0..<200 {if predicate(){return};try await Task.sleep(nanoseconds:10_000_000)}
            throw StudioError("Timed out waiting for Telegram fixture")
        }
        func rejected(_ body:() throws ->Void) {do{try body();fatalError("Invalid input accepted")}catch{}}
        for value in ["../bad.ipa","bad\\evil.ipa","not-ipa.zip",".hidden.ipa","bad\n.ipa"] {rejected{_ = try TelegramRules.name(value)}}
        let validName=try TelegramRules.name("Game v2.ipa");precondition(validName=="Game v2.ipa")
        for value in ["https://evil.example/a/123","http://t.me/name/123","https://t.me/+invite","https://t.me/name","https://u:p@t.me/name/123","https://t.me/name/123#x"] {rejected{_ = try TelegramRules.link(value)}}
        _ = try TelegramRules.link("https://t.me/c/123/456")
        _ = try TelegramRules.link("https://t.me/channelname/123")
        rejected{try TelegramRules.checkSpace(total:2*1024*1024*1024,received:0,available:2*1024*1024*1024)}
        try TelegramRules.checkSpace(total:4*1024*1024*1024,received:3*1024*1024*1024,available:2*1024*1024*1024)
        print("PASS: strict IPA names/message links and 64-bit 2–4 GiB disk/resume accounting")
        let total:Int64=2*1024*1024*1024
        let file:[String:Any]=["id":99,"size":total,"remote":["unique_id":"fixture-remote"],"local":["can_be_downloaded":true]]
        fake.message=["id":11,"chat_id":Int64(-1001234567890),"date":123,"content":["@type":"messageDocument","document":["file_name":"Large.ipa","document":file]]]
        fake.file=["id":99,"size":total,"local":["downloaded_size":0,"path":"","is_downloading_completed":false,"is_downloading_active":true]]
        fake.protected=true
        try service.downloadLink("https://t.me/fixture/11")
        try await settle{!service.working}
        precondition(service.downloads.isEmpty && !fake.calls.contains{($0["@type"] as? String)=="downloadFile"})
        fake.protected=false
        service.refreshSaved();try await settle{!service.working}
        precondition(service.candidates.count==1 && service.candidates[0].bytes==total)
        try service.downloadCandidate(service.candidates[0].id)
        try await settle{!service.working && service.isDownloading}
        let id=service.downloads[0].id
        precondition(service.downloads.count==1 && service.downloads[0].bytes==total)
        let request=fake.calls.first{($0["@type"] as? String)=="downloadFile"}!
        precondition(request["limit"] as? Int==0 && request["synchronous"] as? Bool==false)
        print("PASS: protected files refused; only explicit IPA command starts direct Mac-side TDLib download")
        let cache=download.appendingPathComponent(".telegram-cache"),partial=cache.appendingPathComponent("sparse-fixture")
        FileManager.default.createFile(atPath:partial.path,contents:Data([0x50,0x4b,0x03,0x04]))
        let handle=try FileHandle(forWritingTo:partial);try handle.truncate(atOffset:UInt64(total));try handle.close()
        let inode=(try FileManager.default.attributesOfItem(atPath:partial.path)[.systemFileNumber] as! NSNumber).uint64Value
        fake.file=["id":99,"size":total,"local":["downloaded_size":total-1024,"path":partial.path,"is_downloading_completed":false,"is_downloading_active":true]]
        fake.update?(["@type":"updateFile","file":fake.file])
        try service.pause(id)
        try await Task.sleep(nanoseconds:30_000_000)
        precondition(service.downloads[0].state=="paused" && service.downloads[0].received==total-1024)
        try service.resume(id);try await settle{!service.working && service.isDownloading}
        precondition(service.downloads.count==1 && service.downloads[0].id==id)
        print("PASS: pause/resume keeps downloaded bytes and the same job without loading IPA into memory")
        fake.file=["id":99,"size":total,"local":["downloaded_size":total,"path":partial.path,"is_downloading_completed":true]]
        fake.update?(["@type":"updateFile","file":fake.file])
        try await settle{service.downloads[0].state=="complete"}
        let completed=try service.completedFile(id)
        precondition(!FileManager.default.fileExists(atPath:partial.path))
        let completedInode=(try FileManager.default.attributesOfItem(atPath:completed.path)[.systemFileNumber] as! NSNumber).uint64Value
        precondition(completedInode==inode)
        let restart=TelegramService(root:root.appendingPathComponent("Telegram"),downloadRoot:download,loadSecrets:false)
        precondition(restart.downloads.count==1 && restart.downloads[0].id==id && restart.downloads[0].received==total)
        let before=fake.calls.filter{($0["@type"] as? String)=="downloadFile"}.count
        try service.downloadLink("https://t.me/fixture/11");try await settle{!service.working}
        precondition(fake.calls.filter{($0["@type"] as? String)=="downloadFile"}.count==before)
        var interrupted=service.downloads
        interrupted[0].state="finalizing"
        try JSONEncoder().encode(interrupted).write(to:root.appendingPathComponent("Telegram/downloads.json"))
        let recovered=TelegramService(root:root.appendingPathComponent("Telegram"),downloadRoot:download,loadSecrets:false)
        precondition(recovered.downloads[0].state=="complete" && recovered.downloads[0].id==id)
        interrupted[0].state="downloading";interrupted[0].path=""
        try JSONEncoder().encode(interrupted).write(to:root.appendingPathComponent("Telegram/downloads.json"))
        let pausedAfterRestart=TelegramService(root:root.appendingPathComponent("Telegram"),downloadRoot:download,loadSecrets:false)
        precondition(pausedAfterRestart.downloads[0].state=="paused")
        print("PASS: sparse 2 GiB fixture finalized by rename (same inode), persisted and deduplicated after completion")
        let dto=String(decoding:try JSONSerialization.data(withJSONObject:service.snapshot),as:UTF8.self)
        for secret in ["apiHash","databaseKey","qrLink","phone_number","password","session"] {precondition(!dto.contains(secret))}
        let escape=cache.appendingPathComponent("escape.ipa")
        try FileManager.default.createSymbolicLink(at:escape,withDestinationURL:completed)
        rejected{_ = try TelegramRules.safeFile(escape,in:cache)}
        precondition(!fake.calls.contains{["sendMessage","forwardMessages","uploadFile"].contains($0["@type"] as? String ?? "")})
        print("PASS: credential-free web DTO, cache symlink confinement and no Telegram messaging/upload actions")
        var pausedJob=service.downloads[0];pausedJob.id=UUID().uuidString;pausedJob.state="paused";pausedJob.path=""
        var failedJob=pausedJob;failedJob.id=UUID().uuidString;failedJob.state="failed";failedJob.message="ordinary network error"
        service.downloads += [pausedJob,failedJob]
        service.working=true
        rejected{_ = try service.clearFinishedDownloads(cleanedPaths:[])}
        precondition(service.downloads.count==3);service.working=false
        let cleared=try service.clearFinishedDownloads(cleanedPaths:[])
        precondition(cleared==1 && service.downloads.map(\.id)==[pausedJob.id,failedJob.id] && FileManager.default.fileExists(atPath:completed.path))
        let cleanedRestart=TelegramService(root:service.root,downloadRoot:download,loadSecrets:false)
        precondition(cleanedRestart.downloads.map(\.id)==[pausedJob.id,failedJob.id])
        var legacy=failedJob;legacy.id=UUID().uuidString;legacy.message="IPA đã được chuyển vào Thùng rác khi dọn file. Bấm Tiếp tục để tải lại.";service.downloads.append(legacy)
        let legacyCount=try service.clearFinishedDownloads(cleanedPaths:[]);precondition(legacyCount==1 && service.downloads.count==2)
        print("PASS: cleanup removes completed/previously-cleaned rows persistently even with no files moved, retains paused/network failures and actual protected file, blocks active work")
        let authFake=FakeTelegram(),web=TelegramService(root:root.appendingPathComponent("WebAuth"),downloadRoot:root.appendingPathComponent("WebAuthDownloads"),loadSecrets:false)
        var storedConnection="";web.makeTransport={authFake};web.writeConnectionSecret={storedConnection=$0}
        rejected{try web.connectFromWeb(apiID:"0",apiHash:"bad")}
        try web.connectFromWeb(apiID:"12345",apiHash:String(repeating:"ab",count:16))
        try await settle{web.phase=="phone" && !web.working}
        precondition(web.hasSavedConnection && !storedConnection.isEmpty)
        rejected{try web.authenticateFromWeb(value:"+84901234567",expectedPhase:"code")}
        rejected{try web.authenticateFromWeb(value:"84901234567",expectedPhase:"phone")}
        try web.authenticateFromWeb(value:"+84901234567",expectedPhase:"phone");try await settle{!web.working}
        web.phase="code";try web.authenticateFromWeb(value:"654321",expectedPhase:"code");try await settle{!web.working}
        web.phase="password";try web.authenticateFromWeb(value:"fixture-two-step-secret",expectedPhase:"password");try await settle{!web.working}
        let authDTO=String(decoding:try JSONSerialization.data(withJSONObject:web.snapshot),as:UTF8.self)
        for value in ["+84901234567","654321","fixture-two-step-secret",String(repeating:"ab",count:16),"qrLink"] {precondition(!authDTO.contains(value))}
        precondition(web.code.isEmpty && web.password.isEmpty)
        print("PASS: web Telegram setup/auth validates phase and inputs, stores through Keychain writer, clears transient secrets and never returns credentials/phone/code/password/QR in snapshots")
        let senderFake=FakeTelegram(),sender=TelegramService(root:root.appendingPathComponent("Sender"),loadSecrets:false,transportOverride:senderFake)
        let exportFile=root.appendingPathComponent("Pick one.ipa")
        try (Data([0x50,0x4b,0x03,0x04])+Data("Synthetic IPA sender test".utf8)).write(to:exportFile)
        for bad in ["https://t.me/name/1","@bad name","12345","../bad"] {rejected{_ = try TelegramExportRules.username(bad)}}
        try sender.selectExportFile(exportFile,inspect:{_ in ("1.0","100")});try await settle{!sender.preparingExport}
        precondition(sender.exportSelection != nil && senderFake.calls.isEmpty)
        try sender.resolveRecipient("@FixtureUser");try await settle{!sender.working}
        let selection=sender.exportSelection!,recipient=sender.recipient!
        precondition(recipient.username=="fixtureuser" && recipient.title=="Fixture Recipient" && !senderFake.calls.contains{$0["@type"] as? String=="sendMessage"})
        func confirm(_ service:TelegramService,_ s:TelegramFileSelection,_ r:TelegramRecipient,_ consent:Bool=true)throws {
            try service.sendSelectedIPA(selectionID:s.id,sha256:s.sha256,recipientID:r.id,username:r.username,confirmed:consent)
        }
        rejected{try confirm(sender,selection,recipient,false)}
        rejected{try sender.sendSelectedIPA(selectionID:selection.id,sha256:String(repeating:"0",count:64),recipientID:recipient.id,username:recipient.username,confirmed:true)}
        rejected{try sender.sendSelectedIPA(selectionID:selection.id,sha256:selection.sha256,recipientID:recipient.id,username:"differentuser",confirmed:true)}
        try confirm(sender,selection,recipient);try await settle{sender.uploads.last?.state=="uploading"}
        precondition(sender.uploading && sender.blocksCleanup && sender.pending)
        rejected{try confirm(sender,selection,recipient)}
        rejected{_ = try sender.clearFinishedUploads()}
        let sends=senderFake.calls.filter{$0["@type"] as? String=="sendMessage"};precondition(sends.count==1)
        let content=sends[0]["input_message_content"] as! [String:Any],input=content["document"] as! [String:Any]
        let frozen=URL(fileURLWithPath:input["path"] as! String)
        precondition(content["@type"] as? String=="inputMessageDocument" && input["@type"] as? String=="inputFileLocal" && (try? Data(contentsOf:frozen))==(try? Data(contentsOf:exportFile)))
        precondition((sends[0]["options"] as? [String:Any])?["paid_message_star_count"] as? Int==0)
        senderFake.update?(["@type":"updateFile","file":["id":77,"remote":["uploaded_size":10,"is_uploading_completed":false]]])
        precondition(sender.uploads.last?.transferred==10)
        senderFake.update?(["@type":"updateFile","file":["id":77,"remote":["uploaded_size":selection.bytes,"is_uploading_completed":true]]])
        precondition(sender.uploads.last?.state=="uploading","Upload bytes are not proof of message delivery")
        senderFake.update?(["@type":"updateMessageSendSucceeded","old_message_id":Int64(-999),"message":["id":1000,"chat_id":Int64(999)]])
        precondition(sender.uploads.last?.state=="uploading")
        senderFake.update?(["@type":"updateMessageSendSucceeded","old_message_id":Int64(-999),"message":["id":1000,"chat_id":recipient.chatID]])
        try await settle{!sender.uploading}
        precondition(sender.uploads.last?.state=="sent" && sender.uploads.last?.transferred==selection.bytes)
        rejected{try confirm(sender,selection,recipient)}
        let sentRestart=TelegramService(root:sender.root,loadSecrets:false,transportOverride:senderFake)
        precondition(sentRestart.uploads.last?.state=="sent" && sentRestart.exportSelection==nil && sentRestart.recipient==nil && !sentRestart.uploading)
        print("PASS: choosing IPA/resolving username sends nothing; exact separate consent sends one frozen document, reports progress, waits for server message acknowledgement, prevents duplicate clicks and survives restart")
        // Username ownership is checked again immediately before sending.
        let changedFake=FakeTelegram(),changed=TelegramService(root:root.appendingPathComponent("ChangedRecipient"),loadSecrets:false,transportOverride:changedFake)
        try changed.selectExportFile(exportFile,inspect:{_ in ("1","1")});try await settle{!changed.preparingExport}
        try changed.resolveRecipient("fixtureuser");try await settle{!changed.working}
        let originalRecipient=changed.recipient!;changedFake.targetID=888
        try confirm(changed,changed.exportSelection!,originalRecipient);try await settle{!changed.uploading}
        precondition(changed.uploads.last?.state=="failed" && !changedFake.calls.contains{$0["@type"] as? String=="sendMessage"})
        let alteredFake=FakeTelegram(),altered=TelegramService(root:root.appendingPathComponent("AlteredFile"),loadSecrets:false,transportOverride:alteredFake)
        try altered.selectExportFile(exportFile,inspect:{_ in ("1","1")});try await settle{!altered.preparingExport}
        try altered.resolveRecipient("fixtureuser");try await settle{!altered.working}
        try Data("changed after preview".utf8).write(to:exportFile)
        try confirm(altered,altered.exportSelection!,altered.recipient!);try await settle{!altered.uploading}
        precondition(altered.uploads.last?.state=="failed" && !alteredFake.calls.contains{$0["@type"] as? String=="sendMessage"})
        var oversizedSelection=altered.exportSelection!;oversizedSelection.bytes=2*1024*1024*1024+1;altered.exportSelection=oversizedSelection
        try confirm(altered,oversizedSelection,altered.recipient!);try await settle{!altered.uploading}
        precondition(altered.uploads.last?.state=="failed" && altered.error.contains("2 GB") && !alteredFake.calls.contains{$0["@type"] as? String=="sendMessage"})
        print("PASS: reassigned username, changed IPA and oversized non-Premium file reject before sendMessage; source file is never modified by the sender")
        try (Data([0x50,0x4b,0x03,0x04])+Data("Restored synthetic IPA".utf8)).write(to:exportFile)
        let failureFake=FakeTelegram(),failure=TelegramService(root:root.appendingPathComponent("SendFailure"),loadSecrets:false,transportOverride:failureFake)
        try failure.selectExportFile(exportFile,inspect:{_ in ("1","1")});try await settle{!failure.preparingExport}
        try failure.resolveRecipient("fixtureuser");try await settle{!failure.working}
        try confirm(failure,failure.exportSelection!,failure.recipient!);try await settle{failure.uploads.last?.state=="uploading"}
        failureFake.update?(["@type":"updateMessageSendFailed","old_message_id":Int64(-999),"message":["id":-999,"chat_id":Int64(456)],"error":["code":403,"message":"fixture private error"]])
        try await settle{!failure.uploading};precondition(failure.uploads.last?.state=="failed" && failure.error.contains("403"))
        let ambiguousFake=FakeTelegram();ambiguousFake.sendThrows=true
        let ambiguous=TelegramService(root:root.appendingPathComponent("UncertainSend"),loadSecrets:false,transportOverride:ambiguousFake)
        try ambiguous.selectExportFile(exportFile,inspect:{_ in ("1","1")});try await settle{!ambiguous.preparingExport}
        try ambiguous.resolveRecipient("fixtureuser");try await settle{!ambiguous.working}
        try confirm(ambiguous,ambiguous.exportSelection!,ambiguous.recipient!);try await settle{!ambiguous.uploading}
        precondition(ambiguous.uploads.last?.state=="attention" && ambiguous.protectedUploads.count==1)
        rejected{try confirm(ambiguous,ambiguous.exportSelection!,ambiguous.recipient!)}
        let callsBefore=ambiguousFake.calls.count
        let uncertainRestart=TelegramService(root:ambiguous.root,loadSecrets:false,transportOverride:ambiguousFake)
        precondition(uncertainRestart.uploads.last?.state=="attention" && !uncertainRestart.uploading && ambiguousFake.calls.count==callsBefore)
        let senderDTO=String(decoding:try JSONSerialization.data(withJSONObject:sender.snapshot),as:UTF8.self)
        for secret in ["databaseKey","apiHash","private error"] {precondition(!senderDTO.contains(secret))}
        let clearedSent=try sender.clearFinishedUploads();precondition(clearedSent==1 && sender.uploads.isEmpty && FileManager.default.fileExists(atPath:exportFile.path))
        print("PASS: Telegram failure is visible, ambiguous submission never retries, restart never resumes, uncertain files stay protected, finished progress clears without deleting the original")
        let lib=URL(fileURLWithPath:CommandLine.arguments[2])
        let td=try TelegramClient(libraryURL:lib)
        let version=try await td.request(["@type":"getOption","name":"version"])
        precondition(version["@type"] as? String=="optionValueString")
        let auth=try await td.request(["@type":"getAuthorizationState"])
        precondition(auth["@type"] as? String=="authorizationStateWaitTdlibParameters")
        td.close()
        try await Task.sleep(nanoseconds:200_000_000)
        print("PASS: real TDLib loads, responds and closes without Telegram credentials or network authorization")
        print("Telegram: 11 groups passed. Sparse fixture is not a real bandwidth test or a signed app.")
    }
}
