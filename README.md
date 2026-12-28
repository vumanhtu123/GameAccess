# GameAccess

API và web admin quản lý quyền sử dụng game theo khách hàng: khóa, mở và gia hạn. Mỗi game có **Game ID riêng**, độc lập với Bundle ID và chứng chỉ ký.

Web hiện tại: **https://game-access.gpt-bus-6976.chatgpt.site/**. Mật khẩu admin được cấu hình riêng trên hosting, không có trong repository.

## Có gì trong repo?

| Thư mục | Nội dung |
| --- | --- |
| [`api/`](api/) | Mã Cloudflare Worker, giao diện admin, schema D1 và kiểm thử; khôi phục từ mã nguồn bản cloud đang chạy. |
| [`examples/timed-exit/`](examples/timed-exit/) | Ví dụ dylib iOS tự thoát tại thời hạn cố định, công cụ chuẩn bị/ký bản sao IPA và kiểm thử tiến trình trên Mac. Đây là bộ thử độc lập, không kết nối API cấp quyền. |
| [`docs/`](docs/) | Kiến trúc, API, triển khai, quản lý secret, kiểm thử và phạm vi mã nguồn đã khôi phục. |

**Chưa có trong repo:** mã nguồn GUI Mac GameAccess Studio và runtime iOS kiểm tra thuê bao `GameAccess.framework`. Thư mục chứa hai phần này trước đó không còn trên máy khi tạo repo. Repo hiện là backend/admin cùng ví dụ thử nghiệm, chưa phải toàn bộ bộ cài kéo-thả IPA. Xem [phạm vi bàn giao](docs/RECOVERY.md).

Repo không chứa IPA của khách hàng, app CNow/MUHANOI, chứng chỉ/profile, mật khẩu, token thật, database, log hay thông tin iPhone.

## Chạy API/admin trên máy

Yêu cầu: Node.js **22.5+** có `node:sqlite`, Python **3.9+** và Bash. Không cần cài npm dependencies cho kiểm thử và preview hiện tại.

```bash
git clone https://github.com/vumanhtu123/GameAccess.git
cd GameAccess/api
npm test
npm run dev
```

Mở **http://127.0.0.1:8792**. Mật khẩu **chỉ dành cho preview local**: `local-preview-admin-key-test-only`.

Preview chỉ lắng nghe loopback, dùng database giả lập D1 bằng SQLite trong `api/.local/` và có chế độ thử hạn 30 giây. Hai khóa cố định trong preview là fixture công khai; khi triển khai phải tạo secret riêng. Dữ liệu local không phải dữ liệu cloud.

Build artifact:

```bash
# Vẫn ở thư mục api/
cp .openai/hosting.example.json .openai/hosting.json
npm run build
npm run validate
```

Artifact được tạo tại `api/dist/server/index.js`. Với Sites, thay project ID mẫu bằng ID dự án của bạn trước khi đóng gói/triển khai. Có [hướng dẫn triển khai Sites và Cloudflare](docs/DEPLOYMENT.md).

## Cách quản lý game và bản cập nhật

1. Đăng nhập admin bằng khóa quản trị của hosting.
2. Tạo khách hàng. Khách mới mặc định bị khóa và chưa có hạn dùng.
3. Tạo game mới để nhận Game ID và cấu hình client.
4. Khi xuất **bản cập nhật**, chọn lại **Game ID đã có** qua endpoint cấu hình; không tạo game mới chỉ vì version/build thay đổi.
5. Gia hạn khách hàng để mở quyền cho các game của khách. Khóa khách hàng chặn tất cả game của họ ở lần kiểm tra tiếp theo; cũng có thể tắt riêng từng Game ID.

**Không nhận diện game bằng Bundle ID.** Bốn nhánh dùng chung một Bundle ID vẫn có thể có bốn Game ID để quản lý riêng. Nếu muốn quản lý chung, cả bốn nhánh cùng dùng một Game ID. Bundle ID vẫn phải khớp cấu hình trong từng IPA; nó không thay thế danh tính game trên admin.

Endpoint cập nhật là `POST /api/admin/games/{game_id}/configuration`. Nó giữ Game ID, không đổi tên/trạng thái game và không xoay token của IPA đã phát hành. API cũng trả `Registration.created_game` để công cụ đóng gói chỉ dọn game mới của lượt lỗi, không khóa nhầm game đang dùng.

## Thời điểm kiểm tra quyền

Chính sách của client đã dùng trong dự án là kiểm tra khi mở app và khi trở lại từ nền; không polling trong phiên đang được phép. API cung cấp kết quả kiểm tra, không tự ép tần suất gọi của client. Mã runtime iOS thực hiện chính sách này chưa có trong repo.

Cache phía máy chủ mặc định tối đa **10 giây**, có giới hạn tại thời điểm hết hạn. Vì vậy:

- Khóa/mở có thể trễ thêm tối đa khoảng 10 giây do cache, rồi áp dụng ở lần client kiểm tra tiếp theo.
- Phiên đang được cho phép không tự bị ngắt nếu client không kiểm tra lại.
- Gia hạn đặt hạn mới **một tháng lịch kể từ hiện tại**; không cộng vào phần hạn còn lại. “Mở lại” chỉ bỏ khóa nếu hạn hiện tại còn hiệu lực.

## Cấu hình cần thiết

| Biến | Ý nghĩa |
| --- | --- |
| `DB` | D1 binding, chứa khách hàng, game, metadata và audit. |
| `GAC_ADMIN_KEY` | Secret quản trị, tối thiểu 24 ký tự; nên tạo ngẫu nhiên dài. |
| `GAC_GAME_CONFIG_KEY` | Secret ổn định, tối thiểu 32 ký tự, dùng tạo credential cấu hình lặp lại được. Giữ nguyên khi cập nhật máy chủ. |
| `GAC_PUBLIC_ORIGIN` | HTTPS origin chính xác của API/admin, không kèm path. |
| `GAC_CHECK_CACHE_SECONDS` | Mặc định 10; giới hạn 0–30. `0` tắt lưu cache, vẫn gom request trùng đang chờ. |
| `GAC_DEMO_MODE` | `1` bật thử hạn 30 giây; dùng `0` cho vận hành thông thường. |

Game API nhận kết nối Internet nhưng yêu cầu credential từng game. Mọi admin API đều yêu cầu bearer key; thao tác ghi kiểm tra Origin và CSRF header. Chỉ có URL công khai không đồng nghĩa được đọc/điều khiển admin.

## Kiểm thử

```bash
cd api
npm test                 # 18 kiểm thử Worker/D1 adapter
npm run build
npm run validate
```

Ví dụ timed-exit có bốn kiểm thử tiến trình thật trên Mac, hướng dẫn tại [README riêng](examples/timed-exit/README.md). CI chỉ chạy kiểm thử và build, **không tự deploy cloud hoặc cài lên iPhone**.

Đường check dùng cache có giới hạn, gom request trùng và không ghi thống kê trên từng lượt. Kết quả tải theo đợt trước đây không phải cam kết 2.000 request/giây liên tục hay uptime tuyệt đối; xem [phạm vi xác minh](docs/VALIDATION.md).

## Tài liệu

- [Kiến trúc và dữ liệu](docs/ARCHITECTURE.md)
- [Hợp đồng API](docs/API.md)
- [Triển khai, sao lưu, rollback](docs/DEPLOYMENT.md)
- [Quản lý secret và file không đưa lên Git](SECURITY.md)
- [Kiểm thử và giới hạn](docs/VALIDATION.md)
- [Nguồn mã đã khôi phục và phần còn thiếu](docs/RECOVERY.md)

Push repository này lên GitHub **không cập nhật bản cloud đang chạy**. Triển khai là bước riêng.
