# Dọn toàn bộ IPA trong Downloads/GameAccess — 0.9.7 (48)

Bản cũ đã quét thư mục GameAccess nhưng luôn giữ file đầu ra mới nhất và các Build trong history. Vì vậy bấm Dọn dẹp vẫn còn IPA trong thư mục.

Nút **Dọn IPA cũ & xóa tiến độ** từ bản này chuyển mọi file `.ipa` thông thường trong `~/Downloads/GameAccess` và thư mục con vào Thùng rác, bao gồm:

- IPA đầu ra mới nhất và các bản trong lô ký đã xong.
- IPA tải từ Telegram đã lưu ra thư mục tải.
- IPA tạm cũ trong các thư mục ẩn, trừ cache Telegram còn được giữ để tiếp tục tải.

Nếu đầu vào đang chọn để ký hoặc gửi Telegram nằm trong phạm vi đã dọn, app bỏ chọn file đó. Bản nháp ký được cập nhật ngay để không trỏ vào file đã dọn sau restart. Game ID đang Update và cấu hình ký không bị thay thế.

Không đổi history, Game ID, key, trạng thái khóa hoặc hạn dùng. Các đường dẫn lịch sử có thể trỏ tới file đã dọn: đây là dữ liệu lịch sử, không phải một bản sao IPA. Muốn ký lại cần chọn đầu vào còn tồn tại trên Mac.

Bản duyệt hiện tại và các bản riêng trong lô chờ Verify/Upload được giữ trong `Application Support/GameAccess Studio/Transporter Reviews`. Khi mở lại duyệt một IPA đã có bản đóng băng, app đối chiếu hash và dùng bản đó, không phụ thuộc file đầu ra trong Downloads/GameAccess. Không tạo lượt Verify hoặc upload mới khi dọn hoặc mở lại kết quả.

Ngoài thư mục GameAccess riêng, quy tắc bảo vệ IPA mới nhất/đầu vào vẫn giữ nguyên. Không quét tràn toàn bộ Downloads/Desktop/Documents, không đi theo symlink, không dọn bên trong app package và không xóa DB/khóa Telegram. File đang gửi Telegram hoặc có kết quả gửi chưa rõ được bảo vệ riêng.

Chặn dọn khi đang ký, Verify, upload, đọc file hoặc chuyển file Telegram. Kiểm tra lại inode, thời điểm và kích thước trước khi chuyển. Gặp lỗi quyền hoặc file đổi sẽ báo lỗi; không xóa vĩnh viễn, không dọn Thùng rác thay người dùng.

Kiểm thử: 6 nhóm filesystem với file thử, gồm chế độ quét IPA ẩn, chống symlink, file thay đổi, kích thước hơn 2 GiB và lỗi Trash một phần; luồng HTTP kiểm tra xóa cả bản mới nhất/đầu vào, xóa lựa chọn Telegram/bản nháp và mở lại bản duyệt đóng băng sau khi file gốc đã dọn. Các kiểm tra dùng dữ liệu tổng hợp và không gửi IPA tới Apple/Telegram.
