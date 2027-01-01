# Verify bằng altool, upload bằng Transporter CLI — 0.8.2 (33)

## Quy trình hiện tại

Verify chạy `altool --validate-app ./input.ipa` từ Xcode được chọn bằng xcrun; upload vẫn chạy `iTMSTransporter -m upload -assetFile ./input.ipa` từ Transporter chính thức. Cả hai chạy nền. Không dùng gói XML `.itmsp` hoặc chạy upload để giả lập Verify.

Đã xác thực chữ ký Apple của altool/altoolShim và Transporter trước khi thực thi. Password chỉ đi qua biến môi trường, stdin đóng, argv không chứa password. Phiên bản mới không sửa credential đã lưu hoặc tạo lại khóa ký Mac.

Receipt có driver `apple_validate_transporter_v2`, gắn verification ID, credential ID, đường dẫn bản duyệt và SHA-256. Receipt GUI/CLI cũ không cho phép gửi. Upload vẫn yêu cầu xác nhận riêng, chấp nhận cảnh báo, đúng game/build còn hiệu lực và kiểm tra lại hash. Request lặp, timeout, lỗi hoặc restart không tự gửi lại.

Web revision 8 nói rõ Apple altool Verify trước, Transporter CLI upload sau xác nhận. Bộ đọc kết quả hỗ trợ dòng lỗi/cảnh báo kiểu altool mới và thông báo thành công rõ ràng; exit code 0 đơn lẻ không mở upload. Không trả raw log hoặc secret lên web. File riêng dùng liên kết cứng tên cố định, không sao chép thêm IPA nhiều GB.

## Vì sao thay bước Verify

- 0.8.0: Transporter CLI 4.1.0 yêu cầu `-f` ở verify và không nhận IPA qua `-assetFile` như tài liệu web mô tả.
- 0.8.1: thử package `.itmsp` đã qua lỗi tham số, nhưng Apple từ chối với lỗi **4204 — Decommissioned XML usage**. Không coi đó là Verify thành công hoặc chạy upload để đi tiếp.
- 0.8.2: dùng lệnh validate độc lập chính thức của Apple, giữ Transporter CLI cho upload. Người dùng đã yêu cầu tiếp tục xử lý và Verify, chưa cho phép upload.

## Kiểm chứng thực tế

Đã build/cài **0.8.2 (33)** tại `~/Applications/GameAccess Studio.app`, cùng designated requirement và chứng chỉ cố định với bản trước; chữ ký deep/strict hợp lệ. Login item vẫn enabled, chạy nền không có cửa sổ chính. Backend/Telegram/Apple credential được đọc lại từ Keychain. Bản cũ có backup.

Đã chạy Verify từ web HTTPS cho **DE NHAT 1.5.13 (139)**, Bundle ID `rds.ecasper.warranty.dev`, SHA-256 `<SHA256_OF_REVIEWED_IPA>`.

Apple trả lỗi **-19232 / -19241, HTTP 409, ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE**: `The bundle version must be higher than the previously uploaded version: ‘144’`. Không còn lỗi xác thực 1235 hoặc lỗi XML 4204. Cần ký lại qua Update cùng game với Build tối thiểu **145**, sau đó Verify lại; chưa chứng minh các bước kiểm tra tiếp theo đều qua. Không tự sửa Build hoặc ký lại vì đợt này chỉ được yêu cầu Verify.

Web đã hiện lỗi thực tế, không cảnh báo, `verify_failed`, `canDeliver=false`. Không có lệnh Upload hoặc timestamp chuyển giao. Các game, Game ID/key, deadline 90 ngày, metadata/hash của IPA đang duyệt được giữ nguyên. History vẫn 5 game (9 record gồm item ẩn).

22 nhóm tích hợp HTTP/CLI, 7 nhóm loading, kiểm tra cú pháp JS và DOM ID qua. Test bao gồm lệnh validate không chứa upload, output altool mới, lỗi/cảnh báo, chặn receipt cũ/sai hash/đổi kết nối, xác nhận riêng và chống lặp. Test dùng fixture không gửi Apple; lượt Verify thực tế kể trên được người dùng cho phép riêng. Chưa kiểm thử upload thật.

Tài liệu Apple: [Upload builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/).
