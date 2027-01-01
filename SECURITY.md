# Quản lý secret và bản build

## Không đưa lên Git

Mật khẩu admin, `GAC_GAME_CONFIG_KEY`, GameToken, plist cấu hình khách hàng, database/backup, log thiết bị, packet capture, IPA, profile và khóa/chứng chỉ ký nằm ngoài repository. `.gitignore` hỗ trợ loại trừ các định dạng thường gặp; vẫn cần xem staged diff trước khi commit.

Các khóa trong `api/scripts/preview.mjs` và kiểm thử là fixture công khai cho loopback/in-memory database, không phải secret vận hành. `.dev.vars.example` chỉ chứa placeholder. Không dùng chúng làm khóa production.

## Lưu secret

- Đặt secret trong cấu hình hosting; không nhúng khóa admin trong game hoặc JavaScript frontend.
- Khóa admin cấp toàn quyền quản trị ứng dụng. GameToken chỉ dùng gọi check cho cấu hình game.
- Giữ ổn định `GAC_GAME_CONFIG_KEY` qua các lần deploy. Thay nó là một kế hoạch luân chuyển riêng, không phải bước build thông thường.
- Bản backup D1 không bao gồm secret môi trường. Chuẩn bị khôi phục cả cấu hình secret thích hợp bằng kho lưu trữ riêng.
- Khi thao tác CLI, dùng prompt/secret manager thay vì ghi khóa thật vào README, command history, issue hay commit.

## Giới hạn

Client chạy trên thiết bị do người dùng kiểm soát; kiểm tra quyền bằng giao diện không thay thế kiểm soát phía máy chủ game đối với dữ liệu/phiên có giá trị. Ví dụ timed-exit dùng đồng hồ và vùng dữ liệu local, không phải cơ chế cấp quyền chống can thiệp.

Không đưa thông tin truy cập thật vào issue công khai. Nếu một secret bị commit nhầm, cần thu hồi/luân chuyển credential tương ứng; chỉ xóa khỏi file hiện tại không xóa nó khỏi lịch sử Git.

## Dịch vụ Mac và web Tailscale

- Lưu khóa admin/game, kết nối Apple và Telegram trong Keychain; không đặt trong JavaScript hoặc catalog. Database phiên TDLib cũng là dữ liệu riêng tư dù không chứa trong Git.
- Không commit `catalog.json`, `signing-draft.json`, `downloads.json`, `identity.json`, `GameAccess.plist` đã sinh, chứng chỉ ký Mac, app-specific password hoặc file log/trace thật. Các test dùng placeholder/fixture công khai.
- Dùng tailnet tin cậy cho web điều khiển không đăng nhập; không công khai cổng 8793. API quản trị cloud vẫn yêu cầu bearer key và Origin/CSRF cho ghi dữ liệu.
- Giữ nguyên identity Mac khi cập nhật. Không hạ bảo vệ Keychain, tắt Gatekeeper hoặc đổi tin cậy HTTPS để tránh hộp thoại.
- CI/source test không tự upload IPA. Kết quả Verify phải gắn đúng IPA/hash/tài khoản và được xác nhận riêng trước khi gửi Apple.
