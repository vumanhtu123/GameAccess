import SwiftUI
import AppKit
import CoreImage.CIFilterBuiltins

struct TelegramPane:View {
    @ObservedObject var telegram:TelegramService
    var use:(String)->Void
    var updateName:String?=nil
    @State private var link=""
    var body:some View {
        ScrollView{VStack(alignment:.leading,spacing:18){
            Text("Telegram → Mac trực tiếp").font(.title2.bold())
            Text("Điện thoại chỉ gửi lệnh. IPA được tải bằng kết nối Telegram trên Mac, không đi qua điện thoại. Ký và chuyển sang Transporter là bước riêng.").foregroundColor(.secondary)
            Text(updateName.map{"IPA sẽ dùng để Update game: \($0). Giữ Game ID và key cũ."} ?? "Nếu cập nhật game cũ, chọn Update IPA của game trước rồi dùng file tải về.").font(.caption).foregroundColor(.secondary)
            if !telegram.ready {connectionCard}
            Text(telegram.status).font(.system(size:13,weight:.medium))
            if !telegram.error.isEmpty {Text(telegram.error).foregroundColor(.red).textSelection(.enabled)}
            if telegram.ready {
                GroupBox("Tải từ liên kết tin nhắn") {
                    VStack(alignment:.leading,spacing:12){
                        TextField("https://t.me/tenkenh/123 hoặc https://t.me/c/123/456",text:$link).textFieldStyle(.roundedBorder)
                        Button("Mac tải IPA từ liên kết"){do{try telegram.downloadLink(link)}catch{telegram.error=error.localizedDescription}}.buttonStyle(.borderedProminent).disabled(telegram.pending)
                        Text("Tài khoản Telegram trên Mac phải có quyền đọc tin nhắn. Chỉ tải khi bạn chọn IPA. Gửi IPA từ Mac cần xác nhận riêng trên web.").font(.caption).foregroundColor(.secondary)
                    }.padding(10)
                }
                GroupBox("IPA trong Tin nhắn đã lưu") {
                    VStack(alignment:.leading,spacing:12){
                        Text("Trên điện thoại, có thể chuyển tiếp tin nhắn chứa IPA vào Tin nhắn đã lưu mà không tải file trước.").font(.caption).foregroundColor(.secondary)
                        Button("Tải lại danh sách IPA"){telegram.refreshSaved()}.disabled(telegram.working)
                        ForEach(telegram.candidates){file in HStack{VStack(alignment:.leading){Text(file.name);Text(ByteCountFormatter.string(fromByteCount:file.bytes,countStyle:.file)).font(.caption).foregroundColor(.secondary)};Spacer();Button("Tải trên Mac"){do{try telegram.downloadCandidate(file.id)}catch{telegram.error=error.localizedDescription}}.disabled(telegram.pending)}}
                    }.padding(10)
                }
            }
            GroupBox("Tiến độ và IPA trên Mac") {
                VStack(alignment:.leading,spacing:12){
                    Text(telegram.downloadRoot.path).font(.caption).textSelection(.enabled)
                    Text(telegram.connection).font(.caption).foregroundColor(.secondary)
                    ForEach(telegram.downloads){job in downloadRow(job)}
                    if telegram.downloads.isEmpty {Text("Chưa có IPA tải từ Telegram.").foregroundColor(.secondary)}
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
            }
            if telegram.ready {Button("Dừng kết nối để sửa cấu hình Telegram"){telegram.disconnect()}.disabled(telegram.pending)}
        }.padding(25)}
    }
    var connectionCard:some View {
        GroupBox("Liên kết Telegram một lần trên Mac") {
            VStack(alignment:.leading,spacing:12){
                Text("1. Mở my.telegram.org, đăng nhập số Telegram → API development tools → tạo ứng dụng của bạn → lấy api_id và api_hash. Có thể điền App title: GameAccess Studio; Short name: gameaccessstudio; Platform: Desktop. Giữ các thông tin này trên Mac.").font(.system(size:12)).textSelection(.enabled)
                Button("Mở trang lấy API ID của Telegram"){NSWorkspace.shared.open(URL(string:"https://my.telegram.org/apps")!)}
                if ["setup","connecting"].contains(telegram.phase) {
                    TextField("API ID",text:$telegram.apiID).textFieldStyle(.roundedBorder)
                    SecureField("API hash",text:$telegram.apiHash).textFieldStyle(.roundedBorder)
                    Button("Lưu vào Keychain và kết nối Telegram"){telegram.connect()}.disabled(telegram.working || telegram.phase=="connecting")
                }
                if telegram.phase=="phone" {
                    TextField("Số điện thoại Telegram, ví dụ +84…",text:$telegram.phone).textFieldStyle(.roundedBorder)
                    HStack{Button("Nhận mã đăng nhập"){telegram.authenticate()};Button("Dùng QR trên Mac"){telegram.authenticate(qr:true)}}.disabled(telegram.working)
                }
                if ["code","emailCode"].contains(telegram.phase) {SecureField("Mã xác nhận",text:$telegram.code).textFieldStyle(.roundedBorder);Button("Xác nhận mã"){telegram.authenticate()}.disabled(telegram.working)}
                if telegram.phase=="password" {SecureField("Mật khẩu xác minh hai bước Telegram",text:$telegram.password).textFieldStyle(.roundedBorder);Button("Xác nhận mật khẩu"){telegram.authenticate()}.disabled(telegram.working)}
                if telegram.phase=="email" {TextField("Email xác minh Telegram",text:$telegram.email).textFieldStyle(.roundedBorder);Button("Gửi email xác minh"){telegram.authenticate()}.disabled(telegram.working)}
                if telegram.phase=="qr",let qr=qrImage {Image(nsImage:qr).interpolation(.none).resizable().frame(width:220,height:220).accessibilityLabel("QR liên kết Telegram, quét bằng ứng dụng Telegram trên điện thoại")}
                if !["setup","closing"].contains(telegram.phase) {Button("Dừng kết nối để sửa thông tin"){telegram.disconnect()}.disabled(telegram.pending)}
                Text("API hash, khóa mã hóa phiên được giữ trong Keychain. Mã đăng nhập, mật khẩu và QR chỉ hiện trên Mac; web không nhận các thông tin này. GameAccess không có đăng nhập riêng.").font(.caption).foregroundColor(.secondary)
            }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    var qrImage:NSImage? {
        let filter=CIFilter.qrCodeGenerator();filter.message=Data(telegram.qrLink.utf8)
        guard !telegram.qrLink.isEmpty,let output=filter.outputImage,let image=CIContext().createCGImage(output,from:output.extent) else{return nil}
        return NSImage(cgImage:image,size:NSSize(width:220,height:220))
    }
    func downloadRow(_ job:TelegramDownload)->some View {
        VStack(alignment:.leading,spacing:8){
            Text(job.name).font(.headline)
            Text(job.message).font(.system(size:12)).foregroundColor(job.state=="failed" ? .red:.secondary)
            ProgressView(value:Double(job.received),total:Double(max(job.bytes,1)))
            Text("\(ByteCountFormatter.string(fromByteCount:job.received,countStyle:.file)) / \(ByteCountFormatter.string(fromByteCount:job.bytes,countStyle:.file))"+(job.state=="downloading" && telegram.bytesPerSecond>0 ? " · \(ByteCountFormatter.string(fromByteCount:Int64(telegram.bytesPerSecond),countStyle:.file))/s":"")).font(.caption)
            HStack {
                if job.state=="downloading" {Button("Tạm dừng"){do{try telegram.pause(job.id)}catch{telegram.error=error.localizedDescription}}}
                if ["paused","failed"].contains(job.state) {Button("Tiếp tục trên Mac"){do{try telegram.resume(job.id)}catch{telegram.error=error.localizedDescription}}.disabled(!telegram.ready || telegram.pending)}
                if job.state=="complete" {Button("Dùng để ký"){use(job.id)}.buttonStyle(.borderedProminent)}
            }
            Divider()
        }
    }
}
