# Ví dụ dylib tự thoát theo thời hạn

Đây là **bộ thử local độc lập**, không phải runtime kiểm tra thuê bao GameAccess. Chỉ tích hợp vào app bạn sở hữu hoặc được chủ app cho phép thử. Repo không chứa IPA khách hàng, dylib đã build hoặc chứng chỉ/profile.

## Hành vi

Thư viện đọc `GACTimedExitTest.plist` từ main bundle:

- `Enabled`: bật/tắt bộ thử.
- `TestID`: tên thử nghiệm, chỉ dùng chữ, số, `.`, `_`, `-`, tối đa 80 ký tự.
- `ExpiresAtUnix`: mốc tuyệt đối UTC theo Unix timestamp, không phải thời lượng đếm lại ở mỗi lần mở.

Trước hạn app tiếp tục chạy. Đến hạn, engine ghi trạng thái hết hạn vào Application Support của chính app rồi gọi `_Exit(0)`. Mọi lần mở sau dùng cùng Test ID tiếp tục tự thoát; qua ngày mới không tự mở lại. Đây là tự thoát tiến trình, không tạo lỗi truy cập bộ nhớ có chủ đích.

Nếu iOS tạm dừng tiến trình ở nền, việc thoát có thể bị trễ đến khi app được chạy lại. App có thể chưa kịp lưu dữ liệu đang xử lý. Bộ thử dựa vào đồng hồ thiết bị và dữ liệu local, không phải cơ chế chống can thiệp; không có API mở lại từ web admin. Muốn thử mốc mới sau khi đã latch, thay cả deadline và Test ID rồi đóng gói/ký lại.

## Build và kiểm thử trên Mac

Cần Xcode có iPhoneOS SDK, Python 3.9+, Apple `codesign`/`security`.

```bash
cd examples/timed-exit
sh build_dylib.sh

xcrun clang -fobjc-arc -fblocks -O2 -framework Foundation \
  Tests/host_harness.m -o /tmp/gameaccess-exit-host
python3 Tests/test_exit.py /tmp/gameaccess-exit-host
```

Thư viện build là iPhoneOS arm64, iOS 15+, unsigned. Bốn kiểm thử chạy tiến trình thật trên Mac dùng cùng engine; không thay thế kiểm thử thiết bị iOS.

## Tạo cấu hình

Chạy đoạn sau và nhập **ngày/giờ ISO 8601 có múi giờ** mà bạn muốn thử, ví dụ `2027-01-01T12:00:00+07:00`. Nếu chọn thời điểm đã qua, app sẽ thoát ngay từ lần mở đầu tiên.

```bash
python3 -c 'import datetime,pathlib,plistlib; value=input("Deadline ISO 8601: "); deadline=datetime.datetime.fromisoformat(value); assert deadline.tzinfo is not None, "Phải có múi giờ"; test_id=input("Test ID mới: "); pathlib.Path("GACTimedExitTest.plist").write_bytes(plistlib.dumps({"Enabled":True,"ExpiresAtUnix":deadline.timestamp(),"TestID":test_id,"DeadlineDescription":deadline.isoformat()}))'
```

Plist được tạo nằm trong `.gitignore`. Không có deadline khách hàng hoặc mốc thử cũ được nhúng sẵn trong repo.

## Chuẩn bị IPA unsigned

```bash
python3 prepare_ipa.py \
  --ipa /path/to/authorized-input.ipa \
  --dylib GACTimedExitTest.dylib \
  --config GACTimedExitTest.plist \
  --out /path/to/new-output-unsigned.ipa
```

Công cụ hỗ trợ main executable thin arm64 iPhoneOS, không mã hóa, đủ vùng header trống an toàn. Từ chối ZIP đường dẫn không an toàn, symlink và gói đã có thư viện này. Dùng `codesign --remove-signature` chính thức trên bản sao, không giải mã hoặc vượt kiểm tra chữ ký. Kết quả unsigned cần ký đầy đủ trước khi cài.

Nguồn giữ nguyên; output phải là file mới. Cấu hình đi cùng dylib trong app, bản báo cáo có hash và sidecar entitlements gốc để tham khảo khi ký. Không đưa các file đó lên Git nếu có dữ liệu khách hàng.

## Ký Development và cài thử

`sign_for_device.py` nhận đường dẫn profile, fingerprint chứng chỉ trong Keychain và UDID do bạn cung cấp. Khóa riêng vẫn ở Keychain. Script kiểm tra Bundle ID, hạn profile, cert thuộc profile, thiết bị được phép và các quyền cần thiết; gói có app/extension con bị từ chối nếu cần thêm profile.

```bash
python3 sign_for_device.py \
  --ipa /path/to/new-output-unsigned.ipa \
  --profile /path/to/your.mobileprovision \
  --identity YOUR_CERTIFICATE_SHA1 \
  --udid YOUR_REGISTERED_DEVICE_UDID \
  --mode final \
  --work /path/to/new-private-staging \
  --out /path/to/new-development.ipa
```

`--mode smoke` tạo mốc thử tạm sau khoảng 90 giây và Test ID riêng; `--mode final` giữ cấu hình đã chọn. Các gói ký Development chỉ cài theo điều kiện profile, không phải gói gửi TestFlight.

Script không tự cài lên điện thoại. Sau khi kiểm tra đúng app và thiết bị, có thể dùng công cụ Apple `devicectl` để cài staging `.app`. Cùng Bundle ID có thể thay thế một bản cài tương thích; khác App ID Prefix/team có thể bị iOS từ chối cập nhật. Cần profile phù hợp, không chỉ trùng Bundle ID.
