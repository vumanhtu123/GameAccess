import Foundation
@main struct CoreTests {
 static func main() throws {
    let args=CommandLine.arguments;let root=URL(fileURLWithPath:args[1]);let runtime=URL(fileURLWithPath:args[2])
    let store=try CatalogStore(directory:root.appendingPathComponent("Catalog"))
    var catalog=Catalog();let game=StudioGame.make(name:"Fixture",bundleID:"vn.gameaccess.fixture");catalog.games=[game];try store.save(catalog)
    var loaded=try store.load();loaded.games[0].signedVersion="2.0";loaded.games[0].signedBuild="200";try store.save(loaded)
    let updated=try store.load();precondition(updated.games.count==1 && updated.games[0].id==game.id)
    let savedData = try Data(contentsOf:store.file)
    precondition(!String(decoding:savedData,as:UTF8.self).contains("GameToken"))
    print("PASS: catalog Update preserves one Game ID and stores no credential")
    do {try ZIPGuard.validate(root.appendingPathComponent("unsafe.ipa"));fatalError("Unsafe ZIP accepted")}catch{print("PASS: unsafe ZIP rejected")}
    let archiveBudget=try ZIPGuard.inspect(root.appendingPathComponent("fixture.ipa"))
    precondition(archiveBudget.expandedBytes>0 && archiveBudget.names.contains("Payload/Fixture.app/Info.plist"))
    try DiskSpace.validate(available:archiveBudget.expandedBytes+DiskSpace.reserve,bytes:archiveBudget.expandedBytes)
    do {try DiskSpace.validate(available:archiveBudget.expandedBytes+DiskSpace.reserve-1,bytes:archiveBudget.expandedBytes);fatalError("low disk accepted")}
    catch {precondition(error.localizedDescription.contains("Không đủ dung lượng") && error.localizedDescription.contains("không cần ký lại"))}
    do {try DiskSpace.validate(available:UInt64.max,bytes:UInt64.max);fatalError("overflow accepted")}catch{}
    print("PASS: ZIP expanded size and disk budget include reserve, reject low capacity/overflow before extraction")
    let package=try IPAPackage.extract(root.appendingPathComponent("fixture.ipa"),into:root.appendingPathComponent("Prepared"))
    let original=try Data(contentsOf:package.executable)
    try package.inject([InjectedFile(path:runtime.path)])
    do {try package.inject([InjectedFile(path:runtime.path)]);fatalError("Duplicate accepted")}catch{print("PASS: duplicate injection rejected")}
    let config:[String:Any] = ["APIBaseURL":"https://fixture.example","CustomerID":"000000000000000000000001","GameID":game.id,"BundleID":package.bundle,"GameToken":String(repeating:"a",count:64),"SupportText":"Fixture","Registration":["created_game":true]]
    try package.writeConfiguration(config)
    let plist=try PropertyListSerialization.propertyList(from:Data(contentsOf:package.app.appendingPathComponent("GameAccess.plist")),format:nil) as! [String:Any]
    precondition(plist.count==6 && plist["Registration"]==nil)
    precondition(plist["SupportText"] as? String=="Game đã bị khóa. Vui lòng liên hệ Telegram @atus176.")
    let output=root.appendingPathComponent("prepared.ipa");try package.export(output)
    let roundtrip=try IPAPackage.extract(output,into:root.appendingPathComponent("Roundtrip"))
    precondition(FileManager.default.fileExists(atPath:roundtrip.app.appendingPathComponent("Frameworks/GameAccess.framework/GameAccess").path))
    let binary=try Data(contentsOf:roundtrip.executable);precondition(binary != original)
    let layout=try MachO.layout(binary,offset:0,size:binary.count,type:2);precondition(layout.3.contains("@executable_path/Frameworks/GameAccess.framework/GameAccess"))
    print("PASS: actual iPhoneOS Mach-O injected, exported and re-read with config")
    let malicious=InjectedFile(path:root.appendingPathComponent("Info.plist").path,resource:true)
    try Data("malicious".utf8).write(to:URL(fileURLWithPath:malicious.path))
    do {try roundtrip.inject([malicious]);fatalError("Protected resource accepted")}catch{print("PASS: resource cannot replace Info.plist")}
    let explicitBundle=try ProfileGuard.bundleID(applicationIdentifier:"TEAM123456.vn.example.profile",inputBundle:"vn.source.game")
    precondition(explicitBundle=="vn.example.profile")
    let wildcardBundle=try ProfileGuard.bundleID(applicationIdentifier:"TEAM123456.vn.example.*",inputBundle:"vn.example.game")
    precondition(wildcardBundle=="vn.example.game")
    let universalBundle=try ProfileGuard.bundleID(applicationIdentifier:"TEAM123456.*",inputBundle:"vn.example.game")
    precondition(universalBundle=="vn.example.game")
    do { _ = try ProfileGuard.bundleID(applicationIdentifier:"TEAM123456.vn.other.*",inputBundle:"vn.example.game");fatalError("Mismatched wildcard accepted") } catch {}
    print("PASS: profile sets exact Bundle ID; wildcard keeps matching IPA ID and rejects mismatch")
    let metadata=try IPAMetadata.read(root.appendingPathComponent("fixture.ipa"))
    precondition(metadata.version=="1.0" && metadata.build=="1")
    let nested=try IPAMetadata.read(root.appendingPathComponent("metadata-nested.ipa"))
    precondition(nested.version=="1.0" && nested.build=="1")
    print("PASS: main app Version/Build read from IPA, including bracketed paths and nested framework metadata")
    for name in ["fixture.ipa","Source.app","Widget.appex","Fixture.xcarchive","Swift.xcarchive","fixture.deb"] {
        let input=root.appendingPathComponent(name),preview=try InputArchive.metadata(input)
        precondition(preview.version=="1.0" && preview.build=="1")
        let prepared=try InputArchive.prepare(input,into:root.appendingPathComponent("Normalized-"+name))
        precondition(prepared.version=="1.0" && prepared.build=="1")
        precondition(prepared.app.pathExtension==(name.hasSuffix("appex") ? "appex":"app"))
    }
    print("PASS: IPA/app/appex/xcarchive/deb normalize on private copies")
    precondition(updated.settings.defaultSigningOptions==nil && updated.games[0].signingOptions==nil)
    precondition(SigningOptions().noGetTaskAllow && !SigningOptions().ignorePlugIns)
    var withOptions=updated
    var options=SigningOptions();options.displayName="Renamed";options.ignorePlugIns=true
    withOptions.games[0].signingOptions=options;withOptions.settings.defaultSigningOptions=options
    try store.save(withOptions)
    let migrated=try store.load()
    precondition(migrated.games[0].id==game.id && migrated.games[0].signingOptions==options)
    print("PASS: old catalog migrates without new key/id; signing preset round-trips")
    var managed=game;managed.managed=true;managed.locked=true
    let moment=Date(timeIntervalSince1970:1800000000)
    managed.recordSuccessfulBuild(version:"3.0",build:"30",output:"fixture-signed.ipa",at:moment)
    precondition(managed.id==game.id && managed.locked && managed.expiresAt==nil)
    let pending=managed.pendingBuild!;precondition(pending.completedAt==moment && pending.id.count==32)
    var pendingCatalog=updated;pendingCatalog.games=[managed];try store.save(pendingCatalog)
    let recovered=try store.load().games[0];precondition(recovered.pendingBuild==pending)
    let expiry=moment.addingTimeInterval(90*86400)
    try managed.applyServerRow(["id":game.id,"enabled":0,"built_at":moment.timeIntervalSince1970,"expires_at":expiry.timeIntervalSince1970,"active_release_id":pending.id,"version":"3.0","build":"30"])
    precondition(managed.pendingBuild==nil && managed.locked && managed.expiresAt==expiry && managed.id==game.id)
    var plain=game;plain.recordSuccessfulBuild(version:"4.0",build:"40",output:"plain.ipa",at:moment)
    precondition(plain.expiresAt==expiry && plain.pendingBuild==nil)
    print("PASS: successful local build records 90 days; managed confirmation preserves ID/lock; pending retry survives restart")
    try DistributionAudit.validate(roundtrip)
    let frameworkInfo=try PropertyListSerialization.propertyList(from:Data(contentsOf:roundtrip.app.appendingPathComponent("Frameworks/GameAccess.framework/Info.plist")),format:nil) as! [String:Any]
    precondition(frameworkInfo["CFBundlePackageType"] as? String=="FMWK")
    print("PASS: GameAccess is embedded as an iPhoneOS framework with standard metadata")
    let wrapped=try IPAPackage.extract(root.appendingPathComponent("fixture.ipa"),into:root.appendingPathComponent("Wrapped"))
    try wrapped.inject([InjectedFile(path:root.appendingPathComponent("libParent.dylib").path),InjectedFile(path:root.appendingPathComponent("libLeaf.dylib").path)])
    try DistributionAudit.validate(wrapped)
    let dependency=try Command.require("/usr/bin/xcrun",["otool","-L",wrapped.app.appendingPathComponent("Frameworks/libParent.framework/libParent").path]).text
    precondition(dependency.contains("@loader_path/../libLeaf.framework/libLeaf"))
    try wrapped.export(root.appendingPathComponent("wrapped.ipa"))
    print("PASS: arbitrary injected dylibs become frameworks and inter-library dependencies are rewritten on copies")
    let swift=try IPAPackage.extract(root.appendingPathComponent("swift.ipa"),into:root.appendingPathComponent("SwiftCheck"))
    try DistributionAudit.validate(swift)
    let archive=try InputArchive.prepare(root.appendingPathComponent("Swift.xcarchive"),into:root.appendingPathComponent("SwiftArchiveCheck"))
    try DistributionAudit.validate(archive)
    let appInput=try InputArchive.prepare(root.appendingPathComponent("SwiftAppInput/Payload/Fixture.app"),into:root.appendingPathComponent("SwiftAppCheck"))
    try DistributionAudit.validate(appInput)
    let ipaSupport=try Data(contentsOf:swift.root.appendingPathComponent("SwiftSupport/iphoneos/libswiftFixture.dylib")),archiveSupport=try Data(contentsOf:archive.root.appendingPathComponent("SwiftSupport/iphoneos/libswiftFixture.dylib"))
    precondition(ipaSupport==archiveSupport)
    for name in ["swift-missing.ipa","swift-mismatch.ipa","swift-extra.ipa","loose.ipa"] {
        let invalid=try IPAPackage.extract(root.appendingPathComponent(name),into:root.appendingPathComponent("Invalid-"+name))
        do {try DistributionAudit.validate(invalid);fatalError("Invalid distribution packaging accepted: \(name)")}catch{}
    }
    print("PASS: SwiftSupport survives archive normalization; missing/mismatched/extra support and loose dylibs are rejected")
    let repair=try IPAPackage.extract(root.appendingPathComponent("swift-missing.ipa"),into:root.appendingPathComponent("SwiftRepair"))
    try DistributionAudit.repairAndValidate(repair,swiftDirectories:[root.appendingPathComponent("SwiftPayload/SwiftSupport/iphoneos")])
    let repaired=try Data(contentsOf:repair.root.appendingPathComponent("SwiftSupport/iphoneos/libswiftFixture.dylib"))
    precondition(repaired==ipaSupport)
    let unavailable=try IPAPackage.extract(root.appendingPathComponent("swift-missing.ipa"),into:root.appendingPathComponent("SwiftNoMatch"))
    do {try DistributionAudit.repairAndValidate(unavailable,swiftDirectories:[]);fatalError("Missing Swift library was guessed")}catch{}
    print("PASS: missing SwiftSupport is restored only from an exact matching UUID/architecture; unavailable versions are not guessed")
    let builds=try SigningPlan.builds(count:5,first:"100")
    precondition(builds==["100","101","102","103","104"])
    let filenames=SigningPlan.filenames("Game-signed.ipa",builds:builds)
    precondition(filenames==builds.map{"Game-signed-b"+$0+".ipa"} && Set(filenames).count==5)
    let single=try SigningPlan.builds(count:1,first:"1.2.3");precondition(single==["1.2.3"])
    for invalid in ["","0","-1","1.2","1e2","１２３","9999999999999999999"] {
        do {_ = try SigningPlan.builds(count:5,first:invalid);fatalError("Invalid batch build accepted")}catch{}
    }
    do {_ = try SigningPlan.builds(count:2,first:"100");fatalError("Invalid count accepted")}catch{}
    var legacy=try JSONSerialization.jsonObject(with:JSONEncoder().encode(catalog)) as! [String:Any]
    legacy.removeValue(forKey:"signingBatch")
    _ = try JSONDecoder().decode(Catalog.self,from:JSONSerialization.data(withJSONObject:legacy))
    print("PASS: five-build planner rejects invalid numbers/counts, preserves single-build options, makes unique filenames and loads legacy catalogs")
    print("Native core: 16 checks passed")
 }
}
