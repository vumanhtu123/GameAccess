import Foundation
import CryptoKit

struct TelegramRecipient:Codable,Equatable,Identifiable {
    var id=UUID().uuidString
    var username:String
    var title:String
    var chatID:Int64
    var userID:Int64
    var accountID:Int64
    var resolvedAt=Date()
    var dto:[String:Any] {["id":id,"username":username,"title":title]}
}
struct TelegramExportFile {
    var gameID:String
    var artifactID:String
    var path:String
    var fileName:String
    var bytes:Int64
    var sha256:String
    var caption:String
}
struct TelegramFileSelection:Equatable,Identifiable {
    var id=UUID().uuidString
    var path:String
    var fileName:String
    var bytes:Int64
    var sha256:String
    var version:String
    var build:String
    var dto:[String:Any] {["id":id,"path":path,"name":fileName,"bytes":bytes,"sha256":sha256,"version":version,"build":build]}
}
struct TelegramUpload:Codable,Identifiable {
    var id=UUID().uuidString
    var batchID:String
    var gameID:String
    var artifactID:String
    var path:String
    var fileName:String
    var bytes:Int64
    var sha256:String
    var caption:String
    var recipient:TelegramRecipient
    var state="queued"
    var transferred:Int64=0
    var fileID:Int?
    var messageID:Int64?
    var message="Chờ gửi IPA từ Mac…"
    var updatedAt=Date()
    var dto:[String:Any] {["id":id,"name":fileName,"bytes":bytes,"transferred":transferred,"state":state,"message":message,"username":recipient.username,"recipient":recipient.title,"updatedAt":updatedAt.timeIntervalSince1970]}
}
enum TelegramExportRules {
    static func username(_ raw:String)throws->String {
        var value=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasPrefix("@") {value.removeFirst()}
        guard value.range(of:"^[A-Za-z][A-Za-z0-9_]{3,31}$",options:.regularExpression) != nil else{throw StudioError("Nhập username Telegram hợp lệ, ví dụ @atus176; không dùng số điện thoại hoặc liên kết tin nhắn.")}
        return value.lowercased()
    }
    static func digest(_ url:URL)throws->String {
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        var hash=SHA256()
        while let data=try handle.read(upToCount:1024*1024),!data.isEmpty {hash.update(data:data)}
        return hash.finalize().map{String(format:"%02x",$0)}.joined()
    }
    static func validate(_ file:TelegramExportFile,in root:URL)throws->URL {
        let url=try TelegramRules.safeFile(URL(fileURLWithPath:file.path),in:root)
        guard try TelegramRules.name(file.fileName)==url.lastPathComponent,file.bytes>0,file.bytes<=TelegramRules.maximumBytes,
              (try FileManager.default.attributesOfItem(atPath:url.path)[.size] as? NSNumber)?.int64Value==file.bytes,
              file.sha256.count==64,try digest(url)==file.sha256 else{throw StudioError("IPA gửi Telegram đã thay đổi hoặc không còn khớp bản đã ký.")}
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        guard try handle.read(upToCount:4)==Data([0x50,0x4b,0x03,0x04]) else{throw StudioError("Đầu ra gửi Telegram phải là IPA hợp lệ.")}
        return url
    }
}

struct TelegramCredentials:Codable {
    var apiID:Int
    var apiHash:String
    var databaseKey:String
    func validate() throws {
        guard apiID>0,apiID<=Int(Int32.max),apiHash.range(of:"^[a-fA-F0-9]{32}$",options:.regularExpression) != nil,
              Data(base64Encoded:databaseKey)?.count==32 else{throw StudioError("API ID/API hash Telegram không hợp lệ. Lấy thông tin của bạn tại my.telegram.org.")}
    }
}
struct TelegramIPA:Identifiable,Equatable {
    var chatID:Int64
    var messageID:Int64
    var fileID:Int
    var remoteID:String
    var name:String
    var bytes:Int64
    var date:Double
    var id:String {"\(chatID):\(messageID)"}
    var dto:[String:Any] {["id":id,"name":name,"bytes":bytes,"date":date]}
}
struct TelegramDownload:Codable,Identifiable {
    var id=UUID().uuidString
    var chatID:Int64
    var messageID:Int64
    var remoteID:String
    var fileID:Int
    var name:String
    var bytes:Int64
    var received:Int64=0
    var state="paused"
    var path=""
    var message=""
    var updatedAt=Date()
    var dto:[String:Any] {["id":id,"name":name,"bytes":bytes,"received":received,"state":state,"message":message,"updatedAt":updatedAt.timeIntervalSince1970]}
}
enum TelegramRules {
    static let maximumBytes:Int64=4*1024*1024*1024
    static func name(_ proposed:String) throws ->String {
        let value=proposed.precomposedStringWithCanonicalMapping.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,value.utf8.count<=220,value.lowercased().hasSuffix(".ipa"),
              !value.contains("/"),!value.contains("\\"),!value.hasPrefix("."),value.rangeOfCharacter(from:.controlCharacters)==nil,
              !value.unicodeScalars.contains(where:{(0x202A...0x202E).contains($0.value)||(0x2066...0x2069).contains($0.value)}) else{throw StudioError("Chỉ nhận file .ipa có tên hợp lệ.")}
        return value
    }
    static func link(_ text:String) throws ->String {
        guard let u=URLComponents(string:text.trimmingCharacters(in:.whitespacesAndNewlines)),u.scheme=="https",["t.me","telegram.me"].contains(u.host?.lowercased() ?? ""),u.user==nil,u.password==nil,u.port==nil,u.fragment==nil else{throw StudioError("Dán liên kết tin nhắn HTTPS của Telegram, ví dụ https://t.me/tenkenh/123 hoặc https://t.me/c/123/456.")}
        let parts=u.path.split(separator:"/",omittingEmptySubsequences:false).dropFirst()
        guard (2...4).contains(parts.count),let last=parts.last,Int64(last).map({$0>0})==true,
              parts.allSatisfy({$0.range(of:"^[A-Za-z0-9_]+$",options:.regularExpression) != nil}) else{throw StudioError("Cần liên kết tới một tin nhắn cụ thể chứa IPA; không dùng liên kết mời nhóm.")}
        return u.string!
    }
    static func candidate(_ message:[String:Any]) throws ->TelegramIPA {
        guard let content=message["content"] as? [String:Any],content["@type"] as? String=="messageDocument",
              let doc=content["document"] as? [String:Any],let file=doc["document"] as? [String:Any],
              let fileID=file["id"] as? Int,let remote=file["remote"] as? [String:Any],let remoteID=remote["unique_id"] as? String,!remoteID.isEmpty,
              let chat=(message["chat_id"] as? NSNumber)?.int64Value,let id=(message["id"] as? NSNumber)?.int64Value else{throw StudioError("Tin nhắn này không chứa file IPA có thể tải.")}
        let name=try name(doc["file_name"] as? String ?? "")
        let size=(file["size"] as? NSNumber)?.int64Value ?? 0
        guard size>0,size<=maximumBytes else{throw StudioError("Chỉ hỗ trợ IPA có kích thước đã xác định, tối đa 4 GiB.")}
        if let local=file["local"] as? [String:Any],local["can_be_downloaded"] as? Bool==false,local["is_downloading_completed"] as? Bool != true {throw StudioError("Telegram không cho phép tải file này.")}
        return TelegramIPA(chatID:chat,messageID:id,fileID:fileID,remoteID:remoteID,name:name,bytes:size,date:(message["date"] as? NSNumber)?.doubleValue ?? 0)
    }
    static func checkSpace(total:Int64,received:Int64,available:Int64) throws {
        guard total>0,total<=maximumBytes,received>=0,received<=total,available>=max(0,total-received)+512*1024*1024 else{throw StudioError("Mac không đủ chỗ trống cho IPA và 512 MiB dự phòng. Dọn dung lượng trên Mac rồi thử lại.")}
    }
    static func safeFile(_ file:URL,in root:URL) throws ->URL {
        let canonical=root.resolvingSymlinksInPath().standardizedFileURL
        let value=file.standardizedFileURL
        guard value.path.hasPrefix(canonical.path+"/"),value.resolvingSymlinksInPath().path==value.path,
              try value.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else{throw StudioError("File Telegram không nằm trong thư mục tải hợp lệ trên Mac.")}
        return value
    }
    static func validateFile(_ file:URL,in root:URL,bytes:Int64) throws ->URL {
        let file=try safeFile(file,in:root)
        guard let size=try FileManager.default.attributesOfItem(atPath:file.path)[.size] as? NSNumber,size.int64Value==bytes else{throw StudioError("File Telegram chưa tải đủ kích thước.")}
        let handle=try FileHandle(forReadingFrom:file);defer{try? handle.close()}
        guard try handle.read(upToCount:4)==Data([0x50,0x4b,0x03,0x04]) else{throw StudioError("File tải về không có đầu ZIP/IPA hợp lệ.")}
        return file
    }
    static func finish(source:URL,cache:URL,destination:URL,bytes:Int64) throws {
        let source=try validateFile(source,in:cache,bytes:bytes)
        guard !FileManager.default.fileExists(atPath:destination.path),destination.deletingLastPathComponent().resolvingSymlinksInPath().path==destination.deletingLastPathComponent().standardizedFileURL.path else{throw StudioError("Đường dẫn đích đã tồn tại hoặc bị thay đổi. Không ghi đè IPA cũ.")}
        // Both paths share one download root: rename, without copying a multi-GB IPA.
        try FileManager.default.moveItem(at:source,to:destination)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:destination.path)
    }
}
