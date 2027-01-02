import Foundation

struct IPAFileStamp:Equatable {
    let device:UInt64,inode:UInt64,size:Int64
    let modified:Date,created:Date
    static func read(_ url:URL,directory:Bool=false)throws->Self {
        let normalized=url.standardizedFileURL
        guard normalized.path==normalized.resolvingSymlinksInPath().path else{throw StudioError("Bỏ qua đường dẫn liên kết: \(url.lastPathComponent)")}
        let a=try FileManager.default.attributesOfItem(atPath:normalized.path)
        guard a[.type] as? FileAttributeType == (directory ? .typeDirectory:.typeRegular),
              let device=a[.systemNumber] as? NSNumber,let inode=a[.systemFileNumber] as? NSNumber,
              let size=a[.size] as? NSNumber,let modified=a[.modificationDate] as? Date else{throw StudioError("File hoặc thư mục đã thay đổi: \(url.lastPathComponent)")}
        return Self(device:device.uint64Value,inode:inode.uint64Value,size:size.int64Value,modified:modified,created:a[.creationDate] as? Date ?? modified)
    }
    func sameObject(_ other:Self)->Bool {device==other.device && inode==other.inode}
}
struct IPACleanupItem:Identifiable {
    var id:String {path}
    let path:String,stamp:IPAFileStamp
    var dto:[String:Any] {["path":path,"bytes":stamp.size]}
}
struct IPACleanupPlan:Identifiable {
    let id=UUID().uuidString,createdAt=Date()
    let folder:String,folderStamp:IPAFileStamp,recursive:Bool
    let items:[IPACleanupItem],protectedCount:Int
    var bytes:Int64 {items.reduce(0){$0+$1.stamp.size}}
    var dto:[String:Any] {["id":id,"folder":folder,"recursive":recursive,"count":items.count,"bytes":bytes,"protectedCount":protectedCount,"files":items.map(\.dto),"expiresAt":createdAt.addingTimeInterval(900).timeIntervalSince1970]}
}
struct IPACleanupResult {
    var moved:[String]=[],bytes:Int64=0,errors:[String]=[]
}
enum IPACleanup {
    static func protected(_ path:String,paths:Set<String>,directories:[String])->Bool {
        paths.contains(path) || directories.contains{path==$0 || path.hasPrefix($0+"/")}
    }
    static func scan(_ folder:URL,recursive:Bool,paths:Set<String>,directories:[String],includeHidden:Bool=false)throws->IPACleanupPlan {
        let folder=folder.standardizedFileURL,stamp=try IPAFileStamp.read(folder,directory:true)
        guard !protected(folder.path,paths:[],directories:directories) else{throw StudioError("Thư mục này đang được giữ cho IPA Transporter hoặc dữ liệu đang dùng.")}
        var failure:Error?
        let options:FileManager.DirectoryEnumerationOptions=includeHidden ? [.skipsPackageDescendants]:[.skipsHiddenFiles,.skipsPackageDescendants]
        guard let enumerator=FileManager.default.enumerator(at:folder,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey],options:options,errorHandler:{_,error in failure=error;return false}) else{throw StudioError("Không đọc được thư mục IPA.")}
        var items:[IPACleanupItem]=[],kept=0,visited=0
        for case let entry as URL in enumerator {
            let file=entry.standardizedFileURL
            visited+=1
            guard visited<=20000 else{throw StudioError("Thư mục quá lớn. Chọn thư mục con để dọn.")}
            let info=try file.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey])
            if info.isSymbolicLink==true {enumerator.skipDescendants();continue}
            if info.isDirectory==true {
                if !recursive || protected(file.path,paths:[],directories:directories) {enumerator.skipDescendants()}
                continue
            }
            guard file.pathExtension.lowercased()=="ipa" else{continue}
            if protected(file.path,paths:paths,directories:directories) {kept+=1;continue}
            items.append(IPACleanupItem(path:file.path,stamp:try IPAFileStamp.read(file)))
            guard items.count<=1000 else{throw StudioError("Có hơn 1.000 IPA. Chọn thư mục nhỏ hơn để xem trước.")}
        }
        if let failure=failure {throw failure}
        return IPACleanupPlan(folder:folder.path,folderStamp:stamp,recursive:recursive,items:items.sorted{$0.path.localizedStandardCompare($1.path) == .orderedAscending},protectedCount:kept)
    }
    static func execute(_ plan:IPACleanupPlan,paths:Set<String>,directories:[String],trash:(URL)throws->Void = {try FileManager.default.trashItem(at:$0,resultingItemURL:nil)})throws->IPACleanupResult {
        guard Date().timeIntervalSince(plan.createdAt)<900 else{throw StudioError("Danh sách dọn đã hết hạn. Quét lại thư mục.")}
        let folder=URL(fileURLWithPath:plan.folder)
        guard plan.folderStamp.sameObject(try IPAFileStamp.read(folder,directory:true)),!protected(folder.path,paths:[],directories:directories) else{throw StudioError("Thư mục đã thay đổi. Quét lại trước khi dọn.")}
        func validate(_ item:IPACleanupItem)throws {
            let url=URL(fileURLWithPath:item.path)
            guard item.path.hasPrefix(plan.folder+"/"),url.pathExtension.lowercased()=="ipa",
                  !protected(item.path,paths:paths,directories:directories),try IPAFileStamp.read(url)==item.stamp else{throw StudioError("Danh sách đã thay đổi hoặc IPA đang được dùng. Quét lại: \(url.lastPathComponent)")}
        }
        // Validate the entire preview before moving anything, then check again
        // immediately before each move. New files are never added implicitly.
        for item in plan.items {try validate(item)}
        var result=IPACleanupResult()
        for item in plan.items {
            do {try validate(item);try trash(URL(fileURLWithPath:item.path));result.moved.append(item.path);result.bytes+=item.stamp.size}
            catch {result.errors.append("\(URL(fileURLWithPath:item.path).lastPathComponent): \(error.localizedDescription)")}
        }
        return result
    }
}
