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

## Crate

| Crate | Trách nhiệm |
| --- | --- |
| `actdeck-core` | Model, cue state machine, scheduler, snapshot |
| `actdeck-audio` | Mixer, fade envelope, trait backend âm thanh |
| `actdeck-media` | Nhận diện loại media, probe metadata, waveform |
| `actdeck-storage` | Đọc/ghi show package, atomic save |
| `actdeck-remote` | Command/state protocol, HTTP server |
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
