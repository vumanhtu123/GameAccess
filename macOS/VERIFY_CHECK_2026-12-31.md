# Kiểm tra luồng Verify trên bản 0.6.2

Kiểm tra trên web HTTPS Tailscale đang kết nối app Mac, không gửi IPA thật lên Apple.

- Tab Chrome đang giữ JavaScript/giao diện chuyển IPA cũ từ trước cập nhật. Đã tải lại trang; giao diện hiện đúng “Kiểm tra IPA · Verify · Xác nhận gửi” và “Xác minh trong Transporter…”.
- Trong lúc kiểm tra, người dùng ký mục **Test** đến Version **1.0.0**, Build **200**, Bundle ID **com.dev3.og**; Game ID vẫn là `<GAME_ID>`. Không ngắt tác vụ ký.
- Đã đọc độc lập Info.plist trong IPA được đóng băng và đối chiếu Version/Build/Bundle ID với bản duyệt và giao diện.
- SHA-256 của IPA nguồn và bản duyệt riêng cùng khớp catalog: `<SHA256_OF_REVIEWED_IPA>`. Bản duyệt 384946982 byte, quyền file 0400.
- Đã mở hộp xác nhận Verify trên web, kiểm tra đủ tên file/Version/Build/Bundle ID/dung lượng/SHA-256, rồi **Hủy**. Không bấm “Bắt đầu Verify” cho IPA thật.
- API vẫn ở `ready`, không có kết quả verification và `canDeliver=false`. Không bấm Chuyển giao/Deliver.

## Bước còn chặn

Cài đặt hệ thống hiển thị công tắc Trợ năng GameAccess Studio bật nhưng API của tiến trình app vẫn báo `accessibility=false`. Đã thử làm mới công tắc và mở lại cùng bản app qua Finder; chưa khắc phục. Thao tác bỏ mục quyền cũ để thêm lại đúng app đang chờ xác thực trong ứng dụng Cài đặt hệ thống. Công cụ vẫn thấy hộp yêu cầu mật khẩu Mac sau khi người dùng báo đã xác nhận. Không nhập hay đoán mật khẩu. Đã đưa hộp thoại này ra trước để người dùng hoàn tất.

Chưa có phiên chia sẻ Transporter trong tiến trình hiện tại (`captureScope=none`). Chưa chạy trọn Verify GUI bằng IPA thử nghiệm, chưa kiểm chứng nhận lỗi/cảnh báo từ Transporter trên bản cài này. Không báo kiểm thử hoàn tất khi hai bước này chưa hoạt động.

## Dữ liệu

Không sửa code/build lại app trong lượt kiểm tra này. Không đổi tên/xóa game, không thay key/hạn dùng và không xóa IPA. Mục Test và các bản build của nó do người dùng tạo trong lúc kiểm tra, không phải fixture của công cụ.
