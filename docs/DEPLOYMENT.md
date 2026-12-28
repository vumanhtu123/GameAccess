# Triển khai và vận hành

Mã API dùng Cloudflare Worker ES module và D1 binding `DB`. Repository không tự động kết nối/deploy vào Site đang chạy của chủ repo. CI không nhận production secrets.

## 1. Chuẩn bị

Chạy kiểm thử trước:

```bash
cd api
npm test
cp .openai/hosting.example.json .openai/hosting.json
npm run build
npm run validate
```

Tạo hai secret ngẫu nhiên riêng biệt bằng trình quản lý secret hoặc công cụ cục bộ. Khóa admin tối thiểu 24 ký tự, khóa tạo cấu hình tối thiểu 32; dùng giá trị ngẫu nhiên dài. Không lưu giá trị thật vào Git.

Đặt `GAC_PUBLIC_ORIGIN` đúng origin HTTPS đích, `GAC_DEMO_MODE=0` cho dữ liệu thật và `GAC_CHECK_CACHE_SECONDS=10` nếu dùng mặc định.

## 2. Triển khai qua Sites

1. Tạo/chọn Site của bạn bằng công cụ Sites và dùng source checkout mà công cụ trả về. Không copy project ID của người khác.
2. Đưa nội dung `api/` vào checkout đó, giữ `.openai/hosting.json` đúng project ID và khai báo `"d1": "DB"`.
3. Cấu hình secret/biến môi trường qua Sites. Bật ingress công khai nếu game cần truy cập Internet; admin vẫn được bảo vệ ở tầng ứng dụng.
4. Build để có `dist/server/index.js` và migration tại `dist/.openai/drizzle/`. Đóng gói, lưu version và deploy qua workflow Sites.
5. Xác minh `/healthz`, đăng nhập admin và một cấu hình game thử. Không thử khóa khách hàng thật chỉ để kiểm tra deployment.

Sites áp dụng migration trước khi upload Worker. Nếu deploy lỗi giữa chừng, xác minh schema thực tế trước khi sửa migration; không thay lịch sử SQL đã áp dụng.

## 3. Triển khai Worker/D1 riêng

Đây là tùy chọn cho tài khoản Cloudflare bạn quản lý, không phải thao tác với Site hiện tại. Template dùng Wrangler; thực hiện theo [tài liệu D1](https://developers.cloudflare.com/d1/get-started/) và [Wrangler configuration](https://developers.cloudflare.com/workers/wrangler/configuration/).

Trong `api/`, tạo `wrangler.jsonc` từ `wrangler.example.jsonc`, điền tên/ID database và cập nhật compatibility date phù hợp. Đăng nhập Cloudflare bằng CLI chính thức; các lệnh minh họa:

```bash
cp wrangler.example.jsonc wrangler.jsonc
npx wrangler d1 create game-access
# Điền database_id mà lệnh trên trả về vào wrangler.jsonc trước khi tiếp tục.
npx wrangler d1 migrations apply DB --remote
npx wrangler secret put GAC_ADMIN_KEY
npx wrangler secret put GAC_GAME_CONFIG_KEY
npx wrangler secret put GAC_PUBLIC_ORIGIN
npm run build
npx wrangler deploy
```

Các lệnh `secret put` hỏi giá trị qua prompt; không đặt khóa trong tham số dòng lệnh. `GAC_PUBLIC_ORIGIN` phải là URL Worker/custom domain thật bạn sẽ sử dụng. Chọn/tạo staging trước khi áp dụng vào database có dữ liệu. Các câu lệnh này **không được tự chạy khi clone/build repo**.

Muốn chạy local bằng Wrangler: sao chép `.dev.vars.example` thành `.dev.vars`, điền secret local riêng, áp dụng migrations vào D1 local rồi `npx wrangler dev`. Preview Node tại `npm run dev` là lựa chọn đơn giản hơn và đã dùng để kiểm tra repo.

## 4. Xác minh sau deploy

- `/` và assets tải thành công; `/healthz` trả `{ "ok": true, "storage": "durable" }`.
- Không có bearer key: `/api/admin/state` trả 401.
- Đăng nhập trên đúng HTTPS origin rồi đọc danh sách khách hàng/game.
- Tạo game thử; lấy lại cấu hình qua `/games/{id}/configuration` và kiểm tra Game ID không đổi/số game không tăng.
- Kiểm tra token đúng/sai, khóa và gia hạn trên dữ liệu thử; tính cả cache tối đa 10 giây.

## 5. Backup, rollback và hostname

Backup toàn bộ D1 bằng công cụ provider và giữ file riêng ngoài Git; bao gồm `game_configs`/`game_metadata`, không chỉ snapshot legacy hoặc kết quả `/admin/state`. Giữ secret tạo cấu hình ở kho secret riêng.

Lưu version/commit đã deploy. Rollback code không tự rollback schema. Client dùng credential cấu hình mới cần code đọc `game_configs`; rollback về bản quá cũ có thể làm các client này không được cấp quyền dù database còn dữ liệu.

Giữ hostname ổn định để cập nhật server mà không cần đóng gói IPA lại. Đổi hostname có thể làm link cũ chuyển hướng; runtime iOS trước đây không chuyển credential theo redirect, nên cần cập nhật cấu hình/ký lại IPA khi hostname thay đổi. Không cam kết alias cũ hoạt động lâu dài.

Hosting miễn phí có hạn mức; cache không loại bỏ số request đầu vào. Theo dõi lỗi, độ trễ và quota thực tế của tài khoản. Repository không cung cấp SLA 24/7 hay bảo đảm tải vô hạn.
