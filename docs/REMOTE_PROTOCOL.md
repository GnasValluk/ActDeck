# Remote protocol (skeleton)

Điện thoại/tablet kết nối cùng Wi-Fi với máy chạy show, dùng HTTP + token.

- Mặc định (dự kiến): `http://<may-chinh>:8787`
- Token sinh ngẫu nhiên khi bật remote; nhập tay hoặc quét QR chứa URL + token.
- Giai đoạn sau thay polling bằng WebSocket `/ws`.

## Xác thực

Gửi header:

```
Authorization: Bearer <token>
```

hoặc query `?token=<token>` (dùng cho QR/link tiện lợi).

## Endpoints

### `GET /api/state`

Trả snapshot rút gọn:

```json
{
  "showName": "Văn nghệ mừng Xuân",
  "nextCueId": "uuid",
  "nextCueName": "Song ca 1",
  "playing": ["uuid"],
  "panic": false,
  "lastEvent": "Đang chạy: Múa mở màn"
}
```

### `POST /api/command`

Body:

```json
{ "type": "go" }
{ "type": "next" }
{ "type": "previous" }
{ "type": "panic" }
{ "type": "select", "cue_id": "uuid" }
```

Trả `200` + state mới, hoặc `401` nếu sai token.

## Ghi chú triển khai

- Server nằm ở `crates/actdeck-remote`, dùng `axum`.
- Chưa nối vào Flutter; mốc tiếp theo: bật/tắt remote trong Settings và đẩy
  command vào engine qua FFI.
- Không mở remote ra Internet. Chỉ LAN, có token, có nút tắt.
