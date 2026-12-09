import 'package:flutter/material.dart';

import '../state/engine_controller.dart';
import '../theme.dart';

/// Ask for one line of text. Returns `null` when the user cancels.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? description,
}) async {
  final controller = TextEditingController(text: initial);
  controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: initial.length,
  );
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (description != null) ...[
              Text(
                description,
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('Đồng ý'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

/// Confirm a destructive action.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Xóa',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: Text(title),
      content: Text(
        message,
        style: const TextStyle(
          color: ActDeckTheme.muted,
          fontSize: 12.5,
          height: 1.5,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(backgroundColor: ActDeckTheme.red),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Create a new show package. Returns `true` when a show was created.
Future<bool> showNewShowDialog(
  BuildContext context,
  EngineController controller,
) async {
  final nameController = TextEditingController(text: 'Show mới');
  final pathController = TextEditingController();
  var autoPath = '';
  void syncPath() {
    final next = controller.savePathFor(nameController.text.trim());
    if (pathController.text.isEmpty || pathController.text == autoPath) {
      pathController.text = next;
      autoPath = next;
    }
  }

  syncPath();
  nameController.addListener(syncPath);

  final result = await showDialog<(String, String)>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: const Text('Show mới'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tạo một show trống để bắt đầu xếp cue. Media thêm vào sau sẽ '
              'được copy vào thư mục show, nên copy cả thư mục sang máy khác '
              'vẫn chạy được.',
              style: TextStyle(
                color: ActDeckTheme.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Tên show',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => Navigator.of(
                dialogContext,
              ).pop((nameController.text, pathController.text)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pathController,
              decoration: const InputDecoration(
                labelText: 'Thư mục .actdeck',
                helperText: 'Đổi nếu muốn lưu ở nơi khác.',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => Navigator.of(
                dialogContext,
              ).pop((nameController.text, pathController.text)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            dialogContext,
          ).pop((nameController.text, pathController.text)),
          child: const Text('Tạo show'),
        ),
      ],
    ),
  );

  nameController.removeListener(syncPath);
  nameController.dispose();
  pathController.dispose();
  if (result == null) return false;

  final (name, path) = result;
  final trimmedPath = path.trim();
  if (trimmedPath.isEmpty) return false;
  final ok = await controller.newShow(name.trim(), trimmedPath);
  if (!context.mounted) return ok;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        ok
            ? 'Đã tạo show: ${controller.snapshot?.showName ?? trimmedPath}'
            : (controller.error ?? 'Không tạo được show'),
      ),
      backgroundColor: ok ? const Color(0xFF14532D) : const Color(0xFF7F1D1D),
    ),
  );
  return ok;
}
