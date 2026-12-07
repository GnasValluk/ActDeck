# Trạng thái dự án

Cập nhật: Phase 0 → đầu Phase 1.

## Đã xong

- [x] Khung repo Flutter + Rust workspace
- [x] Model `Show / Act / Cue / Deck / Output`
- [x] Cue engine: GO, Next, Previous, chọn cue, PANIC
- [x] State machine cue + snapshot cho UI
- [x] Auto-continue, auto-follow có delay
- [x] Lưu/mở show package `.actdeck` (JSON + media)
- [x] Mixer/fade abstraction có test
- [x] Media kind detection + waveform placeholder
- [x] Remote protocol + HTTP server skeleton
- [x] Flutter shell: cue list, deck, inspector, preview, transport
- [x] FFI bridge `flutter_rust_bridge`
- [x] CLI demo chạy show trong terminal
- [x] Build Windows desktop (Debug) chạy được
- [x] CI: Rust fmt/clippy/test + Flutter analyze/test

## Đang làm / mốc kế tiếp

- [ ] Phát audio thật (cpal/kira) + đo độ trễ GO < 50 ms
- [ ] Phát video/ảnh qua `media_kit`, cửa sổ output thứ hai fullscreen
- [ ] Preload cue kế tiếp
- [ ] Waveform thật + thumbnail
- [ ] Autosave và khôi phục show sau crash
- [ ] Remote mobile kết nối Wi-Fi/QR, WebSocket thay polling
- [ ] Đóng gói cài đặt Windows/macOS + CI release

## Quyết định kỹ thuật đã chốt

- Rust giữ trạng thái; Flutter chỉ render snapshot và gửi command.
- Engine nhận `now_ms` từ ngoài → test được bằng đồng hồ giả.
- Show package là thư mục (sau này có thể zip) để copy sang máy khác vẫn chạy.
- MVP ưu tiên Windows; mobile giai đoạn đầu chỉ làm remote.
