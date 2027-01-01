# Giao diện web — 0.9.0 (41), revision 13

## Thay đổi

Thiết kế cho cách sử dụng hiện tại: dịch vụ Mac chạy nền, thao tác trên web Tailscale. Không thêm cửa sổ app, màn hình đăng nhập hoặc dịch vụ bên ngoài.

- Sáu mục được giữ nguyên. Điện thoại dùng thanh điều hướng dưới; desktop dùng sidebar. Trạng thái kết nối nhỏ gọn, chỉ dẫn công việc/loading và lỗi vẫn hiện khi cần. Không còn hero lớn hoặc nhiều thông báo trùng ở bước duyệt.
- History có tổng số game, game khóa và sắp hết hạn; tìm kiếm; thẻ có tên/Bundle ID, Version/Build, thời hạn, Update và Kiểm tra IPA. Đổi tên ở đầu thẻ, Khóa/Mở và Xóa vẫn hiện. Ngày build/hạn/Game ID ở phần chi tiết mở rộng, giữ trạng thái mở khi danh sách cập nhật.
- Ký IPA chia thành File/phiên bản, Chứng chỉ/profile, Cách xử lý, Nơi lưu. Mọi field và tùy chọn App Signer vẫn có, Bundle ID tự lấy theo profile. App Display Name và tùy chọn ký ít dùng có phần mở rộng; preset không mặc định tự mở khi vào một form mới. Chế độ Chỉ ký giấu nhóm tiêm không cần thiết, không xóa dữ liệu preset.
- Duyệt IPA có ba bước, thông tin file rõ ràng, kết quả và lỗi ưu tiên, nút Upload chính sau Verify và nút Verify lại phụ. Warning vẫn yêu cầu checkbox trong hộp xác nhận. Không có thao tác Upload tự động. Chưa cấu hình Apple có hướng dẫn và lối vào Cài đặt.
- Trình bày lỗi/cảnh báo gom các dòng metadata trùng thành thông điệp có ích. Toàn bộ phản hồi gốc vẫn mở xem được; dữ liệu, mức lỗi/warning và điều kiện cho Upload không đổi. Không đếm những dòng metadata là nhiều warning khác nhau trên giao diện.
- Telegram chia tải từ link, Saved Messages và file đã tải; tiến độ/tốc độ có đơn vị GB phù hợp. Tạm dừng tải vẫn dùng được. Cài đặt có tổng quan kết nối chính xác: backend đã cấu hình, Telegram đã kết nối, Apple đã lưu (không suy thành đã xác thực).
- Tiến độ tách nhật ký và dọn IPA. Cài đặt dùng các mục chỉnh kết nối mở rộng, có sao chép URL Tailscale. Mọi dialog đồng bộ; điện thoại dùng dạng bottom sheet. Hỗ trợ focus bàn phím, skip link, reduced motion và nhãn truy cập.

Không đổi HTTP actions, CSRF/Origin/Host, hash/receipt/checkbox xác nhận, 1 game–1 key, xóa/khóa history, ngày build/hạn hoặc runtime 1.2.0. Revision 13 yêu cầu web cũ tải lại; nội dung form chưa lưu vẫn được cơ chế tương thích giữ lại cho đến khi người dùng quyết định tải lại.

## Kiểm chứng

Playwright chạy Chrome headless với profile riêng, chỉ truy cập máy chủ fixture localhost và chặn mọi URL bên ngoài. Không dùng profile người dùng, không tương tác App Store Connect hay dịch vụ thật. Sáu màn hình tại 360/390/768/1440 px: không tràn ngang, một tab active đúng, điều hướng không gửi mutation. Thử tìm kiếm, rename giữ Game ID, hủy xóa không gửi lệnh, form chưa lưu qua đổi tab, bộ chọn file, hai chế độ ký, warning checkbox enable/disable Upload và hủy không gửi, hard Error chặn Upload, download Pause vẫn dùng được. Chụp và xem lại ảnh màn hình.

`UIWorkflowTests.cjs` dùng `UIFixture.cjs`; cần package playwright và Chrome riêng cho development, không thêm dependency cho app Mac. Chạy bằng `NODE_PATH=<thư mục node_modules có playwright> node macOS/Tests/UIWorkflowTests.cjs`; có thể đặt UI_CHROME/UI_SCREENSHOTS. Chỉ mutation trên fixture. ReviewStatus 5 nhóm, Loading 7 nhóm và HTTP/CLI 25 nhóm qua. Kiểm tra tất cả ID cũ còn đủ và không có ID trùng.

Trong đợt UI này không ký, Verify, Upload, tải IPA hoặc đổi bất cứ game/key nào trên dịch vụ thật.

## Triển khai

Đã build/cài 0.9.0 (41), cùng designated requirement/chứng chỉ Mac cố định, codesign deep/strict hợp lệ. Bốn file giao diện trong bundle khớp source, runtime vẫn 1.2.0. Sau khởi động, HTTPS Tailscale phục vụ revision 13 và 0.9.0, HTTP 200; cấu hình Serve không đổi.

Smoke test bổ sung với dữ liệu thật qua loopback: Chrome headless dùng profile riêng, mọi request ngoài origin thử bị chặn và mọi POST bị cấm. Mở cả sáu panel tại 390/1440 px, không tràn ngang, không lỗi JS, không phát sinh POST. Không điều khiển trình duyệt người dùng hoặc App Store Connect.

Catalog mới nhất trước cập nhật được sao lưu; so sánh toàn bộ sau startup và kiểm tra giao diện vẫn bằng nhau (6 dòng history đang hiển thị cùng review hiện có). Keychain đã đọc lại, backendReady, telegramReady và appleConnectionLoaded đều true, không lỗi dịch vụ. Không thực hiện xác thực Apple mới hoặc gửi IPA để thử UI.
