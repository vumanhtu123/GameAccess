# Dọn IPA tự động — 0.6.5 (25)

Trên Mac: **Tiến độ & dọn IPA**. Trên web: **Tiến độ**. Cả hai chỉ có một nút **Dọn IPA cũ & xóa tiến độ**; không chọn file/thư mục và không mở danh sách xác nhận.

Một lần bấm tự quét thư mục đầu ra đã cấu hình, thư mục Telegram của app và App Support/GameAccess Studio/Work; loại bỏ thư mục trùng/lồng nhau. Chỉ chuyển file .ipa không còn được bảo vệ vào Thùng rác. Giữ bản đầu ra mới nhất của mọi game chưa xóa/hết hạn, đầu vào đang chọn, file đang dùng để tiêm và toàn bộ Transporter Reviews. Không theo symlink, không quét package/ẩn, không quét toàn bộ home, Desktop/Downloads/Documents hoặc gốc ổ đĩa. Thư mục không tồn tại được bỏ qua; lỗi quyền/quét/chuyển file được báo rõ. Không xóa vĩnh viễn và không dọn Thùng rác.

App chặn dọn khi đang ký, đọc IPA/profile hoặc Telegram đang xử lý/tải. Sau quét, kiểm tra danh tính inode/device, kích thước, ngày sửa và loại file trước lần chuyển đầu tiên và từng file. Chỉ xử lý các file đã quét; file mới xuất hiện không tự thêm vào lượt đang chạy. Tối đa 1.000 IPA mỗi lượt. Lệnh trùng command ID không chạy lại. Không tự tiếp tục lượt dọn sau khi app khởi động lại.

Kết thúc sẽ xóa nhật ký đang hiển thị và giữ kết quả số file/dung lượng ở dòng trạng thái. Log đầy đủ trên đĩa vẫn giữ. Game ID, key, history, trạng thái khóa, ngày build và hạn 90 ngày không bị sửa. Với IPA tải Telegram đã dọn, bản ghi tải chuyển sang cần tải lại; không tiếp tục hiện nút dùng một đường dẫn đã mất.

## Kiểm thử

- 5 nhóm filesystem: lọc tài nguyên, bảo vệ đường dẫn, chặn danh sách cũ, file mới, lỗi chuyển một phần và file sparse >2 GB.
- 17 nhóm HTTP tích hợp, gồm một lệnh dọn tự động với fixture Trash, bảo vệ IPA mới nhất/catalog/review, xóa logs, chống lặp, chặn công việc đang chạy và gốc thư mục quá rộng.
- 7 nhóm loading/tương thích giao diện. Web protocol revision 5 từ chối giao diện cũ.
- Kiểm tra qua UI bằng server giả lập riêng: một nút, không có bộ chọn, gửi đúng một lệnh dọn, logs về rỗng và hiển thị kết quả. Đã đóng cửa sổ/server thử.
- API chuyển vào Thùng rác đã được thử qua giao diện ở bước triển khai 0.6.4 với duy nhất file giả lập riêng 52 byte; file không phải IPA được giữ nguyên. Không bấm nút tự dọn trên các thư mục chứa IPA thật của người dùng.

Báo cáo crash PID 31825 mà người dùng gửi là lỗi assertion trong tiến trình Debug chạy RemoteWorkflowAudit.swift, không phải tiến trình app cài trong Applications. Đã sửa kiểm tra và chạy lại đạt. Các helper lỗi kiểm thử giờ ghi stderr rồi exit(1), không gây SIGTRAP/Crash Reporter. Release được kiểm tra không chứa --remote-smoke, --studio-smoke hay helper TEST FAILED.

## Cài đặt

Đã cài và mở 0.6.5 (25), chữ ký deep/strict hợp lệ. Cả loopback 8793 và HTTPS Tailscale 8443 trả bản 0.6.5/revision 5. Keychain đã kết nối, Telegram đã hết trạng thái xử lý ban đầu và nút dọn đã bật. Catalog 8 record giữ nguyên byte sau khi cài/mở. Bảy file mã ký upstream được đối chiếu không đổi.

Bản mới dùng chữ ký ad-hoc nên TCC hiện chưa ghi nhận lại Trợ năng/Ghi màn hình cho điều khiển Transporter; nút dọn file không phụ thuộc các quyền này. Không bấm Verify/Deliver hoặc gửi IPA lên Apple trong lần triển khai này.
