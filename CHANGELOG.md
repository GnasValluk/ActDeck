# Changelog

Mọi thay đổi đáng chú ý của ActDeck được ghi ở đây. Định dạng theo
[Keep a Changelog](https://keepachangelog.com/vi/1.1.0/), phiên bản theo
[SemVer](https://semver.org/lang/vi/).

## [Chưa phát hành]

### Thay đổi

- Chuyển giấy phép sang Apache-2.0.
- Repo chuyển sang public; CI chạy xanh trên GitHub Actions.
- Thêm `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, issue/PR template.

### Sửa

- Hàng chọn trang deck tự cuộn ngang thay vì tràn header khi có nhiều trang.

## [0.1.0] - 2026-12-12

Bản beta đầu tiên, phát hành cho Windows x64. Mã nguồn tại tag này theo MIT; repo
chuyển sang Apache-2.0 ngay sau bản phát hành.

### Thêm

- Show → Act → Cue với GO / Next / Prev / PANIC, cue engine Rust giữ trạng thái.
- Kéo thả media vào cue list, tự nhận audio/video/ảnh/chữ và copy vào package.
- Inspector sửa tên, âm lượng, fade, trim, lặp, ghi chú, phím tắt F1–F8.
- Trigger tự GO cue kế và auto-follow sau khi cue xong, có delay.
- Deck pad: thêm/đổi tên/xóa trang, gán cue vào pad ngay trong tab Deck.
- Cửa sổ output fullscreen màn hình thứ hai; video/ảnh/text/lyrics/lower-third.
- Group cue, crossfade, ducking, preload cue kế tiếp.
- Preflight (F9): thiếu media, thiết bị âm thanh, phím tắt trùng, màn hình
  output; phát thử 440 Hz kèm độ trễ ước tính.
- Tạo show nhanh từ thư mục media, có nút dừng khi import thư mục lớn.
- Remote điện thoại qua Wi-Fi: GO/Next/Prev/PANIC, chọn cue, QR pairing.
- Import CSV, xuất run-sheet PDF, autosave và tự mở lại show sau crash.
- UI graphite + vàng cam `#F9A524`, phẳng hoàn toàn, không gradient.
- Bộ cài Inno Setup và ZIP portable kèm VC++ runtime, chạy được trên máy sạch.

### Hạn chế đã biết

- Remote chỉ dùng trong LAN, HTTP không mã hóa, token đổi mỗi lần bật.
- Video trong cửa sổ output giải mã software trên Windows.
- macOS chưa ký/notarize; bản macOS chưa có trong release 0.1.0.
- Windows SmartScreen có thể cảnh báo vì chưa đăng ký chứng chỉ/reputation.
- GitHub Actions miễn phí từ khi repo chuyển public; release 0.1.0 được đóng gói
  thủ công trước thời điểm đó, các tag sau tự động qua workflow.

[Chưa phát hành]: https://github.com/GnasValluk/ActDeck/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/GnasValluk/ActDeck/releases/tag/v0.1.0
