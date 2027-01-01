# Upload nền — 0.8.5 (36)

Người dùng đã cho phép gửi IPA thật để trace lỗi. Phạm vi lượt kiểm chứng: eCasper Sale Dev, Version 1.0.4, Build 2, Bundle ID `com.dev03.nk`, SHA-256 `<SHA256_OF_REVIEWED_IPA>`, 18,346,822 byte. Không ký lại, không đổi build và không tạo game/key mới.

## Nguyên nhân và sửa chữa

Transporter CLI trực tiếp trả `Client configuration failed`, exit 1. Chẩn đoán riêng cho thấy kết nối transport hoạt động nhưng khởi tạo legacy service không có phản hồi hữu ích; chưa đủ bằng chứng khẳng định nguyên nhân phía Apple hay mạng.

0.8.4 chuyển sang lệnh chính thức của Xcode: `altool --upload-package ./input.ipa --transport Aspera --throttle 100000`. altool chuẩn bị phiên gửi hiện hành, rồi dùng Transporter/Aspera để chuyển IPA. Verify vẫn dùng `altool --validate-app`; không có upload ẩn trong Verify. Chỉ dùng tài khoản đã lưu trong Keychain, mật khẩu qua biến môi trường của tiến trình con, không qua argv. Kiểm tra chữ ký Apple của cả hai công cụ trước khi chạy.

Lượt gửi với đường mới đã chuyển đủ 18,346,822 byte. Log altool khớp thư mục review `<REVIEW_OR_DELIVERY_ID>`, ghi lúc 17:36:17 ngày 31/12/2026:

```
1 package was uploaded successfully:
No errors uploading archive at './input.ipa'.
```

Tiến trình kết thúc mã 0. Bộ đọc cũ bỏ dòng tóm tắt bọc DEBUG và thiếu mẫu `No errors uploading archive`, gây lỗi giả “CLI chưa xác nhận upload hoàn tất”. 0.8.5 nhận diện đúng hai dạng kết quả cuối này; chỉ đọc mẫu tóm tắt cụ thể, không đưa debug log/auth session lên web. Vẫn yêu cầu exit 0, không timeout, không output bị cắt và không lỗi. “Finished part”, “Finished upload” hoặc 100% riêng lẻ không đủ để báo hoàn tất.

Không gửi lại IPA sau khi có dấu hiệu đã chuyển xong. Kết quả upload không đồng nghĩa build đã sẵn sàng trên TestFlight; Apple còn có bước xử lý riêng. UUID reservation của transport không được coi là Delivery ID đã xác thực của App Store Connect.

## Hiển thị và dữ liệu

Report Verify và Upload tách riêng. Banner và khung kết quả dùng trạng thái cuối của Upload, không bị Verify đã qua che khuất. Chi tiết gồm các lỗi/cảnh báo đã lọc, exit code, timeout và dấu hiệu thiếu output; lưu qua restart. Không có đăng nhập GameAccess.

Thêm truy vấn `altool --build-status --delivery-id ... --output-format json` chỉ đọc khi biết Delivery ID. Truy vấn này không gọi Verify/Upload và không mở lại quyền gửi lặp. Không coi status chưa xác định là thành công.

Lượt gửi trên được sửa lại trạng thái từ lỗi đọc kết quả sang `delivery_requested` bằng bằng chứng log hiện có, sau khi kiểm tra hash IPA, review ID, khoảng thời gian và exit code. Bản catalog trước sửa được sao lưu. Không thay các game, key, settings, ngày build hoặc hạn 90 ngày.

## Kiểm chứng

24 nhóm tích hợp HTTP/CLI qua, gồm mẫu thành công UDP thực tế, lỗi sau dòng thành công vẫn chặn, không nhận câu thành công nằm trong ERROR, tra cứu Apple chỉ đọc và không retry. 4 nhóm ReviewStatus và 7 nhóm loading qua. Các bài thử dùng fixture, không gửi IPA hoặc đọc Keychain thật.

Build Release, kiểm tra codesign deep/strict và designated requirement trùng chữ ký cố định trước khi cập nhật. Dịch vụ tiếp tục chạy nền qua web Tailscale. Không có lần upload bổ sung trong 0.8.5.

Sau cài đặt, HTTP thật và HTTPS Tailscale đều phục vụ 0.8.5/revision 11. Kết quả UI từ dữ liệu thật là `Upload hoàn tất theo kết quả CLI`, không lỗi/cảnh báo, canDeliver/canVerify đều false; đủ 6 dòng history, dữ liệu game/settings giống bản sao trước sửa. Login item enabled, không có cửa sổ chính, chữ ký cố định hợp lệ. Không kiểm tra trực quan bằng trình duyệt ở lượt cuối vì công cụ CUA không truy cập được cửa sổ Mac.

Mac đang khóa màn hình (`CGSSessionScreenIsLocked=true`) ở lần khởi động cuối; dịch vụ web hoạt động nhưng đọc Keychain đang chờ. Chưa xác nhận backend/Telegram/Apple kết nối lại sau lần khởi động này. Đã yêu cầu người dùng mở khóa Mac; không sửa quyền hoặc trích xuất mật khẩu để vượt qua bước này. Không thực hiện truy vấn Apple bằng UUID reservation và không khẳng định trạng thái xử lý App Store Connect/TestFlight.
