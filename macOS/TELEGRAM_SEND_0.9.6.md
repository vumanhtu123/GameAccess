# Gửi đúng một IPA trên Mac qua Telegram — 0.9.6 (47)

Mở web Tailscale → **Telegram → Gửi IPA từ Mac**. Có lối tắt từ **Ký IPA → Nơi lưu kết quả**.

1. Bấm **Chọn IPA**, duyệt file trong Downloads, Desktop, Documents hoặc ổ đĩa ngoài trên Mac. Điện thoại không tải IPA. Không tự lấy IPA mới nhất hay tự gửi lô 5 bản.
2. Nhập `@username`, bấm **Kiểm tra**. Web hiển thị tên và username của người nhận. Hỗ trợ chat cá nhân/bot có username; không phát tin tới nhóm/kênh.
3. Bấm **Xem và xác nhận gửi 1 IPA**. Hộp xác nhận gắn đúng file, dung lượng, Version, Build, SHA-256 và người nhận đã kiểm tra. Đổi file hoặc username cần xác nhận lại.
4. Sau xác nhận, Mac gửi đúng một document qua tài khoản Telegram đã kết nối. Web hiển thị tiến độ và kết quả. Rời web không dừng việc gửi.

IPA được đọc bằng cách streaming, không nạp toàn bộ file lớn vào RAM. Trước khi gửi, Mac kiểm tra lại tài khoản/người nhận, tạo bản riêng trong `Application Support/GameAccess Studio/Telegram/Outgoing`, rồi đối chiếu hash. Thay file nguồn sau bước chọn sẽ dừng trước khi gửi. File gốc và dữ liệu history/Game ID/key không thay đổi.

Tài khoản thường gửi tối đa 2 GB/file; Premium tối đa 4 GB/file theo [Telegram FAQ](https://telegram.org/faq). Thời gian thực tế tùy upload của Mac và Telegram. Tài khoản/người nhận có thể có hạn chế nhắn tin; lỗi hiển thị trên web. GameAccess không tự chi Telegram Stars.

Hoàn tất upload byte chưa được coi là gửi thành công: phải có kết quả gửi tin nhắn từ TDLib. Bấm lặp bị chặn; kết quả chưa rõ được giữ ở trạng thái cần kiểm tra và không tự gửi lại. Khởi động lại dịch vụ giữ tiến độ, không tiếp tục gửi tự động. Dọn dẹp giữ file đang gửi/chưa rõ kết quả, dọn bản gửi đã kết thúc và tiến độ đã hoàn tất.

Kiểm thử: TDLib giả lập xác minh đúng một lệnh gửi, nhận dạng người nhận thay đổi, file bị thay sau preview, xác nhận riêng, tiến độ byte, acknowledgement, lỗi, restart, chống gửi trùng và không lộ thông tin kết nối. Có kiểm thử HTTP chọn IPA thật tổng hợp và giao diện điện thoại. Chưa gửi tin nhắn/IPA thật để kiểm thử vì chưa có người nhận được chỉ định cho một lượt gửi thực tế.

Tính năng này độc lập với Verify/Upload Apple và không thay đổi bộ ký iOS App Signer.
