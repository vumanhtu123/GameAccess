import Cocoa
import SwiftUI
import Darwin

private var appLifetime: AppDelegate?

@main
struct StudioEntry {
    @MainActor static func main() {
        let application=NSApplication.shared
        let delegate=AppDelegate()
        appLifetime=delegate
        application.delegate=delegate
        application.setActivationPolicy(.accessory)
        application.finishLaunching()
        DispatchQueue.main.async { delegate.launchStudio() }
        withExtendedLifetime(delegate) {application.run()}
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var mainView: MainView!
    var state: StudioState!
    private var background:BackgroundService?
    private var drafts:SigningDraftStore?
    @MainActor func launchStudio() {
        if CommandLine.arguments.contains("--configure-backend") {configureBackendFromStdin();return}
        if CommandLine.arguments.contains("--verify-backend") {verifyConfiguredBackend();return}
        let bridge=SignerBridge(frame:.zero);mainView=bridge
        #if STUDIO_TEST
        if let marker=CommandLine.arguments.firstIndex(of:"--remote-smoke"),CommandLine.arguments.count>marker+1 {
            let directory=URL(fileURLWithPath:CommandLine.arguments[marker+1])
            guard FileManager.default.fileExists(atPath:directory.appendingPathComponent("GAMEACCESS_TEST_FIXTURE").path) else {exit(2)}
            runRemoteSmoke(bridge,directory:directory);return
        }
        if let marker=CommandLine.arguments.firstIndex(of:"--studio-smoke"),CommandLine.arguments.count>marker+1 {
            let directory=URL(fileURLWithPath:CommandLine.arguments[marker+1])
            guard FileManager.default.fileExists(atPath:directory.appendingPathComponent("GAMEACCESS_TEST_FIXTURE").path) else {exit(2)}
            runSigningSmoke(bridge,directory:directory);return
        }
        #endif
        do {
            let store=try CatalogStore()
            guard try BackgroundService.acquireInstance(directory:store.directory) else{exit(0)}
            state=StudioState(signer:bridge,storeOverride:store)
            state.remoteControl=RemoteControl(state:state);state.remoteControl?.start()
            background=BackgroundService(state:state);background?.start()
            drafts=SigningDraftStore(state:state)
            state.refreshIdentities();state.refreshProfiles()
        }catch{fputs("GameAccess background startup failed: \(error.localizedDescription)\n",stderr);exit(1)}
    }
    @MainActor private func configureBackendFromStdin() {
        Task {
            do {
                guard NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "vn.gameaccess.studio").allSatisfy({$0.processIdentifier==getpid()}) else{throw StudioError("Đóng cửa sổ GameAccess Studio trước khi nạp cấu hình.")}
                var terminal=termios()
                let isTerminal=isatty(STDIN_FILENO)==1 && tcgetattr(STDIN_FILENO,&terminal)==0
                if isTerminal {var hidden=terminal;hidden.c_lflag &= ~tcflag_t(ECHO);tcsetattr(STDIN_FILENO,TCSANOW,&hidden)}
                print("Ready for backend setup JSON on stdin (input is hidden).")
                fflush(stdout)
                let line=readLine()
                if isTerminal {tcsetattr(STDIN_FILENO,TCSANOW,&terminal)}
                guard let line=line else{throw StudioError("Thiếu cấu hình backend qua stdin.")}
                let input=try BackendSetupInput.decode(Data(line.utf8))
                let client=try await input.verifiedClient()
                let store=try CatalogStore();var catalog=try store.load()
                let previous=catalog
                catalog.settings.apiURL=client.base.absoluteString
                try store.save(catalog)
                do {try Secrets.write("api.admin",input.adminKey)}catch{try? store.save(previous);throw error}
                print("Configured verified backend: \(client.base.absoluteString). Catalog game IDs and game keys preserved.")
                exit(0)
            }catch{fputs("Backend setup failed: \(error.localizedDescription)\n",stderr);exit(1)}
        }
    }
    @MainActor private func verifyConfiguredBackend() {
        Task {
            do {
                let catalog=try CatalogStore().load()
                let input=BackendSetupInput(origin:catalog.settings.apiURL,adminKey:try Secrets.read("api.admin") ?? "")
                let client=try await input.verifiedClient()
                print("Verified configured backend: \(client.base.absoluteString). Keychain credential accepted; no login required.")
                exit(0)
            }catch{fputs("Backend verification failed: \(error.localizedDescription)\n",stderr);exit(1)}
        }
    }
    #if STUDIO_TEST
    func runSigningSmoke(_ bridge:SignerBridge,directory:URL){
        struct Case {
            var name:String;var input:String;var version="";var build=""
            var expectedVersion="1.0";var expectedBuild="1";var display=""
            var custom=false;var ignore=false;var plugins:Bool?=nil
        }
        let cases:[Case]=[
            Case(name:"plain-original",input:"fixture.ipa"),
            Case(name:"injected-custom",input:"prepared.ipa",version:"2.5.1",build:"251",expectedVersion:"2.5.1",expectedBuild:"251"),
            Case(name:"plain-custom",input:"fixture.ipa",version:"3.2",build:"320",expectedVersion:"3.2",expectedBuild:"320"),
            Case(name:"injected-original",input:"prepared.ipa"),
            Case(name:"plain-build-only",input:"fixture.ipa",build:"72",expectedBuild:"72"),
            Case(name:"injected-version-only",input:"prepared.ipa",version:"5.0",expectedVersion:"5.0"),
            Case(name:"app-display-name",input:"Source.app",display:"Game Fixture Đổi Tên"),
            Case(name:"archive-display-reset",input:"Fixture.xcarchive"),
            Case(name:"deb-input",input:"fixture.deb",version:"7.1",build:"71",expectedVersion:"7.1",expectedBuild:"71"),
            Case(name:"extension-input",input:"Widget.appex",version:"8.0",build:"80",expectedVersion:"8.0",expectedBuild:"80"),
            Case(name:"custom-entitlements",input:"fixture.ipa",custom:true),
            Case(name:"entitlements-reset",input:"fixture.ipa"),
            Case(name:"ignore-plugins",input:"plugin.ipa",ignore:true,plugins:false),
            Case(name:"sign-plugins",input:"plugin.ipa",plugins:true),
            Case(name:"wrapped-dylibs",input:"wrapped.ipa"),
            Case(name:"swift-ipa",input:"swift.ipa"),
            Case(name:"swift-archive",input:"Swift.xcarchive"),
            Case(name:"swift-app",input:"SwiftAppInput/Payload/Fixture.app"),
            Case(name:"unity-resources",input:"unity.ipa")
        ]
        func next(_ index:Int){
            if index==cases.count {
                let missing=directory.appendingPathComponent("missing.dylib")
                _ = bridge.codeSign(missing.path,certificate:"-",entitlements:nil,before:nil,after:nil)
                precondition(bridge.hasPayloadFailure)
                bridge.configure(input:directory.appendingPathComponent("fixture.ipa"),output:directory.appendingPathComponent("unused.ipa"),identity:"-",profile:"",bundle:"")
                precondition(!bridge.hasPayloadFailure && !bridge.certificatePreflightPassed)
                print("PASS: real payload signing error is tracked and reset only for a new job")
                print("Signing smoke: 19 real ad-hoc signing cases through the UI async entry point and payload failure regression passed; no user identities or repair scripts used")
                runBatchSigningSmoke(directory:directory);return
            }
            let item=cases[index],source=directory.appendingPathComponent(item.input)
            let standalone=source.pathExtension=="appex"
            let output=directory.appendingPathComponent(item.name+"-signed."+(standalone ? "appex":"ipa"))
            var options=SigningOptions();options.displayName=item.display;options.ignorePlugIns=item.ignore
            if item.custom {options.entitlementsPath=directory.appendingPathComponent("custom.entitlements").path}
            do {
                let input:URL
                if source.pathExtension=="ipa" {input=source}
                else {
                    let package=try InputArchive.prepare(source,into:directory.appendingPathComponent(item.name+"-normalized"))
                    try DistributionAudit.validate(package)
                    if standalone {input=package.app}
                    else {input=directory.appendingPathComponent(item.name+"-normalized.ipa");try package.export(input)}
                }
                bridge.configure(input:input,output:output,identity:"-",profile:"",bundle:"",version:item.version,build:item.build,options:options)
            }catch{fputs("Input normalization failed: \(error.localizedDescription)\n",stderr);exit(1)}
            Task { @MainActor in
                do {
                    try await bridge.runOriginalInBackground()
                    let checked=try standalone ? IPAPackage.inspect(bundle:output,root:directory) : IPAPackage.extract(output,into:directory.appendingPathComponent(item.name+"-signed-check"))
                    _ = try Command.require("/usr/bin/codesign",["--verify","--deep","--strict",checked.app.path])
                    try DistributionAudit.validate(checked)
                    if item.name == "unity-resources" {
                        let relative="Data/Managed/mono/4.0/"
                        for resource in ["mscorlib.dll","texture.pvr","asset.vis","metadata.0","managed.so"] {
                            guard try Data(contentsOf:checked.app.appendingPathComponent(relative+resource)) == Data(contentsOf:directory.appendingPathComponent("UnityPayload/Payload/Fixture.app/"+relative+resource)) else{throw StudioError("Unity resource changed: \(resource)")}
                        }
                        guard !bridge.signedPayloadPaths.contains(where:{$0.hasSuffix("/mono/4.0")}),bridge.signedPayloadPaths.contains(where:{$0.hasSuffix("/mono/4.0/native-leaf")}) else{throw StudioError("Unity traversal incorrect")}
                        _ = try Command.require("/usr/bin/codesign",["--verify","--strict",checked.app.appendingPathComponent(relative+"native-leaf").path])
                    }
                    if item.name.hasPrefix("swift-") {
                        let retained=try Data(contentsOf:checked.root.appendingPathComponent("SwiftSupport/iphoneos/libswiftFixture.dylib"))
                        let original=try Data(contentsOf:directory.appendingPathComponent("SwiftPayload/SwiftSupport/iphoneos/libswiftFixture.dylib"))
                        guard retained==original else{throw StudioError("SwiftSupport bị thay đổi sau ký")}
                    }
                    let runtime=checked.app.appendingPathComponent("Frameworks/GameAccess.framework")
                    if FileManager.default.fileExists(atPath:runtime.path) {_ = try Command.require("/usr/bin/codesign",["--verify","--strict",runtime.path])}
                    guard checked.version==item.expectedVersion,checked.build==item.expectedBuild else {throw StudioError("Sai Version/Build: \(item.name)")}
                    let display=checked.info["CFBundleDisplayName"] as? String ?? ""
                    guard display==item.display else{throw StudioError("Sai App Display Name/reset: \(item.name)")}
                    let raw=try Command.require("/usr/bin/codesign",["-d","--entitlements",":-",checked.app.path]).text
                    if item.custom {
                        guard let begin=raw.range(of:"<?xml"),let end=raw.range(of:"</plist>") else{throw StudioError("Thiếu entitlements tùy chọn")}
                        let data=Data(raw[begin.lowerBound..<end.upperBound].utf8)
                        let ent=try PropertyListSerialization.propertyList(from:data,format:nil) as! [String:Any]
                        guard ent["get-task-allow"] as? Bool==true,ent["vn.gameaccess.fixture.marker"] as? String=="custom-priority" else{throw StudioError("Entitlements riêng chưa được ưu tiên")}
                    }else if raw.contains("custom-priority") {throw StudioError("Entitlements bị giữ từ job cũ")}
                    if let expected=item.plugins {
                        let visited=bridge.signedPayloadPaths.contains{$0.contains("/PlugIns/")}
                        guard visited==expected else{throw StudioError("Ignore PlugIns sai hành vi")}
                        if !expected {
                            let original=directory.appendingPathComponent("Widget.appex/Fixture")
                            let retained=checked.app.appendingPathComponent("PlugIns/Widget.appex/Fixture")
                            guard try Data(contentsOf:original)==Data(contentsOf:retained) else{throw StudioError("Plugin bị sửa dù đã chọn Ignore")}
                        }
                    }
                    print("PASS: \(item.name): metadata, options and code signature verified")
                    DispatchQueue.main.async {next(index+1)}
                }catch{fputs("Signing smoke failed (\(item.name)): \(error.localizedDescription)\n",stderr);exit(1)}
            }
        }
        do {try bridge.runOriginal();fatalError("Main-thread engine entry was not rejected")}
        catch {print("PASS: synchronous main-thread signing entry is rejected safely before upstream main.sync")}
        next(0)
    }
    private func runBatchSigningSmoke(directory:URL) {
        class BatchProbe:SignerBridge {
            var calls=0
            var failAt:Int?
            override func runOriginalInBackground() async throws {
                calls+=1
                if calls==failAt {throw StudioError("Fixture stopped on requested build")}
                try await super.runOriginalInBackground()
            }
        }
        Task { @MainActor in
            do {
                let bridge=BatchProbe(frame:.zero);mainView=bridge
                let store=try CatalogStore(directory:directory.appendingPathComponent("BatchCatalog"))
                let state=StudioState(signer:bridge,storeOverride:store,loadKeychain:false)
                var created:[String]=[]
                state.signingGameKey={id,create in precondition(create);created.append(id);return String(repeating:"f",count:64)}
                var appleCalls=0
                state.transporterVerify={_,_,_ in appleCalls+=1;throw StudioError("Unexpected Apple call")}
                state.transporterDeliver={_,_,_ in appleCalls+=1;throw StudioError("Unexpected Apple call")}
                state.selectIPA(directory.appendingPathComponent("fixture.ipa"))
                for _ in 0..<500 where state.readingIPA {try await Task.sleep(nanoseconds:20_000_000)}
                guard !state.readingIPA else{throw StudioError("Fixture input timeout")}
                state.gameName="Batch fixture";state.appVersionInput="2.5.0";state.appBuildInput="100";state.batchCount=5
                state.catalog.settings.identity="-";state.catalog.settings.profilePath=""
                state.catalog.settings.outputDirectory=directory.appendingPathComponent("BatchOutputs").path
                state.outputFileName="Fixture.ipa";state.injectMode=false;state.manageGame=false
                state.runJob(remote:true)
                for _ in 0..<6000 where state.busy {try await Task.sleep(nanoseconds:20_000_000)}
                guard !state.busy,state.error==nil else{throw StudioError(state.error ?? "Batch fixture timeout")}
                guard let game=state.catalog.games.first,let artifacts=game.signedArtifacts else{throw StudioError("No batch artifacts")}
                precondition(state.catalog.games.count==1 && created==[game.id] && artifacts.count==5 && bridge.calls==5)
                precondition(artifacts.map(\.build)==["100","101","102","103","104"] && Set(artifacts.map(\.version))==["2.5.0"])
                precondition(state.catalog.signingBatch?.state=="completed" && state.catalog.signingBatch?.completed==5 && game.signedBuild=="104")
                precondition(state.catalog.ipaReview?.build=="104" && appleCalls==0)
                for artifact in artifacts {
                    let checked=try IPAPackage.extract(URL(fileURLWithPath:artifact.outputPath),into:directory.appendingPathComponent("BatchCheck-"+artifact.build))
                    precondition(checked.version=="2.5.0" && checked.build==artifact.build && checked.bundle==game.bundleID)
                    _ = try Command.require("/usr/bin/codesign",["--verify","--deep","--strict",checked.app.path])
                }
                state.reviewIPA(game,artifactID:artifacts[0].id)
                for _ in 0..<1000 where state.busy {try await Task.sleep(nanoseconds:20_000_000)}
                guard let oldReview=state.catalog.ipaReview else{throw StudioError(state.error ?? "Missing selected artifact review")}
                precondition(oldReview.build=="100" && oldReview.artifactID==artifacts[0].id && oldReview.matches(game) && appleCalls==0)
                _ = try IPAReviewService.validate(oldReview,game:game,root:store.directory)
                state.cleanupDefaultOutputDirectory=directory.appendingPathComponent("BatchOutputs")
                state.cleanupTrash={_ in throw StudioError("Active batch files must be preserved")}
                try state.autoCleanup()
                for _ in 0..<1000 where state.busy {try await Task.sleep(nanoseconds:20_000_000)}
                precondition(artifacts.allSatisfy{FileManager.default.fileExists(atPath:$0.outputPath)} && state.catalog.games.count==1)
                print("PASS: real five-build signing keeps Version, profile Bundle ID, one game/key; independent signatures, per-build review and cleanup protection; no Apple calls")
                state.catalog.games[0].locked=true
                state.appBuildInput="200";state.outputFileName="Update.ipa";state.error=nil
                bridge.failAt=bridge.calls+3
                state.runJob(remote:true)
                for _ in 0..<6000 where state.busy {try await Task.sleep(nanoseconds:20_000_000)}
                let partial=state.catalog.games[0]
                precondition(!state.busy && state.error != nil && state.catalog.games.count==1 && partial.id==game.id && partial.locked && created==[game.id])
                precondition(partial.signedArtifacts?.map(\.build)==["200","201"] && partial.signedBuild=="201" && state.catalog.signingBatch?.completed==2 && state.catalog.signingBatch?.state=="failed")
                precondition(!oldReview.matches(partial) && state.catalog.ipaReview==nil && appleCalls==0)
                let saved=try store.load();precondition(saved.games[0].signedArtifacts?.count==2 && saved.signingBatch?.state=="failed")
                for artifact in partial.signedArtifacts ?? [] {precondition(FileManager.default.fileExists(atPath:artifact.outputPath))}
                precondition(!FileManager.default.fileExists(atPath:directory.appendingPathComponent("BatchOutputs/Update-b202.ipa").path))
                print("PASS: error on third build stops batch, keeps two signed IPAs and latest successful metadata, preserves one ID/key/lock, retires previous review and survives catalog reload")
                exit(0)
            }catch{fputs("Batch signing smoke failed: \(error.localizedDescription)\n",stderr);exit(1)}
        }
    }
    #endif
    @MainActor @objc func openSigningLog(){state?.openFullLog()}
    @MainActor @objc func exportSigningLog(){state?.exportLog()}
    @MainActor @objc func repairWWDR(){state?.repairCertificates()}
    @objc func openUpstream(){NSWorkspace.shared.open(URL(string:"https://github.com/DanTheMan827/ios-app-signer")!)}
    @objc func openUpstreamReleases(){NSWorkspace.shared.open(URL(string:"https://github.com/DanTheMan827/ios-app-signer/releases")!)}
    @objc func about(){NSApplication.shared.orderFrontStandardAboutPanel(options:[.applicationName:"GameAccess Studio",.applicationVersion:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "",.credits:NSAttributedString(string:"Signing code: iOS App Signer — Daniel Radtke\nUpstream ec11473 · GPL-3.0\nNative workflow and GameAccess integration")])}
    @MainActor func applicationWillTerminate(_ notification:Notification) {
        if #available(macOS 15.2,*) {TransporterCapture.shared.shutdown()}
        drafts?.flush()
        state?.remoteControl?.stop()
        background?.shutdown()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
    @MainActor func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {background?.openWeb();return false}
    @MainActor func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if state?.maintenanceBlocked == true {state?.append("Dịch vụ đang xử lý. Chờ tác vụ hoặc tạm dừng Telegram trước khi thoát.");return .terminateCancel}
        return .terminateNow
    }
}
