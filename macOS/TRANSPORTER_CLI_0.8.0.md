# Transporter CLI chạy nền — 0.8.0 (31)

> Đã được thay thế ở **0.8.2**: Apple từ chối Verify qua `.itmsp` với lỗi 4204. Verify hiện dùng altool, upload giữ Transporter CLI và xác nhận riêng. Xem [kết quả thực tế 0.8.2](APPLE_VERIFY_0.8.2.md). Nội dung bên dưới là lịch sử, không phải hướng dẫn triển khai hiện tại.

## Kiểm tra thực tế và bản sửa 0.8.1 (32)

Sau khi người dùng lưu kết nối Apple và cho phép Verify IPA thật (chưa upload), đã thử từ web với **DE NHAT 1.5.13 (139)**, Bundle ID `rds.ecasper.warranty.dev`, SHA-256 `<SHA256_OF_REVIEWED_IPA>`.

Lượt đầu trên CLI 4.1.0 báo `Please specify a value for required option: f`. Help thực tế của binary yêu cầu `-f` cho verify, dù tài liệu web mô tả `-assetFile` cho IPA. Bản **0.8.1 (32)** đã chuyển Verify sang package riêng `payload.itmsp`: metadata software5.4 chứa Bundle ID/Version/Build, kích thước và checksum MD5 theo định dạng package, cùng hard link đến IPA đã duyệt. SHA-256 vẫn là ràng buộc bảo toàn file trước/sau; MD5 chỉ là trường tương thích định dạng Apple. Upload vẫn giữ lệnh riêng `-m upload -assetFile` và không được dùng thay thế Verify. Kiểm thử xác nhận argv tách hai chế độ, XML escape/parse đúng và từ chối sai kích thước; 22 nhóm tích hợp tiếp tục qua.

Đã build/cài 0.8.1 với cùng designated requirement; Keychain Apple/backend/Telegram đọc lại được, không thay Game ID/key/history. Lượt Verify thứ hai từ web đã qua lỗi tham số nhưng trả **Auth error (1235)**, yêu cầu kiểm tra tài khoản và app-specific password. Chưa chứng minh credential Apple hợp lệ hoặc việc kiểm tra nội dung IPA đã chạy. Chưa xác nhận đầy đủ tương thích metadata với Apple do bị chặn ở xác thực. Web hiện lỗi, `verify_failed`, không cảnh báo, `canDeliver=false`; chưa chạy bất kỳ lệnh upload nào. Cần người dùng kiểm tra/lưu lại kết nối Apple trước khi thử tiếp, không tự lặp xác thực.

Thông tin “chưa Verify IPA thật” trong phần ghi nhận 0.8.0 bên dưới chỉ mô tả đợt triển khai ban đầu, trước lượt được người dùng cho phép này.

## Cách dùng

1. Mở web Tailscale → Cài đặt → **Kết nối Apple · Transporter CLI**. Nhập Apple ID và app-specific password; provider short name chỉ cần khi tài khoản có nhiều provider. Tích xác nhận và lưu vào Keychain trên Mac. Các trường bí mật được xóa sau khi gửi và không trả lại qua API. Lưu cấu hình chưa xác thực với Apple hoặc gửi IPA.
2. Ký xong hoặc mở bản kiểm tra IPA hiện tại. Xem Version, Build, Bundle ID, tên file và mã SHA-256 trong hộp xác nhận Verify.
3. Bấm **Xác minh bằng CLI…** rồi xác nhận. Mac chạy `iTMSTransporter -m verify` ở nền, kiểm tra đầy đủ asset, hiển thị lỗi/cảnh báo trên web. Verify liên hệ Apple để kiểm tra gói; không chạy lệnh upload.
4. Verify thành công mới hiện **Xem và xác nhận gửi IPA…**. Cảnh báo yêu cầu tích đã đọc. Sau xác nhận riêng, Mac đối chiếu lại file và chạy `-m upload`.
5. CLI báo upload xong chưa đồng nghĩa build đã qua xử lý hoặc xuất hiện trong TestFlight. Xem trạng thái cuối tại App Store Connect. Không tự gửi lại khi timeout, mất kết nối hoặc kết quả chưa rõ.

GameAccess không có tài khoản đăng nhập. Kết nối Apple là credential của công cụ phát hành, lưu trong Keychain một lần và đọc lại ở lần chạy sau. CLI không sử dụng phiên đăng nhập của cửa sổ Transporter. Bản đã cài hiện chưa có cấu hình CLI mới, cần người dùng lưu trong form web. Không gửi mật khẩu trong chat.

## Thực thi và bảo toàn dữ liệu

- Gọi CLI trong Transporter chính thức tại `/Applications/Transporter.app` hoặc `~/Applications/Transporter.app`. Trước khi chạy, xác thực chữ ký Apple và bundle identifier; không nhúng, sao chép hoặc sửa chương trình của Apple.
- Không tự động bấm giao diện, không dùng Trợ năng, Ghi màn hình, OCR hoặc mở IPA trong GUI. Những quyền cũ không bị thay đổi; route chọn chia sẻ cũ bị từ chối. Mac cần bật, đăng nhập và có mạng; Keychain vẫn do macOS quản lý.
- Password đi qua `@env`, không đưa vào argv hoặc file cấu hình. Môi trường con giới hạn, stdin đóng để không treo chờ nhập. Không trả stdout/stderr thô, token hoặc log phiên đăng nhập lên web.
- Launcher Apple có xử lý chuỗi lệnh nội bộ. Để tránh đưa tên file tùy ý vào launcher, job dùng liên kết cứng `input.ipa` trong thư mục riêng 0700 và chỉ truyền tên tương đối cố định. Apple ID/provider được giới hạn ký tự. Không tạo thêm bản sao nhiều GB; xóa liên kết tạm khi kết thúc, giữ bản IPA đã duyệt.
- Kiểm tra SHA-256 trước và sau CLI. Chỉ exit code 0, không lỗi, output đầy đủ và có package summary thành công rõ ràng mới tính thành công. Kết quả không nhận diện được chặn upload.
- Receipt mới có driver `transporter_cli_v1`, verification ID, SHA-256, đường dẫn bản đã duyệt và ID kết nối Apple. Receipt GUI/CLI đời cũ, đổi kết nối, đổi file, đổi build, xóa/hết hạn game đều không cho upload bằng kết quả cũ.
- Trạng thái gửi được lưu trước khi gọi CLI. Request lặp, lỗi, timeout hoặc restart không tự upload lại. Verify timeout 1 giờ, upload 6 giờ; tiến trình được kết thúc và không retry tự động.
- Giữ nguyên engine ký upstream, history, Game ID, key, khóa/mở và quy tắc 90 ngày. Verify/upload không ký lại hoặc gia hạn game.

## Kiểm chứng và cài đặt

Đã build/cài **0.8.0 (31)** tại `~/Applications/GameAccess Studio.app`, chạy nền, tự chạy khi đăng nhập vẫn enabled. Chữ ký deep/strict hợp lệ và designated requirement trùng hệt bản 0.7.0; dùng cùng chứng chỉ cục bộ. Bản cũ được giữ làm backup.

- 22 nhóm tích hợp HTTP/CLI qua: phân biệt Verify/upload, tiến trình con thật với fixture, phân loại lỗi/cảnh báo, ẩn thông tin nhạy cảm, exit code, output không đầy đủ, timeout, cảnh báo cần xác nhận, sai hash/account/receipt, chống gửi lặp, khởi động lại không tự tiếp tục gửi, Xóa history và giữ Game ID khi Update. Fixture không dùng credential/network Apple thật.
- 5 nhóm IPA review và 7 nhóm loading qua. Kiểm tra JavaScript và DOM ID hợp lệ. Engine ký gốc không sửa trong bản này.
- Giao diện fixture: Verify 1, Deliver 0. Cảnh báo hiện trên web; nút upload bị khóa trước khi chấp nhận cảnh báo, bật sau khi chấp nhận; bấm Hủy không gửi.
- Trên bản cài thật, nút **Kiểm tra Transporter CLI** chạy lệnh phiên bản thành công ở nền qua web HTTPS. Không cần credential cho probe này. Không mở cửa sổ Transporter hoặc IPA.
- Catalog giữ nguyên byte so với backup ngay trước cập nhật: 9 record, 5 game hiển thị. Review DE NHAT 1.5.13 (139), Bundle ID `rds.ecasper.warranty.dev`, còn `ready`, chưa có verification.
- Backend, Keychain và Telegram sẵn sàng sau khi dịch vụ mới chạy. Không tự thay đổi dữ liệu game hoặc thời hạn.

Chưa kiểm thử một lượt Verify/upload thật qua Apple theo yêu cầu người dùng. Không tuyên bố credential Apple đã hợp lệ hoặc IPA thật đã Verify thành công. Sau khi người dùng lưu kết nối và chủ động xác nhận Verify, kết quả thực tế mới được hiển thị trên web.

Tài liệu tích hợp: [Transporter User Guide](https://help.apple.com/itc/transporteruserguide/en.lproj/static.html).
