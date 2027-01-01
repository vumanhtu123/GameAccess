# Web điện thoại sau khi khởi động Mac — 0.8.8 (39)

## Lỗi thực tế

Sau lần boot Mac lúc 11:35 ngày 01/01/2027, GameAccess 0.8.7 được login item mở tự động. Dịch vụ loopback 127.0.0.1:8793 hoạt động, nhưng webURL rỗng. Tailscale đã Running, Self Online, DNSName đúng và Serve 8443 vẫn chuyển tới 8793; HTTPS trên 8443 trả 403 từ RemoteAccessPolicy vì chưa có origin Tailscale trong bộ nhớ app.

RemoteControl trước đây chỉ đọc tailscale status một lần khi khởi động. Nếu Tailscale chưa sẵn sàng ở thời điểm đó, app bỏ qua và không thử lại, kể cả sau khi VPN đã hoạt động. Đây là lỗi khôi phục sau startup, không phải mất history hay dừng dịch vụ web.

Serve 443 đang trỏ tới 127.0.0.1:80, khác GameAccess, nên địa chỉ thiếu :8443 trả 502. Giữ nguyên route này theo cấu hình có sẵn; dùng đúng https://your-mac.your-tailnet.ts.net:8443/.

## Sửa

Đã khôi phục ngay dịch vụ nền khi Tailscale sẵn sàng và kiểm tra HTTPS 8443 trả 200. Lệnh kickstart của job application do LaunchServices quản lý không hỗ trợ restart trên máy này; đã khởi chạy lại executable của dịch vụ nền đã cài, không mở cửa sổ và không thay login item.

0.8.8 tiếp tục truy vấn chỉ đọc status mỗi 15 giây, mỗi lệnh tối đa 8 giây và output bị giới hạn. Chỉ lấy hostname từ Self.DNSName khi BackendState=Running; kiểm tra định dạng hostname .ts.net rồi tạo origin HTTPS cổng 8443. Không lấy host từ request của điện thoại, không chấp nhận wildcard, không tắt Host/Origin/CSRF. Lần đọc tạm lỗi giữ lại origin đã biết; lần startup chưa có origin sẽ tự nhận khi Tailscale sẵn sàng. Task được hủy khi dừng dịch vụ. Không chạy Apple hoặc sửa Serve bằng việc đọc status này.

## Kiểm thử

Regression HTTP mô phỏng Tailscale khởi động sau GameAccess: status ban đầu lỗi, Host Tailscale trả 403; sau khi status chuyển Running, cùng dịch vụ nhận lại URL và Host đúng trả 200, không restart. Host khác, host chứa port/userinfo/path và cross-origin/thiếu CSRF vẫn bị chặn. Status tạm lỗi chỉ giữ hostname đã biết. Các thử nghiệm này dùng fixture, không đổi kết nối Tailscale thật.

25 nhóm CLI/HTTP qua, cùng ReviewStatus 4 nhóm và Loading 7 nhóm. Đã build/cài 0.8.8 (39), xác minh codesign deep/strict và designated requirement không đổi. Bản sao catalog mới nhất được lưu ngay trước cập nhật; toàn bộ catalog giữ nguyên sau khi mở lại (history lúc này có 5 game hiển thị, theo thao tác người dùng, không phục hồi các dòng cũ).

Dịch vụ 0.8.8 đã tự lấy đúng webURL ngay sau startup; HTTPS 8443 phục vụ đúng phiên bản mới và trả 200. Serve JSON trước/sau giống nhau, cả route 443 và 8443 được giữ. Host không liên quan và Origin khác vẫn trả 403. Login item enabled, app tiếp tục chạy nền không có cửa sổ chính, chữ ký cố định hợp lệ. Tailscale báo peer iOS Online/Active ở lần kiểm tra cuối; vẫn chờ người dùng xác nhận trực tiếp việc mở trang trên điện thoại. Không ký hoặc gửi IPA trong đợt khắc phục này.

Người dùng đã xác nhận mở được web trên điện thoại qua đúng địa chỉ :8443 sau khi khắc phục.

Sau khi chờ đọc Keychain hoàn tất ở startup, backendReady, telegramReady và appleConnectionLoaded đều true; không còn lỗi dịch vụ. Không chạy Verify/Upload để kiểm tra kết nối Apple.
