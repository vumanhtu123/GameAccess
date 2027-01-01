# Đóng gói framework và SwiftSupport — 0.2.4

Apple liệt kê dylib ngoài framework là một nguyên nhân có thể dẫn đến lỗi ITMS-90426, kể cả thông báo nói thiếu SwiftSupport. Xem [Placing content in a bundle](https://developer.apple.com/documentation/bundleresources/placing-content-in-a-bundle) và [TN2435](https://developer.apple.com/library/archive/technotes/tn2435/_index.html).

## Thay đổi chung

- Runtime Objective-C được build từ target framework iPhoneOS bằng Xcode: executable, Info.plist, supported platform, minimum OS, version, identifier và install name framework.
- Bundle đích lấy từ Info.plist của đầu vào; không hardcode Runner, tên game hoặc Bundle ID app. Bundle ID ký vẫn tự lấy theo profile.
- Dylib được chọn để tiêm được bọc vào framework trên bản sao. Install name chuyển sang đường dẫn framework và tham chiếu giữa các thư viện cùng job được cập nhật. Thư viện source không đổi. Tham chiếu system library không bị rewrite.
- MinimumOSVersion của app được nâng khi thư viện được nhúng yêu cầu OS mới hơn; GameAccess hiện yêu cầu iOS 15.
- IPA giữ các thư mục root khi chuẩn bị và ký. xcarchive/.app giữ SwiftSupport tìm thấy ở vị trí chuẩn. Chuẩn hóa thành IPA trước khi gọi engine để không mất support do chỉ truyền một thư mục .app.
- SwiftSupport hiện có được giữ nguyên. Thiếu file: chỉ lấy từ toolchain Xcode được chọn nếu UUID theo kiến trúc khớp bản embedded. Không copy bản khác hoặc tạo folder rỗng. Sai/mất bản phù hợp thì báo lỗi trước khi xuất kết quả.
- Audit trước/sau ký phát hiện loose third-party dylibs, metadata framework thiếu và SwiftSupport thiếu/sai phiên bản/file lạ.
- Tất cả chạy trên bản sao. Không đổi MainView.swift của iOS App Signer, key, Game ID, trạng thái khóa hoặc chính sách 90 ngày.

## Kiểm chứng

- 14 nhóm kiểm tra native core: dữ liệu/key ID, profile, các định dạng đầu vào, Mach-O/config, framework runtime, chuyển dylib và dependency, giữ/khôi phục SwiftSupport có UUID khớp, từ chối support thiếu/sai và loose libraries.
- 18 ca ký ad-hoc qua cùng async entry point của UI ở Release; kiểm tra metadata, chữ ký sâu, framework runtime, các dylib phụ thuộc và giữ nguyên bytes SwiftSupport sau ký. Đây là fixture tự tạo, không phải nộp app thật lên Apple.
- IPA nguồn được dùng trong phiên đã qua preflight và injection framework trên bản sao tạm; không dùng chứng chỉ thật, không đăng ký release, không thay catalog hoặc key.

## Giới hạn

Đây là kiểm tra đóng gói cục bộ, không thay validation của App Store Connect. Không bảo đảm mọi IPA đã chỉnh sửa đều được Apple chấp nhận. Các yêu cầu khác về profile/entitlements, SDK, privacy, extension và bản build vẫn áp dụng. Thư viện có đường dẫn nạp động hardcode hoặc phụ thuộc ngoài danh sách có thể cần source/SDK tương ứng; việc đổi cấu trúc không thể suy ra mọi hành vi runtime.

Injection hiện hỗ trợ binary iPhoneOS arm64 có đủ header padding; không xử lý gói mã hóa, ZIP64, symlink hoặc kiến trúc ngoài phạm vi. Khi không thể chỉnh an toàn, app dừng thay vì xuất kết quả được gắn nhãn hợp lệ.

Để sửa output tạo bằng bản cũ, dùng Update trên đúng game và chọn đầu vào nguồn chưa nhúng. Bản IPA đã bị Apple từ chối không tự được sửa chỉ bằng cập nhật ứng dụng Mac.
