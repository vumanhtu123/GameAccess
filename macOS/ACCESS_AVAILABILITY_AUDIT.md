# Kiểm tra tính sẵn sàng GameAccess

Thời điểm kiểm tra: 2027-01-01T11:43:03.274930+00:00.

## Kết quả xác minh

- Backend công khai: `https://gameaccess-studio-api.gpt-bus-6976.chatgpt.site`.
- Sites trả Site trạng thái `active`, provider `cloudflare`, phiên bản Site 2. Backend dùng Worker và dữ liệu D1; việc xác thực trên iPhone gọi origin cloud trực tiếp, không đi qua web Tailscale/dịch vụ ký trên Mac.
- `/healthz` trả HTTP 200 với `ok=true`, `storage=durable` ở 5/5 lượt probe cách nhau 10 giây (cửa sổ 40 giây), median 338 ms. Trang gốc cũng HTTP 200.
- Kết nối TLS 1.3, chứng chỉ được hệ thống xác thực hợp lệ; chứng chỉ hiện tại hết hạn 12/02/2027 (hosting quản lý chứng chỉ, chưa xác minh được lịch sử gia hạn).
- Gọi `/api/v1/check` bằng hai cấu hình sẵn có trong IPA được phép kiểm tra: cả hai HTTP 200, `allowed=true`, `reason=active`, khoảng 320–341 ms. Không in hoặc ghi token ra báo cáo.
- Hai cấu hình được kiểm tra còn hạn theo phản hồi server. Tên game, hạn cụ thể và token không đưa vào bản báo cáo công khai.
- Bốn game còn lại không còn IPA tại đường dẫn catalog và không tìm được cấu hình phù hợp trong các IPA hiện có thuộc thư mục GameAccess/bản duyệt/Thùng rác. Chưa xác minh trực tiếp key của bốn game này; không kết luận key bị lỗi.
- Chạy chức năng kiểm tra backend của chính dịch vụ Mac, dùng kết nối đã lưu: thành công. Catalog trước/sau giữ nguyên.
- 31 test backend local đạt; test runtime đạt retry 15/30/60 giây, tối đa 60 giây, không có request đồng thời; 10.000 lần resume không phát sinh request/UI sau khi đã cấp quyền.

## Phạm vi 24/24 và điểm chưa hoàn tất

- Kiến trúc xác thực cloud không cần Mac mở hoặc mở khóa Keychain. Keychain/Mac cần cho ký, tải Telegram, quản trị và upload; việc người chơi check key phụ thuộc backend cloud và mạng của điện thoại.
- Runtime mới chỉ check khi khởi chạy tiến trình. Sau khi cho phép vào game, resume/thông báo không gọi lại; hết hạn kiểm tra cục bộ. Mất mạng/backend lỗi lúc khởi chạy sẽ hiện chờ kết nối và thử lại, chưa có quyền offline qua lần khởi chạy mới.
- Backend production trả `X-GameAccess-Version: studio-v4`; checkout deploy `GameAccessBackend/worker/index.js` cũng là v4. Logic giới hạn IP + Game ID ở source `GameAccess/api/worker/index.js` thuộc v5. Không coi kết quả test v5 local là bằng chứng đã triển khai v5 production.
- Sites cho đọc metadata, nhưng yêu cầu đọc log production 7 ngày trả `Sites project not found`. Không có log uptime hay chỉ số tải/quota production để chứng minh không gián đoạn suốt 24 giờ.
- Chưa xác minh được hệ thống giám sát độc lập và cảnh báo khi API lỗi. Các probe ngắn hạn chỉ chứng minh thời điểm kiểm tra, không tương đương SLA hoặc thử nghiệm liên tục 24 giờ.

Để tăng độ tin cậy: hoàn tất quyền quản trị hosting, xác nhận triển khai/migration v5 theo quy trình hiện có và bổ sung giám sát độc lập cho health endpoint lẫn một cấu hình kiểm thử riêng. Không dùng key khách hàng để chạy kiểm thử tải, không tự xoay key hoặc khóa/mở game trong kiểm tra này.
