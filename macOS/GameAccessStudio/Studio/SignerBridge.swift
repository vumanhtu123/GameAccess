import Cocoa

// Upstream MainView.swift remains unchanged. This adapter wires every signing control
// and filters resource paths before invoking the original signing engine.
class SignerBridge: MainView {
    var progress: ((String)->Void)?
    private let stateLock=NSLock()
    private let signingQueue=DispatchQueue(label:"vn.gameaccess.studio.signing",qos:.userInitiated)
    private var testingCertificate=false
    private var payloadFailed=false
    private var certificatePassed=false
    private(set) var signedPayloadPaths:[String]=[]
    var hasPayloadFailure: Bool {stateLock.lock();defer{stateLock.unlock()};return payloadFailed}
    var certificatePreflightPassed: Bool {stateLock.lock();defer{stateLock.unlock()};return certificatePassed}
    override init(frame: NSRect) {super.init(frame:frame);setup()}
    required init?(coder: NSCoder) {fatalError("Programmatic bridge")}
    private func setup() {
        InputFileText=NSTextField();CodesigningCertsPopup=NSPopUpButton();ProvisioningProfilesPopup=NSPopUpButton()
        StatusLabel=NSTextField();BrowseButton=NSButton();StartButton=NSButton();NewApplicationIDTextField=NSTextField()
        downloadProgress=NSProgressIndicator();appDisplayName=NSTextField();appShortVersion=NSTextField();appVersion=NSTextField()
        ignorePluginsCheckbox=NSButton(checkboxWithTitle:"",target:nil,action:nil);noGetTaskAllowCheckbox=NSButton(checkboxWithTitle:"",target:nil,action:nil)
        NewEntitlementsTextField=NSTextField();newEntitlementsPath="";NibLoaded=true
        noGetTaskAllowCheckbox.state = .on
    }
    override func setStatus(_ status: String) {
        // A recoverable certificate test or cleanup warning must not poison payload status.
        SessionLog.append(status)
        DispatchQueue.main.async {self.progress?(status)}
    }
    override func controlsEnabled(_ enabled: Bool) {}
    override func codeSign(_ file: String, certificate: String, entitlements: String?, before: ((String,String,String?)->Void)?, after: ((String,String,String?,AppSignerTaskOutput)->Void)?) -> AppSignerTaskOutput {
        let result=super.codeSign(file,certificate:certificate,entitlements:entitlements,before:before,after:after)
        stateLock.lock()
        if !testingCertificate {signedPayloadPaths.append(file);if result.status != 0 {payloadFailed=true}}
        stateLock.unlock()
        return result
    }
    func performCertificateTest(_ certificate: String,tempFolder: String)->Bool? {
        super.testSigning(certificate,tempFolder:tempFolder)
    }
    override func testSigning(_ certificate: String,tempFolder: String)->Bool? {
        stateLock.lock();testingCertificate=true;stateLock.unlock()
        let result=performCertificateTest(certificate,tempFolder:tempFolder)
        stateLock.lock();testingCertificate=false;certificatePassed=result==true;stateLock.unlock()
        return result
    }
    override func recursiveDirectorySearch(_ path: String,extensions:[String],found:((String)->Void)) {
        if shouldCheckPlugins==false && URL(fileURLWithPath:path).lastPathComponent.caseInsensitiveCompare("PlugIns") == .orderedSame {return}
        super.recursiveDirectorySearch(path,extensions:extensions) { candidate in
            var directory:ObjCBool=false
            guard self.fileManager.fileExists(atPath:candidate,isDirectory:&directory) else{return}
            let suffix=URL(fileURLWithPath:candidate).pathExtension.lowercased()
            // Upstream includes every Mach-O even in its .egg-only pass, and
            // treats a resource directory named 4.0 as code because of '.0'.
            // Preserve those resources; visit only archives in the egg pass
            // and actual code/bundles in the signing pass.
            if extensions == ["egg"] {
                if !directory.boolValue && suffix == "egg" {found(candidate)}
            } else if directory.boolValue {
                if ["app","appex","framework"].contains(suffix) && extensions.contains(suffix) {found(candidate)}
            } else if self.checkMachOFile(candidate) {found(candidate)}
        }
    }
    override func checkMachOFile(_ path:String)->Bool {
        var directory:ObjCBool=false
        guard fileManager.fileExists(atPath:path,isDirectory:&directory),!directory.boolValue,
              let file=FileHandle(forReadingAtPath:path) else{return false}
        defer{try? file.close()}
        let magic=file.readData(ofLength:4)
        // Mach-O 32/64-bit and universal, in either byte order. Extensions
        // alone do not identify executable code (.pvr/.vis may be assets).
        return [[UInt8](arrayLiteral:0xce,0xfa,0xed,0xfe),[0xcf,0xfa,0xed,0xfe],
                [0xfe,0xed,0xfa,0xce],[0xfe,0xed,0xfa,0xcf],
                [0xca,0xfe,0xba,0xbe],[0xbe,0xba,0xfe,0xca],
                [0xca,0xfe,0xba,0xbf],[0xbf,0xba,0xfe,0xca]].contains(Array(magic))
    }
    func configure(input: URL,output: URL,identity: String,profile: String,bundle: String,version: String="",build: String="",options: SigningOptions=SigningOptions()) {
        InputFileText.stringValue=input.path;outputFile=output.path
        CodesigningCertsPopup.removeAllItems();CodesigningCertsPopup.addItem(withTitle:identity);CodesigningCertsPopup.selectItem(at:0)
        profileFilename=profile.isEmpty ? nil : profile
        NewApplicationIDTextField.stringValue=bundle
        appShortVersion.stringValue=version;appVersion.stringValue=build;appDisplayName.stringValue=options.displayName
        NewEntitlementsTextField.stringValue=options.entitlementsPath;newEntitlementsPath=options.entitlementsPath
        ignorePluginsCheckbox.state=options.ignorePlugIns ? .on : .off
        noGetTaskAllowCheckbox.state=options.noGetTaskAllow ? .on : .off
        shouldCheckPlugins = !options.ignorePlugIns;shouldSkipGetTaskAllow=options.noGetTaskAllow
        stateLock.lock();payloadFailed=false;certificatePassed=false;testingCertificate=false;signedPayloadPaths=[];stateLock.unlock()
    }
    // The upstream engine synchronously reads AppKit outlets on DispatchQueue.main.
    // A Swift Task can inherit UI isolation; a dedicated GCD queue guarantees this
    // synchronous engine never enters from the main thread.
    func runOriginalInBackground() async throws {
        try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
            signingQueue.async {
                do {try self.runOriginal();continuation.resume(returning:())}
                catch {continuation.resume(throwing:error)}
            }
        }
    }
    func runOriginal() throws {
        guard !Thread.isMainThread else{throw StudioError("Engine ký cần chạy trên luồng nền. Tác vụ đã dừng an toàn trước khi ký.")}
        SessionLog.append("Khởi chạy engine ký trên luồng nền.")
        signingThread()
        guard certificatePreflightPassed,!hasPayloadFailure,let path=outputFile,FileManager.default.fileExists(atPath:path) else {throw StudioError("iOS App Signer chưa xuất được kết quả hợp lệ. Xem nhật ký đầy đủ để biết bước lỗi.")}
    }
}

enum SessionLog {
    private static let lock=NSLock()
    static var url: URL? {guard Bundle.main.bundleIdentifier != nil else{return nil};return URL(fileURLWithPath:Log.logName)}
    static func append(_ message:String) {
        guard let url=url else{return}
        lock.lock();defer{lock.unlock()}
        if !FileManager.default.fileExists(atPath:url.path) {FileManager.default.createFile(atPath:url.path,contents:nil,attributes:[.posixPermissions:0o600])}
        guard let handle=try? FileHandle(forWritingTo:url) else{return}
        defer{try? handle.close()}
        try? handle.seekToEnd()
        try? handle.write(contentsOf:Data("\(Date().formatted()) \(message)\n".utf8))
    }
}
