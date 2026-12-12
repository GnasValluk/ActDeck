# Đóng góp cho ActDeck

Cảm ơn bạn muốn cải thiện ActDeck! Tài liệu này mô tả cách dựng môi trường, quy
ước code và checklist trước khi gửi pull request.

Bằng việc tham gia, bạn đồng ý tuân theo
[Quy tắc ứng xử](CODE_OF_CONDUCT.md). Lỗ hổng bảo mật xin báo riêng theo
[SECURITY.md](SECURITY.md), không mở issue công khai.

## ActDeck là gì

Soundboard + cue list + màn hình trình chiếu cho văn nghệ và concert, chạy
offline trên Windows/macOS. **Rust giữ trạng thái show** (model, cue engine,
audio, storage, remote); **Flutter chỉ render và gửi lệnh** qua
`flutter_rust_bridge`.

## Môi trường phát triển

| Công cụ | Phiên bản / ghi chú |
| --- | --- |
| Flutter | `3.41.8` stable (khớp CI) |
| Rust | stable, tối thiểu `1.85` (khớp `rust-version`) |
| Visual Studio | Build Tools có workload **Desktop development with C++** |
| Inno Setup 6 | Chỉ cần khi đóng gói installer Windows |
| flutter_rust_bridge_codegen | `2.13.0`, chỉ cần khi sửa API Rust |

Windows là nền tảng chính. macOS build được nhưng chưa ký/notarize; Linux chưa
hỗ trợ chính thức.

```powershell
# Rust workspace
cargo test --workspace
cargo run -p actdeck-cli -- demo

# Ứng dụng
cd app
flutter pub get
flutter run -d windows
```

## Cấu trúc repo

```
app/                 Flutter app + crate FFI (app/rust)
app/lib/src/ui/      widget theo khu vực: cue list, deck, inspector, preview...
app/lib/src/state/   EngineController bọc API Rust, session/autosave
app/lib/src/output/  cửa sổ output thứ hai, protocol JSON
crates/actdeck-core/ model Show/Act/Cue, engine, scheduler
crates/actdeck-audio/ mixer, fade, crossfade, ducking, thiết bị
crates/actdeck-media/ nhận diện media, probe duration, waveform
crates/actdeck-storage/ show package .actdeck, autosave
crates/actdeck-remote/ HTTP + WebSocket server và trang remote
crates/actdeck-io/   run-sheet, CSV
docs/                kiến trúc, trạng thái, protocol, phát hành
packaging/windows/   script Inno Setup + bundle VC++ runtime
```

## Quy tắc kiến trúc

1. **Rust là nguồn sự thật duy nhất.** Mọi thay đổi show (thêm/sửa/xóa
   cue, act, deck pad, transport) phải đi qua method của `Engine` rồi được Dart
   gọi qua `EngineController`. Không sửa trực tiếp model trong Dart.
2. **Snapshot là bất biến.** UI đọc `snapshot`, không giữ tham chiếu mutable.
3. **Offline-first.** Không thêm phụ thuộc mạng bắt buộc để soạn hoặc chạy show.
4. **Remote chỉ trong LAN.** HTTP không mã hóa + token đổi mỗi lần bật; đừng mở
   cổng ra Internet hay thêm tính năng hạ thấp rào cản này mà không bàn trước.
5. **UI phẳng, không gradient.** Nền graphite, accent vàng cam `#F9A524`
   (`#FFBE55` sáng, `#D9850A` đậm, chữ trên accent `#1A1203`). Dùng primitive
   trong `app/lib/src/ui/common.dart`, animation bằng Flutter có sẵn.
6. **Chữ trên giao diện là tiếng Việt**, ngắn gọn, đúng thuật ngữ sân khấu
   (cue, act, GO, PANIC, preflight...).

## Khi sửa API Rust

1. Sửa `app/rust/src/api/mod.rs` (và crate liên quan).
2. Chạy codegen **trong `app/`**:

   ```powershell
   flutter_rust_bridge_codegen generate
   ```

3. Commit cả file sinh ra: `app/lib/src/rust/**` và
   `app/rust/src/frb_generated.rs`.
4. Thêm test cho phần logic mới, tối thiểu ở crate chứa logic.

Không sửa tay file `frb_generated.*`.

## Kiểm tra trước khi gửi PR

Chạy đúng các lệnh CI đang dùng:

```powershell
# Từ thư mục gốc
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Trong app/
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build windows --debug
```

Với thay đổi đóng gói, build thêm bản release và thử cài:

```powershell
cd app
flutter build windows --release
cd ..
.\packaging\windows\bundle_vc_runtime.ps1 -ReleaseDir "app\build\windows\x64\runner\Release"
& "D:\data\Inno Setup 6\ISCC.exe" /DMyAppVersion=0.1.0 packaging\windows\actdeck.iss
```

## Kiểm thử

- **Rust**: test engine/scheduler/mixer/storage là bắt buộc cho logic mới. Đặt
  trong `#[cfg(test)]` cùng module hoặc `tests/` của crate.
- **Dart**: test hàm thuần (format, preflight, protocol, thumbnail). Widget test
  nên nhẹ, không phụ thuộc file media thật.
- Fixture media để ở `fixtures/` và giữ dung lượng nhỏ; không commit file show
  `.actdeck` hay media lớn.

## Commit và pull request

- Commit nhỏ, tập trung một thay đổi; tiêu đề tiếng Anh dạng mệnh lệnh
  (`Fix deck header overflow`, `Add audio test tone`).
- Nêu rõ trong PR: vấn đề, cách làm, cách kiểm tra, ảnh/GIF nếu đổi UI.
- Cập nhật tài liệu liên quan: `README.md`, `docs/STATUS.md`,
  `docs/RELEASE.md`, `CHANGELOG.md` khi hành vi hoặc phạm vi thay đổi.
- Không commit `plan.md`, `Agent.md`, file nháp, `target/`, `build/` hay media
  tạo ra khi thử nghiệm (đã có trong `.gitignore`).

## Xử lý sự cố

### Windows symlink

Nếu `flutter pub get` hoặc build báo không tạo được symlink cho plugin:

1. Bật **Developer Mode**: Settings → System → For developers → **Developer Mode**.
2. Hoặc mở terminal bằng quyền Administrator rồi chạy lại.
3. Hoặc tạo junction thủ công. Các liên kết cần có nằm trong
   `app\windows\flutter\ephemeral\.plugin_symlinks`, mỗi liên kết trỏ tới thư mục
   package tương ứng trong pub cache
   (`%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\<package>-<version>`):

   ```bat
   mklink /J .plugin_symlinks\media_kit_video "%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\media_kit_video-1.x.y\windows"
   ```

   Tên và đường dẫn con tuỳ plugin; xem thông báo lỗi để biết cặp nguồn/đích.

Nếu vẫn lỗi, xoá `app\windows\flutter\ephemeral` rồi chạy `flutter pub get` lại.

## Báo lỗi / đề xuất

Mở issue kèm:

- phiên bản ActDeck (trong Settings/About hoặc tên file Setup),
- Windows/macOS + phiên bản,
- bước tái hiện, hành vi mong đợi và thực tế,
- log nếu có (chạy `actdeck.exe` từ terminal để thấy log Rust).

Câu hỏi sử dụng hoặc thảo luận thiết kế cũng có thể mở issue với nhãn phù hợp.

## Giấy phép

Khi gửi đóng góp, bạn đồng ý cấp phép theo [Apache License 2.0](LICENSE), đúng
như Điều 5 của giấy phép.
