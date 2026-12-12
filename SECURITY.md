# Chính sách bảo mật

## Phiên bản được hỗ trợ

ActDeck đang ở giai đoạn beta. Bản phát hành mới nhất trên trang
[Releases](https://github.com/GnasValluk/ActDeck/releases) được nhận bản vá bảo
mật; các bản cũ hơn không được hỗ trợ.

| Phiên bản | Hỗ trợ |
| --- | --- |
| `0.1.x` (beta) | ✅ |
| `< 0.1` | ❌ |

## Báo cáo lỗ hổng

**Không mở issue công khai cho lỗ hổng bảo mật.**

Gửi báo cáo riêng qua GitHub Security Advisories:

👉 https://github.com/GnasValluk/ActDeck/security/advisories/new

Kênh này chỉ hiển thị với maintainer và người báo cáo, nên không làm lộ chi
tiết trước khi có bản vá.

Báo cáo nên gồm:

- phiên bản ActDeck và nền tảng (Windows/macOS + phiên bản),
- mô tả lỗ hổng và tác động có thể,
- bước tái hiện hoặc proof of concept tối thiểu,
- cấu hình liên quan (remote bật/tắt, show package mẫu nếu cần),
- cách bạn muốn được ghi công (hoặc ẩn danh).

Vui lòng **không** đăng chi tiết kỹ thuật, video khai thác hoặc dữ liệu người
dùng lên issue, thảo luận hay mạng xã hội trước khi hai bên thống nhất thời
điểm công bố.

## Thời gian phản hồi

Đây là dự án beta do một maintainer vận hành, phản hồi theo nỗ lực tốt nhất:

| Bước | Mục tiêu |
| --- | --- |
| Xác nhận đã nhận báo cáo | trong 3 ngày làm việc |
| Đánh giá sơ bộ và mức độ nghiêm trọng | trong 7 ngày làm việc |
| Bản vá cho lỗi nghiêm trọng | sớm nhất có thể, thường trong 30 ngày |
| Công bố sau khi có bản vá | thống nhất với người báo cáo |

Nếu quá thời gian trên mà chưa có phản hồi, bạn có thể nhắc lại trong chính
advisory đó.

## Phạm vi

Trong phạm vi:

- ứng dụng desktop Flutter (`app/`) và cầu nối FFI,
- Rust core: engine, storage, media, audio, IO, remote (`crates/`),
- remote server HTTP/WebSocket và trang điều khiển trên điện thoại,
- bộ cài Inno Setup, script đóng gói và quy trình phát hành,
- xử lý show package `.actdeck`, CSV import và run-sheet PDF.

Ngoài phạm vi hoặc đã biết trước:

- **Remote dùng HTTP không mã hóa, chỉ dành cho LAN tin cậy.** Token phiên đổi
  mỗi lần bật và server không được thiết kế để mở ra Internet. Việc nghe lén
  trong cùng mạng LAN tin cậy, hoặc tự mở cổng/router ra ngoài, không được coi
  là lỗ hổng của ActDeck.
- **Bản beta chưa ký/notarize.** SmartScreen trên Windows và Gatekeeper trên
  macOS có thể cảnh báo; đây là hạn chế đã biết, không phải lỗ hổng.
- **Mã giải mã media bên thứ ba** (libmpv/FFmpeg, symphonia, rodio, cpal). Nếu
  lỗi nằm trong thư viện, hãy báo cho dự án upstream; ActDeck sẽ cập nhật phiên
  bản khi có bản vá.
- **Tấn công cần quyền truy cập vật lý** vào máy đang chạy show, hoặc cần quyền
  ghi vào thư mục cài đặt/dữ liệu người dùng.
- **Từ chối dịch vụ (DoS)** bằng cách gửi lượng lớn yêu cầu từ thiết bị đã có
  token trong cùng LAN.
- Xã hội học, lừa đảo, hoặc vấn đề chất lượng nội dung media.

## Nguyên tắc xử lý

1. Xác nhận và đánh giá báo cáo trong kênh riêng.
2. Tái hiện trên bản mới nhất; xác định phạm vi ảnh hưởng.
3. Chuẩn bị bản vá, thêm test hồi quy khi phù hợp.
4. Phát hành bản vá và ghi công người báo cáo nếu họ đồng ý.
5. Công bố advisory sau khi người dùng có thời gian cập nhật.

Cảm ơn bạn đã giúp ActDeck an toàn hơn cho các buổi diễn.
