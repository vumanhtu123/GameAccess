import Foundation
import Security

struct StudioError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct InjectedFile: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var path: String
    var resource = false
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}
struct SigningOptions: Codable, Equatable {
    var displayName = ""
    var entitlementsPath = ""
    var ignorePlugIns = false
    var noGetTaskAllow = true
}
// A batch is one signing session and one game, with distinct IPA artifacts.
struct SignedArtifact:Codable,Equatable,Identifiable {
    var id:String
    var version:String
    var build:String
    var bundleID:String
    var outputPath:String
    var builtAt:Date
    var isExpired:Bool {builtAt.addingTimeInterval(90*86400)<=Date()}
}
struct SigningBatch:Codable {
    var id=UUID().uuidString
    var gameID:String?
    var state="running"
    var current=0
    var completed=0
    var builds:[String]
    var message="Đang chuẩn bị ký 5 bản…"
}
enum SigningPlan {
    static func builds(count:Int,first:String)throws->[String] {
        guard count==1 || count==5 else{throw StudioError("Chỉ hỗ trợ ký 1 hoặc 5 bản.")}
        if count==1 {return [first]}
        guard !first.isEmpty,first.count<=18,first.utf8.allSatisfy({$0>=48 && $0<=57}),let number=Int64(first),number>0,number<=Int64.max-4 else {
            throw StudioError("Ký 5 bản cần Build là số nguyên dương, tối đa 18 chữ số (ví dụ 100 → 104).")
        }
        return (0..<5).map{String(number+Int64($0))}
    }
    static func filenames(_ filename:String,builds:[String])->[String] {
        guard builds.count>1 else{return [filename]}
        let url=URL(fileURLWithPath:filename),stem=url.deletingPathExtension().lastPathComponent
        return builds.map{stem+"-b"+$0+"."+url.pathExtension}
    }
}
struct PendingBuild: Codable, Equatable {
    var id=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
    var completedAt: Date
    var version: String
    var build: String
    var request: [String:Any] {["build_id":id,"built_at":Int(completedAt.timeIntervalSince1970),"version":version,"build":build]}
}
struct TransporterVerification:Codable,Equatable,Identifiable {
    var id=UUID().uuidString
    var artifactSHA256:String
    var state="verifying"
    var errors:[String]=[]
    var warnings:[String]=[]
    var summary="Đang Verify với Apple…"
    var startedAt=Date()
    var completedAt:Date?
    // Only fresh CLI results authorize this delivery driver; legacy GUI/CLI
    // receipts remain readable but cannot cross the driver/account boundary.
    var driver:String?
    var credentialID:String?
    var packagePath:String?
    var statusText:String?
    var allowsUpload:Bool {driver=="apple_validate_transporter_v2" && credentialID != nil && state=="passed" && errors.isEmpty && completedAt != nil && packagePath != nil}
}
struct TransporterDeliveryReport:Codable,Equatable {
    var errors:[String]=[]
    var warnings:[String]=[]
    var exitCode:Int32?
    var timedOut=false
    var incomplete=false
    var context:[String]?
    var deliveryID:String?
    var appleStatus:String?
    var recordedAt=Date()
}
struct TransporterDeliveryFailure:LocalizedError {
    var report:TransporterDeliveryReport
    var errorDescription:String? {report.errors.first ?? "Transporter CLI chưa xác nhận upload hoàn tất."}
}
struct IPAReview: Codable, Identifiable, Equatable {
    var id=UUID().uuidString
    var gameID:String
    var gameName:String
    var sourcePath:String
    var fileName:String
    var version:String
    var build:String
    var bundleID:String
    var buildID:String
    var bytes:Int64
    var sha256:String
    var builtAt:Date?
    var reviewedAt=Date()
    // A handoff is not proof that Apple has accepted or processed the build.
    var deliveryState="ready"
    var handedOffAt:Date?
    var deliveryMessage="Đã kiểm tra IPA. Chờ bạn xác nhận Verify bằng Transporter."
    var verification:TransporterVerification?
    var deliveryReport:TransporterDeliveryReport?
    var artifactID:String?
    func matches(_ game:StudioGame)->Bool {
        guard gameID==game.id,!game.deleted,!game.isExpired,game.bundleID==bundleID else{return false}
        if let artifactID=artifactID {
            guard let artifact=game.signedArtifacts?.first(where:{$0.id==artifactID}),!artifact.isExpired else{return false}
            return artifact.id==buildID && artifact.outputPath==sourcePath && artifact.version==version && artifact.build==build && artifact.bundleID==bundleID && artifact.builtAt==builtAt
        }
        return game.builtAt==builtAt && game.outputPath==sourcePath && game.signedVersion==version && game.signedBuild==build &&
        (game.pendingBuild?.id ?? game.releaseID ?? "")==buildID
    }
}
struct IPABatchApproval:Codable,Equatable,Identifiable {
    struct Member:Codable,Equatable {var reviewID:String;var sha256:String}
    var id=UUID().uuidString
    var batchID:String
    var representativeReviewID:String
    var verificationID:String
    var credentialID:String
    var payloadSHA256:String
    var members:[Member]
    var checkedAt=Date()
}
struct IPADeliveryBatch:Codable,Equatable,Identifiable {
    var id=UUID().uuidString
    var gameID:String
    var artifactIDs:[String]
    var reviews:[IPAReview]
    var operation:String?
    var approval:IPABatchApproval?
    func matches(_ game:StudioGame)->Bool {
        guard gameID==game.id,!game.deleted,!game.isExpired,let artifacts=game.signedArtifacts,
              artifacts.count==5,artifactIDs==artifacts.map(\.id),Set(artifactIDs).count==5,
              reviews.count==5,Set(reviews.map(\.id)).count==5 else{return false}
        let builds=artifacts.compactMap{UInt64($0.build)}
        guard builds.count==5,builds[0]<=UInt64.max-4,Set(artifacts.map(\.version)).count==1,
              builds.enumerated().allSatisfy({$0.element==builds[0]+UInt64($0.offset)}) else{return false}
        return zip(reviews,artifacts).allSatisfy {review,artifact in
            review.buildID==artifact.id && review.matches(game) && review.sourcePath==artifact.outputPath &&
            review.version==artifact.version && review.build==artifact.build && review.bundleID==artifact.bundleID
        }
    }
    var uploadedCount:Int {reviews.filter{$0.deliveryState=="delivery_requested"}.count}
    var uncertainCount:Int {reviews.filter{["delivery_attention","delivering"].contains($0.deliveryState)}.count}
    var unattempted:[IPAReview] {reviews.filter{!$0.hasDeliveryAttempt}}
    func representative(credentialID:String)->IPAReview? {
        // A known Apple rejection must be resolved, never hidden by a different
        // member's successful result. More than one rejection blocks sharing.
        let rejected=reviews.filter{$0.verification?.state=="failed" || $0.deliveryState=="verify_failed"}
        if !rejected.isEmpty {return rejected.count==1 && !rejected[0].hasDeliveryAttempt ? rejected[0]:nil}
        if let existing=reviews.last(where:{$0.verification?.allowsUpload==true && $0.verification?.artifactSHA256==$0.sha256 && $0.verification?.credentialID==credentialID}) {return existing}
        return unattempted.last
    }
    func sharedVerification(credentialID:String)->TransporterVerification? {
        guard let proof=approval,proof.batchID==id,proof.credentialID==credentialID,
              proof.payloadSHA256.count==64,proof.payloadSHA256.allSatisfy({$0.isHexDigit}),
              proof.members==reviews.map({IPABatchApproval.Member(reviewID:$0.id,sha256:$0.sha256)}),
              !reviews.contains(where:{$0.verification?.state=="failed" || $0.deliveryState=="verify_failed"}),
              let representative=reviews.first(where:{$0.id==proof.representativeReviewID}),
              let result=representative.verification,result.id==proof.verificationID,result.allowsUpload,
              result.credentialID==credentialID,result.artifactSHA256==representative.sha256 else{return nil}
        return result
    }
    func authorizationID(_ ticket:IPAReview,credentialID:String)->String? {
        guard let member=reviews.first(where:{$0.id==ticket.id && $0.sha256==ticket.sha256}) else{return nil}
        if member.verifiedForDelivery(credentialID:credentialID) {return member.verification?.id}
        return sharedVerification(credentialID:credentialID) != nil ? approval?.id:nil
    }
    func warnings(_ ticket:IPAReview,credentialID:String)->[String] {
        ticket.verifiedForDelivery(credentialID:credentialID) ? ticket.verification?.warnings ?? [] : sharedVerification(credentialID:credentialID)?.warnings ?? []
    }
    func needsVerification(credentialID:String)->[IPAReview] {
        guard !unattempted.isEmpty,deliverable(credentialID:credentialID).isEmpty,
              let item=representative(credentialID:credentialID) else{return []}
        return [item]
    }
    func deliverable(credentialID:String)->[IPAReview] {
        let remaining=unattempted
        return !remaining.isEmpty && remaining.allSatisfy{authorizationID($0,credentialID:credentialID) != nil} ? remaining:[]
    }
}
extension IPAReview {
    var hasDeliveryAttempt:Bool {handedOffAt != nil || deliveryReport != nil || ["delivering","delivery_requested","delivery_attention"].contains(deliveryState)}
    func verifiedForDelivery(credentialID:String)->Bool {
        deliveryState=="verified" && verification?.allowsUpload==true && verification?.artifactSHA256==sha256 && verification?.credentialID==credentialID
    }
}
struct StudioGame: Codable, Identifiable {
    var id: String
    var name: String
    var bundleID: String
    var version = ""
    var build = ""
    var signedVersion = ""
    var signedBuild = ""
    var outputPath = ""
    var createdAt = Date()
    var expiresAt: Date?
    var builtAt: Date?
    var pendingBuild: PendingBuild?
    var releaseID: String?
    var appStoreID = ""
    var locked = false
    var deleted = false
    var managed = false
    var files: [InjectedFile] = []
    var profilePath = ""
    var identity = ""
    var apiOrigin = ""
    var signingOptions: SigningOptions?
    var signedArtifacts:[SignedArtifact]?
    var deliveryBatch:IPADeliveryBatch?
    var isExpired: Bool { expiresAt.map { $0 <= Date() } ?? false }
    var hasSuccessfulBuild: Bool { !outputPath.isEmpty }
    var visible: Bool { !deleted && !isExpired && hasSuccessfulBuild }
    static func historyName(_ proposed: String) throws -> String {
        let name=proposed.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, name.count<=120, name.rangeOfCharacter(from:.controlCharacters)==nil else {
            throw StudioError("Tên cần từ 1 đến 120 ký tự và không chứa ký tự xuống dòng.")
        }
        return name
    }
    var status: String {
        if deleted { return "Đã xóa" }
        if isExpired { return "Hết hạn" }
        if pendingBuild != nil {return locked ? "Đã khóa · Chờ đồng bộ" : "Chờ đồng bộ hạn"}
        if locked { return "Đã khóa" }
        if !managed { return "Chỉ ký IPA" }
        return releaseID == nil ? "Chờ xác nhận build" : "Đang mở"
    }
    mutating func recordSuccessfulBuild(version:String,build:String,output:String,at:Date=Date()) {
        let completed=Date(timeIntervalSince1970:floor(at.timeIntervalSince1970))
        signedArtifacts=nil;deliveryBatch=nil
        signedVersion=version;signedBuild=build;outputPath=output;builtAt=completed
        let pending=PendingBuild(completedAt:completed,version:version,build:build)
        if managed {pendingBuild=pending}
        else {self.version=version;self.build=build;expiresAt=completed.addingTimeInterval(90*86400);releaseID=pending.id;pendingBuild=nil}
    }
    mutating func applyServerRow(_ row:[String:Any]) throws {
        guard row["id"] as? String==id,let enabled=row["enabled"] as? Int else{throw StudioError("Server trả trạng thái game không hợp lệ.")}
        locked=enabled==0
        expiresAt=(row["expires_at"] as? Double).map{Date(timeIntervalSince1970:$0)}
        builtAt=(row["built_at"] as? Double ?? row["uploaded_at"] as? Double).map{Date(timeIntervalSince1970:$0)}
        releaseID=row["active_release_id"] as? String
        version=row["version"] as? String ?? "";build=row["build"] as? String ?? ""
        if pendingBuild?.id==releaseID {pendingBuild=nil}
    }
    static func make(name: String, bundleID: String) -> StudioGame {
        StudioGame(id: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(24).description, name: name, bundleID: bundleID)
    }
}
struct StudioSettings: Codable {
    var defaultSigningOptions: SigningOptions?
    var apiURL = ""
    var issuerID = ""
    var appleKeyID = ""
    var outputDirectory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/GameAccess").path
    var identity = ""
    var profilePath = ""
}
struct Catalog: Codable {
    var schema = 1
    var settings = StudioSettings()
    var games: [StudioGame] = []
    var ipaReview:IPAReview?
    var signingBatch:SigningBatch?
    var deliveryBatchGameID:String?
}
final class CatalogStore {
    let directory: URL
    let file: URL
    init(directory: URL? = nil) throws {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("GameAccess Studio")
        file = self.directory.appendingPathComponent("catalog.json")
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    func load() throws -> Catalog {
        guard FileManager.default.fileExists(atPath: file.path) else { return Catalog() }
        let value = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
        guard value.schema == 1 else { throw StudioError("Dữ liệu thuộc phiên bản app mới hơn.") }
        guard Set(value.games.map(\.id)).count == value.games.count else { throw StudioError("Danh sách có Game ID trùng. Hãy khôi phục bản sao dữ liệu.") }
        return value
    }
    func save(_ catalog: Catalog) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(catalog).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
enum Secrets {
    static let service = "vn.gameaccess.studio"
    static func read(_ name: String) throws -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name, kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne] as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else { throw StudioError("Không đọc được Keychain (\(status)).") }
        return value
    }
    static func write(_ name: String, _ value: String) throws {
        let query = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name] as [CFString: Any]
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query; insert[kSecValueData] = data; insert[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(insert as CFDictionary, nil)
            guard added == errSecSuccess else { throw StudioError("Không lưu được Keychain (\(added)).") }; return
        }
        guard status == errSecSuccess else { throw StudioError("Không lưu được Keychain (\(status)).") }
    }
    static func gameKey(_ id: String, create: Bool) throws -> String {
        if let existing = try read("game.\(id)") { return existing }
        guard create else { throw StudioError("Thiếu key gốc của game trong Keychain. App sẽ không tạo key thay thế khi Update.") }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw StudioError("Không tạo được key.") }
        let value = bytes.map { String(format: "%02x", $0) }.joined()
        try write("game.\(id)", value)
        return value
    }
}
