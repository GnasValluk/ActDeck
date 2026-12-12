# Trạng thái dự án

Cập nhật: v0.2.0 beta (logo mới, song ngữ Việt/Anh; graphite + amber-orange, không gradient).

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
- [x] Group cue: gom nhiều cue chạy cùng lúc, nhóm kết thúc theo cue dài nhất;
      thêm nhóm từ menu act hoặc sửa thành viên trong Inspector
- [x] Crossfade: cue audio mới fade nhạc cũ ra thay vì cắt; nhạc cũ vẫn phát
      trong lúc fade (trạng thái `finishing`) rồi mới dừng
- [x] Ducking: hạ nhạc nền theo mức phần trăm khi cue giọng nói đang chạy,
      tự trả lại âm lượng khi cue kết thúc
- [x] Lời bài hát: tách từng dòng, tự sáng dòng đang hát trên output và preview
- [x] Lower-third: hiện tên + nội dung chữ thành thanh dưới màn hình
- [x] Import danh sách cue từ CSV (act, tên, file, thời lượng, loại, nội dung);
      media được copy vào package, act trùng tên được gộp
- [x] Xuất run-sheet PDF cho MC/hậu đài: danh sách act, cue, loại, thời lượng,
      ghi chú; nhúng font hệ thống để in đúng tiếng Việt
- [x] Làm lại UI: nền graphite trung tính, màu chính vàng cam, bề mặt phẳng
      (không dùng gradient), chuyển động mượt cho tab/panel/cue/GO/PANIC
- [x] Trang remote dùng cùng bảng màu vàng cam, bỏ toàn bộ gradient, thêm
      chuyển động nhẹ và trạng thái kết nối rõ ràng
- [x] Cửa sổ chính dùng title bar graphite đồng bộ theme và tự thu vừa vùng
      làm việc trên màn hình co giãn (DPI 125–150%), không mở tràn mép phải
- [x] Gán cue vào deck pad, thêm/đổi tên/xóa trang deck và pad ngay trong UI
- [x] Inspector bật trigger tự GO cue kế và auto-follow sau khi cue xong, có delay
- [x] Preflight phát thử 440 Hz, hiện thiết bị và độ trễ ước tính (queue + buffer)
- [x] Wizard tạo show nhanh có nút dừng khi import thư mục lớn (giữ các cue đã nhập)
- [x] Chốt hardening remote: chỉ LAN, HTTP không mã hóa + token đổi mỗi lần bật;
      dialog pairing cảnh báo không mở cổng ra Internet
- [x] Chốt phạm vi v0.1.0: bỏ qua ký/notarize macOS và đăng ký SmartScreen
- [x] Version 0.1.0, workflow release không để lỗi macOS chặn bản Windows
- [x] Logo ActDeck mới áp dụng cho app, boot screen, About, README và bộ icon
      Windows/macOS/Android/iOS
- [x] Giao diện song ngữ Việt/Anh toàn bộ UI, hộp thoại, thông báo và remote;
      đổi ngôn ngữ trên thanh công cụ, lưu lựa chọn vào `settings.json`
- [x] Version 0.2.0+2, README/CHANGELOG cập nhật cho bản phát hành mới

## Đang làm / mốc kế tiếp

- [x] Push tag `v0.1.0`, đóng gói và phát hành Setup.exe + ZIP Windows thủ công
- [x] Chuyển repo sang public — CI (Rust, Flutter, Windows build) chạy xanh,
      Actions miễn phí; tag tiếp theo tự tạo release kèm bản macOS
- [x] Phát hành `v0.2.0` với logo mới và giao diện song ngữ Việt/Anh
- [ ] Ký/notarize bản macOS và đăng ký SmartScreen khi có chứng chỉ (sau beta)

## Hạn chế đã biết

- Video trong cửa sổ output giải mã software; hardware texture của media_kit
  không composite được trong Flutter engine thứ hai (Windows).
- Remote dùng HTTP/WebSocket không mã hóa và chỉ nên dùng trong LAN tin cậy;
  trang điều khiển chưa có service worker nên cần mạng Wi-Fi khi dùng.
- Trang remote là web (không phải app store); phù hợp MVP, app mobile native
  để Phase 3.
- Kéo thả chỉ nhận khi đang ở tab Cue list (tab Deck chưa nhận file).
- Preflight đo độ trễ ước tính từ lúc gửi lệnh đến khi nguồn phát được xếp hàng
  cộng buffer thiết bị, không đo bằng micro ngoài.
- Wizard tạo show quét cả thư mục trong một isolate; nút dừng chỉ dừng phần
  import, thao tác quét thư mục rất lớn vẫn chạy tới khi xong.
- Bản v0.1.0 được build và phát hành thủ công trước khi repo chuyển public; từ
  tag sau workflow release tự chạy. Bản macOS chưa ký/notarize nên người dùng
  phải mở bằng chuột phải → Open.
- Windows SmartScreen có thể cảnh báo bản beta chưa có chứng chỉ/reputation.
- Đổi tên show chỉ đổi tên hiển thị, không đổi tên thư mục package.
- Run-sheet PDF dùng font hệ thống (Arial/DejaVu/Liberation); máy không có font
  TrueType phù hợp sẽ báo lỗi thay vì xuất file.
- Crossfade áp dụng cho các voice audio đang phát; video/ảnh vẫn chuyển ngay.

## Checklist beta

- [x] Làm lại UI: graphite + vàng cam, phẳng hoàn toàn, animation mượt
- [x] `flutter analyze`, `flutter test` và `cargo test --workspace` sạch
- [x] Build Windows Debug thành công
- [x] Kiểm tra cục bộ SmartScreen/VC++ runtime/font trên máy dev; chưa có máy
      Windows sạch để chạy thử độc lập (chấp nhận cho beta)
- [x] Workflow release sẵn sàng; tag `v0.1.0` được đóng gói/phát hành thủ công,
      repo đã chuyển public để CI và release tự chạy từ tag sau
- [x] Repo public, community profile 100% (README, CoC, contributing, security,
      Apache-2.0, issue/PR template)
- [x] Chốt hardening remote: chỉ LAN, HTTP + token, cảnh báo trong UI
- [x] Bổ sung UI gán deck pad và bật trigger/auto-follow
- [x] Preflight phát thử audio và đo độ trễ ước tính
- [x] Thêm nút hủy khi import show nhanh thư mục lớn

## Quyết định kỹ thuật đã chốt

- Rust giữ trạng thái; Flutter chỉ render snapshot và gửi command.
- Engine nhận `now_ms` từ ngoài → test được bằng đồng hồ giả.
- Show package là thư mục (sau này có thể zip) để copy sang máy khác vẫn chạy.
- MVP ưu tiên Windows; mobile giai đoạn đầu chỉ làm remote.
- Remote chỉ dành cho LAN: HTTP không mã hóa, token ngẫu nhiên mỗi lần bật,
  không mở cổng ra Internet; HTTPS/scope chi tiết để sau beta.
- v0.1.0 bỏ qua ký/notarize macOS và đăng ký SmartScreen; hai việc này làm khi
  có chứng chỉ, không chặn bản beta.
- Soạn show đi qua engine (không sửa model từ Dart) để con trỏ, preload và
  autosave luôn nhất quán; media được copy vào package ngay khi thêm.
