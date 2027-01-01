# Kiểm tra khi khởi chạy game — 0.8.9 (40), runtime 1.2.0 (5)

## Tự chạy trên Mac

Login item hiện enabled, dịch vụ dùng SMAppService.mainApp và chạy sau khi người dùng đăng nhập tài khoản Mac. Khởi động Mac nhưng chưa đăng nhập chưa đủ để chạy dịch vụ của phiên người dùng. Sau đăng nhập, GameAccess/Tailscale tự nối lại; khóa màn hình khi dịch vụ đang chạy không tắt web.

Login Keychain của máy hiện báo no-timeout; không sửa cài đặt này. Keychain thường tự mở cùng đăng nhập nếu mật khẩu đồng bộ. Quyền Always Allow đã lưu cho app/chữ ký ổn định giúp tránh hỏi lại trên các lần truy cập bình thường, nhưng macOS vẫn có thể hỏi khi Keychain bị khóa, quyền bị thu hồi, khóa mới hoặc danh tính ứng dụng thay đổi. Không lưu mật khẩu Mac vào script, không tự mở khóa Keychain hoặc đổi ACL/tắt bảo vệ để bỏ qua xác nhận.

Tham khảo: [SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp), [quyền truy cập Keychain](https://support.apple.com/en-gb/guide/mac-help/kychn002/26/mac/26), [Keychain và mật khẩu đăng nhập](https://support.apple.com/en-gb/guide/keychain-access/kyca2429/mac).

## Nguyên nhân gián đoạn

Runtime cũ gọi GACShow ở UIApplicationWillResignActiveNotification, nên mở Trung tâm thông báo/Điều khiển cũng phủ màn hình game bằng trạng thái kiểm tra. UIApplicationDidBecomeActiveNotification lại gọi GACCheck; sau lease ngắn 15 giây nó gửi API mới. Vì thế quay lại từ background hoặc gián đoạn hệ thống có thể tạo kiểm tra và UI không cần thiết.

## Hành vi mới

- Chỉ lần active đầu tiên của tiến trình mới bắt đầu xác thực. Khởi tạo và notification cùng đến cũng không tạo yêu cầu trùng.
- Khi server cho phép, kết quả được giữ trong RAM của chính tiến trình. Active sau đó chỉ trả về ngay; không network, không phủ gate, không countdown retry đang chơi. Không lưu quyền qua việc tắt/mở game.
- Resign active/background chỉ dừng countdown của gate chưa xác thực; không dựng màn hình kiểm tra.
- Trong bước mở game chưa được phép, lỗi mạng vẫn tự retry với backoff 15/30/60 giây, không quá 60 và single-flight. Nếu bị từ chối, giữ gate và cho kiểm tra lại chủ động theo cooldown; chỉ trở về foreground không tự phát lệnh network mới.
- Lấy hạn còn lại từ expires_at/server_time, trừ thời gian yêu cầu. Lưu deadline theo mach_continuous_time, bao gồm thời gian ngủ của thiết bị. Một timer một lần và kiểm tra cục bộ lúc active chặn khi hết hạn, không polling API. Đổi đồng hồ máy không kéo dài phiên được phép.
- Hệ quả theo yêu cầu: lệnh khóa/xóa từ xa trong lúc game đang được phép chơi không ngắt ngay phiên đó; server được kiểm tra ở lần khởi chạy thật tiếp theo. Hạn đã biết vẫn chặn cục bộ. Quyền mới không tự được cấp khi chỉ quay lại từ nền.

Không đổi backend, Game ID, key, ngày build hoặc hạn của history khi cập nhật dịch vụ. Không tự ký hoặc upload IPA người dùng. Các IPA đã tiêm runtime cũ không tự thay đổi: chọn Update của cùng game và dùng IPA đầu vào gốc để tiêm/ký lại bằng runtime mới.

## Kiểm chứng

test-check-policy.sh giữ kiểm thử rate/backoff trước đây và thêm policy khởi chạy: lần đầu check, 10.000 active/resume sau khi được phép không tạo network/UI work; vượt lease 15 giây không khởi động lại check; hết hạn cục bộ vẫn chặn mà không gọi server; lỗi/deny không cấp quyền; tiến trình mới mới check lại; từ chối deadline không hợp lệ. Runtime được build cho iPhoneOS arm64. Chưa đo FPS hoặc thử trực tiếp game trên iPhone thật trong đợt này.

Core 15 nhóm và HTTP/CLI 25 nhóm qua với bundle mới. Đã cài Mac 0.8.9 (40), runtime nhúng 1.2.0 (5), cùng designated requirement/chứng chỉ cố định và codesign deep/strict hợp lệ. HTTPS Tailscale trả 200, login item enabled. Catalog được sao lưu mới nhất ngay trước cập nhật và giữ nguyên toàn bộ sau startup; cấu hình Serve không đổi. Không sửa IPA cũ, không gọi Verify hoặc Upload Apple. Binary framework trong app đã cài khớp artifact đã build.

Ở bước kiểm tra sau cập nhật, Mac đang khóa màn hình; web vẫn phục vụ được nhưng các lần đọc Keychain của tiến trình mới đang chờ, nên chưa báo backend/Telegram/Apple đã nối lại. Đã yêu cầu người dùng mở khóa Mac và chọn Always Allow nếu có hộp thoại. Không đổi cài đặt khóa màn hình, Keychain hoặc ACL để bỏ qua bước này.

Sau khi người dùng xác nhận đã mở khóa và chọn Always Allow, app đọc Keychain thành công: backend health/state được kiểm tra lại, Telegram ready và lấy lại danh sách IPA thành công; kết nối Apple đã được nạp, probe phiên bản Transporter CLI phản hồi. Không xác thực mới với máy chủ Apple, Verify hoặc Upload trong lượt kiểm tra này. Toàn bộ catalog, bao gồm review đã có trước đó, giữ nguyên; HTTPS Tailscale tiếp tục trả 200.
