# Kiểm thử và giới hạn

## API

`cd api && npm test` chạy 18 kiểm thử dùng SQLite thật qua adapter D1 local, gồm:

- Xác thực admin, Origin/CSRF, kiểm tra input/body.
- Khóa, mở, gia hạn theo tháng lịch, hết hạn đúng thời điểm.
- Token và customer isolation, xoay token, tắt game.
- Nhập legacy có transaction và từ chối nhập lặp.
- 2.000 request logic đồng thời cho cùng game được gom truy vấn và không ghi presence.
- Cache tuyệt đối qua isolate, không kéo dài hạn; lỗi DB trả 503.
- Bốn game dùng chung Bundle ID vẫn riêng biệt; cập nhật chỉ tái dùng Game ID được chọn.
- Đổi Bundle ID ký không thu hồi credential cũ; cập nhật đồng thời không thêm game/config cùng cặp.
- Route cập nhật không tạo game mới; dọn draft từ chối game đã có cấu hình.

Test 2.000 request này chạy trong một tiến trình Node, **không phải kiểm thử mạng với 2.000 kết nối cloud**. `npm run validate` kiểm tra artifact có export Worker fetch hợp lệ. Preview smoke test trên localhost không truy cập production.

## Ví dụ iOS timed-exit

Host harness biên dịch cùng exit engine bằng Foundation trên Mac và thử: giữ deadline qua khởi chạy lại; latch hết hạn thắng cấu hình muộn hơn; mở lần đầu sau hạn thoát; Test ID khác độc lập. Build iPhoneOS xác nhận code biên dịch được, không chứng minh mọi app tương thích.

Trong lượt thử CNow trước đó, bản Development trên iPhone đã tự thoát và hai lần mở lại tiếp tục thoát. Ghi nhận độ trễ lập lịch khoảng 31 giây so với mốc đặt của lượt thử ngắn. Không dùng kết quả đó để cam kết đóng đúng từng giây khi iOS tạm dừng app ở nền. IPA, log thiết bị và báo cáo chứa thông tin riêng không được đưa lên Git.

## Những điều không khẳng định

- Không cam kết mọi IPA, kiến trúc, extension, quyền ký hoặc cơ chế phân phối đều tương thích.
- Không có source runtime cấp quyền on-open/GUI Mac cũ để kiểm thử lại trong repo này.
- Các lượt đo cloud ngắn trước đây không thay cho thử tải bền hoặc SLA. Dữ liệu thô cũ không còn trong repo, nên không trình bày lại các con số đó như benchmark có thể tái lập từ đây.
- Không chạy load test hoặc thay quyền khách hàng trên production trong CI.


## Xác minh bản đưa lên repository

Đã chạy trên Mac với Node.js 22.19.0: 18 kiểm thử API đạt; Worker build/validate đạt; preview localhost tạo khách hàng, tạo game và lấy cấu hình cập nhật mà không tăng số game; token đúng/sai được xử lý đúng. Dylib iPhoneOS đã biên dịch; bốn kiểm thử host process đạt. Đã kiểm tra liên kết Markdown và các file staged trước khi commit. Các kiểm tra này không thay đổi bản cloud đang chạy.
