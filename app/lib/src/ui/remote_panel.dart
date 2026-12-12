import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';

/// Pairing dialog for the Wi-Fi remote: toggle the server, show the QR code the
/// phone scans, and the URL/token for manual entry.
Future<void> showRemoteDialog(
  BuildContext context,
  EngineController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => RemoteDialog(controller: controller),
  );
}

class RemoteDialog extends StatefulWidget {
  const RemoteDialog({super.key, required this.controller});

  final EngineController controller;

  @override
  State<RemoteDialog> createState() => _RemoteDialogState();
}

class _RemoteDialogState extends State<RemoteDialog> {
  bool _busy = false;

  Future<void> _toggle(bool enable) async {
    if (_busy) return;
    setState(() => _busy = true);
    if (enable) {
      await widget.controller.startRemote();
    } else {
      await widget.controller.stopRemote();
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã copy $label'),
        backgroundColor: ActDeckTheme.successSurface,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final info = widget.controller.remote;
        final active = info?.active ?? false;
        return AlertDialog(
          backgroundColor: ActDeckTheme.surface,
          title: Row(
            children: [
              const Icon(
                Icons.phone_iphone_rounded,
                size: 20,
                color: ActDeckTheme.accent,
              ),
              const SizedBox(width: 10),
              const Text('Remote điện thoại'),
              const Spacer(),
              if (active)
                const _Chip(label: 'ĐANG BẬT', color: ActDeckTheme.green),
            ],
          ),
          content: SizedBox(
            width: 430,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!active) _intro(context) else _pairing(context, info!),
                if (info?.error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    info!.error!,
                    style: const TextStyle(
                      color: ActDeckTheme.red,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Đóng'),
            ),
            if (!active)
              FilledButton.icon(
                onPressed: _busy ? null : () => _toggle(true),
                icon: _busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_rounded, size: 17),
                label: const Text('Bật remote'),
                style: FilledButton.styleFrom(
                  backgroundColor: ActDeckTheme.accent,
                  foregroundColor: ActDeckTheme.onAccent,
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _toggle(false),
                icon: const Icon(Icons.power_settings_new_rounded, size: 17),
                label: const Text('Tắt remote'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ActDeckTheme.red,
                  side: BorderSide(
                    color: ActDeckTheme.red.withValues(alpha: 0.5),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _intro(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Điện thoại kết nối cùng Wi-Fi có thể bấm GO, Next, Prev và PANIC, '
          'xem cue đang chạy và chọn cue — không cần cài app.',
          style: TextStyle(
            color: ActDeckTheme.muted,
            fontSize: 12.5,
            height: 1.55,
          ),
        ),
        SizedBox(height: 16),
        _Bullet(
          icon: Icons.qr_code_2_rounded,
          text: 'Bật remote rồi quét mã QR bằng camera điện thoại.',
        ),
        SizedBox(height: 8),
        _Bullet(
          icon: Icons.lan_rounded,
          text: 'Chỉ mở trong mạng LAN, có mã kết nối riêng mỗi lần bật.',
        ),
        SizedBox(height: 8),
        _Bullet(
          icon: Icons.lock_outline_rounded,
          text:
              'Kết nối HTTP không mã hóa: chỉ dùng Wi-Fi tin cậy, đừng mở cổng '
              'này ra Internet.',
        ),
        SizedBox(height: 8),
        _Bullet(
          icon: Icons.power_settings_new_rounded,
          text: 'Tắt remote khi không dùng để đóng cổng mạng.',
        ),
      ],
    );
  }

  Widget _pairing(BuildContext context, rust.RemoteInfoView info) {
    final url = info.url;
    final token = info.token;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: QrImageView(
                data: url,
                size: 168,
                version: QrVersions.auto,
                backgroundColor: Colors.white,
                padding: EdgeInsets.zero,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Colors.black,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quét bằng camera điện thoại',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Hoặc mở link bên dưới trên trình duyệt của điện thoại. '
                    'Máy tính và điện thoại phải chung một mạng Wi-Fi.',
                    style: TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 11.5,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ValueRow(
                    label: 'URL',
                    value: url,
                    onCopy: () => _copy('link', url),
                  ),
                  const SizedBox(height: 8),
                  _ValueRow(
                    label: 'Mã',
                    value: token,
                    onCopy: () => _copy('mã kết nối', token),
                    monospace: true,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Gợi ý: lưu trang vào màn hình chính để mở nhanh trong lúc chạy show. '
          'Mã kết nối chỉ dùng trong LAN và đổi mỗi lần bật remote.',
          style: TextStyle(
            color: ActDeckTheme.muted.withValues(alpha: 0.85),
            fontSize: 11,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.label,
    required this.value,
    required this.onCopy,
    this.monospace = false,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            label,
            style: const TextStyle(
              color: ActDeckTheme.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            maxLines: 1,
            style: TextStyle(
              color: ActDeckTheme.text,
              fontSize: 11.5,
              fontFamily: monospace ? 'Consolas' : null,
              letterSpacing: monospace ? 0.6 : 0,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Copy',
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 15),
          color: ActDeckTheme.muted,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        ),
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: ActDeckTheme.accent),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: ActDeckTheme.text,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}
