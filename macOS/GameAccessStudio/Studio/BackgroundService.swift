import AppKit
import ServiceManagement
import Security
import CryptoKit
import Darwin

@MainActor final class BackgroundService:NSObject,NSMenuDelegate {
    private weak var state:StudioState?
    private var item:NSStatusItem?
    private var signalSource:DispatchSourceSignal?
    private let startedAt=Date()
    private let defaults:UserDefaults
    private var loginMessage=""
    private static let registrationKey="background-login-requested-v1"
    private static var lockFD:Int32 = -1
    init(state:StudioState,defaults:UserDefaults = .standard){self.state=state;self.defaults=defaults;super.init()}
    static func acquireInstance(directory:URL)throws->Bool {
        if NSRunningApplication.runningApplications(withBundleIdentifier:"vn.gameaccess.studio").contains(where:{$0.processIdentifier != getpid() && !$0.isTerminated}) {return false}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let path=directory.appendingPathComponent("service.lock").path
        let fd=Darwin.open(path,O_CREAT|O_RDWR|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw StudioError("Không mở được khóa phiên dịch vụ nền.")}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else{close(fd);return false}
        lockFD=fd;return true
    }
    func start(registerAtLogin:Bool=true) {
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength);self.item=item
        item.button?.image=NSImage(systemSymbolName:"gamecontroller.fill",accessibilityDescription:"GameAccess đang chạy nền")
        item.button?.toolTip="GameAccess · Điều khiển qua web Tailscale"
        let menu=NSMenu();menu.delegate=self
        menu.addItem(withTitle:"Mở web GameAccess",action:#selector(openWeb),keyEquivalent:"").target=self
        menu.addItem(.separator())
        menu.addItem(withTitle:"Tự chạy khi đăng nhập Mac",action:#selector(toggleLogin),keyEquivalent:"").target=self
        menu.addItem(withTitle:"Mở Mục đăng nhập trên Mac…",action:#selector(openLoginSettings),keyEquivalent:"").target=self
        menu.addItem(.separator())
        menu.addItem(withTitle:"Thoát dịch vụ GameAccess",action:#selector(stop),keyEquivalent:"").target=self
        item.menu=menu
        signal(SIGTERM,SIG_IGN)
        let source=DispatchSource.makeSignalSource(signal:SIGTERM,queue:.main)
        source.setEventHandler {NSApplication.shared.terminate(nil)};source.resume();signalSource=source
        state?.backgroundStatus = {[weak self] in self?.snapshot ?? [:]}
        state?.backgroundLogin = {[weak self] enabled in try self?.setLogin(enabled)}
        state?.backgroundLoginSettings = {SMAppService.openSystemSettingsLoginItems()}
        // Register only the installed bundle, once. Do not re-enable an item the
        // user later disables in System Settings, or register a build/test copy.
        if registerAtLogin,Self.isInstalledBundle,!defaults.bool(forKey:Self.registrationKey) {
            defaults.set(true,forKey:Self.registrationKey)
            do{try setLogin(true)}catch{loginMessage=error.localizedDescription}
        }
    }
    static var isInstalledBundle:Bool {
        Bundle.main.bundleURL.standardizedFileURL.path == FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/GameAccess Studio.app").standardizedFileURL.path
    }
    func setLogin(_ enabled:Bool)throws {
        guard Self.isInstalledBundle else{throw StudioError("Chỉ bật tự khởi động từ bản đã cài trong Applications của bạn.")}
        if enabled {
            if SMAppService.mainApp.status != .enabled {try SMAppService.mainApp.register()}
        }else if SMAppService.mainApp.status != .notRegistered {try SMAppService.mainApp.unregister()}
        defaults.set(true,forKey:Self.registrationKey)
        loginMessage=SMAppService.mainApp.status == .requiresApproval ? "macOS đang chờ bạn cho phép tại Mục đăng nhập.":""
    }
    var snapshot:[String:Any] {
        let status:String
        switch SMAppService.mainApp.status {
        case .enabled:status="enabled"
        case .requiresApproval:status="requiresApproval"
        case .notRegistered:status="disabled"
        default:status="unavailable"
        }
        return ["mode":"background","pid":Int(getpid()),"startedAt":startedAt.timeIntervalSince1970,"mainWindowVisible":NSApplication.shared.windows.contains{$0.isVisible && $0.level == .normal && !($0 is NSPanel)},"loginStatus":status,"loginMessage":loginMessage,"signing":Self.signingInfo]
    }
    private static let signingInfo:[String:Any] = {
        var code:SecStaticCode?,information:CFDictionary?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL,[],&code)==errSecSuccess,let code=code,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&information)==errSecSuccess,
              let info=information as? [String:Any],let certificates=info[kSecCodeInfoCertificates as String] as? [SecCertificate],let leaf=certificates.first else{return ["stable":false,"kind":"adhoc","name":"Chữ ký tạm ad-hoc"]}
        var commonName:CFString?;SecCertificateCopyCommonName(leaf,&commonName)
        let name=commonName as String? ?? "Chứng chỉ ký Mac"
        let digest=SHA256.hash(data:SecCertificateCopyData(leaf) as Data).map{String(format:"%02x",$0)}.joined()
        return ["stable":true,"kind":name.hasPrefix("Developer ID Application:") ? "developerID":"local","name":name,"sha256":digest]
    }()
    func menuWillOpen(_ menu:NSMenu) {
        menu.items.first{$0.action == #selector(toggleLogin)}?.state=SMAppService.mainApp.status == .enabled ? .on:.off
        menu.items.first{$0.action == #selector(stop)}?.isEnabled=state?.maintenanceBlocked != true
    }
    @objc func openWeb(){NSWorkspace.shared.open(URL(string:state?.webURL.isEmpty==false ? state!.webURL:"http://127.0.0.1:8793")!)}
    @objc private func toggleLogin(){do{try setLogin(SMAppService.mainApp.status != .enabled)}catch{state?.error=error.localizedDescription}}
    @objc private func openLoginSettings(){SMAppService.openSystemSettingsLoginItems()}
    @objc private func stop(){NSApplication.shared.terminate(nil)}
    func shutdown(){signalSource?.cancel();signalSource=nil;if Self.lockFD>=0{close(Self.lockFD);Self.lockFD = -1}}
}
