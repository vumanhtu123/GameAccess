import Foundation
import CryptoKit
import AppKit

enum IPAReviewService {
    static func directory(_ root:URL,id:String) throws -> URL {
        guard let uuid=UUID(uuidString:id),uuid.uuidString==id else{throw StudioError("Mã kiểm tra IPA không hợp lệ.")}
        return root.resolvingSymlinksInPath().appendingPathComponent("Transporter Reviews",isDirectory:true).appendingPathComponent(id,isDirectory:true)
    }
    static func file(_ ticket:IPAReview,root:URL) throws -> URL {
        guard URL(fileURLWithPath:ticket.fileName).lastPathComponent==ticket.fileName,
              !ticket.fileName.contains("/"),!ticket.fileName.contains("\\"),ticket.fileName.lowercased().hasSuffix(".ipa") else{
            throw StudioError("Tên file IPA kiểm tra không hợp lệ.")
        }
        let folder=try directory(root,id:ticket.id),file=folder.appendingPathComponent(ticket.fileName)
        guard file.resolvingSymlinksInPath().path==file.standardizedFileURL.path,
              (try file.resourceValues(forKeys:[.isRegularFileKey])).isRegularFile==true else{throw StudioError("Bản IPA đã duyệt không còn hợp lệ. Hãy kiểm tra lại IPA.")}
        return file
    }
    static func digest(_ file:URL) throws -> String {
        let handle=try FileHandle(forReadingFrom:file);defer{try? handle.close()}
        var hash=SHA256()
        while let data=try handle.read(upToCount:1024*1024),!data.isEmpty {hash.update(data:data)}
        return hash.finalize().map{String(format:"%02x",$0)}.joined()
    }
    static func prepare(_ original:StudioGame,root:URL,artifact:SignedArtifact?=nil) throws -> IPAReview {
        var game=original
        if let artifact=artifact {
            guard original.signedArtifacts?.contains(artifact)==true,!artifact.isExpired,artifact.bundleID==original.bundleID else{throw StudioError("Build đã thay đổi hoặc hết hạn. Chọn lại IPA từ history.")}
            game.outputPath=artifact.outputPath;game.signedVersion=artifact.version;game.signedBuild=artifact.build;game.builtAt=artifact.builtAt
        }
        let source=URL(fileURLWithPath:game.outputPath)
        guard !game.deleted,!game.isExpired,game.hasSuccessfulBuild,source.pathExtension.lowercased()=="ipa" else{
            throw StudioError("Chỉ IPA đã ký thành công của game còn hiệu lực mới gửi được qua Transporter.")
        }
        let archive=try ZIPGuard.inspect(source)
        let bytes=(try FileManager.default.attributesOfItem(atPath:source.path)[.size] as? NSNumber)?.uint64Value ?? 0
        let (required,overflow)=archive.expandedBytes.addingReportingOverflow(bytes)
        guard !overflow else{throw StudioError("Kích thước IPA vượt giới hạn dung lượng.")}
        // Account for both the frozen archive and its inspection tree, before
        // creating/copying either. Never delete a user's IPA to make room.
        try DiskSpace.require(bytes:required,at:root)
        let id=UUID().uuidString,folder=try directory(root,id:id)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        var keep=false
        defer{if !keep {try? FileManager.default.removeItem(at:folder)}}
        let copy=folder.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.copyItem(at:source,to:copy)
        guard (try copy.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])).isRegularFile==true,
              copy.resolvingSymlinksInPath().path==copy.standardizedFileURL.path else{throw StudioError("File đầu ra phải là IPA thông thường, không phải liên kết.")}
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:copy.path)
        let unpack=folder.appendingPathComponent("Inspection",isDirectory:true)
        defer{try? FileManager.default.removeItem(at:unpack)}
        let package=try IPAPackage.extract(copy,into:unpack)
        guard package.app.pathExtension.lowercased()=="app",package.bundle==game.bundleID,
              package.version==game.signedVersion,package.build==game.signedBuild else {
            throw StudioError("Version, Build hoặc Bundle ID của IPA đầu ra không khớp bản ký trong history. Hãy chọn lại đúng IPA hoặc ký lại.")
        }
        _ = try Command.require("/usr/bin/codesign",["--verify","--deep","--strict",package.app.path])
        try DistributionAudit.validate(package)
        let size=try FileManager.default.attributesOfItem(atPath:copy.path)[.size] as? NSNumber
        var ticket=IPAReview(gameID:game.id,gameName:game.name,sourcePath:game.outputPath,fileName:source.lastPathComponent,
                             version:package.version,build:package.build,bundleID:package.bundle,buildID:game.pendingBuild?.id ?? game.releaseID ?? "",bytes:size?.int64Value ?? 0,
                             sha256:try digest(copy),builtAt:game.builtAt)
        ticket.id=id
        if let artifact=artifact {ticket.artifactID=artifact.id;ticket.buildID=artifact.id}
        try FileManager.default.setAttributes([.posixPermissions:0o400],ofItemAtPath:copy.path)
        keep=true;return ticket
    }
    static func validate(_ ticket:IPAReview,game:StudioGame,root:URL) throws -> URL {
        guard ticket.matches(game) else {throw StudioError("Game hoặc bản build đã thay đổi sau khi duyệt. Hãy kiểm tra lại IPA mới nhất.")}
        let snapshot=try file(ticket,root:root)
        guard try digest(snapshot)==ticket.sha256 else{throw StudioError("Bản IPA đã duyệt bị thay đổi. Đã dừng gửi; hãy kiểm tra lại IPA.")}
        return snapshot
    }
}
