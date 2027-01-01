import Foundation

@main struct PackagingProbe {
    static func main() throws {
        let input=URL(fileURLWithPath:CommandLine.arguments[1]),runtime=URL(fileURLWithPath:CommandLine.arguments[2])
        let work=FileManager.default.temporaryDirectory.appendingPathComponent("gameaccess-packaging-probe-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:work)}
        let package=try InputArchive.prepare(input,into:work)
        try DistributionAudit.repairAndValidate(package)
        try package.inject([InjectedFile(path:runtime.path)])
        try DistributionAudit.validate(package)
        guard FileManager.default.fileExists(atPath:package.app.appendingPathComponent("Frameworks/GameAccess.framework/GameAccess").path),!FileManager.default.fileExists(atPath:package.app.appendingPathComponent("Frameworks/GameAccess.dylib").path) else{throw StudioError("Runtime packaging is incorrect")}
        print("PASS: source IPA preflight and framework injection on a temporary copy (\(package.bundle)); no signing credential, server call, game key or catalog used")
    }
}
