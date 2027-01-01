# Hiển thị lỗi rõ ràng — 0.8.3 (34)

## Sửa lỗi hiển thị

Trạng thái thực tế khi bắt đầu kiểm tra là **eCasper Sale Dev 1.0.4 (2)**, Bundle ID `com.dev03.nk`, đã Verify thành công nhưng một lượt upload do người dùng thực hiện trước đó kết thúc ở `delivery_attention` với `Client configuration failed`. Không dùng lại kết quả DE NHAT cũ để giải thích lỗi mới này.

Trước đây banner chỉ hiện cho ready/verified/verify_failed; delivery_attention bị bỏ qua. Kết quả Verify thành công vẫn hiện nổi bật, thông báo lỗi Upload nằm trong dòng trạng thái nhỏ màu xanh, và chi tiết lỗi chỉ giữ thông báo đầu tiên. Sau restart, lỗi global tạm thời mất nên càng khó nhận biết.

0.8.3 bổ sung:

- Banner kết quả tồn tại ở mọi tab, hiện đúng bước Verify hoặc Upload, đổi màu theo lỗi/cảnh báo/đang chạy/thành công.
- Khung kết quả đỏ trên đầu tab Kiểm tra IPA: tiêu đề, giải thích tiếng Việt, bước cần làm và mục mở chi tiết. Bấm banner chuyển đến khung này.
- Upload lỗi luôn được ưu tiên hơn Verify đã qua; không hiển thị Verify thành công như trạng thái cuối. Không coi delivery_attention là upload thất bại chắc chắn hoặc Apple đã nhận build.
- Lỗi Build nêu rõ Build hiện tại, Build Apple đã nhận và Build tối thiểu khi có thể xác định; hướng dẫn Update cùng game để giữ ID/key. Có diễn giải lỗi xác thực, SwiftSupport và cấu hình CLI.
- `deliveryReport` tùy chọn lưu lỗi đã lọc, cảnh báo, exit code, timeout/incomplete và thời gian, trả riêng qua API; giữ qua restart. Dữ liệu cũ không có report vẫn đọc được. Không dựng lại chi tiết đã mất hoặc khẳng định nguyên nhân không có bằng chứng.
- Tiếp tục chỉ lưu các lỗi/cảnh báo đã phân loại và che secret, không trả raw log Transporter. Giới hạn 200 mục, đánh dấu output bị cắt/không đầy đủ để chặn coi đó là thành công.
- Không mở lại quyền gửi của delivery_attention, không thêm tự retry, không chạy Verify/Upload hoặc ký lại trong đợt này.

## Kết quả kiểm chứng

23 nhóm tích hợp HTTP/CLI qua, gồm report Upload nhiều lỗi/cảnh báo/exit code, lưu/đọc lại qua restart, tách khỏi receipt Verify đã qua và chặn gửi lặp. 4 nhóm ReviewStatus cùng 7 nhóm loading qua; cú pháp JS và tham chiếu DOM hợp lệ.

Thử GUI bằng server riêng với fixture: banner Upload lỗi hiện trên tab history, bấm mở đúng khung đỏ; mở được chi tiết; không bị kết quả Verify trước đó lấn át. Không có lệnh ghi nào: Verify 0, Deliver 0, Sign 0. Đã đóng cửa sổ/server thử.

Đã build/cài 0.8.3 (34), cùng designated requirement/chứng chỉ cố định với 0.8.2, chữ ký deep/strict hợp lệ. Dùng backup catalog mới nhất ngay trước cập nhật, giữ nguyên byte catalog và toàn bộ **6 game** cùng review mới của người dùng. Không khôi phục backup DE NHAT/5 game từ trước. Bản app cũ được giữ làm backup.

Trên web Tailscale thật sau restart, banner lỗi vẫn hiện ở History; bấm vào mở khung đỏ **Upload gặp lỗi · Chưa xác nhận hoàn tất**, diễn giải `Transporter CLI không khởi tạo được cấu hình`, có mục chi tiết và thông báo rõ bản cũ chỉ lưu tóm tắt. Backend/Telegram/Apple credential đọc lại được; dịch vụ vẫn chạy nền, tự chạy khi đăng nhập enabled. Không thử gửi lại để lấy thêm log. Chưa xác định hoặc sửa nguyên nhân gốc Client configuration failed; không kết luận trạng thái build trên Apple từ lỗi này.
