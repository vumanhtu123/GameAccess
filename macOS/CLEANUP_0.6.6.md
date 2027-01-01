# Dọn cả tiến độ Telegram — 0.6.6 (26)

Giữ một nút **Dọn IPA cũ & xóa tiến độ** trên app và web. Khi bấm nút, ngoài việc dọn file IPA cũ và log đang hiển thị, app xóa các bản ghi Telegram đã tải hoàn tất khỏi danh sách tiến độ. Áp dụng cả khi không có file vật lý nào cần chuyển vào Thùng rác, hoặc IPA vật lý được giữ vì đang dùng/bản mới nhất của game.

Các bản ghi lỗi do cách dọn cũ (đã chuyển IPA vào Thùng rác nhưng để lại hàng cần tải lại) cũng được loại bỏ. Các lượt tải tạm dừng hoặc lỗi mạng chưa hoàn tất vẫn được giữ để có thể tiếp tục. Không dọn khi Telegram đang xử lý/tải/finalize.

Danh sách được lưu vào downloads.json để không hiện lại khi mở app. Nếu lưu thất bại, khôi phục danh sách trong bộ nhớ và báo lỗi. Nút dọn không thay Game ID, key, history, ngày build hoặc hạn 90 ngày; file đang dùng, bản IPA mới nhất và Transporter Reviews vẫn được bảo vệ.

Kiểm thử: 7 nhóm Telegram, gồm xóa khi không có file được dọn, giữ file vật lý, giữ paused/failed, chặn khi đang xử lý, xóa bản ghi dọn cũ và đọc lại sau khởi động. 17 nhóm tích hợp HTTP, gồm cùng nút dọn xóa cả row Telegram gắn với IPA cũ lẫn IPA được bảo vệ, snapshot web chỉ còn lượt tải chưa xong và catalog/review nguyên vẹn. Tất cả dùng fixture riêng; không dọn file IPA thật của người dùng khi kiểm thử.
