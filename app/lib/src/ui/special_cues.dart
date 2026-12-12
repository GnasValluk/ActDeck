import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';

/// Add a `Group` cue: pick existing cues and start them together.
Future<void> addGroupCue(
  BuildContext context,
  EngineController controller, {
  String? actId,
}) async {
  final acts = controller.snapshot?.acts ?? const <rust.ActView>[];
  if (acts.every((act) => act.cues.every((cue) => cue.kind == 'group'))) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Chưa có cue nào để gom thành nhóm.'),
        backgroundColor: ActDeckTheme.errorSurface,
      ),
    );
    return;
  }
  final result = await showDialog<({String name, Set<String> ids})>(
    context: context,
    builder: (_) => _GroupCueDialog(acts: acts),
  );
  if (result == null || !context.mounted) return;
  final ok = await controller.addGroup(
    actId: actId,
    name: result.name,
    cueIds: result.ids.toList(),
  );
  if (!context.mounted) return;
  _report(context, controller, ok, 'Đã thêm nhóm cue');
}

/// Import cues from a CSV file (act, name, file, duration, kind, text).
Future<void> importCsvCues(
  BuildContext context,
  EngineController controller, {
  String? actId,
}) async {
  const typeGroup = XTypeGroup(label: 'CSV', extensions: ['csv']);
  final file = await openFile(acceptedTypeGroups: const [typeGroup]);
  if (file == null || !context.mounted) return;
  final ok = await controller.importCsv(actId: actId, path: file.path);
  if (!context.mounted) return;
  _report(context, controller, ok, 'Đã import danh sách cue từ CSV');
}

/// Add a non-media cue from the act menu: wait, text/lyrics, note or stop.
Future<void> addSpecialCue(
  BuildContext context,
  EngineController controller,
  String kind, {
  String? actId,
}) async {
  if (kind == 'stop') {
    final ok = await controller.addCue(actId: actId, kind: 'stop');
    if (!context.mounted) return;
    _report(context, controller, ok, 'Đã thêm cue dừng tất cả');
    return;
  }

  if (kind == 'wait') {
    final result = await showDialog<({String name, double seconds})>(
      context: context,
      builder: (_) => const _WaitCueDialog(),
    );
    if (result == null || !context.mounted) return;
    final ok = await controller.addCue(
      actId: actId,
      kind: 'wait',
      name: result.name,
      durationSec: result.seconds,
    );
    if (!context.mounted) return;
    _report(context, controller, ok, 'Đã thêm cue chờ');
    return;
  }

  final isText = kind == 'text';
  final result = await showDialog<({String name, String text})>(
    context: context,
    builder: (_) => _ContentCueDialog(
      title: isText ? 'Thêm chữ / lời' : 'Thêm ghi chú',
      description: isText
          ? 'Chữ này hiện trên màn hình output. Có thể sửa lại trong Inspector.'
          : 'Ghi chú chỉ dành cho người vận hành, không hiện ra output.',
      nameLabel: isText ? 'Tên cue' : 'Tên ghi chú',
      textLabel: isText ? 'Nội dung chữ' : 'Nội dung ghi chú',
      minLines: isText ? 6 : 3,
      requireText: isText,
      confirmLabel: isText ? 'Thêm chữ' : 'Thêm ghi chú',
    ),
  );
  if (result == null || !context.mounted) return;
  final ok = await controller.addCue(
    actId: actId,
    kind: kind,
    name: result.name,
    text: result.text,
  );
  if (!context.mounted) return;
  _report(
    context,
    controller,
    ok,
    isText ? 'Đã thêm cue chữ' : 'Đã thêm ghi chú',
  );
}

void _report(
  BuildContext context,
  EngineController controller,
  bool ok,
  String success,
) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(ok ? success : (controller.error ?? 'Không thêm được cue')),
      backgroundColor: ok
          ? ActDeckTheme.successSurface
          : ActDeckTheme.errorSurface,
    ),
  );
}

class _GroupCueDialog extends StatefulWidget {
  const _GroupCueDialog({required this.acts});

  final List<rust.ActView> acts;

  @override
  State<_GroupCueDialog> createState() => _GroupCueDialogState();
}

class _GroupCueDialogState extends State<_GroupCueDialog> {
  final _name = TextEditingController(text: 'Nhóm cue');
  final Set<String> _selected = <String>{};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: const Text('Thêm nhóm cue'),
      content: SizedBox(
        width: 560,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Các cue được chọn sẽ bắt đầu cùng một thời điểm khi bấm GO. '
              'Nhóm kết thúc khi cue dài nhất chạy xong.',
              style: TextStyle(
                color: ActDeckTheme.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Tên nhóm'),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: [
                  for (final act in widget.acts) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 2),
                      child: Text(
                        act.name.toUpperCase(),
                        style: const TextStyle(
                          color: ActDeckTheme.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    for (final cue in act.cues)
                      if (cue.kind != 'group')
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _selected.contains(cue.id),
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _selected.add(cue.id);
                              } else {
                                _selected.remove(cue.id);
                              }
                            });
                          },
                          title: Text(
                            cue.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ActDeckTheme.text,
                              fontSize: 12,
                            ),
                          ),
                          subtitle: Text(
                            cue.kindLabel,
                            style: const TextStyle(
                              color: ActDeckTheme.muted,
                              fontSize: 9.5,
                            ),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop((name: _name.text.trim(), ids: _selected)),
          child: Text('Thêm nhóm (${_selected.length})'),
        ),
      ],
    );
  }
}

class _WaitCueDialog extends StatefulWidget {
  const _WaitCueDialog();

  @override
  State<_WaitCueDialog> createState() => _WaitCueDialogState();
}

class _WaitCueDialogState extends State<_WaitCueDialog> {
  final _name = TextEditingController(text: 'Chờ');
  final _seconds = TextEditingController(text: '5');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _submit() {
    final seconds = double.tryParse(_seconds.text.trim().replaceAll(',', '.'));
    if (seconds == null || seconds <= 0) {
      setState(() => _error = 'Số giây phải lớn hơn 0.');
      return;
    }
    Navigator.of(context).pop((name: _name.text.trim(), seconds: seconds));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: const Text('Thêm cue chờ'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Cue chờ giữ chỗ trong cue list. Hết số giây, cue kế tiếp có thể '
              'tự chạy nếu bật auto-follow.',
              style: TextStyle(
                color: ActDeckTheme.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Tên cue'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _seconds,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Số giây'),
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: ActDeckTheme.red, fontSize: 11.5),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Thêm cue chờ')),
      ],
    );
  }
}

class _ContentCueDialog extends StatefulWidget {
  const _ContentCueDialog({
    required this.title,
    required this.description,
    required this.nameLabel,
    required this.textLabel,
    required this.minLines,
    required this.requireText,
    required this.confirmLabel,
  });

  final String title;
  final String description;
  final String nameLabel;
  final String textLabel;
  final int minLines;
  final bool requireText;
  final String confirmLabel;

  @override
  State<_ContentCueDialog> createState() => _ContentCueDialogState();
}

class _ContentCueDialogState extends State<_ContentCueDialog> {
  final _name = TextEditingController();
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final text = _text.text.trim();
    if (widget.requireText && text.isEmpty) {
      setState(() => _error = 'Cần nhập nội dung.');
      return;
    }
    if (!widget.requireText && name.isEmpty && text.isEmpty) {
      setState(() => _error = 'Nhập tên hoặc nội dung ghi chú.');
      return;
    }
    Navigator.of(context).pop((name: name, text: text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: Text(widget.title),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.description,
              style: const TextStyle(
                color: ActDeckTheme.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(
                labelText: widget.nameLabel,
                helperText: 'Để trống sẽ lấy dòng đầu của nội dung.',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: widget.minLines,
              maxLines: widget.minLines + 4,
              decoration: InputDecoration(
                labelText: widget.textLabel,
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: ActDeckTheme.red, fontSize: 11.5),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
