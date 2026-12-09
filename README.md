# ActDeck

**Soundboard + cue list + màn hình trình chiếu cho văn nghệ và concert.**

ActDeck giúp bạn kéo nhạc/hình/video vào, xếp thành kịch bản, bấm **GO** là chạy —
giống QLab/vMix nhưng gọn và dễ hơn cho người không chuyên kỹ thuật.

- **UI:** Flutter (Windows/macOS ưu tiên, mobile làm remote)
- **Core:** Rust — nguồn sự thật duy nhất của trạng thái show
- **Cầu nối:** `flutter_rust_bridge`
- **Offline-first**, không cần mạng khi chạy show

> Trạng thái hiện tại: **cuối Phase 1 (MVP)**. Đã có Rust cue engine có test, soạn
> show ngay trong app, phát audio/video/ảnh thật, output fullscreen và remote
> điện thoại qua Wi-Fi. Xem [`docs/STATUS.md`](docs/STATUS.md).

## Tính năng đã có

- Show → Act → Cue, cue list chạy bằng GO / Next / Prev
- Tạo show mới, thêm/đổi tên/xóa act, thêm media bằng hộp chọn file hoặc
  **kéo thả từ ngoài vào cue list** (thả vào act nào thì thêm vào act đó; thả cả
  thư mục sẽ quét media bên trong), tự nhận audio/video/ảnh/chữ và copy vào package
- Inspector sửa tên, âm lượng, fade, trim, lặp, ghi chú, phím tắt; xóa cue
- Cue engine state machine: `Idle → Ready → Playing → Done`
- Auto-continue & auto-follow (có delay), PANIC dừng tất cả
- Deck pad, chọn thiết bị output, output fullscreen màn hình thứ hai
- Phát audio thật (fade, trim, volume, preload) + video/ảnh/text ra projector
- Waveform, thumbnail video, autosave và tự mở lại show sau crash
- **Remote điện thoại** qua Wi-Fi: quét QR là bấm được GO/Next/Prev/PANIC,
  xem và chọn cue — không cần cài app, có WebSocket đẩy trạng thái
- **Preflight** (F9): kiểm tra thiếu file media, thiết bị âm thanh, phím tắt
  trùng, cue chữ trống và màn hình output trước khi chạy show
- **Tạo show nhanh** từ một thư mục: quét media, mỗi thư mục con thành một act,
  xếp cue theo thứ tự tự nhiên (2 trước 10) rồi copy vào package
- Tạo cue **Chờ / Chữ / Ghi chú / Dừng** trong menu act; sửa thời lượng cue
  chờ/chữ/ảnh trực tiếp trong Inspector
- Lưu/mở show package `.actdeck` (`show.json` + `media/`)
- Flutter UI: cue list, deck, inspector, preview, transport bar, Edit/Show mode
- Rust unit/integration test cho engine, storage, audio fade, media, remote

## Cài đặt & chạy

Yêu cầu: Flutter 3.41+, Rust 1.85+, Visual Studio Build Tools (Windows).

> **Windows:** Flutter cần quyền tạo symlink cho plugin. Bật **Developer Mode**
> (Settings → System → For developers) hoặc dùng terminal có quyền Administrator.
> Nếu không bật được, xem cách tạo junction thủ công trong [`Agent.md`](Agent.md).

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
push tag `v*`; xem [`docs/RELEASE.md`](docs/RELEASE.md) để build thủ công.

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

## Ghi chú cho contributor

Đọc [`Agent.md`](Agent.md) trước khi sửa code. File kế hoạch (`plan.md`) và các file
nháp là **local-only**, không commit (đã nằm trong `.gitignore`).

## Giấy phép

MIT — xem [`LICENSE`](LICENSE).
