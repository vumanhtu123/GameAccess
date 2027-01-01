# Backend GameAccess Studio đang vận hành

- Origin: https://gameaccess-studio-api.gpt-bus-6976.chatgpt.site
- Site: `<YOUR_SITES_PROJECT_ID>`
- Hosting: Cloudflare Worker + D1 qua Sites.
- Source backend: thư mục cùng cấp `../GameAccessBackend` so với root repo GameAccess.
- Version 2: commit `f47e11e408849caed16b4ca1c9105642c407009e`.
- Ứng dụng Mac hiện tại: 0.9.2 (43), tại `~/Applications/GameAccess Studio.app`.
- Kiểm tra gần nhất: endpoint cloud trả `studio-v4`; source repo là `studio-v5` với migration `0008_check_rate_limits.sql`. Chưa xác nhận triển khai v5 lên cloud. Thông tin Version 2/commit bên trên là mốc triển khai đã ghi nhận, không phải bằng chứng source mới đã được publish.

## Trạng thái cấu hình

Mac này đã được nạp origin và admin key qua stdin của chính app, xác thực API thành công trước khi lưu. Key nằm ở Keychain service `vn.gameaccess.studio`, account `api.admin`; catalog chỉ có origin và dữ liệu game. Game ID và key đã có không bị thay thế. App không có màn hình đăng nhập.

Secret production được lưu bằng cấu hình hosting: `GAC_ADMIN_KEY`, `GAC_GAME_CONFIG_KEY`. `GAC_DEMO_MODE=0`, `GAC_CHECK_CACHE_SECONDS=0`. Không đưa giá trị secret vào source, bản ZIP hoặc tài liệu.

Site có ingress công khai để runtime iPhone gọi không cần ChatGPT login. Các API quản trị vẫn bắt buộc bearer admin key và kiểm tra Origin/CSRF header cho ghi dữ liệu. Trang gốc chỉ là thông tin dịch vụ, không hiển thị danh sách game hoặc form quản trị. Runtime không chứa admin key.

## Quy tắc 90 ngày hiện tại

Theo yêu cầu mới: ngày bắt đầu là lúc build/ký thành công trên Mac, không đọc App Store Connect. Sau khi kiểm tra chữ ký/metadata và lưu IPA, app gửi xác nhận `/build`; server tính `built_at + 90*86400`. Không yêu cầu `.p8`, Issuer ID, Key ID hoặc App Apple ID.

Update giữ Game ID/key và một dòng history, thay bản build hiện tại và hạn 90 ngày. Trạng thái khóa không bị thay đổi. Ký lỗi không gửi xác nhận build. Mỗi bản ký thành công có ID xác nhận riêng; gửi lại cùng ID phải giữ nguyên timestamp/version/build và không gia hạn thêm. App lưu pending confirmation để đồng bộ lại khi mất mạng, không phải ký lại.

Quyền được từ chối đúng timestamp hết hạn; history server và Mac lọc item đã hết hạn. Tombstone thu hồi được giữ để retry/update không phục hồi game đã xóa. Cleanup được thực hiện khi đồng bộ Studio. Scheduled handler có sẵn trong Worker, nhưng chưa cấu hình cron riêng trên Sites; kiểm tra hạn/ẩn history không phụ thuộc cron hoặc việc Mac đang mở.

Đây là hạn quản lý GameAccess, không phải thao tác thay đổi hoặc đồng bộ hạn TestFlight của Apple.

## Kiểm chứng

- Backend: 25 test gồm key cố định, đổi bundle, lock/unlock/delete, local build 90 ngày, retry bất biến, hết hạn tại ranh giới và tương thích API cũ.
- Native core: 10 nhóm kiểm tra, gồm lưu/khôi phục pending build, giữ ID/lock, ký đơn thuần 90 ngày, metadata/injection và đọc catalog cũ.
- Kết nối native: app đã đọc admin key từ Keychain và gọi API Studio thành công.
- Smoke production dùng fixture riêng, xác minh các thao tác quản lý và thu hồi fixture sau khi kiểm tra; không dùng game/IPA khách hàng.
- Chưa ký thử bằng chứng chỉ thật hoặc chạy runtime trên iPhone của chủ app.

Có thể kiểm tra lại kết nối từ Cài đặt → Kiểm tra kết nối. Các lỗi Origin/khóa trống được báo riêng trước khi tạo game/key.

## Duy trì và chuyển máy

Giữ origin ổn định vì runtime nhúng địa chỉ này trong IPA. Thay host đòi hỏi cập nhật cấu hình và ký lại các IPA cần chuyển. Sao lưu database cùng cấu hình hosting qua công cụ provider. Catalog đơn lẻ không chứa game key: chuyển máy phải giữ được Keychain gốc, không tạo key mới cho game đang dùng.

Bản ZIP là bản phân phối chung, không chứa cấu hình nhạy cảm cá nhân. Cài lại trên Mac hiện tại giữ catalog/Keychain; trên Mac mới cần cấu hình quyền máy riêng.

Các lần sửa backend cần đồng bộ source Worker/tests/migrations từ `GameAccess/api` sang checkout deploy, giữ trang trạng thái và Site identity của checkout đó, chạy test/build/validate, rồi save/deploy qua workflow Sites. Không tự ghi đè các Site GameAccess cũ.
