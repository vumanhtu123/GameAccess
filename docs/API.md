# API

Base URL khi tự host là HTTPS origin của bạn. Không có dấu `/api` ở cuối `APIBaseURL` trong plist client.

## Public game API

### `GET /healthz`

Kiểm tra Worker và khả năng đọc D1. Khi tốt:

```json
{"ok": true, "storage": "durable"}
```

### `POST /api/v1/check`

Content-Type: `application/json`.

```json
{
  "customer_id": "CUSTOMER_ID_24_HEX",
  "game_id": "GAME_ID_24_HEX",
  "bundle_id": "com.example.game",
  "game_token": "CLIENT_GAME_TOKEN"
}
```

```json
{
  "allowed": true,
  "reason": "active",
  "server_time": 1800000000,
  "expires_at": 1802592000,
  "lease_seconds": 180,
  "retry_after": 60
}
```

Các số trên là ví dụ. `lease_seconds` được giữ để tương thích client cũ, không yêu cầu client on-open tự polling. Lý do từ chối gồm `invalid_credentials`, `customer_locked`, `game_disabled`, `expired`. Không phải mọi phản hồi từ chối đều có `expires_at`.

Sai credential có thể trả HTTP 200 với `allowed: false`; client phải đọc JSON. HTTP 400/413/415 là yêu cầu không hợp lệ. Lỗi DB/quá tải trả 503, không được suy thành “đã hết hạn”. `Retry-After` là gợi ý cho caller; runtime on-open cũ không tự thử lại.

Headers kiểm tra: `X-GameAccess-Version: studio-v4`, `X-GameAccess-Cache: db|coalesced|memory|edge|invalid`.

## Admin API

Mọi request có:

```text
Authorization: Bearer <GAC_ADMIN_KEY>
```

Mọi POST còn có:

```text
Content-Type: application/json
Origin: <GAC_PUBLIC_ORIGIN>
X-CSRF-Token: same-origin
```

Đăng nhập web chỉ dùng mật khẩu/khóa, không có tên đăng nhập. Khóa được giữ trong bộ nhớ tab, không phải session cookie bền vững; reload cần đăng nhập lại.

| Method và path sau `/api/admin` | Ý nghĩa |
| --- | --- |
| `GET /session` | Kiểm tra khóa quản trị và trả CSRF marker. |
| `GET /state` | Khách hàng, game, metadata phiên bản và 100 audit gần nhất; không trả token/hash. |
| `POST /login`, `/logout` | Luồng web admin; vẫn yêu cầu bearer key hợp lệ. |
| `POST /customers` | Body `{ "name": "Tên khách hàng" }`; mặc định khóa/chưa có hạn. |
| `POST /customers/{id}/renew` | Mở khóa, hạn một tháng lịch từ hiện tại. |
| `POST /customers/{id}/lock` | Khóa toàn bộ game của khách. |
| `POST /customers/{id}/unlock` | Mở lại, giữ hạn; từ chối nếu đã hết hạn. |
| `POST /customers/{id}/trial30` | Thử hạn 30 giây khi demo mode được bật. |
| `POST /games` | Tạo game mới theo lựa chọn rõ ràng. |
| `POST /games/{id}/configuration` | Cấu hình bản cập nhật cho Game ID đã chọn. |
| `POST /games/{id}/enable`, `/disable` | Bật/tắt riêng một Game ID. |
| `POST /games/{id}/rotate` | Thu hồi credential cũ, trả cấu hình mới. |

### Tạo game mới

```json
{
  "customer_id": "CUSTOMER_ID_24_HEX",
  "name": "Game A / nhánh chính",
  "bundle_id": "com.example.game",
  "version": "1.0.0",
  "build": "100"
}
```

### Cập nhật một game

Gửi tới `POST /api/admin/games/{game_id}/configuration` với cùng kiểu body. Game ID lấy từ đường dẫn, phải thuộc khách hàng trong body. Không đổi tên hoặc tự bật lại game đang tắt. Có thể đổi Bundle ID ký cho cấu hình mới mà credential legacy vẫn được giữ cho cấu hình cũ.

`POST /games` với `existing_game_id` vẫn tương thích công cụ quản trị cũ, nhưng công cụ mới nên dùng đường dẫn cập nhật riêng. Nếu gọi nhầm vào máy chủ cũ chưa hỗ trợ route, nó báo lỗi thay vì tạo game mới.

### Cấu hình trả về

```json
{
  "APIBaseURL": "https://your-service.example.com",
  "CustomerID": "CUSTOMER_ID_24_HEX",
  "GameID": "GAME_ID_24_HEX",
  "BundleID": "com.example.game",
  "GameToken": "CLIENT_GAME_TOKEN",
  "SupportText": "Vui lòng liên hệ nhà cung cấp để gia hạn.",
  "Registration": {
    "created_game": false,
    "game_name": "Game A / nhánh chính",
    "version": "1.0.1",
    "build": "101"
  }
}
```

Khi tạo plist, chỉ lấy sáu trường cấu hình string; bỏ `Registration`. Nếu đóng gói lỗi, chỉ được tắt game mới khi `created_game: true`; không tắt game cũ đang được cập nhật. Version/build trong admin là lần đăng ký gần nhất, chưa chứng minh IPA đã xuất/cài/phát hành thành công.

## Bảo trì

`POST /import-initial` nhận snapshot format-version-1 vào database trống và từ chối nhập lặp. Endpoint này chỉ nhập các bảng legacy được code liệt kê, **không thay thế backup toàn bộ D1**.

`POST /games/{id}/discard-draft` là lệnh bảo trì dành cho bản nháp dưới 30 phút, có `expected_created_at` chính xác và chưa có cấu hình, metadata hoặc presence. Không phải chức năng xóa game đã phát hành và không nên gọi trong luồng cập nhật bình thường.

Chỉ kiểm thử thao tác thay đổi quyền trên khách hàng/dữ liệu thử được tách riêng.


## Native Studio

App Mac dùng namespace `/api/admin/studio/` cho chính sách một key cố định theo Game ID, thời hạn 90 ngày từ lúc build/ký local thành công và xóa history đồng thời khóa game. Xem [hợp đồng và hướng dẫn Studio](../macOS/README.md#backend-đã-triển-khai-và-kết-nối). API cũ tiếp tục hỗ trợ game legacy; route rotate/configuration legacy từ chối game Studio để tránh đổi key ngoài ý muốn.


### Xác nhận build local (Studio 0.2.2)

`POST /api/admin/studio/games/{id}/build` nhận `build_id` (32 ký tự hex), `built_at` (Unix seconds của lúc ký/kiểm tra/lưu thành công), `version`, `build`. Server tính hạn `built_at + 90*86400`, không nhận deadline tùy ý từ client. Cùng build_id phải giữ nguyên metadata; retry không gia hạn. Update dùng ID build mới, giữ key và trạng thái khóa, vẫn một dòng history. Bản cũ/đã xóa/hết hạn không được phục hồi bằng retry. Trạng thái trả về có `built_at`, `active_release_id`, `expires_at` và không chứa token/hash.


### Giới hạn public check (Worker studio-v5, chờ triển khai)

`POST /api/v1/check` mặc định tối đa 60 request mỗi cửa sổ 60 giây trên cặp IP do hosting xác định + Game ID. Quota nguyên tử ở D1, không phụ thuộc isolate hoặc game_token. Quá quota: HTTP 429, `Retry-After` và JSON `{allowed:false,reason:"rate_limited",retry_after:seconds,server_time:epoch}`. Giữ nguyên xác thực và Game ID/key. Migration `0008_check_rate_limits.sql` phải được áp dụng trước code. Xem `../macOS/ANTI_SPAM.md` về trạng thái production và trust boundary.
