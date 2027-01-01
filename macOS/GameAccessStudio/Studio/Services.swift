import Foundation
import CryptoKit

struct ShellResult { let status: Int32; let data: Data; var text: String { String(decoding: data, as: UTF8.self) } }
enum Command {
    static func run(_ executable: String, _ args: [String], directory: URL? = nil) throws -> ShellResult {
        let p = Process(); p.executableURL = URL(fileURLWithPath: executable); p.arguments = args; p.currentDirectoryURL = directory
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return ShellResult(status: p.terminationStatus, data: data)
    }
    static func require(_ executable: String, _ args: [String], directory: URL? = nil) throws -> ShellResult {
        let result = try run(executable, args, directory: directory)
        guard result.status == 0 else { throw StudioError("\(URL(fileURLWithPath: executable).lastPathComponent): \(result.text.suffix(1200))") }
        return result
    }
}
struct APIClient {
    let base: URL
    let secret: String
    init(origin: String, secret: String) throws {
        let origin=origin.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !origin.isEmpty else {throw StudioError("Chưa kết nối backend GameAccess. Mở Cài đặt để thêm địa chỉ server và khóa kết nối; chế độ Chỉ ký IPA không cần backend.")}
        guard let url = URL(string: origin), let host = url.host, url.user == nil, url.password == nil,
              (url.scheme == "https" || (url.scheme == "http" && ["127.0.0.1", "localhost"].contains(host))),
              url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil else { throw StudioError("Địa chỉ GameAccess phải là HTTPS origin, không có /api ở cuối. Local được dùng http://127.0.0.1:8792.") }
        guard secret.count >= 24 else { throw StudioError("Hãy nhập khóa kết nối GameAccess trong Cài đặt. Không cần đăng nhập.") }
        base = url; self.secret = secret
    }
    func call(_ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: base.appendingPathComponent(path)); request.timeoutInterval = 25
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        if let body = body {
            request.httpMethod = "POST"; request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
            request.setValue("same-origin", forHTTPHeaderField: "X-CSRF-Token")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (response as? HTTPURLResponse)?.statusCode == 401 {throw StudioError("Khóa kết nối GameAccess không hợp lệ. Kiểm tra Cài đặt.")}
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw StudioError(object["error"] as? String ?? "Không kết nối được GameAccess. Hãy kiểm tra API và mạng.") }
        return object
    }
    func register(_ game: StudioGame, key: String, bundle: String) async throws -> [String: Any] {
        try await call("api/admin/studio/games", body: ["game_id":game.id, "game_token":key, "name":game.name, "bundle_id":bundle])
    }
}
enum ProfileGuard {
    static func read(path: String) throws -> [String:Any] {
        let output=try Command.require("/usr/bin/security",["cms","-D","-i",path])
        guard let range=output.data.range(of:Data("<?xml".utf8)),let profile=try PropertyListSerialization.propertyList(from:output.data.subdata(in:range.lowerBound..<output.data.count),format:nil) as? [String:Any] else {throw StudioError("Không đọc được provisioning profile.")}
        return profile
    }
    static func pattern(applicationIdentifier: String) throws -> String {
        guard let dot=applicationIdentifier.firstIndex(of:"."),dot != applicationIdentifier.startIndex else {throw StudioError("Profile thiếu application-identifier hợp lệ.")}
        let value=String(applicationIdentifier[applicationIdentifier.index(after:dot)...])
        guard !value.isEmpty else {throw StudioError("Profile thiếu Bundle ID.")}
        return value
    }
    static func identifier(in profile: [String:Any]) throws -> String {
        guard let ent=profile["Entitlements"] as? [String:Any],let identifier=ent["application-identifier"] as? String else {throw StudioError("Profile thiếu application-identifier.")}
        return identifier
    }
    static func bundleID(applicationIdentifier: String, inputBundle: String) throws -> String {
        let allowed=try pattern(applicationIdentifier:applicationIdentifier)
        if allowed.contains("*") {
            guard (allowed=="*" || (allowed.hasSuffix(".*") && allowed.filter({$0=="*"}).count==1)),NSPredicate(format:"SELF LIKE %@",allowed).evaluate(with:inputBundle) else {throw StudioError("Profile wildcard \(allowed) không cho phép Bundle ID \(inputBundle) của IPA. Hãy chọn profile phù hợp.")}
            return inputBundle
        }
        return allowed
    }
    static func resolve(path: String, inputBundle: String, identity: String) throws -> String {
        guard !path.isEmpty else {return inputBundle}
        let profile=try read(path:path)
        guard let expiry=profile["ExpirationDate"] as? Date,expiry>Date() else{throw StudioError("Provisioning profile thiếu hạn hoặc đã hết hạn.")}
        let bundle=try bundleID(applicationIdentifier:identifier(in:profile),inputBundle:inputBundle)
        let certs=profile["DeveloperCertificates"] as? [Data] ?? []
        let fingerprints=certs.map{Insecure.SHA1.hash(data:$0).map{String(format:"%02X",$0)}.joined()}
        guard fingerprints.contains(identity.uppercased()) else{throw StudioError("Chứng chỉ đã chọn không thuộc provisioning profile này.")}
        return bundle
    }
}


struct BackendSetupInput: Decodable {
    let origin: String
    let adminKey: String
    static func decode(_ data:Data) throws -> BackendSetupInput {
        guard !data.isEmpty,data.count<=16384 else{throw StudioError("Cấu hình backend không hợp lệ.")}
        do{return try JSONDecoder().decode(Self.self,from:data)}catch{throw StudioError("Không đọc được cấu hình backend.")}
    }
    func verifiedClient() async throws -> APIClient {
        let client=try APIClient(origin:origin,secret:adminKey)
        let state=try await client.call("api/admin/studio/state")
        guard state["games"] is [[String:Any]],state["server_time"] is NSNumber else{throw StudioError("Server chưa hỗ trợ API Studio cần thiết.")}
        return client
    }
}
