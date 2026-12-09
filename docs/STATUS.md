# Trạng thái dự án

Cập nhật: cuối Phase 1 (MVP) + soạn show, kéo thả media và preflight trong app.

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
- [x] Phát audio thật bằng rodio (cpal + symphonia), thread riêng, fade in/out
- [x] Đo độ trễ GO → audio và buffer thiết bị, hiển thị trong UI
- [x] Probe duration thật từ file audio/video và đồng bộ progress bar
- [x] Cửa sổ output thứ hai fullscreen (`desktop_multi_window` + `media_kit`)
- [x] Output phát video/ảnh/text; preview hiển thị ảnh thật
- [x] Chọn đúng cue ra sân khấu (video/ảnh/text mới nhất thay vì nhạc nền)
- [x] Mở/đóng output bằng nút hoặc `Ctrl+Shift+O`
- [x] Chọn màn hình output trong top bar; lưu index + display id vào show
- [x] Preload cue audio kế tiếp vào RAM; GO không phải mở file/khởi tạo decoder
- [x] Waveform thật từ mẫu audio, cache theo cue và hiển thị trong preview
- [x] Lưu show tự copy media; autosave 5 giây và tự mở lại show sau crash
- [x] Thumbnail video + filmstrip trong preview (poster + 6 frame, cache theo path)
- [x] Remote điện thoại qua Wi-Fi: bật/tắt trong app, QR + link có token,
      trang web điều khiển (GO/Next/Prev/PANIC, chọn cue), WebSocket đẩy state
- [x] Test end-to-end cho remote: HTTP API, xác thực token, WebSocket, pump
- [x] Tạo show mới (1 act trống), thêm/đổi tên/xóa act ngay trong app
- [x] Thêm media bằng hộp chọn file: tự nhận audio/video/ảnh/chữ, probe duration,
      copy file vào `media/` của package (không phá file gốc)
- [x] Sửa cue trong Inspector: tên, âm lượng, fade in/out, trim start/end, lặp,
      ghi chú, nội dung chữ, phím tắt F1–F8; xóa cue có xác nhận
- [x] Mọi thay đổi đi qua engine rồi autosave; con trỏ và cue đang chạy được giữ
      đúng khi thêm/xóa cue hoặc act
- [x] Kéo thả media từ ngoài vào cue list: thả vào act nào thì cue vào act đó,
      thả cả thư mục thì quét audio/video/ảnh/chữ bên trong, có overlay báo đích
- [x] Preflight (F9): thiếu file media, thiết bị âm thanh, phím tắt trùng,
      cue chữ trống, màn hình output chưa chọn/không còn kết nối
- [x] Wizard tạo show nhanh từ một thư mục media: quét file, tách act theo
      thư mục con, sắp xếp tự nhiên và import hàng loạt vào package
- [x] Đóng gói release: script Inno Setup (`packaging/windows/actdeck.iss`) và
      workflow GitHub Actions tạo Setup.exe + ZIP Windows + ZIP macOS khi push tag
- [x] Tạo cue Chờ / Chữ / Ghi chú / Dừng trong menu act; Inspector sửa được
      thời lượng cue chờ/chữ/ảnh và ẩn các trường âm thanh không áp dụng

## Đang làm / mốc kế tiếp

- [ ] Chạy thử workflow release bằng tag đầu tiên; ký/notarize bản macOS
- [ ] Lời bài hát/lower-third nâng cao, Group cue, crossfade, ducking (Phase 2)

## Hạn chế đã biết

- Video trong cửa sổ output giải mã software; hardware texture của media_kit
  không composite được trong Flutter engine thứ hai (Windows).
- Remote dùng HTTP/WebSocket không mã hóa (chỉ trong LAN); trang điều khiển
  chưa có service worker nên cần mạng Wi-Fi khi dùng.
- Trang remote là web (không phải app store); phù hợp MVP, app mobile native
  để Phase 3.
- Chưa sửa trigger/auto-follow hay gán deck pad trong UI (dùng file show hoặc code).
- Kéo thả chỉ nhận khi đang ở tab Cue list (tab Deck chưa nhận file).
- Preflight kiểm tra file/thiết bị/danh sách màn hình, chưa phát thử tiếng hoặc
  đo độ trễ thực tế trên máy.
- Wizard tạo show quét cả thư mục và import lần lượt từng file; thư mục rất lớn
  sẽ mất vài giây, chưa có nút dừng giữa chừng.
- Workflow release chưa chạy thật trên GitHub; bản macOS chưa ký/notarize nên
  người dùng phải mở bằng chuột phải → Open ở lần đầu.
- Đổi tên show chỉ đổi tên hiển thị, không đổi tên thư mục package.

## Quyết định kỹ thuật đã chốt

- Rust giữ trạng thái; Flutter chỉ render snapshot và gửi command.
- Engine nhận `now_ms` từ ngoài → test được bằng đồng hồ giả.
- Show package là thư mục (sau này có thể zip) để copy sang máy khác vẫn chạy.
- MVP ưu tiên Windows; mobile giai đoạn đầu chỉ làm remote.
- Soạn show đi qua engine (không sửa model từ Dart) để con trỏ, preload và
  autosave luôn nhất quán; media được copy vào package ngay khi thêm.
