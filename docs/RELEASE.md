# Đóng gói và phát hành

## Tự động bằng GitHub Actions

Workflow [`.github/workflows/release.yml`](../.github/workflows/release.yml) chạy khi
push tag `v*` (hoặc bấm **Run workflow** để chỉ build thử, không tạo release).

```powershell
git tag v0.1.0
git push origin v0.1.0
```

Kết quả trên trang Release:

| Tệp | Nội dung |
| --- | --- |
| `ActDeck-Setup-<version>-x64.exe` | Bộ cài Windows (Inno Setup), có shortcut + uninstall |
| `ActDeck-Windows-x64-<version>.zip` | Bản portable, giải nén là chạy |
| `ActDeck-macOS-<version>.zip` | `actdeck.app` cho macOS (chưa ký/notarize) |

Cả ba gói đều đã gồm Rust core (`actdeck_ffi`), Flutter engine và media_kit, nên
máy đích không cần cài Rust/Flutter.

> Bản macOS chưa có Apple Developer ID. Người dùng mở lần đầu bằng chuột phải →
> **Open**, hoặc vào System Settings → Privacy & Security để cho phép. Ký và
> notarize là việc của Phase 3 khi có tài khoản Apple. Job macOS được đánh dấu
> `continue-on-error`, nên lỗi build macOS không chặn bản Windows phát hành.

> SmartScreen có thể cảnh báo bản beta vì chưa đăng ký chứng chỉ/reputation.
> Người dùng chọn **More info → Run anyway** sau khi xác nhận nguồn tải.

> Repo đang **public** nên GitHub Actions chạy miễn phí. Nếu Actions bị chặn
> (billing/quota), vẫn có thể đóng gói/phát hành thủ công như mô tả bên dưới.
> Tag `v0.1.0` được phát hành thủ công trước khi repo chuyển public; các tag sau
> sẽ tự động tạo release.

## Build gói cài Windows trên máy

```powershell
cd app
flutter build windows --release

# Chép VC++ runtime cạnh actdeck.exe để máy sạch chạy được ngay.
..\packaging\windows\bundle_vc_runtime.ps1 -ReleaseDir "build\windows\x64\runner\Release"

# Cần Inno Setup 6: https://jrsoftware.org/isinfo.php
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" `
  /DMyAppVersion=0.1.0 `
  ..\packaging\windows\actdeck.iss
```

Kết quả: `app/build/installer/ActDeck-Setup-0.1.0-x64.exe`.

Nếu chỉ cần bản portable, nén `app/build/windows/x64/runner/Release/` thành zip.

## Kiểm tra trước khi phát hành

- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings`,
  `cargo test --workspace`
- `cd app; dart format --output=none --set-exit-if-changed lib test`,
  `flutter analyze`, `flutter test`
- Build release Windows và mở thử: tạo show nhanh từ thư mục, GO/PANIC, output
  fullscreen, remote điện thoại trong cùng Wi-Fi
- Chạy preflight (F9) trên show mẫu trước khi đóng gói
