# Dịch vụ web Tailscale — 0.7.0 (30)

## Bản đã cài

`~/Applications/GameAccess Studio.app` chạy dạng accessory, không tạo cửa sổ chính hoặc biểu tượng Dock. Biểu tượng thanh menu có Mở web, tự chạy khi đăng nhập và Thoát dịch vụ. `SMAppService.mainApp` đăng ký tự chạy khi đăng nhập; chỉ bản cài đúng đường dẫn được đăng ký. Người dùng tắt tự chạy thì dịch vụ không tự bật lại ở lần mở sau. Khóa file ngăn nhiều instance cùng ghi catalog hoặc giữ cổng web.

- Mac: `http://127.0.0.1:8793`
- Điện thoại: `https://your-mac.your-tailnet.ts.net:8443/`
- Chỉ listener loopback; giữ Tailscale Serve hiện có, không thay route cổng 443.
- Không thêm đăng nhập GameAccess. Thiết bị được phép truy cập địa chỉ Tailscale có quyền điều khiển web; các kiểm tra origin, CSRF và revision vẫn áp dụng.

Web có cấu hình backend, trạng thái dịch vụ/chữ ký, tự khởi động và kết nối Telegram bằng số điện thoại/mã xác nhận/2FA khi cần. Secret chỉ ghi vào Keychain trên Mac, không trả lại trong snapshot web. Đổi origin backend yêu cầu khóa mới và xác nhận đúng đích trước khi kiểm tra/lưu.

## Dữ liệu và phiên ký

History và Keychain dùng lại dữ liệu cũ, không tạo database hoặc key thay thế. Update giữ nguyên Game ID, key và một dòng history. Thời hạn 90 ngày vẫn tính lại từ bản build thành công; đổi tên, Verify và chuyển giao không gia hạn.

Bản nháp phiên ký chỉ lưu các trường không bí mật vào `signing-draft.json` với quyền 0600. Khôi phục kiểm tra đường dẫn, kích thước và thời gian sửa file nguồn, giữ cùng Game ID. Job đã hoàn tất không trở thành bản nháp mới hoặc làm mất bản IPA đang chờ duyệt. Khi khôi phục, form ID mới chặn thao tác từ tab cũ. Không tự khôi phục/gửi lại yêu cầu chuyển giao Apple.

## Chữ ký Mac cố định

Identity **GameAccess Studio Local Signing** đã được người dùng cho phép tạo và dùng trên Mac này. Khóa riêng RSA 3072 nằm trong login Keychain, không cho xuất; ACL cho `/usr/bin/codesign`, không mở quyền cho mọi ứng dụng. Trust chỉ áp dụng chính sách codeSign cho chứng chỉ này và codesign trong user domain; không đổi HTTPS trust hoặc Gatekeeper.

Metadata public được lưu tại `~/Library/Application Support/GameAccess Studio/Signing/`; không chứa khóa riêng. Script build ghim fingerprint chứng chỉ và designated requirement. Hai executable có nội dung/phiên bản khác nhau đã được ký thử: hash khác nhau, requirement giống hệt nhau, chữ ký deep/strict hợp lệ. Không tái tạo identity khi cập nhật. Đây là chữ ký cục bộ, không phải Developer ID hoặc notarization của Apple.

Chuyển từ identity ad-hoc cũ sang identity cố định cần xác nhận Keychain và làm mới các quyền đã được người dùng chấp thuận trên Mac. Sau đó đã khởi động lại thực tế và kiểm tra kết nối/quyền còn hoạt động. Cách này hạn chế việc macOS coi mỗi bản cập nhật là ứng dụng khác; không cam kết macOS sẽ không bao giờ hỏi lại. macOS vẫn quản lý các hộp xác nhận quyền và có thể yêu cầu thao tác trực tiếp.

## Kiểm chứng trên bản đã cài

- Local và HTTPS Tailscale đều trả 0.7.0, UI revision 6; một PID giữ cổng 8793.
- Chế độ background, không có cửa sổ chính; login status `enabled`. Đã thử khởi động lại dịch vụ thực tế, chưa thử đăng xuất/reboot hệ điều hành.
- Kết nối backend và Telegram sẵn sàng sau khởi động lại. Đọc được metadata profile trên Desktop.
- Duyệt thư mục Telegram từ web thấy IPA trên Mac rồi đóng bộ chọn, không đổi đầu vào hoặc xóa review hiện tại; không xuất hiện yêu cầu quyền file mới trong lần thử này.
- Trợ năng/Ghi màn hình được macOS ghi nhận. Probe thực tế đọc chế độ **Xác minh** và OCR Transporter thành công, không mở IPA hoặc gửi file.
- Catalog giữ nguyên byte so với backup ngay trước cập nhật: 9 record, 5 game hiển thị. Review DE NHAT 1.5.13 (139), Bundle ID `rds.ecasper.warranty.dev` giữ state `ready`, chưa có verification.
- 20 nhóm HTTP, 8 nhóm Telegram, 19 ca ký fixture qua engine upstream, 7 nhóm loading đã qua. Bảy file engine upstream giữ nguyên; không ký IPA thật của người dùng trong đợt kiểm tra này.

Mac cần bật và đăng nhập để chạy login item. Điều khiển GUI Transporter cần phiên Mac mở khóa; dịch vụ không tự mở khóa. Probe không thay thế thử trọn một lượt Verify với Apple. Chưa Verify hoặc gửi IPA thật lên Apple trong đợt này.
