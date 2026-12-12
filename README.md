# ActDeck

<p align="center">
  <img src="app/assets/branding/actdeck-logo.png" alt="ActDeck logo" width="360">
</p>

[![CI](https://github.com/GnasValluk/ActDeck/actions/workflows/ci.yml/badge.svg?style=flat-square)](https://github.com/GnasValluk/ActDeck/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/GnasValluk/ActDeck?style=flat-square)](https://github.com/GnasValluk/ActDeck/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue?style=flat-square)](LICENSE)

**Soundboard + cue list + màn hình trình chiếu cho văn nghệ và concert.**

ActDeck giúp bạn kéo nhạc/hình/video vào, xếp thành kịch bản, bấm **GO** là chạy —
giống QLab/vMix nhưng gọn và dễ hơn cho người không chuyên kỹ thuật.

> **English:** ActDeck is an offline-first soundboard, cue list and output screen
> for live shows and concerts. Drop in music, images and video, arrange them into
> a running order, then press **GO**. The interface is fully bilingual
> (Vietnamese/English) and the language can be switched at any time.

- **UI:** Flutter (Windows/macOS ưu tiên, mobile làm remote)
- **Ngôn ngữ:** song ngữ Việt/Anh, đổi ngay trên thanh công cụ và ghi nhớ lựa chọn
- **Core:** Rust — nguồn sự thật duy nhất của trạng thái show
- **Cầu nối:** `flutter_rust_bridge`
- **Offline-first**, không cần mạng khi chạy show

> Trạng thái hiện tại: **v0.2.0 beta**, UI đã được làm lại theo phong cách
> graphite + vàng cam, phẳng hoàn toàn (không gradient), logo mới và giao diện
> song ngữ Việt/Anh. Đã có Rust cue engine có test, soạn show ngay trong app,
> phát audio/video/ảnh thật, output fullscreen, remote điện thoại qua Wi-Fi,
> group/crossfade/ducking, lyrics + lower-third, import CSV và xuất run-sheet
> PDF. Xem [`docs/STATUS.md`](docs/STATUS.md).

## Tính năng đã có

- Show → Act → Cue, cue list chạy bằng GO / Next / Prev
- Tạo show mới, thêm/đổi tên/xóa act, thêm media bằng hộp chọn file hoặc
  **kéo thả từ ngoài vào cue list** (thả vào act nào thì thêm vào act đó; thả cả
  thư mục sẽ quét media bên trong), tự nhận audio/video/ảnh/chữ và copy vào package
- Inspector sửa tên, âm lượng, fade, trim, lặp, ghi chú, phím tắt, trigger và
  auto-follow; xóa cue
- Cue engine state machine: `Idle → Ready → Playing → Done`
- Auto-continue & auto-follow (có delay), PANIC dừng tất cả
- Deck pad: thêm trang, gán cue vào pad, sửa/xóa pad ngay trong tab Deck
- Chọn thiết bị output, output fullscreen màn hình thứ hai
- Phát audio thật (fade, trim, volume, preload) + video/ảnh/text ra projector
- Waveform, thumbnail video, autosave và tự mở lại show sau crash
- **Remote điện thoại** qua Wi-Fi: quét QR là bấm được GO/Next/Prev/PANIC,
  xem và chọn cue — không cần cài app, có WebSocket đẩy trạng thái. Remote chỉ
  dành cho LAN tin cậy, dùng HTTP không mã hóa và mã kết nối đổi mỗi lần bật.
- **Preflight** (F9): kiểm tra thiếu file media, thiết bị âm thanh, phím tắt
  trùng, cue chữ trống và màn hình output; có nút **phát thử 440 Hz** kèm độ
  trễ ước tính của thiết bị.
- **Tạo show nhanh** từ một thư mục: quét media, mỗi thư mục con thành một act,
  xếp cue theo thứ tự tự nhiên (2 trước 10) rồi copy vào package; có nút dừng
  khi thư mục quá lớn.
- Tạo cue **Chờ / Chữ / Ghi chú / Dừng** trong menu act; sửa thời lượng cue
  chờ/chữ/ảnh trực tiếp trong Inspector
- **Group cue** chạy nhiều cue cùng lúc, **crossfade** và **ducking** cho audio
- **Lời bài hát** tự sáng dòng đang hát và **lower-third** dạng thanh dưới màn hình
- **Import CSV** danh sách cue và **xuất run-sheet PDF** cho MC/hậu đài
- Lưu/mở show package `.actdeck` (`show.json` + `media/`)
- Flutter UI: cue list, deck, inspector, preview, transport bar, Edit/Show mode;
  giao diện graphite + vàng cam, phẳng, animation mượt, không dùng gradient
- **Song ngữ Việt/Anh** toàn bộ giao diện, gồm cả hộp thoại và thông báo; nút
  đổi ngôn ngữ trên thanh công cụ, lựa chọn được lưu vào `settings.json`
- Logo ActDeck mới áp dụng cho cửa sổ app, màn hình khởi động, About, README và
  icon Windows/macOS/Android/iOS
- Rust unit/integration test cho engine, storage, audio fade, media, remote

## Cài đặt & chạy

Yêu cầu: Flutter 3.41+, Rust 1.85+, Visual Studio Build Tools (Windows).

> **Windows:** Flutter cần quyền tạo symlink cho plugin. Bật **Developer Mode**
> (Settings → System → For developers) hoặc dùng terminal có quyền Administrator.
> Nếu không bật được, xem mục xử lý sự cố trong
> [`CONTRIBUTING.md`](CONTRIBUTING.md#windows-symlink).

```powershell
# Rust core
cargo test --workspace
cargo run -p actdeck-cli -- demo

# Flutter app
cd app
flutter pub get
flutter run -d windows
flutter build windows --debug
```

Bản phát hành (Setup.exe Windows, ZIP portable, macOS .app) được tạo tự động khi
push tag `v*`; repo public nên Actions chạy miễn phí. Xem
[`docs/RELEASE.md`](docs/RELEASE.md) để build/phát hành thủ công.

### Tải v0.2.0

Bản v0.2.0 đã phát hành tại
[github.com/GnasValluk/ActDeck/releases/tag/v0.2.0](https://github.com/GnasValluk/ActDeck/releases/tag/v0.2.0).
Tải:

- `ActDeck-Setup-0.2.0-x64.exe` — bản cài đặt cho Windows (khuyên dùng)
- `ActDeck-Windows-x64-0.2.0.zip` — bản portable, giải nén và chạy `actdeck.exe`
- `SHA256SUMS-0.2.0.txt` — mã kiểm tra tải xuống

Bản macOS chưa có trong release này: job macOS trong workflow vẫn chạy nhưng
bản build chưa ký/notarize và đang lỗi liên kết audio trên CI, sẽ bổ sung khi
ổn định.

Windows SmartScreen có thể cảnh báo vì bản beta chưa đăng ký chứng chỉ; chọn
**More info → Run anyway** sau khi đã kiểm tra nguồn tải.

## Cấu trúc

```
app/                 Flutter app + crate FFI (app/rust)
crates/
  actdeck-core/      model, cue engine, scheduler/state
  actdeck-audio/     mixer, fade, backend abstraction
  actdeck-media/     nhận diện media, probe, waveform
  actdeck-storage/   lưu/mở show package
  actdeck-remote/    protocol + HTTP server cho remote
  actdeck-io/        MIDI/OSC skeleton
  actdeck-cli/       chạy show demo trong terminal
docs/                kiến trúc, trạng thái, protocol
```

## Cộng đồng

- [`CONTRIBUTING.md`](CONTRIBUTING.md) — dựng môi trường, quy ước code, checklist
  trước khi gửi PR
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) — quy tắc ứng xử
- [`SECURITY.md`](SECURITY.md) — báo lỗ hổng riêng tư
- [`CHANGELOG.md`](CHANGELOG.md) — thay đổi theo phiên bản

Kế hoạch phát triển và ghi chú nội bộ là file local-only, không có trong repo.

## Giấy phép

Apache License 2.0 — xem [`LICENSE`](LICENSE).
