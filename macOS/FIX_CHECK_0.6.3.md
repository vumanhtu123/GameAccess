# GameAccess Studio 0.6.3 (23) — kiểm tra ngày 31/12/2026

Đã build Release, kiểm tra chữ ký deep/strict, cài tại `/Users/your-user/Applications/GameAccess Studio.app` và mở bản mới. Catalog được sao lưu mới ngay trước khi thay app và giữ nguyên byte trong lúc cài; không phục hồi bản sao cũ đè lên dữ liệu người dùng. Bản app 0.6.2 được giữ để quay lại nếu cần.

## Lỗi trong log người dùng

iOS App Signer nhận diện đường dẫn có đuôi `.0` là mục cần ký, nên gửi thư mục dữ liệu Unity `Data/Managed/mono/4.0` tới codesign. Thư mục này không phải bundle và làm job thất bại. Lượt tìm `.egg` của upstream cũng nhận cả Mach-O, dẫn tới các dòng “Error extracting” khi thử giải nén executable/framework.

Bộ thích nghi SignerBridge lọc callback: lượt `.egg` chỉ nhận file archive tương ứng; lượt ký chỉ nhận bundle app/appex/framework hoặc file có magic Mach-O. Giữ nguyên tài nguyên, kể cả các tên `.pvr`, `.vis`, `.0`, `.so` chứa dữ liệu. Vẫn duyệt và ký binary lồng trong thư mục tài nguyên. Bảy file ký gốc iOS App Signer được đối chiếu và không thay đổi.

## Kiểm tra thực tế bằng IPA đã báo lỗi

Đã tiếp tục bản nháp AvatarStar VN có sẵn, cùng Game ID `<GAME_ID>`, đầu vào `78879741-AvatarStarMobile.ipa`. Giữ profile PicoXDev, chứng chỉ Pico, chế độ tiêm GameAccess, Version 1.1.20 và Build 3395 như phiên người dùng đã chọn.

Ký thành công; app hoàn tất kiểm tra chữ ký và kiểm tra phân phối cục bộ. Đầu ra:

- File: `/Users/your-user/Downloads/GameAccess/AvatarStar VN-signed.ipa`
- Version: 1.1.20; Build: 3395; Bundle ID: `com.pico.x.dev`
- Dung lượng: 288667184 byte
- SHA-256: `<SHA256_OF_REVIEWED_IPA>`

Đã đọc độc lập metadata từ ZIP, tính SHA-256 và đối chiếu với review. File tài nguyên trong `Data/Managed/mono/4.0` của IPA nguồn giữ nguyên byte. Tập Game ID và số record không đổi; bản nháp cũ trở thành game đã build trong cùng một record. Không tạo key cho một game mới. Chưa Verify IPA này qua Apple; chưa bấm Chuyển giao.

## Web và Transporter

Cả loopback 8793 và HTTPS Tailscale 8443 trả 0.6.3 / uiRevision 3, hiển thị đúng bản duyệt IPA trên. Giao diện có trạng thái chờ chọn/chia sẻ thật, hủy bộ chọn, kiểm tra điều khiển không mở IPA và khóa Verify khi thiếu quyền. Chặn lệnh từ tab cũ/endpoint handoff cũ trước khi mở file. Phiên ký mới xóa review cũ ngay; xác nhận cũ không được tái sử dụng.

Đã thử qua UI với server giả lập tách biệt: chờ chia sẻ → active → probe → Verify → hiện cảnh báo → hộp gửi riêng bị khóa trước khi chấp nhận cảnh báo → Hủy. Bộ đếm cuối probe 1, Verify 1, Deliver 0. Đổi phiên bản khi có bản nháp giữ nguyên nội dung và chặn thao tác đến khi tải lại. Cửa sổ/server giả lập đã đóng.

Đã làm mới mục Trợ năng qua System Settings cho đúng app. Sau khi người dùng chọn chia sẻ, bộ lọc phiên nhận callback nhưng từ chối lựa chọn; chưa xác định được metadata cụ thể gây từ chối. Chưa tuyên bố đường chia sẻ theo phiên hoạt động.

Đã thêm đúng bản app vào quyền Ghi màn hình bằng System Settings và chọn Thoát & mở lại. API hiện báo accessibility=true, screenRecording=true, captureScope=global, controlReady=true. Chẩn đoán thực tế đã đọc chế độ Xác minh và OCR Transporter thành công: “Đã kết nối điều khiển Transporter · Xác minh. Chưa mở IPA hoặc gửi file.” Các lượt đầu dừng đúng khi Transporter mất foreground do thao tác UI kiểm tra; lượt không can thiệp hoàn tất.

Đã mở hộp xác nhận Verify trên web thật, đối chiếu đầy đủ Version/Build/Bundle ID/SHA-256 với IPA đầu ra, rồi bấm Hủy. Không bấm Bắt đầu Verify; không tạo receipt, không bấm Chuyển giao. IPA thật vẫn state=ready, canVerify=true và canDeliver=false. Luồng nhận kết quả Verify/Deliver vẫn chỉ được thử bằng driver giả lập; chưa thử trọn với IPA thật qua Apple.

## Kiểm thử tự động

- 5 nhóm audit bộ thích nghi ký.
- 19 ca ký ad-hoc thật, gồm Unity, SwiftSupport, framework, extension, tùy chọn ký và reset giữa job.
- 15 nhóm tích hợp điều khiển HTTP với driver giả lập, không dùng dữ liệu thật hoặc gửi Apple.
- 4 nhóm nhận diện trạng thái/nút GUI và chính sách chia sẻ.
- 6 nhóm loading/tương thích phiên bản/chờ bộ chọn.

Không gửi IPA thật lên Apple trong đợt kiểm tra này. Không thay mã runtime, không yêu cầu đăng nhập GameAccess và không thay quy tắc một game/một key qua các bản update.
