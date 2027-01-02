# GameAccess

GameAccess Studio **0.9.7 (48)** là dịch vụ nền trên Mac, điều khiển bằng web qua Tailscale để tải, tiêm file, ký IPA và quản lý quyền sử dụng game. Mọi file được xử lý trực tiếp trên Mac; điện thoại chỉ gửi lệnh. Không cần tài khoản đăng nhập GameAccess.

Phần ký dùng mã gốc [iOS App Signer](https://github.com/DanTheMan827/ios-app-signer), được cố định tại commit `ec11473fba2a693d2638d6225fba1873a961cdbb`. Xem [nguồn gốc và giấy phép](macOS/UPSTREAM.md).

## Chức năng hiện tại

- **Chỉ ký IPA** hoặc **tiêm dylib/framework/resource rồi ký**; có thể tự nhúng `GameAccess.framework` để quản lý game. Bundle ID tự lấy theo provisioning profile; có Version, Build, App Display Name, entitlements, Ignore PlugIns và tùy chọn get-task-allow.
- **Ký 1 bản hoặc 5 bản liên tiếp**: giữ Version, tăng Build +1, lưu từng IPA riêng; tự chuẩn bị lô đủ 5 IPA. Verify 1 IPA đại diện sau khi đối chiếu 5 bản chỉ khác Build và chữ ký, đọc lỗi/cảnh báo rồi xác nhận một lần để gửi tuần tự toàn bộ bản còn lại. Giữ kết quả riêng, bỏ qua bản đã gửi và không tự gửi lại kết quả chưa rõ.
- **Gửi 1 IPA qua Telegram**: chọn file có sẵn trên Mac, kiểm tra `@username` và tên người nhận, xác nhận riêng rồi theo dõi tiến độ gửi trực tiếp từ Mac. Xem [hướng dẫn](macOS/TELEGRAM_SEND_0.9.6.md).
- **Một game — một Game ID — một key**: Update giữ key gốc và một dòng history. Đổi tên history, khóa/mở và xóa game từ web; xóa history đồng thời thu hồi quyền game.
- **Hạn 90 ngày từ lúc build/ký thành công**: bản cập nhật thay ngày bắt đầu và hạn của game, không tạo game/key mới. Đây là hạn quản lý GameAccess, không đọc hoặc thay đổi hạn TestFlight do Apple quản lý.
- **Duyệt IPA → Verify → xem lỗi/cảnh báo → xác nhận Upload**. Verify dùng Apple altool; sau xác nhận riêng, upload dùng công cụ Transporter/Aspera chính thức ở nền. Warning không chặn upload sau khi được chấp nhận; error vẫn chặn. Đối chiếu Version, Build, Bundle ID và SHA-256 trước khi gửi; không tự upload hoặc gửi lại khi kết quả chưa rõ.
- **Telegram tải trực tiếp về Mac**: chọn IPA từ tin nhắn đã lưu hoặc liên kết nhóm/kênh tài khoản có quyền truy cập; có tiến độ, tạm dừng và tiếp tục. Không tải qua điện thoại.
- **Dọn IPA và tiến độ bằng một nút**: chuyển mọi IPA trong `Downloads/GameAccess` và thư mục con vào Thùng rác, kể cả đầu ra mới nhất và đầu vào đang được chọn khi không có tác vụ chạy. Giữ history/key và bản IPA riêng để Verify/Upload. Ngoài thư mục này vẫn bảo vệ IPA mới nhất/đầu vào; không quét tràn Downloads/Desktop/Documents. Xem [quy tắc dọn 0.9.7](macOS/CLEANUP_0.9.7.md).
- **Dịch vụ nền tự chạy khi đăng nhập Mac**, dùng chữ ký Mac cố định để giữ danh tính qua cập nhật. Không cần cửa sổ app hoặc quyền điều khiển GUI Transporter trong luồng CLI hiện tại.

## Mã nguồn trong repo

| Thư mục | Nội dung |
| --- | --- |
| [`macOS/`](macOS/README.md) | Dịch vụ Mac, web Tailscale, adapter iOS App Signer, Telegram, Transporter CLI, script build và kiểm thử. |
| [`runtime/`](runtime/) | Source runtime iOS `GameAccess.framework`, chính sách kiểm tra khi khởi chạy và retry. |
| [`api/`](api/README.md) | Cloudflare Worker, D1 migrations, API Studio, admin legacy và kiểm thử. |
| [`examples/timed-exit/`](examples/timed-exit/README.md) | Ví dụ thử nghiệm độc lập; không thay thế runtime cấp quyền GameAccess. |
| [`docs/`](docs/) | Hợp đồng API, triển khai, nguồn gốc và giới hạn kiểm chứng. |

Repo không chứa IPA khách hàng, binary `.app`/framework/dylib, chứng chỉ/profile, mật khẩu, key thật, database, log hoặc dữ liệu Keychain.

## Dùng trên Mac và điện thoại

1. Build/cài dịch vụ theo [hướng dẫn macOS](macOS/README.md). Cấu hình chữ ký Mac cố định một lần, dùng lại khi cập nhật.
2. Mở web local tại **http://127.0.0.1:8793**. Kết nối Mac và điện thoại vào cùng tailnet; dùng URL HTTPS Tailscale cổng **8443** hiển thị trong Cài đặt.
3. Chọn IPA trên Mac hoặc tải trực tiếp từ Telegram. Chọn profile, chứng chỉ, chế độ ký và số bản; bấm bắt đầu ký.
4. Chọn Build cần duyệt từ history, kiểm tra metadata, chạy Verify và đọc kết quả. Chỉ upload sau khi xác nhận riêng trên web.

Không cần đăng nhập GameAccess; Telegram và Apple có bước kết nối riêng nếu dùng các chức năng đó. Secret được giữ trong Keychain, không đưa lên web dưới dạng giá trị có thể đọc lại. macOS vẫn có thể yêu cầu mở khóa/cho phép truy cập Keychain hoặc thư mục. Dịch vụ chạy sau khi người dùng đăng nhập Mac, không phải daemon chạy trước đăng nhập.

## Build và kiểm thử Mac

Yêu cầu: macOS 13+, Xcode có SDK macOS/iPhoneOS, Python 3, Homebrew và các thư viện TDLib/OpenSSL mà [script đóng gói](macOS/Scripts/bundle-telegram.sh) sử dụng. Runtime nhúng yêu cầu iOS 15+. Chứng chỉ/profile iOS và điều kiện phân phối TestFlight do chủ ứng dụng cung cấp.

```bash
git clone https://github.com/vumanhtu123/GameAccess.git
cd GameAccess
bash macOS/Scripts/build.sh
```

Kết quả ở `macOS/Artifacts/GameAccess Studio.app` và `macOS/Artifacts/GameAccess-Studio-Mac.zip`, đều bị loại khỏi Git. Build production yêu cầu identity Mac đã cấu hình; không tự tạo lại chứng chỉ hoặc chuyển sang ad-hoc khi thiếu cấu hình. Xem [hướng dẫn chữ ký cố định và build](macOS/README.md#build-và-kiểm-thử).

Các kiểm tra chính:

```bash
npm --prefix api test
bash macOS/Scripts/test-check-policy.sh
bash macOS/Scripts/test-cleanup.sh
bash macOS/Scripts/test-telegram.sh
bash macOS/Scripts/test-remote.sh
bash macOS/Scripts/test-signing.sh
```

Các test dùng fixture và chữ ký ad-hoc thử nghiệm khi cần; không tự gửi IPA thật lên Apple. Bộ kiểm tra UI tùy chọn dùng Playwright và Chrome riêng, không dùng profile trình duyệt cá nhân; xem [hướng dẫn macOS](macOS/README.md#build-và-kiểm-thử).

## Chạy backend local

Yêu cầu Node.js 22.5+ có `node:sqlite`, Python 3.9+ và Bash. API test/preview không cần npm dependencies.

```bash
cd api
npm test
npm run dev
```

Mở **http://127.0.0.1:8792**. Khóa fixture chỉ dùng cho preview local: `local-preview-admin-key-test-only`. Preview lắng nghe loopback và lưu SQLite tại `api/.local/`; không dùng fixture làm secret production.

Build artifact Worker:

```bash
cp .openai/hosting.example.json .openai/hosting.json
npm run build
npm run validate
```

Điền project/database của bạn, áp dụng D1 migrations theo thứ tự và cấu hình secret riêng trước khi deploy. Xem [triển khai backend](docs/DEPLOYMENT.md) và [hợp đồng API](docs/API.md).

| Cấu hình | Ý nghĩa |
| --- | --- |
| `DB` | D1 binding lưu khách hàng, game, release và audit. |
| `GAC_ADMIN_KEY` | Secret quản trị, tối thiểu 24 ký tự. |
| `GAC_GAME_CONFIG_KEY` | Secret ổn định để cấp cấu hình legacy, tối thiểu 32 ký tự; giữ nguyên qua deploy. |
| `GAC_PUBLIC_ORIGIN` | HTTPS origin của API, không kèm `/api`; local được dùng `http://127.0.0.1:8792`. |
| `GAC_CHECK_CACHE_SECONDS` | Cache check 0–30 giây, mặc định 10; `0` tắt cache. |
| `GAC_CHECK_RATE_LIMIT` | Source v5: số lần check/phút theo IP + Game ID, mặc định 60; `0` tắt giới hạn. |
| `GAC_DEMO_MODE` | `1` chỉ dùng thử, `0` cho vận hành thông thường. |

API quản trị yêu cầu bearer key; thao tác ghi kiểm tra Origin/CSRF. Web Mac không có màn hình đăng nhập nhưng chỉ nên truy cập qua tailnet tin cậy; không mở cổng điều khiển ra Internet công khai.

## Kiểm tra quyền và tính sẵn sàng

Runtime hiện tại chỉ gọi API khi **khởi chạy tiến trình game**. Sau khi được cho phép, về nền/quay lại hoặc mở thông báo không gọi lại và không phủ màn hình kiểm tra. Hết hạn được theo dõi cục bộ; khóa từ xa áp dụng ở lần khởi chạy tiếp theo. Lỗi kết nối lúc khởi chạy có retry **15 → 30 → tối đa 60 giây**, không có quyền offline qua lần khởi chạy mới.

Backend cloud hoạt động độc lập với Mac/Tailscale/Keychain; Mac cần hoạt động để ký, tải và quản trị từ web. Kiến trúc này không phải cam kết uptime tuyệt đối hoặc bảo đảm mọi mạng người dùng luôn kết nối được.

**Trạng thái đã kiểm chứng:** source repo có backend `studio-v5`, gồm migration `0008_check_rate_limits.sql` và giới hạn IP + Game ID. Trong lượt kiểm tra vận hành gần nhất, endpoint cloud còn trả `studio-v4`; bản v5 chưa được xác nhận triển khai production. Kiểm tra health ngắn hạn và unit test không thay thế log uptime/giám sát 24 giờ. Xem [báo cáo kiểm tra](macOS/ACCESS_AVAILABILITY_AUDIT.md).

**Commit/push GitHub không deploy backend, cập nhật database hoặc cài app Mac.** Không tự động upload IPA/TestFlight từ CI.

## Tài liệu và giấy phép

- [Hướng dẫn GameAccess Studio](macOS/README.md)
- [Mã ký upstream và giấy phép GPL-3.0](macOS/UPSTREAM.md)
- [Backend API](docs/API.md)
- [Triển khai, sao lưu và rollback](docs/DEPLOYMENT.md)
- [Quản lý secret](SECURITY.md)
- [Nguồn mã khôi phục và phần bổ sung](docs/RECOVERY.md)

Đánh giá quy mô: [5.000–10.000 người dùng](docs/CAPACITY_5000_10000.md), phân biệt lưu lượng trung bình, đợt mở game đồng thời và giới hạn hosting chưa được xác minh.
