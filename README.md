# Pocket Toolkit

Bộ 16 công cụ cho iOS và Android, viết bằng Flutter. Mọi xử lý diễn ra trên thiết bị, app không có máy chủ.

| Nhóm | Công cụ |
|---|---|
| Tài liệu | PDF (ghép, tách, xoay, nén), OCR ảnh và PDF |
| Ảnh | Nén, đổi định dạng (PNG/JPG/WebP/HEIC), đổi kích thước, metadata |
| Văn bản, dữ liệu | Văn bản, JSON, CSV, Regex, lịch sử clipboard |
| Mã hóa, tạo mã | Base64, Hash, UUID, Timestamp, mật khẩu |

## Chạy

Cần Flutter 3.50 và JDK 21 trở lên. iOS cần Xcode 15.3+ và iOS 15+. Android cần Android 7 (API 24) trở lên.

```sh
flutter pub get
flutter test
flutter run --release            # đo hiệu năng bằng bản release, không phải debug
flutter build apk --split-per-abi
flutter build ipa
```

Lần build đầu cần mạng để tải PDFium và ML Kit. Trước khi phát hành:

- đổi `com.toolbox.pocket_toolkit` (Android `build.gradle.kts`, Xcode *Bundle Identifier*);
- cấu hình chữ ký: Android đang ký bằng debug key, iOS cần chọn *Team* trong Xcode;
- thay biểu tượng app mặc định của Flutter.

## Cấu trúc

```
lib/core/       logic thuần Dart, không phụ thuộc thiết bị
lib/services/   PDF, ảnh, OCR, metadata, clipboard
lib/ui/         giao diện
android/…/MainActivity.kt, ios/Runner/*.swift   cầu nối clipboard, che màn hình
```

## Các quyết định kỹ thuật

- **PDF**: PDFium qua FFI. Nén mức Nhẹ/Mạnh thay từng ảnh bên trong tài liệu nên chữ vẫn chọn được. Ảnh trong suốt và ảnh 1-bit được bỏ qua. PDFium không an toàn đa luồng, nên worker của pdfrx được tạm dừng khi isolate nén làm việc.
- **OCR**: ML Kit với model Latin đóng gói sẵn (có tiếng Việt). Trang PDF đã có lớp chữ thì lấy thẳng, chỉ trang scan mới OCR. Từng trang được xử lý tuần tự để RAM không tăng theo số trang.
- **Ảnh**: codec của hệ điều hành; khi đổi kích thước, ảnh được giải mã thẳng ở cỡ đích.
- **Regex**: chạy trong isolate và bị hủy sau 2 giây, nên biểu thức kiểu `(a+)+$` không làm treo app.
- **JSON**: định dạng theo token, không decode rồi encode, nên số lớn và khóa trùng được giữ nguyên.

## Clipboard và dữ liệu nhạy cảm

- iOS và Android 10+ **không cho app đọc clipboard khi chạy nền**. Lịch sử chỉ gồm nội dung lưu bằng nút bấm, hoặc nội dung có sẵn lúc mở app nếu bật "Tự lưu khi mở app" (mặc định tắt).
- Lưu trong Keychain / Android Keystore, không vào bản sao lưu. Mặc định tối đa 50 mục, 7 ngày, 10.000 ký tự mỗi mục.
- Mật khẩu, OTP, số thẻ, token, khóa riêng tư… mặc định không được lưu. Đây là phỏng đoán theo mẫu, có thể sót hoặc nhầm.
- Mật khẩu do app tạo được đánh dấu nhạy cảm khi sao chép và tự xóa khỏi clipboard sau 60 giây. Trên Android, nếu app đang ở nền thì việc xóa chờ tới khi mở lại app.

## Giới hạn đã biết

- OCR chỉ hỗ trợ chữ Latin. Bản iOS của plugin chưa hỗ trợ chữ Trung, Nhật, Hàn.
- Xuất HEIC trên Android cần Android 9+ và bộ mã hóa HEVC trong máy.
- Android có thể tự gỡ GPS khỏi ảnh chọn từ thư viện. Nếu thiếu vị trí, hãy chọn ảnh qua mục "Tệp".
- ML Kit không gửi ảnh hay chữ đi đâu, nhưng SDK của Google có thể gửi thông tin thiết bị và số liệu hiệu năng; cần khai báo điều này trên App Store và Google Play.
