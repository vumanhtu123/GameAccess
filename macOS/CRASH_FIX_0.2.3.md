# Crash khi bắt đầu ký — 0.2.3

Báo cáo `GameAccess Studio-2026-12-30-121802.ips` ghi `EXC_BREAKPOINT/SIGTRAP`, với chẩn đoán libdispatch: `dispatch_sync called on queue already owned by current thread`. Stack đi từ `StudioState.runJob` qua `SignerBridge.runOriginal` vào `MainView.signingThread`, dòng đọc outlet bằng `DispatchQueue.main.sync`.

Nguyên nhân: adapter gọi engine đồng bộ qua một Swift task nhưng engine thực tế vào trên main thread. Engine upstream đòi hỏi luồng nền vì đồng bộ với main queue để đọc AppKit. Các smoke test trước gọi trực tiếp từ GCD global queue nên không kiểm tra đường gọi của giao diện.

Sửa trong adapter, giữ nguyên source ký upstream:

- `runOriginalInBackground()` dùng serial DispatchQueue và checked continuation để đảm bảo engine chạy nền, trong khi UI có thể phục vụ main.sync của upstream.
- `runOriginal()` từ chối main-thread entry bằng lỗi trước khi gọi upstream, thay vì để libdispatch trap.
- Giao diện và smoke test dùng cùng async entry point, bắt đầu từ MainActor.
- Hiển thị mọi bản nháp, mới nhất trước, để có thể tiếp tục game bị gián đoạn bằng Game ID/key gốc. Lưu preset ngay lúc tạo bản nháp mới.

Không thay key, schema backend, quy tắc 90 ngày hoặc thuật toán ký. Lần ký crash trước khi có output hợp lệ không xác nhận build và không bắt đầu/gia hạn thời hạn.

Kiểm chứng: 14 ca ký thật bằng identity ad-hoc trên fixture tự tạo qua async entry point, xác minh metadata/chữ ký, cùng hồi quy từ chối gọi sync trên main thread. Chạy ở Debug và Release. Không dùng chứng chỉ/IPA khách hàng để kiểm thử.
