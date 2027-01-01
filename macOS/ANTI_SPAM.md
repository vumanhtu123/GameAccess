# Chống gọi dồn — 0.2.6

## Runtime GameAccess.framework 1.1.1

- Một request đang chạy tại mỗi thời điểm; giữ khoảng chờ tối thiểu 15 giây giữa các lượt.
- Tái sử dụng quyền đã cho phép tối đa 15 giây, giới hạn bởi lease và hạn server; trừ thời gian truyền mạng/xử lý UI. Đổi đồng hồ lùi không kéo dài quyền cache.
- Lỗi mạng/HTTP: chờ 15, 30 rồi giữ mức tối đa 60 giây. Jitter và Retry-After cùng được giới hạn trong trần 60 giây theo yêu cầu hiện tại; không phát sinh mức 63 hoặc 120 giây. Quota server vẫn độc lập và có thể tiếp tục trả 429 nếu chưa hết giới hạn.
- Nút thử lại có countdown, bị vô hiệu trong khoảng chờ. NSTimer chỉ cập nhật giao diện; không phải timer gọi API mỗi giây.
- Tự thử lại lỗi tạm thời khi app đang active và màn hình chờ còn hiển thị. Dừng timer khi ra nền; quay lại app vẫn giữ khoảng chờ. Không polling liên tục trong phiên chơi đã được cho phép.
- Cache có thể làm lần nhận khóa chậm thêm tối đa khoảng 15 giây ở các lần quay lại app. Khóa trong phiên chơi liên tục vẫn chờ lần kiểm tra kế tiếp, như thiết kế trước.
- Policy dùng bộ nhớ tiến trình; khởi động lại app có thể reset khoảng chờ client. Giới hạn backend là lớp độc lập, không dựa vào việc client tuân thủ.

## Backend đã chuẩn bị

Migration `0008_check_rate_limits.sql` và Worker studio-v5 thêm quota mặc định 60 request/cửa sổ cố định 60 giây cho mỗi cặp IP + Game ID. `GAC_CHECK_RATE_LIMIT` cấu hình ceiling (0 tắt cho kiểm thử chuyên biệt). Không giới hạn thấp toàn bộ game theo shared key.

Dùng CF-Connecting-IP từ hosting, bỏ qua X-Forwarded-For của caller. Thiếu IP hợp lệ được đưa vào nhóm unavailable của game, không bỏ qua quota. Header không thay xác thực key. [Cloudflare mô tả nguồn và giới hạn tin cậy của header](https://developers.cloudflare.com/fundamentals/reference/http-headers/).

D1 dùng một guarded UPSERT RETURNING để tăng counter nguyên tử giữa các isolate; local cache chỉ giữ các cặp đã bị từ chối để giảm truy vấn tiếp. Không increment thêm khi đã đầy; trả HTTP 429 cùng JSON reason=rate_limited và Retry-After. Counter lưu hash của IP + Game ID, không lưu raw IP, game token hay admin key. Dọn bản ghi hết hạn theo lô khi có lưu lượng (tối đa một lần/phút/isolate) và trong scheduled handler nếu hosting bật lịch.

Không thay Game ID, key, trạng thái khóa, history hoặc hạn 90 ngày. Các thao tác quản trị không dùng quota public check. IP/NAT dùng chung cùng game chia sẻ quota; có thể nâng ceiling nếu nhiều thiết bị hợp lệ cùng mạng. Đây không phải bảo đảm chống tấn công phân tán/đổi IP hoặc thay cho giới hạn ở tầng edge.

## Kiểm chứng và trạng thái triển khai

- C test chạy chính policy header được runtime sử dụng: single-flight, ranh giới 15s, cache/hạn, backoff/jitter, Retry-After và đổi đồng hồ.
- 31 test API đạt, gồm chia quota giữa các isolate/request đồng thời, khác token cùng bucket, tách IP/game, IPv6 canonicalization, bỏ qua XFF giả, reset cửa sổ, cleanup, không ghi IP/token thô, lỗi storage fail closed và quản trị vẫn hoạt động.
- 18 ca ký Release đạt với runtime mới; giữ framework/SwiftSupport và các tùy chọn ký.
- Chưa chạy UI retry trên iPhone thật.
- Backend production CHƯA được cập nhật trong lượt này: Sites hiện trả `project_not_found`, current_user_role=null và không liệt kê Site sở hữu. Bản source đã kiểm thử/build/validate sẵn ở `Artifacts/Backend-AntiSpam-Ready`. Phải khôi phục quyền owner/editor đúng tài khoản/workspace rồi deploy cùng Site, áp dụng migration trước Worker. Giữ nguyên origin và các secret hiện hành.

Sau khi cập nhật Mac, các IPA cũ vẫn chứa runtime cũ. Dùng Update trên đúng game và IPA nguồn để nhúng policy mới; Game ID/key giữ nguyên. Khi backend mới được deploy, quota server cũng áp dụng cho IPA cũ mà không cần thay key.


Bản Mac 0.2.5 (7) đã được đặt tại `~/Applications/GameAccess Studio.app`, runtime framework 1.1.0 (2); chữ ký deep/strict hợp lệ. Phiên app cũ được giữ nguyên vì hiện không đọc được cửa sổ bằng công cụ điều khiển. Cần thoát/mở lại để nạp executable mới. Catalog, key, history và ngày build/hết hạn không đổi trong lần cài này. Kiểm tra public endpoint vẫn trả studio-v4, xác nhận quota server chưa được triển khai.


Bản 0.2.6 giảm trần chờ xuống 60 giây, kể cả jitter và Retry-After. Unit test kiểm tra ranh giới và 100 lần lỗi liên tiếp. Không đổi key, Bundle ID theo profile, history hoặc hạn 90 ngày.
