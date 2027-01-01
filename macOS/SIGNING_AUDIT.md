> Bản 0.2.4 bổ sung kiểm tra đóng gói, GameAccess.framework và giữ/khôi phục SwiftSupport; 18 ca ký Release và 14 nhóm core đạt. Xem `DISTRIBUTION_PACKAGING.md`. Source ký upstream vẫn nguyên byte.

> Bản 0.2.2 giữ nguyên các tùy chọn ký dưới đây, đồng thời đã kết nối backend và đổi thời hạn sang 90 ngày từ build local thành công theo yêu cầu mới. Không cần kết nối App Store Connect.

# Đối chiếu phần ký — GameAccess Studio 0.2.0

Chuẩn đối chiếu: [iOS App Signer, commit ec11473](https://github.com/DanTheMan827/ios-app-signer/tree/ec11473fba2a693d2638d6225fba1873a961cdbb). Bản 0.2.0 bổ sung các lựa chọn thiếu trong lượt rà soát trước.

| Tùy chọn/khả năng gốc | Bản triển khai |
| --- | --- |
| Signing Certificate | Danh sách chứng chỉ ký từ Keychain, tải lại, dùng fingerprint; kiểm tra chứng chỉ thuộc profile |
| Provisioning Profile | Profile đã cài ở cả hai thư mục Xcode/macOS, hiển thị tên/ID/hạn, tooltip team; chọn/kéo file riêng |
| Re-Sign Only | Có lựa chọn reset về profile nhúng; Update phục hồi cả preset profile rỗng |
| New Application ID | Theo yêu cầu: tự lấy Bundle ID từ profile, không nhập tay; wildcard giữ ID nguồn khớp mẫu |
| App Display Name | Field riêng, độc lập tên history; trống giữ gốc |
| App Short Version | Version → CFBundleShortVersionString; trống giữ gốc |
| App Version | Build → CFBundleVersion; trống giữ gốc |
| Entitlements Path | Chọn/nhập/xóa file riêng; file riêng được ưu tiên như upstream |
| No get-task-allow | Checkbox mặc định bật như XIB gốc; tác động entitlements tạo từ profile, không sửa file riêng |
| Ignore PlugIns folder | Checkbox mặc định tắt; adapter lọc thực sự traversal PlugIns |
| Định dạng đầu vào | IPA, app, appex, xcarchive, deb; bản sao riêng trước khi xử lý, appex xuất bản sao |
| URL | HTTP(S) IPA/deb, kéo URL hoặc nhập; kiểm tra HTTP status, đọc metadata trước khi ký |
| Tên/vị trí output | Field tên file, save panel, chọn thư mục, xác nhận thay file; chỉ thay sau kiểm tra thành công |
| Application Log | Mở/xuất log gốc đầy đủ qua menu, Cài đặt và thanh trạng thái |
| Update Apple WWDR Certificate | Menu và Cài đặt gọi công cụ upstream; không tự chạy trong kiểm thử |
| GitHub/About/menu văn bản | Có credit, link nguồn và các thao tác sửa văn bản |
| Check for Updates | Mở trang phát hành upstream; không chạy updater sản phẩm upstream trên GameAccess |

## Lỗi đã sửa trong adapter

- Tách kết quả kiểm tra chứng chỉ khỏi lỗi ký payload. Test chứng chỉ thất bại rồi retry thành công không còn giữ cờ lỗi cũ. Lỗi codesign payload thật vẫn khiến job thất bại.
- Chặn duyệt PlugIns ngay trong override recursiveDirectorySearch. Source upstream chỉ dùng cờ ở một phần nhánh đổi ID; thêm checkbox đơn thuần không đủ.
- Reset mọi field khi cấu hình job mới: display name, version/build, entitlements và checkbox không bị giữ từ job cũ.
- Update khôi phục profile rỗng đúng preset và xóa URL nguồn của job trước; không vô tình tải/ký lại URL cũ.
- Đọc deb bằng libarchive có sẵn của macOS; không phụ thuộc biến thể ar trên Darwin khi đọc thành viên SysV. Chỉ lấy data.tar đã kiểm tra, không chạy script trong deb.

## Giữ nguyên mã ký và dữ liệu

Các file MainView.swift, ProvisioningProfile.swift, NSTask-execute.swift, StringByAppendingPathComponent.swift, Log.swift, Classes/iASShared.swift, Resources/fix-wwdr.sh được đối chiếu byte với upstream đã ghim. Nối giao diện và hai sửa lỗi nằm ở Studio/SignerBridge.swift; AppDelegate là bootstrap/giao diện riêng.

Không có màn hình đăng nhập. Bundle ID tiếp tục do profile quyết định. Không thay schema/key service, không tạo lại key khi Update: editingID giữ nguyên, key đọc với create:false và API từ chối Game ID/key khác. Tùy chọn mới dùng field optional để catalog cũ đọc được. Game bị khóa vẫn giữ khóa khi có release mới.

## Bằng chứng kiểm thử

- Native core: 9 nhóm kiểm tra, gồm các định dạng đầu vào, injection Mach-O/config, metadata, Bundle ID theo profile, preset/catalog cũ và giữ Game ID.
- Adapter audit: 4 kiểm tra mặc định XIB, nối outlet, lọc PlugIns, preflight retry. Không sửa chứng chỉ.
- Signing smoke: 14 ca ký ad-hoc trên fixture iPhoneOS tự tạo, xác minh chữ ký và metadata; kiểm tra riêng ưu tiên custom entitlements, reset field, hai trạng thái PlugIns và chữ ký plugin được giữ nguyên khi bỏ qua. Thêm hồi quy lỗi codesign payload thật.
- URL: tải IPA/deb từ loopback, kiểm metadata, từ chối 404 và URL ngoài HTTP(S).
- Backend: 22 test, gồm 4 test Studio về key cố định, chống dùng chung key, Update giữ một dòng/deadline mới và thu hồi khi xóa.

## Phạm vi chưa xác minh

Backend production đã triển khai và kiểm thử, xem `../docs/BACKEND_STUDIO_DEPLOYMENT.md`. Chưa chạy bằng chứng chỉ/profile thật của chủ app hoặc runtime trên iPhone; bản 0.2.2 không đọc App Store Connect. Công cụ sửa WWDR vẫn dùng upstream và chỉ chạy khi người dùng gọi/chấp nhận nhánh sửa của upstream; không dùng nó để kiểm thử tự động.

Lựa chọn ký đã được bổ sung theo upstream, với ngoại lệ Bundle ID và updater nêu rõ phía trên. Không tuyên bố hỗ trợ mọi archive tùy ý: preflight từ chối ZIP64, symlink và đường dẫn nguy hiểm; deb/xcarchive cần đúng một app chính. Giới hạn Mach-O arm64/header padding áp dụng cho tiêm file, không phải thuật toán ký gốc.
