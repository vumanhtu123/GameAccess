# Cho Upload sau Verify chỉ có warning — 0.8.7 (38)

## Lỗi tái hiện

Lượt JX2 Version 1.1.19, Build 6440, review `<REVIEW_OR_DELIVERY_ID>` nhận warning 90725 về yêu cầu SDK từ tháng 4/2027. Apple kết thúc bằng `No errors, 1 warnings, validating archive at './input.ipa'.`

Bộ đọc cũ nhận warning đúng nhưng không nhận dạng câu kết quả này. Vì giữ trạng thái continuation của WARNING trước đó, nó còn đưa dòng `No errors…` vào danh sách warning. `verified=false` gây lỗi do app tự tạo: `CLI chưa trả về xác nhận Verify thành công rõ ràng. Chưa cho phép upload.` Vì vậy canDeliver=false dù không có Error từ Apple. Đây là lỗi đọc kết quả, không phải checkbox chấp nhận warning hoặc điều kiện warnings.isEmpty trong receipt.

## Sửa

- Nhận diện đúng câu kết thúc `No errors, N warning(s), validating archive…`, cả dạng số ít/số nhiều và tiền tố thời gian chuẩn của altool. Reset trạng thái continuation; dòng tóm tắt không phải một warning riêng.
- Nếu Apple chỉ báo số warning nhưng thiếu chi tiết, giữ một cảnh báo mô tả thiếu thông tin để vẫn yêu cầu người dùng chấp nhận; không lặng lẽ coi đó là không có warning.
- Không suy luận thành công từ riêng exit 0 hoặc chỉ có warning. Vẫn cần xác nhận kết thúc rõ ràng, exit 0, không Error, không timeout và output đầy đủ. Dòng thành công nằm trong ERROR không được nhận; một Error thật trước/sau dòng kết thúc vẫn chặn.
- Dùng chung hàm chuyển kết quả CLI thành receipt thật trong cả Verify và kiểm thử HTTP; receipt tiếp tục gắn SHA-256, đường dẫn file, kết nối Apple và verification ID.
- Web giải thích rõ warning có thể Upload sau khi đọc/chấp nhận trong hộp xác nhận. Không thay điều kiện chấp nhận warning hay xác nhận Upload riêng; không tự gửi.
- Revision web 12 chặn các giao diện cũ gửi lệnh, phiên bản 0.8.7 (38), dùng lại chữ ký Mac cố định.

## Kiểm thử

24 nhóm tích hợp CLI/HTTP qua. Regression dùng đúng dạng output Apple kể trên đi qua parser → receipt → state → HTTP canDeliver=true, có warning, chưa Upload. Thiếu chấp nhận warning, xác nhận riêng, sai hash/receipt/account vẫn bị chặn; lỗi thật/nonzero/timeout không được coi là thành công. Test dùng fixture, không gọi Apple thật. ReviewStatus 4 nhóm và Loading 7 nhóm qua.

Lượt kiểm tra thật chỉ được Verify lại đúng IPA hiện hành để xác nhận bộ đọc mới. Không ký lại, đổi ngày build/hạn, tạo game/key hoặc chạy Upload để kiểm tra chức năng này.

## Kết quả triển khai thật

Đã cài 0.8.7 (38), cùng designated requirement/chứng chỉ ổn định, codesign deep/strict hợp lệ. Lưu backup catalog mới nhất trước cập nhật; giữ đúng 6 game đang hiện trong history, không khôi phục các game đã bị người dùng xóa.

Chạy Verify lại JX2 1.1.19 (6440), com.pico.x.dev, IPA 24,698,213 byte, SHA-256 `<SHA256_OF_REVIEWED_IPA>`. Apple trả cùng warning 90725 (SDK 26.5, yêu cầu SDK 27 từ tháng 4/2027), không Error. Receipt mới `<REVIEW_OR_DELIVERY_ID>` passed, review verified, canDeliver=true. Dòng No errors… không còn bị thêm vào warning hoặc gây lỗi thiếu xác nhận.

Đã thử trên Chrome/web Tailscale thật: banner Verify thành công · Có cảnh báo; nút Xem và xác nhận gửi IPA mở đúng JX2/Build 6440/hash. Khi checkbox chấp nhận warning chưa chọn, nút Xác nhận upload disabled; chọn checkbox thì nút enabled; bỏ chọn thì disabled trở lại. Đã bấm Hủy, không bấm Upload. handedOffAt/deliveryReport vẫn nil, review vẫn verified. Chữ ký/hash IPA và mọi game/settings giống backup trước cập nhật; Keychain, backend, Telegram và kết nối Apple đọc lại được.
