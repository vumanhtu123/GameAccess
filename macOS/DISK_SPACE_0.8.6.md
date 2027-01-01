# Thiếu dung lượng khi kiểm tra IPA — 0.8.6 (37)

## Lỗi thực tế

Game Chiến Dịch Cầu Nguyệt Test đã ký và lưu thành công Version 1.0.0, Build 200, Bundle ID `com.dev3.og`. Bước tạo review sau đó gặp `No space left on device` khi ditto giải nén `WeFire.app/Data/sharedassets111.assets`; thông báo `Couldn't read pkzip signature` đi kèm là lỗi của lần giải nén này, chưa phải bằng chứng IPA bị hỏng.

IPA đầu ra tồn tại, 845,308,519 byte; thư mục ZIP có 1,280 mục, tổng giải nén 2,393,334,503 byte. Không ký lại, Verify hoặc Upload. Sau khi thư mục tạm của lượt ký đã được defer dọn, gọi lại **Kiểm tra IPA** thành công bằng chính đầu ra đó: review `<REVIEW_OR_DELIVERY_ID>`, state `ready`. Game ID, key, builtAt/hạn và mọi game/settings trong catalog giữ nguyên. Không dùng backup 6 game từ trước vì history hiện có 7 dòng.

## Sửa chữa

- Trước đây Work chỉ được dọn khi toàn bộ tác vụ kết thúc; vì vậy Input/Verified, prepared.ipa và signed.ipa còn chiếm dung lượng khi tạo bản sao/giải nén review. Nay Work của đúng UUID lượt ký được dọn sau khi đầu ra đã kiểm tra, lưu và persist, trước sync/review. Nguồn, IPA đầu ra, review và history được giữ. Defer vẫn dọn lại nếu lần dọn sớm thất bại.
- ZIPGuard trả thêm tổng kích thước giải nén từ các central-directory entry đã được kiểm tra. Giữ nguyên chặn ZIP64, symlink, đường dẫn nguy hiểm và giới hạn 20 GiB.
- Kiểm tra dung lượng ổ đích trước giải nén; riêng tạo review dự tính cả bản IPA đóng băng và cây giải nén. Chừa 512 MiB dự phòng. Dự tính bảo thủ theo dung lượng vật lý, không dựa vào khả năng clone/compression hoặc purgeable storage.
- Thông báo rõ dung lượng cần/còn trống và cách thử lại Kiểm tra IPA nếu đầu ra đã lưu. Nếu dung lượng bị tiến trình khác dùng hết sau preflight, lỗi ditto ENOSPC được giải thích rõ; các bước kiểm tra chữ ký/metadata vẫn được giữ.

Không tự xóa file người dùng hoặc các IPA cũ để tạo chỗ trống. Không sửa mã ký upstream iOS App Signer. Không thay thông tin hay thời hạn game khi chỉ khôi phục review.

## Kiểm chứng

Core fixture kiểm tra tổng giải nén, mức dung lượng sát ngưỡng, vùng dự phòng và overflow; kiểm tra IPA review 5 nhóm và HTTP/CLI 24 nhóm qua. Không lấp đầy ổ đĩa thật để thử. Lần khôi phục review thật dùng file đã ký có sẵn, không gọi Apple.

Đã build/cài 0.8.6 (37), codesign deep/strict hợp lệ, designated requirement trùng bản đang dùng. Sao lưu catalog mới nhất trước cập nhật, giữ nguyên toàn bộ 7 game và review đã khôi phục. Trên Chrome/Tailscale thật đã mở tab Kiểm tra IPA: không còn banner lỗi dung lượng, hiện đúng 1.0.0 (200), com.dev3.og, file 806.1 MiB, nút Xác minh bằng CLI và trạng thái Chưa gửi IPA; không có nút upload trước Verify. Chỉ xem màn hình này, không bấm Verify/Upload.
