# Remote điện thoại

Điện thoại/tablet kết nối cùng Wi-Fi với máy chạy show, mở địa chỉ ActDeck hiển
thị (hoặc quét QR) là điều khiển được ngay. Không cần cài app: ActDeck phục vụ
một trang web nhỏ, tối ưu cho màn hình điện thoại.

## Bật remote

1. Trên desktop bấm **Remote** (góc phải top bar) hoặc `Ctrl+Shift+R`.
2. Bấm **Bật remote**. ActDeck mở cổng `8787` (nếu bận thì dùng cổng trống) và
   sinh mã kết nối mới cho phiên này.
3. Điện thoại quét QR, hoặc mở link `http://<ip-máy-tính>:8787/?token=<mã>`.

- Mỗi lần bật là một mã mới; tắt remote là đóng cổng và ngắt mọi điện thoại.
- Chỉ dùng trong LAN. Không mở cổng ra Internet, không có mDNS/UPnP.
- Nếu Windows Firewall hỏi, cho phép ActDeck trên mạng riêng (Private).

## Trang điều khiển

- **GO / Trước / Sau / PANIC** — cùng hành vi với desktop.
- Hiển thị cue tiếp theo, act, thời lượng và sự kiện gần nhất.
- Danh sách cue: chạm để chọn cue (đưa con trỏ về đó), rồi bấm GO.
- Cue đang chạy tô xanh, cue kế tiếp có vạch cam.
- Tự kết nối lại khi mất Wi-Fi; mã được lưu trong `localStorage` của trình duyệt.

## Giao thức

### Xác thực

Mọi endpoint (trừ trang `/` và `/health`) cần token:

```
Authorization: Bearer <token>
```

hoặc query `?token=<token>` — dùng cho link/QR và WebSocket (trình duyệt không
gắn header tùy ý vào WebSocket).

### `GET /` — trang điều khiển

HTML tĩnh, mobile-first. Không chứa token; người dùng nhập mã nếu mở bằng tay.

### `GET /api/state`

Trả snapshot rút gọn:

```json
{
  "show_name": "Văn nghệ mừng Xuân",
  "total_cues": 12,
  "next_cue_id": "uuid",
  "next_cue_name": "Song ca 1",
  "playing": ["uuid"],
  "panic": false,
  "last_event": "Đang chạy: Múa mở màn",
  "cues": [
    {
      "id": "uuid",
      "name": "Múa mở màn",
      "act": "Tiết mục 1",
      "kind": "audio",
      "state": "playing",
      "duration_secs": 185.0,
      "elapsed_secs": 12.5
    }
  ]
}
```

`state` là một trong `idle`, `ready`, `playing`, `paused`, `done`.

### `POST /api/command`

Body (cùng shape với message WebSocket):

```json
{ "type": "go" }
{ "type": "next" }
{ "type": "previous" }
{ "type": "panic" }
{ "type": "select", "cue_id": "uuid" }
```

Trả `200` + state hiện tại, hoặc `401` nếu sai token.

### `GET /ws?token=<token>` — WebSocket

Kênh chính của trang điều khiển. Ngay sau khi kết nối, server gửi:

```json
{ "type": "state", "state": { ...RemoteState... } }
```

Sau đó server đẩy `state` mới mỗi khi show thay đổi (GO, cue kết thúc, chọn cue,
PANIC, tiến độ chạy). Điện thoại gửi lệnh bằng đúng JSON của `POST /api/command`.
Frame không hợp lệ bị bỏ qua, không làm rớt kết nối.

- Trạng thái được đẩy tối đa ~5 lần/giây; thời gian chạy làm tròn 0.5 giây và
  state trùng nhau không gửi lại.
- Khi tắt remote, server gửi `Close` cho mọi phiên rồi mới đóng cổng.

## Ghi chú triển khai

- Crate `actdeck-remote` chứa protocol, HTTP API, WebSocket và trang HTML
  (`src/remote.html`).
- `actdeck-remote::spawn` bind socket **trước** rồi chạy server trên thread +
  tokio runtime riêng, nên lỗi cổng bận trả về ngay cho UI.
- FFI (`remote_start` / `remote_stop` / `remote_info`) giữ hub; một thread riêng
  (`actdeck-remote-cmd`) nhận lệnh từ điện thoại và áp vào cùng engine với UI.
- Lock order: engine → remote. Mọi command UI/remote đều đẩy state mới cho
  điện thoại qua `publish` (bỏ qua nếu state không đổi).
