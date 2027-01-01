> Cập nhật yêu cầu: bản 0.2.2 tính 90 ngày từ lúc build/ký local thành công, không đọc App Store Connect. Phần kế hoạch về ngày hết hạn Apple dưới đây đã được thay thế. Xem `BACKEND_STUDIO_DEPLOYMENT.md`.

# Kế hoạch GameAccess Studio — ứng dụng macOS

Trạng thái: đã triển khai bản Mac 0.1 tại `macOS/`, module tiêm IPA, runtime iOS mới và API Studio/migration. Phần ký gốc giữ nguyên; đã build và kiểm thử local. Chưa triển khai thay đổi lên cloud hoặc xác minh tài khoản TestFlight/iPhone thật. Hướng dẫn thực tế và giới hạn phiên bản: [`macOS/README.md`](../macOS/README.md).

## Quyết định đã chốt

- Sản phẩm là ứng dụng macOS native `.app`, phát triển từ iOS App Signer bằng Swift/AppKit.
- Dùng nguyên phần ký IPA của `DanTheMan827/ios-app-signer`; không thay bằng script ký trong ví dụ timed-exit hoặc tự viết engine ký khác.
- Giao diện có hai chế độ riêng: **Chỉ ký IPA** và **Tiêm file + ký IPA**. Mặc định là Chỉ ký IPA.
- Điều khiển từ điện thoại bằng cách truy cập màn hình Mac theo cách người dùng đang dùng; app không cần web server hay Tailscale Serve. Cấu hình điều khiển màn hình từ xa nằm ngoài phạm vi app.
- Giữ backend/admin GameAccess hiện có để quản lý quyền. App Mac kết nối API khi người dùng bật tích hợp GameAccess.
- App có danh sách game đã build; chọn game rồi bấm **Update** để thay version/build trên cùng Game ID, không tạo thêm game.
- **Một game = một Game ID = một key cố định = một dòng history.** Mọi bản Update của game dùng lại key cũ; key của game này không được dùng cho game khác. Khóa/Mở chỉ đổi quyền truy cập, không xoay hoặc tạo lại key.
- Mỗi bản phát hành TestFlight có vòng đời tối đa **90 ngày**. Update sang build TestFlight mới lấy hạn theo bản mới, giữ nguyên Game ID và một dòng history. Hết hạn bản phát hành hiện tại mà chưa có bản mới thay thế thì tự thu hồi quyền và xóa khỏi history.
- **Xóa khỏi lịch sử đồng thời khóa/thu hồi quyền game**, không phải chỉ ẩn giao diện.
- Kênh phát hành đã chốt là **TestFlight thật**. App cần đồng bộ thông tin build/hạn từ App Store Connect; việc ký thành công ở local chưa tự bắt đầu hoặc đặt lại thời hạn TestFlight. Chưa bổ sung yêu cầu tự upload hoặc gửi beta review.

## Mã nguồn được sử dụng

| Thành phần | Nguồn và trạng thái |
| --- | --- |
| API/admin GameAccess | Repo GameAccess, commit `3ef47a3` |
| App nền và engine ký | Repo ios-app-signer, commit `ec11473fba2a693d2638d6225fba1873a961cdbb` |
| Điều phối ký hiện tại | `AppSigner/MainView.swift`: `startSigning()`, `signingThread()`, `codeSign()` |
| Profile và thực thi công cụ | `ProvisioningProfile.swift`, `NSTask-execute.swift` cùng các dependency gốc |
| Runtime quản lý quyền iOS | Chưa có trong repo GameAccess; cần binary/source cũ hoặc triển khai client mới |

Cả hai repo đã được clone trong workspace. Giữ nguyên bản nguồn ios-app-signer để đối chiếu; khi triển khai tạo bản phát triển riêng, ghi lại thay đổi so với commit nguồn và giữ LICENSE/credit gốc.

Đã build thử bản upstream Debug arm64 bằng Xcode hiện tại, tắt ký app Mac trong lần build kiểm tra. Cấu hình gốc macOS 10.13 bị SDK hiện tại từ chối; truyền `MACOSX_DEPLOYMENT_TARGET=12.0` khi build đã tạo được `.app` mà không sửa source/project. Build còn cảnh báo API cũ và bố cục XIB; chưa chạy ký IPA hoặc kiểm thử thiết bị.

## Cách giữ nguyên phần ký

```mermaid
flowchart TD
  Input[Chọn IPA và bộ ký] --> Mode{Chế độ}
  Mode -->|Chỉ ký IPA| Original[iOS App Signer: luồng ký gốc]
  Mode -->|Tiêm file + ký IPA| Prepare[Chuẩn bị bản sao và tiêm file]
  Prepare --> Intermediate[IPA trung gian]
  Intermediate --> Original
  Original --> Verify[Kiểm tra đầu ra bổ sung]
  Verify --> Output[IPA đã ký và báo cáo]
```

Bước tiêm là module tiền xử lý riêng. Sau khi hoàn tất, truyền đường dẫn IPA trung gian vào luồng ký gốc. Không chèn logic tiêm vào `codeSign()` hoặc thay cách tạo entitlements, ký, kiểm tra và đóng gói của upstream.

Chế độ Chỉ ký IPA bỏ qua toàn bộ module tiêm và GameAccess. Bundle ID được tự xác định từ provisioning profile; wildcard giữ ID nguồn phù hợp. Không có mục Nâng cao hoặc nhập Bundle ID thủ công.

Các bước kiểm tra nguồn/đầu ra, đặt tên file và báo cáo nằm ngoài engine ký. Bản build mới có thể cần điều chỉnh project hoặc API tương thích SDK; mọi thay đổi bắt buộc phải được tách rõ khỏi thuật toán ký và ghi lại, không âm thầm thay hành vi.

## Bố cục giao diện

```text
GameAccess Studio

IPA đầu vào       [ Kéo thả hoặc chọn file…              ]
Version           [ Tự đọc từ IPA, có thể sửa ]  Build [ … ]
Preset            [ Chọn preset                        ▾]

Chế độ            (●) Chỉ ký IPA   (○) Tiêm file + ký IPA

Chứng chỉ ký      [ Chọn từ Keychain                    ▾]
Provisioning      [ Chọn profile                        ▾] [Duyệt…]
Bundle ID         [ Tự lấy theo provisioning profile; chỉ xem ]

┌ File cần tiêm — hiện khi chọn Tiêm file + ký IPA ───────┐
│ [Thêm dylib/framework] [Thêm resource/cấu hình]          │
│ Tên file        Loại        Đích/thứ tự       Bật/Tắt    │
│ …                                                       │
│ [ ] Áp dụng tool sửa lỗi đã cấu hình                     │
│ [ ] Tích hợp GameAccess                                  │
│     Khách hàng [ … ▾ ]  Game [ … ▾ ]                     │
└────────────────────────────────────────────────────────┘

Thư mục xuất      [ …                                  ]
                  [ Lưu preset ]    [ Ký IPA ]

Tiến độ và log…                         [ Mở thư mục kết quả ]
```

- Chuyển chế độ sẽ cập nhật nội dung và nút chính thành **Ký IPA** hoặc **Tiêm file và ký**. Có thể giữ lựa chọn file tiêm trong bộ nhớ/preset nhưng chúng không được áp dụng ở chế độ Chỉ ký IPA.
- Chế độ Tiêm file + ký IPA yêu cầu có ít nhất một file hoặc cấu hình tích hợp hợp lệ trước khi chạy.
- Phân biệt nhúng dylib/framework có tham chiếu tải với sao chép resource/configuration vào bundle; không coi mọi file được thêm là thư viện thực thi.
- Giao diện ưu tiên nút dễ bấm, thông tin rõ ràng khi điều khiển màn hình Mac qua điện thoại.

## Quản lý game và lịch sử ngay trong app

Danh sách chính chỉ có một dòng cho mỗi Game ID. Các lần build không tạo thêm dòng game; có thể xem chi tiết những lần build ở bảng phụ. Game ID là khóa quản lý ổn định, không suy đoán theo tên game, Bundle ID hoặc chứng chỉ.

```text
Game đã build
[Tìm tên game…]             [Tất cả trạng thái ▾] [Game mới]

Game       Version / Build      Còn hạn       Trạng thái
Game A     2.1 / 210             72 ngày       Đang mở
Game B     1.0 / 100             30 ngày       Đã khóa

Game đang chọn: Game A
[Update IPA] [Khóa] [Mở] [Xóa khỏi lịch sử]

Chi tiết: Game ID, khách hàng, Bundle ID, hạn chính xác,
lần ký thành công, bản TestFlight hiện tại, hạn TestFlight
và đường dẫn IPA kết quả.
```

### Tạo mới và cập nhật

- **Game mới:** tạo một bản nháp và cấu hình cần nhúng; sau khi build, ký và kiểm tra đầu ra thành công mới đưa vào danh sách game đã build. Khi chưa có bản TestFlight tương ứng, hiển thị Chờ phát hành/đồng bộ, không tự bắt đầu 90 ngày từ ngày ký local.
- **Update IPA:** bắt buộc có Game ID được chọn; chọn IPA mới và dùng lại preset/bộ ký có thể chỉnh sửa. Dùng endpoint configuration của Game ID đó, không chuyển sang tạo mới nếu ID không tồn tại hoặc máy chủ lỗi.
- Ký local thành công cập nhật kết quả đóng gói trên cùng dòng. Khi xác nhận bản TestFlight mới tương ứng, cập nhật version/build đang phát hành và thay deadline bằng hạn thực tế của bản mới trên cùng Game ID. Không đổi chủ sở hữu, trạng thái khóa hoặc token hiện hữu chỉ vì cập nhật version; retry ký hoặc đồng bộ lại cùng build không đặt lại hạn.
- Build thất bại giữ version/build thành công trước đó và không thêm game mới. Thông tin lần thử lỗi nằm trong chi tiết job, không ghi đè phiên bản đang phát hành.
- Phiên bản đăng ký cấu hình, phiên bản đã ký local và bản TestFlight đang phát hành phải lưu riêng: API hiện tại ghi metadata ngay khi lấy cấu hình, trước khi có IPA kết quả. History chính chỉ một dòng/game; chi tiết các build lưu bên dưới.
- Đổi Bundle ID vẫn thuộc Game ID đã chọn; các cấu hình IPA cũ tiếp tục chịu chung trạng thái của Game ID đó. Update game đang khóa không tự mở khóa.

### Key cố định theo game

- Key ở đây là credential của game (`GameToken`), phân biệt với Game ID và chứng chỉ ký Apple. Game ID và GameToken đều giữ nguyên qua các lần Update.
- Chỉ cấp key khi tạo game lần đầu. Update lấy lại key đã cấp, kể cả khi đổi version/build, chứng chỉ hoặc profile ký; không sinh credential riêng cho từng bản IPA.
- Vì key thuộc game, đổi Bundle ID của cùng game không tự tạo key khác. Kiểm tra Bundle ID hợp lệ là ràng buộc cấu hình riêng, không thay thế việc xác minh key thuộc đúng Game ID.
- Khóa, Mở hoặc xóa history thay đổi trạng thái của game ở server, không thay giá trị key. Xóa history vẫn làm mọi bản đang dùng key đó bị chặn theo quy tắc đã chốt.
- Không gọi endpoint rotate trong quy trình Update, ký lại, đồng bộ TestFlight hoặc Khóa/Mở. Nếu một giá trị key xuất hiện ở Game ID khác, server phải từ chối.

### Chính sách 90 ngày và khóa/mở

- Lưu deadline TestFlight thực tế theo UTC trên máy chủ, hiển thị giờ địa phương cùng số ngày còn lại trong app. Đồng bộ hạn của đúng build trên App Store Connect, không tính lại bằng thời gian hiện tại cộng 90 ngày mỗi lần bấm Update.
- Đề xuất mặc định game mới đang mở khi kích hoạt bản build đầu tiên. Khóa/mở thông thường không đặt lại deadline hoặc dừng đồng hồ 90 ngày.
- **Khóa:** chặn riêng Game ID đã chọn, áp dụng cho mọi IPA/version thuộc game đó; không khóa các game khác cùng khách hàng.
- **Mở:** bỏ khóa Game ID đã chọn khi bản TestFlight hiện tại còn hạn; không tự cấp lại 90 ngày. Muốn có thời hạn mới cần Update sang build TestFlight mới; item hết hạn không được mở lại bằng lệnh Mở thông thường.
- **Hết hạn:** server từ chối quyền ngay khi kiểm tra deadline, đồng thời loại item khỏi kết quả history. Tác vụ dọn trạng thái chạy phía server để vẫn hoạt động khi Mac tắt; không chỉ dùng timer trong app Mac.
- TestFlight giới hạn theo từng build. Bản cũ hết hạn không xóa hoặc khóa dòng game đang có bản mới còn hạn trên cùng Game ID. Tác vụ hết hạn phải kiểm tra lại ID/revision của bản phát hành hiện tại trong giao dịch trước khi thu hồi; tác vụ đã lên lịch cho build cũ không được áp dụng cho build mới.
- Update sang build mới thay deadline và vẫn giữ trạng thái Khóa nếu người dùng đã khóa game. Đồng bộ cùng build lặp lại có cùng hạn; chọn lại build cũ không được tự ghi đè bản phát hành mới hơn.
- Chế độ Chỉ ký IPA vẫn hoạt động độc lập. Quản lý quyền từ xa chỉ có tác dụng với IPA đã nhúng runtime/cấu hình GameAccess; việc chọn một dòng game không tự thêm runtime khi đang ở chế độ Chỉ ký IPA.
- App phải báo trạng thái đang gửi/thành công/thất bại của lệnh; không hiển thị đã mở/khóa thành công trước khi API xác nhận. Mất mạng phải báo chưa đồng bộ.
- Khóa/mở áp dụng khi runtime kiểm tra API. Theo chính sách kiểm tra lúc mở app/trở lại từ nền đang có trong tài liệu, không hứa ngắt ngay phiên chơi đang chạy. Cache máy chủ hiện có thể trễ tối đa khoảng 10 giây rồi chờ lần kiểm tra client tiếp theo.

### Xóa khỏi lịch sử

Hành vi đã chốt: xóa item khỏi history đồng thời khóa/thu hồi quyền của Game ID đó. Các IPA/version thuộc game sẽ bị từ chối ở lần kiểm tra tiếp theo; không chỉ ẩn item trên Mac.

API phải thực hiện thu hồi và đánh dấu xóa trong cùng một giao dịch, rồi mới báo thành công. Giữ bản ghi thu hồi tối thiểu ngoài history để cập nhật cấu hình hoặc retry cũ không vô tình làm game đã xóa hoạt động lại. Không cho job build đang chạy ghi đè trạng thái đã xóa; muốn tái phát hành phải có thao tác rõ ràng.

Nếu Mac mất mạng thì chưa coi xóa/khóa là thành công, vì IPA đang phát hành vẫn phụ thuộc trạng thái trên server. Xóa history không tự xóa IPA khỏi ổ đĩa, gỡ game khỏi iPhone, xóa khách hàng hoặc điều khiển trạng thái TestFlight trên Apple.

### Phần backend cần thay đổi

- API hiện hỗ trợ cập nhật cùng Game ID và bật/tắt từng game; chưa có endpoint xóa/lưu trữ game đã phát hành hoặc xác nhận build thành công.
- API hiện cấp token cấu hình theo Game ID, Bundle ID và thế hệ token; đổi Bundle ID có thể nhận token khác. Khi triển khai phải điều chỉnh thành key ổn định theo game đúng yêu cầu mới, đồng thời có phương án tương thích credential đã phát hành. Không coi backend hiện tại đã đáp ứng hoàn toàn quy tắc một key/game.
- Deadline hiện nằm ở `customers.expires_at`; lệnh gia hạn hiện đặt một tháng lịch. Cần thêm chính sách deadline/kích hoạt ở từng game để các game có 90 ngày độc lập. Không chỉ đổi nhãn trên giao diện Mac.
- Giữ tương thích game/cấu hình cũ; dự kiến dùng chính sách quyền riêng cho game do Studio mới quản lý và giữ cơ chế legacy khi game chưa được chuyển. Khi chuyển dữ liệu cũ phải xem trước tác động, tránh âm thầm reset hạn hoặc mở những game đang khóa.
- Với game theo chính sách mới, trạng thái hiển thị và API check phải cùng tính từ quyền của game; hạn khách hàng legacy không được vô tình chặn một game còn 90 ngày. Khóa toàn khách hàng nếu giữ lại phải là thao tác được đặt tên riêng, không dùng cho nút Khóa game.
- Thêm ghi nhận phiên bản build thành công theo mã job để retry không tạo game mới, không kích hoạt/gia hạn lặp và không làm kết quả job cũ ghi đè phiên bản mới hơn.
- Lưu liên kết tường minh giữa Game ID và app/build App Store Connect, deadline, thời điểm đồng bộ và revision đang phát hành. Dùng đồng bộ metadata chỉ đọc để lấy hạn; không chọn build chỉ bằng tên hiển thị hoặc chuỗi version. Secret App Store Connect lưu trong kho secret phù hợp, không nhúng vào IPA hoặc log.
- Đồng bộ TestFlight/kiểm tra hết hạn phải có thành phần server nếu cần tiếp tục tự động khi Mac tắt. Thiếu dữ liệu hoặc lỗi đồng bộ không tự cộng thêm 90 ngày, không xóa game chỉ vì request lỗi; hiển thị trạng thái chưa đồng bộ.
- Chọn schema/endpoint cụ thể khi triển khai, viết migration và kiểm thử quyền trước khi tích hợp vào GUI. Chưa thay dịch vụ/database thật trong bước lập kế hoạch.

## Quy trình Tiêm file + ký IPA

1. Tạo job và bản sao làm việc; ghi hash IPA nguồn, preset và phiên bản/hash của từng tool/file.
2. Kiểm tra cấu trúc gói, dung lượng, kiến trúc, thư viện phụ thuộc và điều kiện hỗ trợ của module tiêm. Không sửa IPA nguồn.
3. Chạy các tool sửa lỗi trong preset theo thứ tự đã cấu hình; từng tool có kiểm tra đầu vào/đầu ra và timeout.
4. Nhúng dylib/framework, cập nhật tham chiếu tải cần thiết, sao chép resource/configuration. Phát hiện tiêm lặp, tên file trùng, đường dẫn không hợp lệ và xung đột phiên bản.
5. Nếu bật GameAccess, lấy cấu hình cho đúng khách hàng/Game ID và Bundle ID cuối cùng sẽ ký, sau đó nhúng runtime đã được xác minh. Cập nhật IPA phải dùng lại cả Game ID lẫn key cũ.
6. Xuất IPA trung gian vào thư mục job và chuyển sang phần ký gốc iOS App Signer với bộ ký đã chọn.
7. Kiểm tra kết quả bổ sung trước khi công bố thành công; chỉ chuyển IPA kết quả sang đường dẫn xuất mới khi hợp lệ. Kiểm tra chữ ký không thay thế việc chạy thử trên iPhone.

Preset lưu chế độ, bộ ký được tham chiếu, file cần tiêm, đích resource, thứ tự tool, lựa chọn GameAccess và tùy chọn ký. Secret quản trị lưu Keychain; không lưu vào preset hoặc log. File làm việc và lịch sử nằm ngoài Git trong Application Support của app.

## Lộ trình triển khai

1. **Ổn định bản build upstream:** build iOS App Signer trên Xcode hiện tại; chỉ điều chỉnh cấu hình cần thiết. Lưu mốc so sánh trước khi thêm tính năng.
2. **Làm app với hai chế độ:** giữ luồng Chỉ ký IPA chạy được, thêm giao diện chọn chế độ, file, thư mục xuất và trạng thái tiến trình.
3. **Thêm module tiêm:** hỗ trợ một IPA mẫu và một dylib trước; sau đó thêm nhiều thư viện/framework/resource, phát hiện lặp và xử lý lỗi. Những định dạng ngoài phạm vi phải được báo rõ.
4. **Lưu preset và tool sửa lỗi:** dùng đúng tool người dùng đang thao tác thủ công. Chỉ thêm adapter khi xác định được công cụ, tham số và kết quả mong muốn.
5. **Tích hợp quản lý game và TestFlight:** danh sách một dòng/Game ID, Update giữ ID và lấy hạn theo build TestFlight mới, đồng bộ App Store Connect, khóa/mở, tự xóa khi bản hiện tại hết hạn và xóa thủ công đồng thời thu hồi quyền. Cập nhật backend/migration và kiểm thử tương thích; dùng runtime cũ nếu còn, hoặc viết client mới theo API. Ví dụ timed-exit không thay thế runtime này.
6. **Đóng gói `.app`:** kiểm tra mở trên Mac, lưu cấu hình, dọn file tạm, lịch sử, thông tin phiên bản nguồn và thử toàn bộ quy trình trên thiết bị.

Không tự thêm cài IPA qua USB ở bản đầu; đầu ra mặc định là IPA đã ký và nút mở Finder. Tính năng cài thiết bị có thể bổ sung sau.

## Điều kiện nghiệm thu

- Chế độ Chỉ ký IPA không gọi module tiêm, không nhúng runtime/config GameAccess và không đăng ký game.
- So sánh hành vi ký với bản upstream trên cùng IPA/profile/chứng chỉ; kiểm tra cấu trúc, quyền và khả năng cài/chạy, không yêu cầu ZIP/chữ ký trùng từng byte.
- Chế độ kết hợp tiêm đúng file trước khi gọi engine ký gốc; không thêm trùng thư viện khi chạy lại từ IPA nguồn.
- Bài kiểm tra bật rồi tắt chế độ tiêm chứng minh file được lưu trong preset không bị áp dụng nhầm.
- Lỗi tool/ký/kiểm tra đầu ra dừng job, giữ nguyên nguồn và không gắn nhãn thành công. Tách rõ tiến độ upstream với kết quả xác minh cuối cùng.
- Bản cập nhật không tạo Game ID mới ngoài ý muốn hoặc vô hiệu hóa Game ID đang phát hành khi job lỗi.
- Update nhiều lần vẫn giữ nguyên GameToken, kể cả thay bộ ký hoặc Bundle ID của cùng game; không phát sinh key cho mỗi version. Khóa rồi Mở không đổi key; dùng key game A để truy cập game B bị từ chối.
- Cập nhật liên tiếp và retry vẫn giữ một dòng game; version chỉ đổi sau build thành công, retry không tự gia hạn và trạng thái khóa giữ nguyên. Kết quả job cũ không ghi đè phiên bản từ job mới hơn.
- Hai game tạo ở thời điểm khác nhau có deadline 90 ngày riêng; khóa/mở một game không ảnh hưởng game còn lại, kể cả khi cùng khách hàng/Bundle ID.
- Kiểm tra đúng ranh giới hết hạn: quyền bị từ chối và item biến mất khỏi history kể cả khi Mac tắt; Mở không làm sống lại game đã hết hạn. Kiểm tra cập nhật game đang khóa và lỗi API khi đồng bộ trạng thái.
- Xóa history thu hồi quyền cả cấu hình/version cũ lẫn mới thuộc Game ID, không xóa nhầm game khác hoặc IPA trên ổ đĩa; job đang chạy/retry không phục hồi item đã xóa.
- Update từ build A sang B giữ một Game ID và một dòng history, chuyển hạn sang hạn B. Chạy lại tác vụ hết hạn A không xóa/khóa game đang dùng B. Retry ký hoặc đồng bộ B không kéo dài hạn B; lỗi đồng bộ không tự tạo game hoặc thay hạn.
- Kiểm tra trên iPhone thực tế với IPA mẫu và bộ ký hợp lệ trước khi coi quy trình hoàn thành.

## Các điểm còn cần dữ liệu thực tế

- Tên tool sửa lỗi, dylib/framework và thứ tự đang dùng; ít nhất một IPA mẫu phù hợp để xác minh.
- Chứng chỉ đã nằm trong Keychain hay hiện dùng `.p12` cùng profile. Luồng mặc định theo iOS App Signer là chọn identity trong Keychain.
- Có còn runtime GameAccess cũ hay phải xây mới. Điểm này không cản làm chế độ Chỉ ký IPA.
- Khi triển khai đồng bộ TestFlight: cần kết nối tài khoản App Store Connect có quyền đọc app/build tương ứng và ánh xạ Game ID. Kênh phát hành và nguyên tắc lấy hạn theo build mới đã được chốt, không cần hỏi lại.

## Nguồn đối chiếu

- [iOS App Signer](https://github.com/DanTheMan827/ios-app-signer)
- [MainView.swift tại commit đã ghim](https://github.com/DanTheMan827/ios-app-signer/blob/ec11473fba2a693d2638d6225fba1873a961cdbb/AppSigner/MainView.swift)
- [GameAccess](https://github.com/vumanhtu123/GameAccess)
- [Apple: TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/): thời hạn tối đa 90 ngày áp dụng cho build TestFlight.
- [Apple: Builds API](https://developer.apple.com/documentation/appstoreconnectapi/builds): đọc thông tin build đã được App Store Connect xử lý.
