# Ký 5 bản IPA liên tiếp — 0.9.1 (42)

Trong **Ký IPA → Nơi lưu kết quả → Số bản ký**, chọn **5 bản liên tiếp · Build +1**. Version giữ nguyên; Build phải là số nguyên dương. Ví dụ Version `2.5.0`, Build `100` tạo các Build `100`, `101`, `102`, `103`, `104`.

Tên đầu ra `Game-signed.ipa` sẽ thành `Game-signed-b100.ipa` đến `Game-signed-b104.ipa`. Tất cả dùng cùng profile, Bundle ID theo profile, chứng chỉ, entitlements, tùy chọn ký và cấu hình GameAccess. Việc chuẩn bị/tiêm được thực hiện một lần trên bản sao đầu vào; mỗi IPA gọi lại engine iOS App Signer gốc và được kiểm tra chữ ký/metadata độc lập.

Mac chạy tuần tự, giữ chống ngủ trong toàn bộ lượt; điện thoại không cần giữ trang mở. Một lô tạo/cập nhật một game, giữ cùng Game ID và key. History và hạn 90 ngày theo bản thành công mới nhất. Nếu lỗi ký hoặc đồng bộ backend, lô dừng ngay, giữ IPA đã xuất và trạng thái chờ đồng bộ. Không tự chạy lại sau khi dịch vụ khởi động lại.

**Tiến độ** hiển thị số IPA hoàn tất. **History → Chi tiết bản build** liệt kê các Build của lô hiện tại và nút **Duyệt IPA** tương ứng. Mỗi lựa chọn tạo một bản duyệt riêng, kiểm tra metadata/chữ ký, đóng băng file và tính SHA-256. Luồng Verify, cảnh báo, xác nhận upload vẫn yêu cầu đúng IPA và kết quả Verify tương ứng. Ký lô không tự gọi Apple.

Dọn dẹp giữ đủ các IPA trong lô hiện tại của game còn hiệu lực và xóa báo cáo tiến độ. Lần ký thành công tiếp theo thay danh sách lô hiện tại; các file của lô cũ có thể được dọn theo quy tắc IPA cũ.

Đã kiểm thử:

- 16 kiểm tra core: planner, tên riêng từng Build, giá trị không hợp lệ, dữ liệu catalog cũ và các quy tắc ký/đóng gói hiện có.
- 19 lượt ký ad-hoc IPA/đầu vào mẫu qua engine gốc, tiếp theo lô 5 bản thật bằng IPA mẫu; kiểm tra metadata/chữ ký độc lập từng bản, một game/key, chọn lại Build đầu tiên và bảo vệ file khi dọn.
- Giả lập lỗi ở bản thứ 3: giữ hai IPA hoàn tất, một Game ID/key/trạng thái khóa, metadata bản thành công gần nhất và catalog đọc lại được.
- 26 nhóm tích hợp HTTP, gồm nhận biểu mẫu 5 bản, từ chối count/Build sai trước khi thay đổi biểu mẫu; bảo vệ CSRF/revision/replay và các xác nhận Verify/upload hiện có.
- 24 kiểm tra giao diện responsive trên 4 kích thước, thêm preview 5 Build, kiểm tra giá trị, một lần gửi lệnh, tiến độ và chọn artifact theo ID.
- 5 nhóm IPA review, 7 nhóm loading, 5 nhóm hiển thị kết quả Verify/upload.
- Bản cài 0.9.1 ký bằng identity cố định, kiểm tra web thật ở kích thước điện thoại, Tailscale HTTPS 200; không gửi lệnh ghi từ kiểm tra web thật, không ký/Verify/upload IPA người dùng.
