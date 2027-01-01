# Verify rồi xác nhận chuyển giao qua Transporter — 0.6.3

> Từ **0.8.0 (31)**, quy trình hiện tại dùng Transporter CLI chạy nền, không dùng GUI/OCR hoặc phiên đăng nhập trong cửa sổ Transporter. Xem [hướng dẫn 0.8.0](TRANSPORTER_CLI_0.8.0.md). Nội dung bên dưới là lịch sử triển khai GUI.

> Cập nhật 0.7.0 (30): thao tác qua web, dịch vụ Mac chạy nền với chữ ký cục bộ cố định. Đã kiểm tra lại probe Transporter thành công sau khi khởi động lại, chưa mở/Verify/gửi IPA thật. Thông tin chữ ký ad-hoc và bản cài 0.6.3 bên dưới là lịch sử; xem [trạng thái 0.7.0](BACKGROUND_0.7.0.md). Luồng Verify và xác nhận gửi riêng vẫn giữ nguyên.

GameAccess điều khiển **giao diện ứng dụng Transporter 1.4.5** đã đăng nhập trên Mac. Không dùng altool, không lấy token/phiên đăng nhập Transporter, không thêm tài khoản GameAccess. Không dùng iTMSTransporter CLI để thay thế giao diện.

1. Ký xong, app tạo bản IPA riêng chỉ đọc và kiểm tra chữ ký, Version, Build, Bundle ID, mã build nội bộ và SHA-256.
2. Chọn **Xác minh trong Transporter…**, duyệt thông tin rồi xác nhận Verify.
3. App đọc trực tiếp chế độ **Khi gói được thêm** trong cửa sổ Cài đặt Transporter. Chỉ chấp nhận **Chờ lựa chọn** hoặc **Xác minh**, chặn **Xác minh và Chuyển giao** và chế độ không đọc được.
4. Nhận diện dòng gói bằng OCR Version/Build; nếu có nhiều dòng giống nhau trong vùng nhìn thấy thì dừng. Nút ba chấm được nhận diện từ hình ảnh của dòng đó, không dùng tọa độ màn hình cố định.
5. Lệnh **Hiển thị trong Finder** của chính dòng gói phải chọn đúng đường dẫn bản IPA riêng; SHA-256 phải vẫn khớp. Kiểm tra này lặp lại trước khi chuyển giao.
6. Quan sát trạng thái xác minh trên GUI. Chỉ trạng thái xác minh thành công rõ ràng và gắn với lượt Verify mới mới mở bước gửi. Các lỗi/cảnh báo được lấy bằng nút số **Sự cố → Sao chép sự cố** của đúng gói; không đọc hay công khai log chứa thông tin phiên đăng nhập. Clipboard được khôi phục nếu người dùng chưa thay đổi nó.
7. Web/Mac hiển thị kết quả, lỗi và cảnh báo. Lỗi chặn gửi; cảnh báo yêu cầu tích đã đọc trong hộp xác nhận gửi.
8. Nút **Xem và xác nhận gửi IPA…** giữ riêng review ID, verification ID và SHA-256. Server kiểm tra lại game/build còn hiệu lực, đúng hash, kết quả GUI hợp lệ và xác nhận cảnh báo trước khi bấm đúng nút **Chuyển giao** của gói.

Trạng thái gửi được lưu trước hiệu ứng bên ngoài. Bấm lặp, mất kết nối hay khởi động lại không tự gửi lại. `delivery_requested` chỉ có nghĩa đã bấm yêu cầu Chuyển giao, **không phải** Apple đã nhận hoặc xử lý xong build; kết quả cuối vẫn xem trong Transporter. Nếu xuất hiện hộp thoại ngoài dự kiến, app dừng để người dùng xử lý, không tự chấp nhận nó.

## Quyền và giới hạn

- macOS 14+ (chia sẻ theo phiên cần 15.2+), Transporter **1.4.5**, Mac đã mở khóa, Transporter ở phía trước trong lúc tự động thao tác. App giữ màn hình/Mac thức khi Verify hoặc chuyển giao; không tự mở khóa Mac.
- App có `NSScreenCaptureUsageDescription` và yêu cầu quyền bằng API Core Graphics/ScreenCaptureKit. Nút **Kiểm tra điều khiển (không mở IPA)** kiểm tra quyền, đọc chế độ an toàn và OCR cửa sổ mà không mở/gửi IPA.
- Trong **GameAccess Studio → Cài đặt → Transporter**, cấp **Trợ năng**. Để đọc hình, dùng **Chọn chia sẻ riêng Transporter** trên macOS 15.2+; trong bộ chọn chính thức của macOS chọn ứng dụng Transporter rồi Chia sẻ. Bộ lọc từ chối toàn màn hình, cửa sổ riêng, ứng dụng khác và nhiều ứng dụng; không tái sử dụng quyền của chương trình khác.
- Phiên chia sẻ giữ một stream 16×16, 1 fps, không âm thanh; các khung nhỏ bị bỏ ngay. OCR dùng ảnh tĩnh của chính bộ lọc Transporter đã được người dùng duyệt. Dừng chia sẻ hoặc thoát app sẽ mất quyền theo phiên; giữ GameAccess chạy để dùng từ điện thoại. `captureScope=transporter_session` khác với quyền Ghi màn hình toàn cục.
- Có thể dùng quyền **Ghi màn hình** toàn cục thay thế nếu macOS cho phép thêm app. Ghi màn hình dùng để OCR riêng cửa sổ Transporter trên Mac; không stream hình ảnh qua web. macOS có thể yêu cầu mở lại app sau khi cấp quyền.
- Nếu che cửa sổ, đổi ứng dụng, không nhận diện được dòng/nút/kết quả, hoặc không lấy đủ lỗi/cảnh báo, app dừng và khóa gửi. Đưa gói vào vùng nhìn thấy nếu danh sách Transporter dài. Không bấm mù hoặc coi việc mở file là Verify thành công.
- Verify có thể liên hệ Apple và gửi dữ liệu để xác minh, nhưng không bấm Chuyển giao. Không kiểm thử gửi IPA thật trong đợt phát triển này.
- Ứng dụng đang dùng chữ ký ad-hoc; macOS có thể hỏi lại quyền/Keychain khi thay phiên bản. Không tự cấp quyền hoặc thay chính sách Keychain/TCC.

## Phiên ký và dữ liệu

Bắt đầu tác vụ mới, Update, chọn đầu vào hoặc bắt đầu ký sẽ xóa bản duyệt IPA cũ khỏi catalog ngay, trước công việc bất đồng bộ. Bản duyệt cũ không quay lại khi ký thất bại; mọi xác nhận cũ bị từ chối. File bản duyệt cũ vẫn giữ vì Transporter có thể đang đọc nó.

Verify/Chuyển giao không ký lại, không tạo game hoặc key mới, không thay ngày build/hạn 90 ngày. History giữ một dòng, một Game ID và một key khi Update. Không đổi mã ký gốc iOS App Signer.

## Kiểm thử

- `test-remote.sh`: 15 nhóm tích hợp HTTP thật với driver GUI giả lập; Verify không gọi gửi, xác nhận riêng, cảnh báo, chống nhầm hash/kết quả, lỗi/khởi động lại/chống lặp, clear phiên ký và Xóa history. Không dùng dữ liệu thật hay Keychain.
- `test-transporter.sh`: 4 nhóm trạng thái GUI tiếng Việt/Anh, sai/trùng build, nhận diện vị trí ba chấm từ bitmap; không phát sinh GUI event hoặc request Apple.
- `test-ipa-review.sh`: 5 nhóm IPA ký ad-hoc riêng, đóng băng file, chống thay file/sai metadata/stale build.
- `LoadingTests.cjs`: 6 nhóm loading, chống poll cũ, tương thích phiên bản và kết thúc chờ bộ chọn.
- `audit-signing.sh`: 5 nhóm, gồm bộ lọc tài nguyên Unity và lượt tìm archive không nhận nhầm Mach-O.
- `test-signing.sh`: 19 ca ký ad-hoc thật; ca Unity giữ nguyên dữ liệu `Data/Managed/mono/4.0`, ký binary lồng bên trong và xác minh chữ ký đầu ra.

Kiểm thử giả lập không thay thế thử trực tiếp trên GUI đã cấp quyền. Không tuyên bố tự động hóa đã chạy trọn vẹn trên Mac cho đến khi đọc được quyền và quan sát được lượt Verify thử nghiệm bằng bản app đã cài. Luồng Chuyển giao chỉ kiểm thử giả lập; không gửi IPA thật lên Apple.

## Trạng thái giao diện và tương thích

Web luôn hiện phần Chuẩn bị Transporter, kể cả chưa có IPA. Trạng thái `capturePhase` phân biệt chưa chia sẻ, đang chọn trên Mac, đang kết nối, đã chia sẻ, hủy, bị từ chối và đã dừng. Mở bộ chọn chưa cấp quyền. Trong lúc chờ, web có nút hủy và chưa cho Verify. Kiểm tra kết nối điều khiển chỉ đọc chế độ/OCR; không mở IPA hoặc tạo kết quả Verify.

Các lệnh ghi của web mang `uiRevision=3`; lệnh cũ thiếu revision hoặc endpoint handoff/upload cũ bị trả 409 trước hiệu ứng bên ngoài. Khi phiên bản app/giao diện thay đổi, tab sạch và rảnh tự tải lại; tab đang có nội dung chưa lưu giữ bản nháp và yêu cầu tải lại trước thao tác tiếp. Tải lại thủ công có cảnh báo mất nội dung chưa lưu. Tác vụ Mac đang chạy không bị ngắt bởi việc tải lại trang.

## Trạng thái cài đặt trên Mac

Đã cài/mở **0.6.3 (23)** tại `~/Applications/GameAccess Studio.app`; chữ ký deep/strict hợp lệ. Tám record catalog được giữ nguyên byte khi thay app; có cả record đã ẩn và bản nháp do người dùng tạo. Không khôi phục dữ liệu cũ đè lên thay đổi của người dùng.

Đã kiểm thử web qua server giả lập riêng: thiếu quyền khóa Verify; chọn chia sẻ hiện trạng thái chờ rồi kết thúc khi active; probe không tạo Verify; Verify hiện cảnh báo; hộp gửi yêu cầu chấp nhận cảnh báo và xác nhận riêng; Hủy không phát lệnh gửi. Bộ đếm cuối: probe 1, Verify 1, Deliver 0. Đã thử nâng phiên bản trong lúc có bản nháp: giữ nguyên nội dung, chặn lệnh cũ, tải lại theo xác nhận thủ công. Đã đóng cửa sổ và server thử.

Keychain kết nối; đã làm mới Trợ năng và thêm đúng app vào Ghi màn hình qua System Settings. Sau Thoát & mở lại, API ghi nhận Trợ năng, Ghi màn hình và controlReady. Probe thực tế đã đọc chế độ Xác minh và OCR cửa sổ Transporter thành công. Đã mở hộp Verify trên web với đúng metadata/hash AvatarStar rồi Hủy; IPA thật còn state=ready và chưa có verification. Đường chia sẻ theo phiên vẫn bị bộ lọc từ chối sau lựa chọn của người dùng, chưa xác định nguyên nhân; bản đang chạy dùng quyền Ghi màn hình toàn cục đã được người dùng chấp thuận trước đó. Chưa chạy trọn Verify tự động với IPA thật qua Apple; không gửi IPA thật lên Apple.
