# Agent.md — Ghi chú cho AI agent / contributor

> Đọc file này trước khi sửa code. Đây là "nguồn sự thật" ngắn gọn về quy ước dự án.
> Kế hoạch chi tiết (`plan.md`) là **file local-only**, không được commit lên repo.

## Dự án là gì?

**ActDeck** — phần mềm điều khiển nhạc, hình, video cho văn nghệ và concert.
Mục tiêu: soundboard + cue list + màn hình trình chiếu trong một app dễ dùng,
ổn định trên sân khấu, offline-first.

- **UI:** Flutter (desktop ưu tiên Windows/macOS, mobile làm remote).
- **Core:** Rust — là nguồn sự thật của trạng thái show.
- **Cầu nối:** `flutter_rust_bridge` (FFI).
- **Lưu trữ:** show package `.actdeck` (thư mục gồm `show.json` + `media/`).

## Cấu trúc repo

```
app/                 Flutter app (desktop + mobile)
  lib/               UI, features, bridge generated code
  rust/              crate FFI do flutter_rust_bridge sinh ra
crates/
  actdeck-core/      model, cue engine, scheduler, state
  actdeck-audio/     mixer, fade, backend abstraction + rodio playback thread
  actdeck-media/     nhận diện media, probe duration, waveform (dần)
  actdeck-storage/   lưu/mở show package
  actdeck-remote/    protocol + WebSocket server cho remote
  actdeck-io/        MIDI/OSC/HTTP (skeleton)
docs/                kiến trúc, hướng dẫn dev
```

## Nguyên tắc bất di bất dịch

1. **Rust giữ trạng thái show.** Flutter chỉ gửi command và render snapshot.
   Không cài logic cue/transport quan trọng vào Dart.
2. **Đồng hồ đơn điệu (monotonic).** Không dùng timer UI để quyết định thời điểm phát.
   Engine nhận `now_ms` từ ngoài để test được với đồng hồ giả.
3. **Không chặn UI / audio thread.** Không cấp phát bộ nhớ trong callback realtime.
4. **PANIC luôn hoạt động.** Mọi thay đổi không được làm mất nút dừng khẩn cấp.
5. **Offline-first.** Không thêm phụ thuộc mạng bắt buộc khi chạy show.
6. **MVP gọn.** Tính năng nâng cao để sau; không "vMix hóa" phạm vi.

## Quy ước code

- Rust: `cargo fmt`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo test --workspace`.
- Dart: `dart format lib test`, `flutter analyze`, `flutter test`.
- Tên crate: `actdeck-*`. Tên Dart package: `actdeck`.
- Riêng crate FFI ở `app/rust` phải tên **`actdeck_ffi`** (gạch dưới, không gạch nối):
  cargokit tìm artifact theo tên package; `actdeck-ffi` sẽ không khớp `actdeck_ffi.dll`.
- ID trong model dùng `String` (UUID) để dễ serialize và đi qua FFI.
- Thời lượng/giây dùng `f64`; thời điểm trong engine dùng `u32` ms tương đối từ lúc khởi động.
- Mọi command engine trả về `Snapshot` mới để UI cập nhật một lần.
- Lỗi storage/FFI trả `Result<_, String>` (message thân thiện, không lộ panic).

## Lệnh thường dùng

```powershell
# Rust
cargo test --workspace
cargo run -p actdeck-cli -- demo

# Flutter
cd app
flutter pub get
flutter run -d windows
flutter analyze
flutter test
```

Sinh lại cầu nối FFI sau khi đổi API trong `app/rust/src/api/mod.rs`:

```powershell
cd app
flutter_rust_bridge_codegen generate
```

## Windows & plugin symlink

Flutter tạo symlink cho plugin khi build Windows. Nếu máy không bật Developer Mode
và terminal không có quyền Administrator, build sẽ báo:

```text
Building with plugins requires symlink support.
```

Cách xử lý tạm (chạy trong `app/`, sau `flutter pub get` và trước khi build):

```powershell
$json = Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json
foreach ($platform in @('windows', 'linux')) {
  $dir = Join-Path (Get-Location) "$platform\flutter\ephemeral\.plugin_symlinks"
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  foreach ($plugin in $json.plugins.$platform) {
    $link = Join-Path $dir $plugin.name
    $target = $plugin.path.TrimEnd('\')
    if (Test-Path $link) { cmd /c rmdir $link }
    New-Item -ItemType Junction -Path $link -Target $target | Out-Null
  }
}
```

Phải tạo junction cho **mọi** plugin của cả `windows` và `linux` (Flutter xử lý
cả hai thư mục nếu tồn tại), không chỉ `actdeck_ffi`. Khi `pubspec.yaml` thay đổi,
`flutter pub get` có thể xoá junction; chạy lại đoạn trên. Cách chuẩn vẫn là bật
Developer Mode.

## Việc cần làm / trạng thái

Xem `docs/STATUS.md`. Cập nhật file đó khi hoàn thành mốc lớn.

## KHÔNG commit

- `plan.md` và mọi file kế hoạch local (`plan-*.md`, `planning/`).
- `scratch/`, `tmp/`, file nháp, log, `.env`.
- Build output (`target/`, `build/`, `.dart_tool/`).
- File show/media sinh ra khi test (trừ fixture có chủ đích).

Nếu cần ghi chú tạm: tạo trong `scratch/` (đã gitignore) hoặc dùng `plan.md`.
