// Non-destructive regression checks for the signing adapter.
import Cocoa
class AppDelegate:NSObject,NSApplicationDelegate {var mainView:MainView!}
class UpdatesController {static func checkForUpdate(){}}
class RecoveryProbe:SignerBridge {
    var calls=0
    override func performCertificateTest(_ certificate:String,tempFolder:String)->Bool? {
        calls+=1
        if calls==1 {setStatus("Error testing codesign (simulated)");return false}
        setStatus("Ready after retry (simulated)");return true
    }
}
@main struct SigningAudit {
    static func main() throws {
        let app=NSApplication.shared,delegate=AppDelegate();app.delegate=delegate
        let bridge=SignerBridge(frame:.zero);delegate.mainView=bridge
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("gameaccess-signing-audit-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        bridge.configure(input:root.appendingPathComponent("fixture.ipa"),output:root.appendingPathComponent("output.ipa"),identity:"-",profile:"",bundle:"")
        precondition(bridge.noGetTaskAllowCheckbox.state == .on && bridge.ignorePluginsCheckbox.state == .off)
        print("PASS: signing checkbox defaults match upstream XIB")
        let plugin=root.appendingPathComponent("Payload/Fixture.app/PlugIns/Widget.appex")
        try FileManager.default.createDirectory(at:plugin,withIntermediateDirectories:true)
        bridge.shouldCheckPlugins=false;var visited:[String]=[]
        bridge.recursiveDirectorySearch(root.appendingPathComponent("Payload/Fixture.app").path,extensions:["appex"]){visited.append($0)}
        precondition(visited.isEmpty)
        bridge.shouldCheckPlugins=true
        bridge.recursiveDirectorySearch(root.appendingPathComponent("Payload/Fixture.app").path,extensions:["appex"]){visited.append($0)}
        precondition(visited.contains(plugin.path))
        print("PASS: Ignore PlugIns actually filters traversal, normal mode still visits extension")
        let fixture=root.appendingPathComponent("Payload/Fixture.app")
        let resources=fixture.appendingPathComponent("Data/Managed/mono/4.0")
        try FileManager.default.createDirectory(at:resources,withIntermediateDirectories:true)
        for name in ["texture.pvr","asset.vis","metadata.0","managed.so"] {
            try Data("resource bytes, not Mach-O".utf8).write(to:resources.appendingPathComponent(name))
        }
        let native=resources.appendingPathComponent("native-without-extension")
        try FileManager.default.copyItem(at:URL(fileURLWithPath:"/usr/bin/true"),to:native)
        let egg=fixture.appendingPathComponent("archive.egg")
        try Data("archive fixture".utf8).write(to:egg)
        var code:[String]=[],eggs:[String]=[]
        bridge.recursiveDirectorySearch(fixture.path,extensions:bridge.signableExtensions){code.append($0)}
        bridge.recursiveDirectorySearch(fixture.path,extensions:["egg"]){eggs.append($0)}
        precondition(code.contains(native.path) && code.contains(plugin.path))
        precondition(!code.contains(resources.path) && !code.contains{$0.hasSuffix("texture.pvr") || $0.hasSuffix("asset.vis") || $0.hasSuffix("metadata.0") || $0.hasSuffix("managed.so")})
        precondition(eggs == [egg.path])
        print("PASS: Unity mono/4.0 and extension-like assets remain resources; nested Mach-O is visited; egg pass excludes binaries")
        var options=SigningOptions();options.displayName="Fixture Name";options.entitlementsPath="/tmp/fixture.entitlements";options.ignorePlugIns=true;options.noGetTaskAllow=false
        bridge.configure(input:root.appendingPathComponent("f.ipa"),output:root.appendingPathComponent("o.ipa"),identity:"-",profile:"",bundle:"vn.profile.fixture",version:"2.0",build:"20",options:options)
        precondition(bridge.appDisplayName.stringValue=="Fixture Name" && bridge.newEntitlementsPath==options.entitlementsPath)
        precondition(bridge.appShortVersion.stringValue=="2.0" && bridge.appVersion.stringValue=="20")
        precondition(bridge.ignorePluginsCheckbox.state == .on && bridge.noGetTaskAllowCheckbox.state == .off)
        print("PASS: every upstream signing field reaches the matching outlet")
        let retry=RecoveryProbe(frame:.zero)
        retry.configure(input:root.appendingPathComponent("f.ipa"),output:root.appendingPathComponent("o.ipa"),identity:"-",profile:"",bundle:"")
        precondition(retry.testSigning("-",tempFolder:root.path)==false)
        precondition(!retry.hasPayloadFailure && !retry.certificatePreflightPassed)
        precondition(retry.testSigning("-",tempFolder:root.path)==true)
        precondition(!retry.hasPayloadFailure && retry.certificatePreflightPassed)
        print("PASS: failed preflight then successful retry does not poison payload result")
        withExtendedLifetime(delegate){}
        print("Adapter audit: 5 checks passed; no signing, certificate repair or Keychain changes.")
    }
}
