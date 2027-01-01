# Xác minh bản Mac 0.1

Đã thực hiện trên Mac Apple Silicon của workspace, macOS 26 / Xcode hiện tại.

- Build Release thành công; đóng gói `GameAccess-Studio-Mac.zip`; `codesign --verify --deep --strict` cho app Mac đạt.
- `MainView.swift`, `ProvisioningProfile.swift`, `NSTask-execute.swift` trùng từng byte với upstream ec11473.
- Backend: 22/22 test đạt, gồm 18 test legacy và 4 test Studio. Kiểm tra key cố định theo game, cập nhật Bundle ID giữ key, từ chối dùng key cho game khác, khóa/mở, xóa history có thu hồi, retry xóa, thay hạn theo build mới và tác vụ hết hạn bản cũ không xóa bản mới.
- Native core: 7 kiểm tra đạt với IPA iPhoneOS tự biên dịch: lưu/đọc catalog giữ Game ID, ZIP traversal, inject trùng, load command thực tế + cấu hình + xuất/đọc lại IPA, resource không ghi đè Info.plist và Bundle ID tự theo profile (cụ thể/wildcard khớp hoặc không khớp), đọc Version/Build đúng app chính kể cả tên chứa dấu ngoặc và framework có metadata riêng.
- Engine upstream chạy thật 6 trường hợp trên IPA mẫu gốc và IPA đã tiêm runtime: giữ nguyên Version/Build, sửa cả hai, chỉ sửa Build, chỉ sửa Version và kiểm tra không lưu nhầm giá trị từ lượt ký trước. Tất cả đều đọc lại đúng Info.plist và qua kiểm tra chữ ký độc lập. Dùng chữ ký ad-hoc thử nghiệm, không dùng chứng chỉ khách hàng và không cài lên iPhone.
- Đã quan sát giao diện native danh sách game, trang ký và chuyển hai chế độ. Kiểm tra khởi động Release nội bộ xác nhận tạo một cửa sổ hiển thị; app không có màn hình đăng nhập.
- Worker artifact build và validate ESM đạt. Chưa deploy cloud/database; không thay secret hoặc dữ liệu vận hành.

Chưa xác minh bằng credential/thiết bị thật: upload/chấp nhận TestFlight, đọc App Store Connect tài khoản chủ app, ký IPA khách hàng bằng profile thật và chạy runtime trên iPhone. Chưa tích hợp adapter cho các tool sửa lỗi bên ngoài vì chưa có bộ tool cụ thể; dylib/framework/resource có thể thêm trực tiếp bằng giao diện.

Xem README.md để cấu hình backend và TestFlight. Bản cloud cũ cần migration/API Studio mới trước khi bật quản lý từ app Mac.
