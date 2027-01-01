# Phạm vi mã nguồn đã khôi phục

Backend/admin được sao chép từ source của bản GameAccess đã host, commit nguồn:

```text
02b5c178bc83f7adcceb3695294e022ca5de8a36
```

Chỉ lấy source Worker, assets, migration, script và kiểm thử. Không sao chép lịch sử Git riêng của Sites, live manifest/project identity, secret hoặc database. `api/.openai/hosting.example.json` dùng placeholder.

Điều chỉnh để chạy repo độc lập: thêm npm script `test`/`dev`, bổ sung fixture secret tạo cấu hình còn thiếu trong local preview, thêm template triển khai, tài liệu và CI. Logic cấp quyền của backend khôi phục được giữ nguyên.

Ví dụ timed-exit lấy từ bộ thử đã viết cho IPA được chủ ứng dụng cho phép thử. Repo chỉ chứa code của bộ thử; không có app của khách hàng, IPA, binary ký hoặc dữ liệu thiết bị.

## Phần thiếu trong lần khôi phục ban đầu (lịch sử)

- Source GUI Mac GameAccess Studio, bản `.app` và engine đóng gói của GUI đó.
- Source/runtime `GameAccess.framework` kiểm tra thuê bao trong game.
- Bộ phát tải cloud và các artifact đo tải cũ đã bị mất cùng thư mục trước đó.

Không thể dùng ví dụ timed-exit thay cho runtime cấp quyền: nó chỉ đọc thời hạn local và tự thoát, không gọi API. Muốn phục hồi toàn bộ bộ cài GUI/SDK cũ cần cung cấp lại archive hoặc nguồn gốc tương ứng; tài liệu API trong repo đủ để triển khai client tương thích mới, nhưng repo không giả nhận đó là source cũ đã được khôi phục.

## Source bổ sung hiện tại

Repo hiện đã có GameAccess Studio 0.9.2 tại `macOS/` và runtime iOS mới tại `runtime/`. Mã ký iOS App Signer được giữ theo commit upstream và giấy phép GPL-3.0; adapter, dịch vụ nền/web Tailscale, quản lý game, Telegram và Transporter CLI là các phần bổ sung. Runtime mới không phải binary/runtime cũ đã khôi phục.

Danh sách thiếu ở mục trên mô tả lần khôi phục backend ban đầu, không mô tả nội dung repo hiện tại. Binary, IPA khách hàng, database, Keychain và secret vận hành vẫn không nằm trong Git. Xem [README hiện tại](../README.md).
