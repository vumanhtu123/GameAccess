# Telegram → Mac trực tiếp

GameAccess Studio 0.5.0 dùng TDLib native chính thức để tải IPA bằng kết nối Telegram của Mac. Điện thoại chỉ gửi lệnh nhỏ qua web Tailscale và đọc metadata/tiến độ. Không tải hoặc chuyển nội dung IPA qua điện thoại; không dùng bot download API giới hạn file nhỏ.

## Cấu hình Telegram một lần

1. Trên Mac, mở GameAccess Studio → **Telegram** → **Mở trang lấy API ID của Telegram**.
2. Trên `https://my.telegram.org/apps`, đăng nhập số Telegram, nhận mã trong Telegram và mở **API development tools**. Tạo ứng dụng của bạn: App title `GameAccess Studio`, Short name `gameaccessstudio`, Platform `Desktop`. Điền các trường khác nếu Telegram yêu cầu và tự xem/xác nhận điều khoản của Telegram.
3. Nhập `api_id` và `api_hash` vào hai ô tương ứng trong app Mac, bấm **Lưu vào Keychain và kết nối Telegram**. Không gửi thông tin này trong chat.
4. Liên kết tài khoản bằng số điện thoại/mã Telegram, mật khẩu hai bước nếu có; hoặc dùng QR trên Mac và quét bằng Telegram điện thoại → Cài đặt → Thiết bị → Liên kết thiết bị.
5. Khi app báo **Sẵn sàng**, tải lại tab Telegram trên web điện thoại. Các lần sau Mac tự mở lại phiên đã lưu; GameAccess vẫn không có tài khoản đăng nhập riêng.

Không trích xuất cookie, khóa hoặc phiên từ Telegram Desktop/Web. Phiên riêng tạo qua API Telegram chính thức. Không dùng API credentials thử nghiệm hoặc của ứng dụng khác.

## Sử dụng từ điện thoại

- **Liên kết tin nhắn:** sao chép liên kết tin nhắn chứa file IPA (public hoặc private mà tài khoản được đọc), dán vào tab Telegram → **Mac tải IPA từ liên kết**.
- **Tin nhắn đã lưu:** chuyển tiếp tin nhắn chứa IPA vào Saved Messages trong Telegram điện thoại mà không tải file trước; web → **Tải lại danh sách IPA** → **Tải trên Mac**. Danh sách lấy tối đa 100 tin nhắn gần nhất, chỉ hiện tài liệu `.ipa` và không hiện caption/tin nhắn khác.
- Xem số byte, %, tốc độ. **Tạm dừng** giữ phần đã tải; **Tiếp tục trên Mac** dùng lại TDLib cache. Sau khi app bị đóng/crash, tác vụ đang tải chuyển về tạm dừng để bạn tiếp tục. Không tự tải một file khác nếu tin nhắn đã sửa nội dung.
- File hoàn tất ở `~/Downloads/GameAccess/Telegram/<job-prefix>-<tên-file>.ipa`. **Dùng để ký** chọn đúng file trên Mac. Muốn Update, chọn game cũ trước; thao tác chọn IPA giữ nguyên Game ID và key, đồng thời đổi mã biểu mẫu để chặn yêu cầu cũ. Tải file không tự tạo game, ký, đặt lại 90 ngày hoặc mở/gửi IPA qua Transporter.

## File lớn và dung lượng

Hỗ trợ metadata/progress 64 bit và file đến 4 GiB. TDLib ghi ra đĩa; Swift/web không giữ nội dung IPA trong bộ nhớ. Cache ẩn và file cuối cùng cùng thư mục/ổ đĩa nên hoàn tất bằng rename, không tạo thêm bản sao nhiều GB. Không ghi đè IPA cũ.

Trước tải cần đủ phần dung lượng còn thiếu và ít nhất 512 MiB dự phòng. Nếu ổ xuống dưới 128 MiB trong lúc tải, app tạm dừng. Chọn file để giải nén/ký/chuẩn bị bản Transporter sau đó vẫn cần thêm dung lượng ngoài file tải về. Mac phải thức và app đang chạy; app giữ Mac thức trong lúc tải, và yêu cầu tạm dừng trước khi thoát.

Tốc độ thực phụ thuộc mạng Mac, Telegram, tài khoản và tình trạng máy. Không hứa tốc độ cố định, không tuyên bố đã đo tải Telegram 2 GB khi chưa liên kết tài khoản và thử file thật.

## Bảo vệ dữ liệu

- API hash và khóa mã hóa database ở Keychain; database TDLib ở Application Support/Telegram, thư mục 0700. Mã đăng nhập/mật khẩu/QR chỉ nhập/hiện native Mac, không có trong DTO HTTP hoặc session log.
- Chỉ nhận link tin nhắn HTTPS của t.me/telegram.me; không tải URL tùy ý. Kiểm tra tên `.ipa`, kích thước, quyền lưu Telegram, đường dẫn/symlink và header ZIP trước khi chuyển file vào danh sách hoàn tất.
- Không tự tham gia nhóm, gửi/chuyển tiếp tin nhắn, trả phí hoặc vượt giới hạn tài khoản. Nội dung được bảo vệ không tải khi Telegram không cho phép lưu.
- Web tiếp tục chỉ loopback + Tailscale, cùng kiểm tra Origin/Host/CSRF. Không thêm endpoint proxy Telegram hoặc truyền file IPA về trình duyệt.

## Build và kiểm thử

`brew install tdlib` (bản đang kiểm chứng 1.8.72, OpenSSL 4.1.1). `build.sh` đóng gói TDLib/OpenSSL vào Contents/Frameworks/Telegram, đổi dependency về @loader_path, ký từng dylib rồi ký app. Máy người dùng không cần Homebrew hoặc Python để chạy. License nằm trong Resources/ThirdParty. Bản thư viện native hiện tại dành cho Apple Silicon/macOS 26+, được nạp động; phần ký hiện có vẫn hỗ trợ macOS 13+.

- `test-telegram.sh`: quy tắc link/tên file, kiểm tra dung lượng, quyền lưu, start/pause/resume, dedupe, phục hồi, path confinement, DTO không có credentials. File sparse 2 GiB kiểm tra số lớn và rename cùng inode; không phải phép thử băng thông. Có kiểm tra nạp/đóng TDLib thật không cần tài khoản.
- `test-remote.sh`: HTTP Telegram khi chưa liên kết, chặn URL lạ/endpoint auth, chọn IPA fixture thật cho Update giữ ID/lock/hạn và chặn biểu mẫu cũ, cùng các hồi quy history/Transporter.
- `TELEGRAM_TEST_LIBRARY='/đường/dẫn/GameAccess Studio.app/Contents/Frameworks/Telegram/libtdjson.dylib' bash macOS/Scripts/test-telegram.sh` kiểm chứng đúng thư viện đã bundle.

Tham khảo: [TDLib](https://core.telegram.org/tdlib), [Creating your Telegram application](https://core.telegram.org/api/obtaining_api_id), [downloadFile](https://core.telegram.org/tdlib/docs/classtd_1_1td__api_1_1download_file.html), [Telegram FAQ](https://telegram.org/faq).

## Kiểm chứng bản cài 0.5.0 (18)

Đã build, ký và cài/mở tại `~/Applications/GameAccess Studio.app`. Native tab Telegram hiển thị đúng hướng dẫn, API ID/hash và nút kết nối. Web HTTPS phục vụ đúng HTML/JS và trạng thái Telegram mới; đã mở được trang 0.5.0 qua Chrome. Catalog không đổi, ba game đang hiện được giữ nguyên; backend Keychain vẫn sẵn sàng. 12 nhóm HTTP workflow và 6 nhóm Telegram đã qua, gồm kiểm chứng TDLib từ chính artifact đã đóng gói. Chưa có API ID/hash/tài khoản Telegram nên chưa thực hiện tải file thật hoặc đo tốc độ 2 GB. Người dùng cần hoàn tất liên kết Telegram trên Mac theo hướng dẫn ở trên.
