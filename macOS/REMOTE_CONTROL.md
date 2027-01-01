# Điều khiển GameAccess Studio qua Tailscale

Bản 0.3.0 bổ sung web điện thoại ngay trong app Mac. Web và giao diện Mac dùng **cùng một StudioState, CatalogStore và SignerBridge**, không có bản sao history hoặc dịch vụ ký thứ hai. Chế độ Update lấy game bằng ID có sẵn và chỉ đọc lại key gốc trong Keychain. Không thêm tài khoản hay màn hình đăng nhập.

## Truy cập

- Trên Mac: `http://127.0.0.1:8793`.
- Trên tailnet hiện tại: `https://your-mac.your-tailnet.ts.net:8443`.
- Điện thoại phải bật Tailscale trong cùng mạng. Giữ Mac bật và GameAccess Studio chạy. Đóng cửa sổ không thoát app; menu **Thoát GameAccess Studio** dừng cả web. Mở lại app từ Applications để hiện lại cửa sổ.
- Trong **Cài đặt → Điều khiển qua điện thoại**, dùng **Kết nối web với Tailscale** để cấu hình Serve nếu cần. Cổng HTTPS 8443 dành riêng cho app và không thay route hiện có ở 443. Không dùng Funnel hoặc mở cổng Internet.

Tailscale Serve chuyển HTTPS về `127.0.0.1:8793`. App chỉ lắng nghe loopback, không mở trên Wi-Fi/LAN. Các thiết bị được phép truy cập Mac theo chính sách tailnet có thể dùng web mà không đăng nhập thêm; quản lý thành viên/quyền của tailnet trong Tailscale khi cần.

## Ký từ điện thoại

1. Chọn **Ký IPA mới**, hoặc chọn **Update IPA** trên đúng game trong history.
2. **Chọn file** duyệt Desktop, Downloads, Documents và ổ ngoài trên Mac. Các thư mục này thuộc quyền macOS của app; web không upload file từ điện thoại. Không duyệt thư mục Library/Keychain hoặc trả nội dung file tùy ý qua HTTP.
3. Chọn chứng chỉ sẵn có trong Keychain và profile đã cài hoặc file mobileprovision trên Mac. Bundle ID vẫn tự lấy theo profile. Nhập Version/Build, App Display Name, entitlements và hai tùy chọn ký như giao diện Mac.
4. Chọn **Chỉ ký IPA** hoặc **Tiêm file + ký IPA**; chọn dylib/framework và resource từ Mac. Game đang quản lý cần giữ Nhúng GameAccess khi Update.
5. Chọn thư mục/tên đầu ra. Nếu cần thay file cũ, bật **Cho phép thay file đầu ra đã tồn tại** trước khi ký. File cũ chỉ bị thay sau khi kiểm tra chữ ký đầu ra thành công.
6. Bấm ký và theo dõi tab Tiến độ. Mac giữ thức trong lúc tác vụ chạy. Web mất kết nối không hủy tác vụ đang ký; tải lại để đọc trạng thái và history hiện tại. Đừng gửi lại job khi chưa kiểm tra trạng thái.

Đổi tên, Update, Khóa/Mở, Xóa và Đồng bộ dùng cùng chức năng của app Mac. Đổi tên lưu local, không sửa IPA/key/hạn dùng. Update ký thành công đặt lại 90 ngày, giữ Game ID/key/khóa và một dòng history. Xóa history khóa game đang quản lý. API của web không trả key game hay khóa kết nối quản trị.

## Quyền macOS

App không chạy trong App Sandbox, nhưng vẫn tuân theo quyền truy cập file và Keychain của macOS. Trong Cài đặt app có nút mở **Quyền truy cập ổ đĩa đầy đủ**. Nếu cần, thêm `/Users/your-user/Applications/GameAccess Studio.app` và bật quyền trực tiếp trong System Settings. Sau khi thay quyền có thể cần thoát/mở lại app.

Khi macOS hỏi đọc khóa kết nối, key game hoặc dùng private key của chứng chỉ, chủ máy phải xác nhận trên Mac, nhập mật khẩu Mac vào hộp thoại hệ thống nếu được hỏi. Các quyền này không thể được cấp bằng web hoặc tự bỏ qua. Không thay đổi ACL Keychain, không tắt Gatekeeper/SIP, không cấp root cho dịch vụ web. Đọc khóa kết nối và key game chạy ngoài main thread để web/cửa sổ vẫn phản hồi khi hệ thống đang chờ xác nhận. Lỗi chứng chỉ của bộ ký upstream vẫn có thể cần xử lý trên Mac; web không tự chạy công cụ sửa chứng chỉ yêu cầu quyền quản trị.

## Kiểm thử và giới hạn

- `bash macOS/Scripts/test-remote.sh`: chạy HTTP listener thật với catalog/fixture riêng, không đọc Keychain hoặc gọi backend thật; kiểm tra assets/history, origin/Host/CSRF, đổi tên/lưu lại, lệnh trùng, stale form, khóa tác vụ và đường dẫn/symlink.
- `bash macOS/Scripts/test-signing.sh`: các ca ký thật bằng identity ad-hoc, kiểm tra metadata/chữ ký độc lập, framework/SwiftSupport và tùy chọn của engine upstream.
- HTTP listener giới hạn 32 kết nối, header 16 KiB, body 512 KiB, timeout và không hỗ trợ upload/chunked/pipelining. Mutation cần JSON + Origin chính xác + token CSRF của lần chạy app. CSP chặn nhúng iframe và script bên ngoài. Origin HTTPS chỉ nhận đúng tên máy Tailscale phát hiện trên Mac.
- Chỉ chạy một tác vụ và một biểu mẫu dùng chung tại một thời điểm. Form ID ngăn điện thoại gửi biểu mẫu cũ sau khi đổi game trên Mac/thiết bị khác; command ID ngăn gửi trùng trong cùng lần chạy app. Không mở đồng thời nhiều bản GameAccess Studio ghi cùng catalog.
- Web có thể thao tác history trong khi chờ Keychain, nhưng quản lý server/ký vẫn cần khóa tương ứng được macOS cho phép. Không thay đổi backend license hoặc trạng thái triển khai chống spam API đang chờ quyền Sites.

## Kết quả cài đặt trên Mac hiện tại

Đã cài và mở GameAccess Studio 0.3.0 (11), xác minh chữ ký app và listener chỉ ở loopback. Tailscale Serve cổng 8443 trả HTTPS 200 và giữ nguyên route 443 cũ. Trên Chrome qua URL HTTPS đã đổi tên eC Dev rồi khôi phục tên gốc, mở Update đúng Game ID và chọn IPA ở Desktop/App; web đọc đúng Version 1.0.0 / Build 140 và Bundle ID profile com.dev04.nk. Không bấm ký lại IPA thật, không đặt lại hạn 90 ngày. Toàn bộ catalog bằng bản trước kiểm thử; biểu mẫu thử đã được xóa. Keychain hiện kết nối thành công. Chưa trực tiếp kiểm tra bằng điện thoại của người dùng.

## Bản 0.4.2: chuyển sang Transporter

Trang duyệt có nút **Chuyển sang Transporter…** và hộp xác nhận Version/Build/Bundle ID. Mac mở đúng IPA đã duyệt trong Transporter; dùng tài khoản đăng nhập ở đó. Không cấu hình Apple credential trong GameAccess. Verify, lỗi/cảnh báo và gửi tiếp thực hiện trong Transporter; chỉ chuyển khi chế độ thêm gói là Chờ lựa chọn hoặc Xác minh. Xem [quy trình](TRANSPORTER_UPLOAD.md).

## Bản 0.5.1: loading trên web

Web có loading khi kết nối Mac, gửi lệnh, đọc IPA/profile/chứng chỉ, duyệt thư mục, ký/kiểm tra IPA, đồng bộ/khóa/mở/xóa/đổi tên, chuyển sang Transporter và thao tác Telegram. Nút vừa bấm có spinner và nhãn tác vụ; trạng thái chờ giữ theo cờ công việc thực tế từ Mac, không kết thúc chỉ vì HTTP đã nhận lệnh. Tải Telegram có phần trăm, tốc độ và spinner riêng khi đang tải/lưu; vẫn cho tạm dừng và chuyển tab. Không tự thực hiện thêm thao tác ký, tải hoặc upload để kiểm tra loading.

Phản hồi polling cũ không được ghi đè kết quả lệnh mới. Hộp file có loading riêng và bỏ qua kết quả cũ nếu đã đóng/chuyển thư mục. Lỗi/timeout dừng trạng thái gửi, hiện thông báo; không tự thử lại lệnh ghi. Có aria-busy/status và tôn trọng giảm chuyển động.

Kiểm chứng: `node macOS/Tests/LoadingTests.cjs` (4 nhóm chuyển trạng thái/race); `test-remote.sh` (12 nhóm HTTP, có assets loading.js và cờ tác vụ). Đã thử giao diện bằng máy chủ fixture trả lời chậm: loading tiếp tục qua giai đoạn request → chờ Telegram, nút bị khóa đúng và trở lại sau khi có danh sách. Đây là fixture riêng, không dùng Telegram/IPA/history thật.
