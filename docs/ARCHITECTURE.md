# Kiến trúc

## Nguyên tắc

Rust là **nguồn sự thật** của trạng thái show. Flutter chỉ gửi command và render
snapshot. Nhờ vậy engine có thể chạy headless (CLI, test, remote) và UI không thể
làm hỏng timing.

```
Flutter UI ──command──▶ FFI (flutter_rust_bridge) ──▶ actdeck-core::Engine
     ▲                                                      │
     └──────────────── Snapshot ◀──────────────────────────┘
```

## Luồng một lần bấm GO

1. Flutter gọi `go()` qua FFI.
2. FFI lấy `now_ms()` (monotonic, tương đối từ lúc app khởi động) và gọi
   `Engine::go(now_ms)`.
3. Engine chạy cue ở con trỏ, chuyển state sang `Playing`, tính `ends_at`,
   đặt cue kế tiếp thành `Ready`, tăng con trỏ.
4. Nếu cue có auto-continue/auto-follow, engine đặt `pending_auto`.
5. FFI trả `SnapshotView`; Flutter render lại một lần.

UI gọi `tick()` định kỳ (~200 ms) để engine kết thúc cue, kích hoạt auto cue và
cập nhật thời gian còn lại.

## Lưu show và autosave

- `show.json` được ghi atomic (temp + rename); media đi kèm trong `media/`.
- Lưu sang thư mục mới sẽ copy các file media còn thiếu từ package hiện tại
  (hoặc thư mục làm việc khi đang chạy demo), nên package mới chạy được ngay.
- Flutter ghi `%APPDATA%\ActDeck\session.json` (hoặc `~/.config/ActDeck`) mỗi
  khi lưu/mở show. Lần khởi động sau tự mở lại show đó — đây là cơ chế khôi
  phục sau crash.
- Sau mỗi thay đổi nội dung show, controller bật cờ dirty; timer 5 giây gọi
  `saveShow` qua đúng hàng đợi command (không chen giữa GO/PANIC).
- Khi chưa lưu lần nào (đang chạy demo) thì không autosave; demo luôn tái tạo được.

## Soạn show (authoring)

```
Flutter (Inspector / nút +) ──FFI──▶ Engine (show + cursor + runtime)
                                        │
                          ShowPackage::import_media ──▶ <show>/media/
                                        │
                                   autosave 5 s
```

- Mọi thao tác soạn show đi qua `Engine` (`new_show`, `add_act`, `import_media`,
  `update_cue`, `delete_cue`, `delete_act`…), không sửa `Show` từ Dart. Nhờ vậy
  `locations` (thứ tự GO), con trỏ, runtime và preload được cập nhật cùng lúc.
- `resync_locations` giữ con trỏ theo **cue id**: thêm cue trước/giữa không làm
  nhảy cue kế tiếp; xóa cue đang chọn thì con trỏ rơi về cue kế bên. Xóa cue
  đang chạy sẽ bỏ runtime của nó, `sync_audio` thấy vậy và dừng voice.
- Thêm media: `ShowPackage::import_media` copy file vào `media/` (trùng tên thì
  thêm hậu tố) rồi trả đường dẫn tương đối; duration được probe từ file nguồn
  trước khi copy. File `.txt`/`.srt` được đọc vào `params.text` để hiện chữ.
- Khi chưa có package trên đĩa (demo), lần thêm media đầu tiên mở hộp thoại tạo
  show: `new_show(name, path)` tạo `show.json` + `media/`, từ chối ghi đè thư
  mục đã có show.
- Sửa cue trong Inspector ghi đè một `CueEditView` (tên, volume, fade, trim,
  lặp, ghi chú, chữ, hotkey). Trim `end` làm duration suy ra từ trim; hotkey
  F1–F8 được đăng ký thành shortcut toàn cục (pad của Deck vẫn được ưu tiên).
- Sau mỗi thay đổi controller bật cờ dirty; autosave 5 giây ghi `show.json`.

## Remote điện thoại

```
Điện thoại ──HTTP/WebSocket (LAN)──▶ axum server (thread + tokio riêng)
   ▲                                      │
   │  RemoteState (đẩy khi state đổi)     │ RemoteCommand
   └──────────────────────────────────────┘
                                          ▼
                     thread actdeck-remote-cmd ──▶ engine + audio
```

- `actdeck-remote::spawn` bind socket **trước** rồi mới chạy axum; lỗi cổng bận
  trả về ngay cho UI. Tắt remote gửi tín hiệu shutdown, đóng các phiên WebSocket
  rồi mới nhả cổng.
- FFI giữ `RemoteHub` + `RemoteServer`. Một thread riêng nhận lệnh từ điện thoại
  qua `broadcast` và áp vào **cùng** engine singleton với UI (kèm `sync_audio`,
  preload, probe duration), nên hai đường điều khiển không lệch nhau.
- Sau mỗi command (UI hoặc remote), engine được mirror thành `RemoteState`
  (cue phẳng kèm act/state/progress, thời gian làm tròn 0.5 giây) và publish;
  state trùng thì không gửi, nên tick 5 Hz không tạo spam.
- Trang điều khiển là HTML nhúng (`include_str!`), không asset ngoài, chạy được
  offline trong LAN; token nằm trong query/QR và `localStorage` của điện thoại.
- Lock order cố định: **engine → remote**; không có đường nào lấy ngược lại.

## Audio

`actdeck-audio` mở thiết bị mặc định trên một thread riêng (`actdeck-audio`) và
giữ `rodio` mixer/player ở đó. UI thread chỉ gửi lệnh nhỏ qua `mpsc`:

```
FFI ──Play/Stop/Retain/FadeOutAll──▶ audio thread ──▶ cpal
 │                                        │
 └──────────── AudioStatus ◀──────────────┘
```

- `Retain` dừng các voice không còn trong `Engine::playing_ids()`.
- PANIC gửi `FadeOutAll` theo `panic_fade_sec`; lúc panic đang bật thì FFI không
  `Retain` để fade không bị cắt.
- Duration thật lấy từ `actdeck_media::probe_duration` (symphonia) rồi ghi vào
  engine bằng `set_playing_duration`, nên progress bar khớp với tiếng/video.
  Video dùng chung hàm này; container MP4 chỉ có track hình vẫn trả duration.
- Cue audio kế tiếp được decode sẵn vào RAM trên thread `actdeck-preload` ngay
  khi con trỏ đổi. GO dùng lại buffer (`MemorySource`) nên không mở file hay
  khởi tạo decoder trên đường tới loa.
- Waveform: FFI gọi `actdeck_audio::waveform` (decode → gộp peak theo bucket,
  chuẩn hoá 0..1) một lần cho mỗi `path|buckets`; Flutter cache theo cue id và
  vẽ ngay khi có kết quả. Lúc chưa có dữ liệu thì dùng waveform placeholder.
- Callback realtime không cấp phát bộ nhớ; decode/seek chạy trên audio thread.

## Cửa sổ output

Output là một Flutter engine riêng do `desktop_multi_window` tạo, nên nó có
plugin registry riêng (`windows/runner/flutter_window.cpp` đăng ký plugin cho
mọi cửa sổ con).

```
Operator window ──WindowMethodChannel "actdeck/output"──▶ Output window
   (Rust snapshot)        (chỉ gửi khi cue đổi)            media_kit / Image.file
```

- Operator gửi `OutputFrame` (kind, media path, state, color, volume…).
- Operator tự chọn **stage cue**: cue hình/video/text mới bắt đầu nhất; audio chỉ
  là fallback khi không có cue hình nào đang chạy. Nhờ vậy nhạc nền không che video.
- Output tự fullscreen trên màn hình phụ (`screen_retriever` + `window_manager`).
- Video dùng `media_kit`; ảnh dùng `Image.file`; text/audio có layout riêng.
- Video trong cửa sổ output giải mã bằng **software** (`enableHardwareAcceleration:
  false`): texture ANGLE phần cứng không composite được trong Flutter engine thứ
  hai trên Windows (cửa sổ đen). Một clip 1080p vẫn chạy mượt; tối ưu sau.
- Cửa sổ đóng thì manager tự phát hiện qua `onWindowsChanged` và cho mở lại.

## Thumbnail video trong preview

```
PreviewPanel ──ensure(path)──▶ VideoThumbnailStore ──▶ Player (libmpv, software)
                                        │
                              screenshot-raw (JPEG)
                                        ▼
                       poster + 6 frame ──▶ Image.memory (cacheWidth)
```

- Store dùng một `Player`/`VideoController` riêng, tách khỏi player của output,
  và sinh thumbnail tuần tự để không mở nhiều decoder cùng lúc.
- libmpv chỉ render khi video texture được composite; `VideoThumbnailHost` giữ
  một texture 1×1 dưới nền Scaffold đục, nên `screenshot-raw` luôn có frame.
- Mỗi clip: mở, chờ duration (fallback duration của cue), chờ frame đầu, pause,
  rồi seek tới các vị trí 5%..95% và chụp JPEG. Kết quả cache theo path (tối đa
  12 clip) và dùng chung cho poster lẫn filmstrip.
- Preview hiển thị poster khi standby hoặc đang chạy; filmstrip tô frame gần
  progress hiện tại. Ảnh được decode ở `cacheWidth` 640/160 để giảm bộ nhớ.

## Crate

| Crate | Trách nhiệm |
| --- | --- |
| `actdeck-core` | Model, cue state machine, scheduler, snapshot |
| `actdeck-audio` | Mixer, fade envelope, rodio playback thread, waveform, audio status |
| `actdeck-media` | Nhận diện loại media, probe duration audio/video |
| `actdeck-storage` | Đọc/ghi show package, atomic save |
| `actdeck-remote` | Command/state protocol, HTTP API + WebSocket server, trang remote |
| `actdeck-io` | MIDI/OSC mapping (skeleton) |
| `actdeck-cli` | Chạy demo show trong terminal |
| `app/rust` (`actdeck_ffi`) | API cho Flutter, giữ engine singleton |

## Thời gian

- Engine **không đọc đồng hồ hệ thống**. Mọi method nhận `now_ms: u32`.
- `u32` ms tương đối đủ cho ~49 ngày chạy liên tục; tránh BigInt khi qua FFI.
- Test dùng thời gian giả: gọi `tick(now)` với các mốc chính xác.

## Trạng thái cue

```
Idle → Ready → Playing → Finishing → Done
                │  ▲
                └──┘ (pause/resume — mốc sau)
```

- Chỉ cue ở con trỏ được `Ready` (preload/preview).
- Cue `Done` có thể chọn lại và chạy lại.
- `PANIC` dừng mọi cue đang chạy; trạng thái panic tự hết sau 2 giây.

## Show package

```
MyShow.actdeck/
├─ show.json      # model Show (versioned)
└─ media/         # file media được gom vào khi lưu
```

Ghi atomic: ghi `show.json.tmp` rồi rename. Copy nguyên thư mục sang máy khác là chạy.

## FFI

- API nằm ở `app/rust/src/api/mod.rs`.
- Sau khi sửa API: `cd app && flutter_rust_bridge_codegen generate`.
- DTO (`SnapshotView`, `CueView`…) nằm trong `api/mod.rs` để FRB sinh code Dart.
- Không expose `Engine` opaque ra Dart ở giai đoạn này; dùng engine singleton +
  command/snapshot để API nhỏ và dễ test.
