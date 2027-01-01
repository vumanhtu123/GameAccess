# Upload có warning — 0.9.3 (44)

Apple CLI có thể ghi cảnh báo `java.lang.IllegalArgumentException: eTags cannot be empty. (-18000)` rồi kết thúc bằng `No errors, 1 warnings, uploading archive at './input.ipa'.` và exit code 0. Dòng cảnh báo riêng không chứng minh thành công hoặc thất bại; cần đọc toàn bộ kết quả cuối.

Bộ đọc trước đây chỉ nhận dạng summary upload không có số warning, khiến summary có warning bị nối vào cảnh báo trước và tạo lỗi do GameAccess: `CLI chưa xác nhận upload hoàn tất (mã thoát 0).` Verify có thể đã passed, còn lượt upload bị hiển thị attention dù CLI có summary không có error.

## Thay đổi

- Nhận dạng summary validation/upload có hoặc không có số warning; không đưa summary thành cảnh báo nối tiếp.
- Giữ warning gốc. Nếu CLI chỉ nêu số lượng mà thiếu nội dung, giữ cảnh báo thiếu chi tiết.
- Vẫn bắt buộc exit 0, output đầy đủ, không timeout và không error thật. Warning đơn lẻ, mã thoát 0 đơn lẻ, progress 100%, chuỗi được trích trong ERROR/WARNING không chứng minh upload hoàn tất.
- Trường hợp eTags được CLI xác nhận kết thúc, web hiển thị warning và yêu cầu kiểm tra đúng Version/Build trên App Store Connect. Không khẳng định Apple đã xử lý xong/TestFlight đã sẵn sàng.
- Sửa lại bản ghi cũ theo phạm vi hẹp: chỉ delivery_attention với đúng lỗi tổng hợp cũ, exit 0, không timeout/incomplete, receipt hợp lệ và khớp hash, có đúng summary upload đã lưu. Chỉ cập nhật receipt hiển thị từ dữ liệu cũ; không chạy CLI, đọc secret hoặc gửi IPA.
- Không thay Game ID/key, ngày build/hạn dùng, luật Verify trước và xác nhận Upload riêng. Không tự retry/upload.

## Kiểm tra

Regression dùng warning eTags và summary thực tế, các biến thể số ít/số nhiều/timestamp, trường hợp thiếu summary, dòng ERROR/WARNING trích dẫn, error thật trước/sau summary, nonzero/timeout/incomplete; kiểm tra sửa bản ghi cũ không đổi metadata/receipt và không áp dụng cho kết quả chưa rõ.

Luồng UI fixture kiểm tra trạng thái warning, chỉ dẫn đối chiếu App Store Connect và không có nút gửi lại cho lượt đã có kết quả. Không upload IPA thật để kiểm thử bản sửa này.
