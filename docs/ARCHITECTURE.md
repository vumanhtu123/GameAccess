# Kiến trúc

```mermaid
flowchart LR
    Client[Client game] -->|POST check + credential| Worker[Cloudflare Worker]
    Admin[Web admin] -->|Bearer key + Origin/CSRF| Worker
    Worker --> Cache[Cache giới hạn và gom request]
    Cache -->|Cache miss| DB[(D1)]
```

## Danh tính

- `customer_id`: chủ thuê bao, có hạn sử dụng và trạng thái khóa chung.
- `game_id`: game/nhánh được người quản trị chọn. Đây là danh tính quản lý ổn định.
- `bundle_id`: ràng buộc của cấu hình client; nhiều Game ID có thể dùng cùng Bundle ID.
- `game_token`: credential riêng của cấu hình. Không phải khóa admin.

Tạo mới không suy đoán hay gộp game theo tên, Bundle ID hoặc chứng chỉ. Cập nhật phải đưa Game ID cụ thể. Khách hàng khác không được chọn nhầm Game ID không thuộc họ.

## Bảng dữ liệu

| Bảng | Nội dung |
| --- | --- |
| `customers` | Tên, hạn Unix, cờ khóa, thời điểm tạo. |
| `games` | Game ID, khách hàng, tên, Bundle ID ban đầu, hash credential legacy, cờ bật. |
| `game_metadata` | Phiên bản/build đăng ký gần nhất, thế hệ token, thời điểm cập nhật. |
| `game_configs` | Hash credential theo `(game_id, bundle_id)`; cập nhật cùng cặp không thêm dòng cấu hình. |
| `audit` | Nhật ký thao tác quản trị. |
| `game_presence` | Lịch sử đếm từ bản trước; đường check hiện không cập nhật bảng này. |
| `metadata` | Trạng thái kỹ thuật như đánh dấu đã nhập dữ liệu ban đầu. |

Các migration trong `api/drizzle/` chỉ thay schema. Không tạo bảng hoặc backfill trong request thông thường.

## Credential và bản cập nhật

Server dùng Web Crypto HMAC-SHA-256 chuẩn với `GAC_GAME_CONFIG_KEY` để tạo credential ổn định theo Game ID, Bundle ID và thế hệ token. Chỉ lưu hash trong database. Mỗi lần xuất cập nhật cùng cặp nhận lại cùng credential, không thêm game.

Hash credential legacy trong `games` vẫn được chấp nhận cho Bundle ID ban đầu. Xoay token là thao tác thu hồi riêng: thay credential legacy, xóa cấu hình cũ và tăng thế hệ để credential cũ không được tạo lại ở lần xuất tiếp theo.

Giữ secret tạo cấu hình khi deploy/khôi phục. Không lấy khóa admin làm secret thay thế và không xoay secret cấu hình trong mỗi lần build.

## Tải và cache

Mỗi cache miss hợp lệ có một truy vấn join theo khóa được đánh index. Không có ghi telemetry trên đường check. Cache per-isolate giới hạn 2.048 mục; tối đa 256 cache miss khác nhau đang chờ, sau đó trả 503 có `Retry-After`. Các request trùng dùng chung truy vấn đang chạy.

Workers Cache API là lớp bổ sung nếu hosting hỗ trợ, không phải cache toàn cầu. Dữ liệu không trượt hạn theo số lần truy cập; cache mặc định hết sau 10 giây, còn giấy phép active không được cache quá hạn sử dụng. Thời gian và kết quả hết hạn được tính lại cho từng phản hồi. Phản hồi gửi về client là `Cache-Control: no-store`.

Cache giảm truy vấn DB, không giảm số request đầu vào bị tính hạn mức hosting. Hết hạn/khóa không ngắt phiên đang chơi nếu client không gọi lại API.
