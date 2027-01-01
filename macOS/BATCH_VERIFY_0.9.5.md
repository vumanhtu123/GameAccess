# Verify đại diện cho lô 5 IPA — 0.9.5 (46)

Trong **Kiểm tra IPA → Lô 5 IPA**, chọn **Verify 1 IPA đại diện**. Mac kiểm tra chữ ký, Version, Bundle ID và SHA-256 của cả 5 file đã đóng băng, giải nén lần lượt để đối chiếu nội dung. Chỉ `CFBundleVersion` của app chính và dữ liệu chữ ký được phép khác; code, resource, profile, entitlements và danh tính người ký phải giống nhau. Việc chuẩn hóa chữ ký chỉ diễn ra trên bản giải nén tạm, không sửa IPA đầu ra.

Sau khi đối chiếu đạt, chỉ một IPA được gửi tới Apple altool để Verify: ưu tiên bản lỗi cần xử lý, nếu không thì Build cao nhất chưa gửi. Nếu đã có kết quả Verify đạt với cùng kết nối Apple trong lô, Mac dùng lại kết quả đó sau khi đối chiếu, không gọi Apple lần nữa. Các kết quả Verify riêng đã lưu từ bản cũ vẫn có hiệu lực như trước.

Web phân biệt **Đã Verify** (Apple kiểm tra chính IPA đó) và **Đối chiếu bản đại diện** (nội dung được kiểm tra trên Mac). Không tạo kết quả Apple giả cho các bản còn lại. Bằng chứng dùng chung gắn với ID lô, đủ 5 ID/hash, kết quả đại diện và kết nối Apple; đổi file, tài khoản hoặc kết quả Verify làm mất hiệu lực. Lỗi Apple đã biết không được bỏ qua bằng kết quả của một Build khác.

Đọc lỗi/cảnh báo, bấm **Xem và xác nhận gửi 5 IPA**, kiểm tra danh sách và chấp nhận cảnh báo nếu có. Mac chỉ upload sau xác nhận riêng, lần lượt theo Build tăng dần; mỗi file được đối chiếu hash trước khi gửi. Apple vẫn kiểm tra từng Build khi upload và có thể báo lỗi riêng của Build đó.

Build đã gửi hoặc có kết quả upload chưa rõ không được tự gửi lại. Gặp lỗi dừng lô, hiện lỗi trên web; cần một xác nhận mới để gửi những bản chưa từng gửi. Restart không tự tiếp tục. Giữ một dòng history, Game ID và key cho cả lô.

Kiểm thử dùng IPA tổng hợp và driver Apple giả lập; không Verify hoặc upload IPA thật khi phát triển bản cập nhật này.

Kiểm thử: 31 nhóm luồng HTTP/native; 24 lượt giao diện trên nhiều kích thước cùng hộp xác nhận Verify một bản/Upload năm bản; 16 kiểm tra lõi, 19 ca ký thực bằng chữ ký ad-hoc và lô ký 5 bản; 5 nhóm kiểm tra IPA. Kiểm tra cục bộ lô IPA hiện có cũng xác nhận nội dung nhân bản khớp, không ghi catalog hoặc gọi Apple.
