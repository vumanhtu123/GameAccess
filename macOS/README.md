# GameAccess Studio cho macOS

**Bản hiện tại: 0.9.7 (48)** · Web revision **20** · Runtime iOS **1.2.0 (5)**.

Dịch vụ nền trên Mac để thao tác qua web Tailscale: tải IPA trực tiếp từ Telegram, tiêm file, ký, quản lý game và gửi IPA qua công cụ chính thức của Apple. Không cần đăng nhập GameAccess; Telegram/Apple có kết nối riêng khi sử dụng. Điện thoại chỉ gửi lệnh, file và công việc xử lý nằm trên Mac.

## Bắt đầu sử dụng

1. Build app theo phần bên dưới và cài vào `~/Applications/GameAccess Studio.app`.
2. Chạy dịch vụ, mở **http://127.0.0.1:8793** trên Mac. Bật tự chạy khi đăng nhập trong Cài đặt web.
3. Kết nối Mac và điện thoại cùng Tailscale. Mở URL dạng `https://your-mac.your-tailnet.ts.net:8443` hiển thị trong Cài đặt. Cấu hình cổng 8443 giữ nguyên route 443 đã có.
4. Nếu dùng quản lý game, thêm backend HTTPS origin và khóa quản trị trong Cài đặt; origin không có `/api` ở cuối. Local dùng `http://127.0.0.1:8792`. Chế độ chỉ ký không cần backend.
5. Chọn đầu vào trên Mac hoặc tải IPA từ Telegram, chọn profile/chứng chỉ và bắt đầu ký. Duyệt đúng IPA trước khi Verify/upload.

Dịch vụ chạy sau khi người dùng đăng nhập Mac, không chạy trước đăng nhập. macOS có thể yêu cầu mở khóa Keychain hoặc cho phép thư mục; chữ ký cố định giúp giữ danh tính ứng dụng nhưng không thay thế chính sách bảo mật của macOS. Không mở cổng điều khiển công khai ra Internet.

## Ký và tiêm IPA

Engine ký là mã gốc iOS App Signer, cố định tại commit upstream được ghi trong [UPSTREAM.md](UPSTREAM.md). Adapter cung cấp dữ liệu cho `signingThread`/`codeSign` gốc và kiểm tra kết quả độc lập.

- Đầu vào: IPA, app, appex, xcarchive hoặc deb trên Mac. Extension độc lập chỉ dùng chế độ chỉ ký, không upload TestFlight như app chính.
- Hai chế độ: **Chỉ ký IPA** và **Tiêm file + ký**. Chế độ thứ hai có thể tự nhúng GameAccess và thêm dylib/framework/resource do người dùng chọn.
- **Bundle ID tự lấy theo profile**; profile wildcard phải phù hợp với Bundle ID đầu vào. Không có bước nhập Bundle ID nâng cao.
- **Tên trong history** dùng quản lý; **App Display Name** thay tên trên iPhone. Version (`CFBundleShortVersionString`) và Build (`CFBundleVersion`) tự điền từ đầu vào, có thể sửa riêng hoặc để trống giữ gốc.
- Giữ các tùy chọn ký: custom entitlements, Ignore PlugIns và loại get-task-allow. Các trường được đặt lại đúng giữa các tác vụ.
- File nguồn được giữ nguyên. Chỉ thay file đầu ra đã tồn tại khi được cho phép và kết quả mới đã qua kiểm tra.

Khi nhúng GameAccess, runtime yêu cầu iOS 15+ và bản sao đầu vào có `MinimumOSVersion` được nâng lên 15.0 nếu thấp hơn. Dylib thêm vào được đóng gói framework, sửa install name/tham chiếu trên bản sao. SwiftSupport chỉ được khôi phục khi tìm được thư viện khớp UUID/kiến trúc; không thể biến mọi IPA thiếu source thành bản được Apple chấp nhận. Xem [đóng gói phân phối](DISTRIBUTION_PACKAGING.md).

### Ký 5 bản liên tiếp

Trong **Ký IPA → Nơi lưu kết quả → Số bản ký**, chọn **5 bản liên tiếp · Build +1**. Giữ nguyên Version, dùng Build là số nguyên dương, ví dụ `100` tạo `100`, `101`, `102`, `103`, `104`. Tên đầu ra `Game.ipa` tạo các file `Game-b100.ipa` … `Game-b104.ipa`.

Mac chạy tuần tự dù điện thoại rời trang. Một lô giữ cùng Game ID/key, profile, chứng chỉ, tùy chọn ký và cấu hình tiêm. Nếu ký hoặc đồng bộ backend lỗi, dừng lô và giữ IPA đã hoàn tất. Không tự chạy lại lô sau khi khởi động lại dịch vụ. Sau khi ký đủ 5 bản, mở **Kiểm tra IPA → Lô 5 IPA**, Verify 1 IPA đại diện, xem lỗi/cảnh báo rồi xác nhận upload toàn bộ danh sách còn lại. Trong History có nút **Duyệt lô 5 IPA**; từng Build vẫn có kết quả riêng. Bản đã gửi được bỏ qua, kết quả chưa rõ không tự gửi lại. Xem [Verify đại diện và upload cả lô](BATCH_VERIFY_0.9.5.md). Xem [chi tiết lô ký](BATCH_SIGNING_0.9.1.md).

## Gửi một IPA qua Telegram

Trong tab **Telegram**, chọn **Gửi IPA từ Mac**. Chọn một file IPA có sẵn trên Mac, kiểm tra `@username` và tên người nhận, rồi xác nhận gửi đúng một file. Mac gửi trực tiếp và báo tiến độ/kết quả; không tự gửi sau khi ký hoặc gửi cả lô. Xem [hướng dẫn 0.9.6](TELEGRAM_SEND_0.9.6.md).

## History, key và hạn dùng

- **Một game — một Game ID — một key**, kể cả Update và đổi Version/Build. Chọn **Update IPA** trên game hiện có, không tạo game mới cho mỗi lần ký.
- Đổi tên trong history hoặc ngay biểu mẫu ký; không đổi danh tính/key của game.
- Bản ký thành công thay hạn quản lý bằng **ngày build + 90 ngày**, giữ trạng thái khóa/mở. Không dùng App Store Connect API hoặc `.p8` để đọc hạn TestFlight.
- Khi chưa đồng bộ được backend, giữ pending build; dùng **Đồng bộ** để thử lại, không cần ký lại và không tạo key thay thế.
- Xóa history đồng thời thu hồi quyền game. Game hết hạn được từ chối đúng timestamp và ẩn khỏi history; tombstone giúp thao tác retry không phục hồi game đã xóa.
- Catalog không chứa secret. Nếu chuyển máy, phải giữ cả credential gốc trong Keychain; catalog đơn lẻ không đủ để Update game.

Runtime chỉ check khi khởi chạy tiến trình game. Sau khi cho phép chơi, về nền/quay lại hoặc vuốt thông báo không gọi API hoặc phủ màn hình kiểm tra. Hết hạn theo dõi bằng đồng hồ đơn điệu; lỗi mạng lúc khởi chạy retry 15 → 30 → tối đa 60 giây. Khóa từ xa áp dụng ở lần khởi chạy tiếp theo. IPA cũ phải được ký/nhúng lại để nhận runtime mới; cập nhật dịch vụ Mac không sửa các IPA đã phát hành.

## Verify và upload

Luồng hiện tại chạy nền, không điều khiển cửa sổ Transporter và không cần quyền Trợ năng/Ghi màn hình cho CLI:

1. Ký xong, đọc lại Version, Build, Bundle ID; tạo bản duyệt riêng, tính SHA-256 và kiểm tra chữ ký/đóng gói.
2. Người dùng xác nhận **Verify**, chạy Apple altool chính thức từ Xcode.
3. Hiện lỗi/cảnh báo và thông tin chẩn đoán trên web. Warning cho phép tiếp tục sau khi chấp nhận; error, timeout hoặc thiếu xác nhận thành công đều chặn.
4. Người dùng xác nhận **Upload** riêng. Xcode khởi tạo lượt gửi; Transporter/Aspera gửi đúng IPA đã Verify.

Receipt gắn với IPA/hash, verification ID và kết nối Apple. Thay Build/IPA/tài khoản yêu cầu Verify lại. Không tự upload hoặc tự gửi lại sau restart/kết quả chưa rõ. Thông báo upload thành công không đồng nghĩa Apple đã xử lý xong hoặc TestFlight đã sẵn sàng.

Nhập Apple ID và app-specific password trong Cài đặt web; lưu Keychain, không đưa vào chat/source. Lỗi Verify và Upload được lưu/hiển thị riêng. Tài liệu GUI/Transporter cũ chỉ là ghi nhận lịch sử; không phải hướng dẫn cho luồng hiện tại.

## Telegram

Mac dùng TDLib để tải trực tiếp bằng tài khoản đã kết nối. Nhập API ID/API hash lấy tại `my.telegram.org` và thực hiện đăng nhập Telegram một lần trong Cài đặt; không đưa thông tin này lên Git. Có thể chọn IPA trong Tin nhắn đã lưu hoặc dán liên kết nhóm/kênh mà tài khoản có quyền truy cập.

Có tiến độ/tốc độ, tạm dừng, tiếp tục và chọn file đã tải để ký. Sau restart, không tự tiếp tục tải bị gián đoạn. Kết nối được lưu trong Keychain; database phiên TDLib và file tải nằm trên Mac. File lớn không đi qua điện thoại; tốc độ thực tế phụ thuộc mạng Mac, Telegram và quyền tải của tài khoản. Xem [hướng dẫn Telegram](TELEGRAM.md).

## Dọn IPA và tiến độ

Nút **Dọn IPA cũ & xóa tiến độ** tự quét:

- `~/Downloads/GameAccess`, kể cả khi đã đổi đầu ra sang `Downloads`.
- Thư mục đầu ra cụ thể đã chọn và thư mục tải Telegram.
- Work và các bản IPA duyệt cũ trong `Transporter Reviews`.

Từ 0.9.7, **mọi IPA trong Downloads/GameAccess và thư mục con đều được dọn**, kể cả bản đầu ra mới nhất hoặc đầu vào đang chọn khi không có tác vụ chạy. Đầu vào ký/IPA gửi Telegram đã bị dọn được bỏ chọn để không khôi phục bản nháp lỗi. Giữ các bản IPA riêng trong Transporter Reviews cho Verify/Upload; ngoài Downloads/GameAccess vẫn giữ IPA mới nhất/đầu vào. Không sửa history, key hay ngày build/hạn dùng. Các file chuyển vào **Thùng rác** và các mục tiến độ đã xong được xóa; cần dọn Thùng rác riêng để giải phóng dung lượng. Xem [chi tiết](CLEANUP_0.9.7.md).

Không quét tràn toàn bộ Downloads/Desktop/Documents hoặc toàn ổ đĩa. Bỏ qua symlink và package; chỉ quét cả IPA ẩn trong thư mục GameAccess riêng, giữ cache Telegram còn chờ để tiếp tục tải. Kiểm tra lại danh tính/trạng thái file trước khi di chuyển. Chặn dọn khi ký, Verify, upload, đọc đầu vào hoặc Telegram đang xử lý/tải file; việc Telegram chỉ chờ đọc Keychain không chặn dọn.

## Build và kiểm thử

Từ root repo. Cần Xcode có SDK macOS/iPhoneOS, Python 3 và Homebrew. [Script đóng gói Telegram](Scripts/bundle-telegram.sh) hiện dùng TDLib và OpenSSL 4 từ Homebrew; thư viện build không nằm trong Git.

Production build yêu cầu chữ ký Mac cố định tại `~/Library/Application Support/GameAccess Studio/Signing/identity.json`. Trên máy mới, đọc [script tạo identity](Scripts/setup-local-signing.py), chỉ tạo identity sau khi đồng ý dùng chứng chỉ ký mã cục bộ:

```bash
# Chỉ thiết lập một lần trên máy mới; không tạo lại identity khi cập nhật.
python3 macOS/Scripts/setup-local-signing.py --create --trust-codesign
bash macOS/Scripts/build.sh
```

Private key được import không cho xuất, quyền dùng khóa giới hạn theo script; tin cậy cục bộ chỉ cho ký mã, không đổi tin cậy HTTPS hoặc tắt Gatekeeper. Chữ ký này độc lập với chứng chỉ ký IPA. `sign-mac-app.py` kiểm tra fingerprint và designated requirement; thiếu/sai identity thì dừng, không fallback ad-hoc. `STUDIO_ALLOW_ADHOC=1` chỉ dành cho build thử riêng, không dùng cập nhật dịch vụ đã cài.

Kết quả: `macOS/Artifacts/GameAccess Studio.app` và `GameAccess-Studio-Mac.zip`. Việc build không tự cài đè bản đang chạy. Khi cập nhật, chờ hết ký/tải/Verify/upload, sao lưu catalog mới nhất, thoát dịch vụ, thay app tại cùng đường dẫn rồi mở lại; giữ nguyên Keychain và identity.

```bash
npm --prefix api test
bash macOS/Scripts/test-check-policy.sh
bash macOS/Scripts/test-cleanup.sh
bash macOS/Scripts/test-telegram.sh
bash macOS/Scripts/test-remote.sh
bash macOS/Scripts/test-core.sh
bash macOS/Scripts/test-signing.sh
bash macOS/Scripts/test-ipa-review.sh
bash macOS/Scripts/test-network-input.sh
bash macOS/Scripts/audit-signing.sh
node macOS/Tests/LoadingTests.cjs
node macOS/Tests/ReviewStatusTests.cjs
```

`test-signing.sh` tạo fixture iPhoneOS, chạy 19 ca ký ad-hoc qua engine gốc, kiểm tra lô 5 Build, lỗi giữa lô và chữ ký/metadata độc lập. Không dùng chứng chỉ/IPA khách hàng hoặc gửi Apple. Script test có thể ghi đè build test trong `.build`; chạy lại `build.sh` trước khi đóng gói bản production.

UI test tùy chọn cần Node.js, Playwright và Chrome. Cài công cụ riêng, đặt `NODE_PATH` nếu module ở ngoài repo; `UI_CHROME` là đường dẫn executable Chrome trên máy, mặc định `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`:

```bash
NODE_PATH=/path/to/ui-tools/node_modules \
UI_CHROME='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' \
node macOS/Tests/UIWorkflowTests.cjs
```

UI test dùng trình duyệt headless/profile mới và API fixture loopback, không dùng phiên trình duyệt cá nhân hoặc dịch vụ Apple thật. Ảnh kiểm thử ghi trong `/tmp` theo cấu hình test.

## Dữ liệu và phạm vi kiểm chứng

Catalog: `~/Library/Application Support/GameAccess Studio/catalog.json`. Secret: Keychain service `vn.gameaccess.studio`. Các bản nháp, review và database Telegram nằm trên máy; không đưa vào Git.

Backend cloud độc lập với dịch vụ Mac. Source repo là `studio-v5` với giới hạn IP + Game ID; lượt kiểm tra cloud gần nhất còn trả `studio-v4`, chưa xác nhận triển khai v5. Push GitHub không deploy Worker/database. Xem [kiểm tra tính sẵn sàng](ACCESS_AVAILABILITY_AUDIT.md), [API](../docs/API.md) và [triển khai backend](../docs/DEPLOYMENT.md).

Các kết quả với fixture không bảo đảm mọi IPA được Apple chấp nhận, tốc độ tải thực tế, khả năng chống can thiệp trên thiết bị hoặc uptime tuyệt đối. Runtime overlay không thay thế kiểm soát quyền của máy chủ game. Bộ ví dụ timed-exit độc lập không thay thế GameAccess runtime.

Bản 0.9.3 nhận dạng đúng kết quả upload `No errors, N warning(s), uploading archive…`, giữ cảnh báo eTags và lỗi thật. Chỉ sửa lại trạng thái cũ khi bản ghi có đúng summary thành công, exit 0, output đầy đủ và receipt khớp; không kết nối Apple hoặc upload lại khi đọc lại kết quả. Xem [chi tiết](UPLOAD_WARNINGS_0.9.3.md).

Bản 0.9.5 chỉ Verify 1 IPA đại diện sau khi đối chiếu nội dung cả 5 bản, hiện lỗi/cảnh báo rồi chờ xác nhận riêng để gửi toàn bộ lô. Kết quả cũ vẫn được giữ; không tự gửi lại bản đã gửi hoặc chưa rõ kết quả.

Các thay đổi gần đây: [UI 0.9.0](UI_0.9.0.md), [lô ký 0.9.1](BATCH_SIGNING_0.9.1.md), bản 0.9.2 sửa dọn thư mục đầu ra/bản duyệt cũ và không chờ Keychain khi chỉ dọn file. Các ghi nhận phiên bản cũ là lịch sử kiểm thử, không phải chỉ dẫn thao tác hiện tại.
