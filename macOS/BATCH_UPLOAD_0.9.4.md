# Verify và upload đủ lô 5 IPA — 0.9.4 (45)

Trước đây ký lô tạo đủ 5 file nhưng chỉ đưa bản cuối vào một IPAReview; nút upload đơn chỉ gửi file đó. Bản này giữ danh sách 5 IPAReview trong cùng game, với receipt, SHA-256 và trạng thái riêng từng Build.

## Cách dùng

1. Chọn ký 5 bản. Sau khi ký thành công, app tự chuẩn bị đủ 5 bản duyệt; không gọi Apple ở bước chuẩn bị.
2. Mở **Kiểm tra IPA → Lô 5 IPA**, hoặc **Duyệt lô 5 IPA** trong history. Với lô ký từ bản cũ, bước này giữ kết quả đã gửi của IPA hiện tại.
3. Bấm **Verify N IPA cần kiểm tra**, xác nhận danh sách. Mac Verify tuần tự các bản chưa gửi/chưa có receipt hiện hành, dừng nếu một Build Verify lỗi. Những bản đã Verify thành công không phải làm lại nếu IPA và kết nối Apple không đổi.
4. Đọc lỗi/cảnh báo từng Build. Khi các bản chưa gửi đã Verify đủ, bấm **Xem và xác nhận gửi N IPA**. Hộp thoại liệt kê Version, Build, Bundle ID, file, SHA-256 và cảnh báo của toàn bộ danh sách.
5. Sau xác nhận riêng và chấp nhận warning, Mac gửi tuần tự theo Build tăng dần. Không cần giữ điện thoại mở trang. Đã gửi hoặc chưa rõ kết quả đều không tự gửi lại.

Ví dụ lô 310–314 mà bản cũ đã gửi 314: giữ receipt 314, không gửi lặp. Các bản thấp hơn có thể bị Apple từ chối nếu 314 đã được tiếp nhận. Kiểm tra App Store Connect; khi cần gửi 5 bản mới, ký lô mới từ 315 (315–319), giữ cùng Game ID/key.

## Trạng thái, lỗi và dữ liệu

- Catalog schema vẫn tương thích dữ liệu cũ bằng các field optional mới. Hàng đợi nằm trong game, không tạo thêm dòng history hoặc key.
- Phiên ký mới không xóa proof upload của lô game khác. Chọn lại Build hoặc mở lại lô giữ review ID/kết quả cũ, không tạo lượt gửi mới để vượt chống gửi trùng.
- Một tác vụ lô giữ quyền xử lý trong cả khoảng giữa các IPA; API/web không nhận lệnh ký, đổi file hoặc gửi lô khác đồng thời.
- Confirm upload gắn với đúng batch ID và toàn bộ manifest còn lại: review ID, verification ID, SHA-256, cùng kết nối Apple hiện hành. Thiếu/sai một mục hoặc chưa chấp nhận warning đều bị chặn.
- Lỗi Upload dừng lô. Sau khi đối chiếu, một xác nhận mới có thể gửi các mục chưa từng được thử; không tự gửi lại mục đã gửi hoặc mục chưa rõ. Tra cứu trạng thái Apple cho Build có delivery ID vẫn là thao tác chỉ đọc.
- Restart không tự Verify/upload tiếp. Build đang gửi chuyển trạng thái cần kiểm tra; các kết quả đã xong được giữ.
- Cleanup giữ các bản đóng băng của lô chưa hoàn tất; sau khi cả lô đã gửi, các bản duyệt cũ có thể được dọn, receipt vẫn giữ. IPA nguồn của lô hiện tại vẫn được bảo vệ theo quy tắc trước.
- Không đổi ngày build/hạn 90 ngày, khóa/mở, Bundle ID theo profile hay quy tắc một game/một key khi Verify/upload.

## Kiểm chứng

Test HTTP dùng IPA iPhoneOS tổng hợp, ký ad-hoc và driver Apple giả lập: lô mới Verify/gửi đủ 5 theo thứ tự; lô đã gửi bản cuối chỉ xử lý 4 bản còn lại; xác nhận thiếu/sai hash/receipt/warning/replay bị chặn; Verify lỗi dừng và chỉ Verify lại phần cần kiểm tra; Upload lỗi không tự retry, xác nhận mới chỉ gửi mục chưa thử; trạng thái qua restart, chọn lại history và cleanup không làm mất proof. UI test kiểm tra bảng 5 Build, hai bước xác nhận, warning đầy đủ, manifest 5/4 mục và layout điện thoại/desktop. Không upload IPA thật để kiểm thử.
