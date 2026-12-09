import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'edit_dialogs.dart';
import 'format.dart';

class InspectorPanel extends StatelessWidget {
  const InspectorPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final cue = controller.selectedCue;
    return Container(
      color: ActDeckTheme.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Text(
                  'INSPECTOR',
                  style: TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const Spacer(),
                if (cue != null)
                  _Chip(
                    label: cue.isNext
                        ? 'SẴN SÀNG'
                        : cue.stateLabel.toUpperCase(),
                    color: cue.isNext
                        ? ActDeckTheme.accent
                        : ActDeckTheme.parse(cue.color),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: ActDeckTheme.border),
          Expanded(
            child: cue == null
                ? const _EmptyInspector()
                : _CueInspector(
                    controller: controller,
                    cue: cue,
                    actName: _actName(cue.id),
                  ),
          ),
        ],
      ),
    );
  }

  String _actName(String cueId) {
    for (final act in controller.snapshot?.acts ?? const <rust.ActView>[]) {
      for (final cue in act.cues) {
        if (cue.id == cueId) return act.name;
      }
    }
    return '—';
  }
}

class _CueInspector extends StatefulWidget {
  const _CueInspector({
    required this.controller,
    required this.cue,
    required this.actName,
  });

  final EngineController controller;
  final rust.CueView cue;
  final String actName;

  @override
  State<_CueInspector> createState() => _CueInspectorState();
}

class _CueInspectorState extends State<_CueInspector> {
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _text = TextEditingController();
  final _fadeIn = TextEditingController();
  final _fadeOut = TextEditingController();
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _duration = TextEditingController();

  double _volume = 1.0;
  bool _looped = false;
  String? _hotkey;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _CueInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_differs(oldWidget.cue, widget.cue)) _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _notes,
      _text,
      _fadeIn,
      _fadeOut,
      _start,
      _end,
      _duration,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  static bool _differs(rust.CueView a, rust.CueView b) {
    const durationKinds = {'wait', 'text', 'image'};
    return a.id != b.id ||
        a.name != b.name ||
        (a.volume - b.volume).abs() > 0.0001 ||
        (a.fadeIn - b.fadeIn).abs() > 0.0001 ||
        (a.fadeOut - b.fadeOut).abs() > 0.0001 ||
        (a.startSec - b.startSec).abs() > 0.0001 ||
        a.endSec != b.endSec ||
        a.looped != b.looped ||
        a.notes != b.notes ||
        a.text != b.text ||
        a.hotkey != b.hotkey ||
        (durationKinds.contains(a.kind) &&
            (a.durationSecs - b.durationSecs).abs() > 0.0001);
  }

  void _load() {
    final cue = widget.cue;
    _name.text = cue.name;
    _notes.text = cue.notes;
    _text.text = cue.text ?? '';
    _volume = cue.volume;
    _looped = cue.looped;
    _hotkey = cue.hotkey;
    _fadeIn.text = _fmt(cue.fadeIn);
    _fadeOut.text = _fmt(cue.fadeOut);
    _start.text = _fmt(cue.startSec);
    _end.text = cue.endSec == null ? '' : _fmt(cue.endSec!);
    _duration.text = _fmt(cue.durationSecs);
  }

  static String _fmt(double value) {
    if (value == 0) return '0';
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  static double _parse(TextEditingController controller, double fallback) {
    final text = controller.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return fallback;
    return double.tryParse(text)?.clamp(0.0, 86400.0) ?? fallback;
  }

  Future<void> _apply() async {
    final endText = _end.text.trim().replaceAll(',', '.');
    final end = endText.isEmpty
        ? null
        : double.tryParse(endText)?.clamp(0.0, 86400.0);
    final kind = widget.cue.kind;
    final hasDuration = kind == 'wait' || kind == 'text' || kind == 'image';
    await widget.controller.updateCue(
      widget.cue.id,
      rust.CueEditView(
        name: _name.text,
        volume: _volume,
        fadeIn: _parse(_fadeIn, 0),
        fadeOut: _parse(_fadeOut, 0),
        startSec: _parse(_start, 0),
        endSec: end,
        durationSec: hasDuration
            ? _parse(_duration, widget.cue.durationSecs)
            : null,
        looped: _looped,
        notes: _notes.text,
        text: kind == 'text' ? _text.text : widget.cue.text,
        hotkey: _hotkey,
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: 'Xóa cue?',
      message:
          'Xóa "${widget.cue.name}" khỏi show. Media trong thư mục show vẫn '
          'được giữ lại.',
    );
    if (!confirmed) return;
    await widget.controller.deleteCue(widget.cue.id);
  }

  @override
  Widget build(BuildContext context) {
    final cue = widget.cue;
    final color = ActDeckTheme.parse(cue.color);
    final editable = !widget.controller.showMode;
    final hasAudio = cue.kind == 'audio' || cue.kind == 'fade';
    final hasTrim = cue.kind == 'audio' || cue.kind == 'video';
    final hasDuration =
        cue.kind == 'wait' || cue.kind == 'text' || cue.kind == 'image';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Icon(_iconFor(cue.kind), color: color, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cue.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ActDeckTheme.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${cue.kindLabel} · ${widget.actName}',
                    style: TextStyle(color: color, fontSize: 10),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SectionLabel('THUỘC TÍNH'),
        const SizedBox(height: 7),
        _InfoRow(label: 'Thời lượng', value: formatDuration(cue.durationSecs)),
        _InfoRow(label: 'Còn lại', value: formatDuration(cue.remainingSecs)),
        _InfoRow(label: 'Trigger', value: cue.triggerLabel),
        _InfoRow(label: 'Media', value: mediaName(cue.media)),
        const SizedBox(height: 14),
        _SectionLabel('CHỈNH SỬA'),
        const SizedBox(height: 8),
        _field(
          _name,
          label: 'Tên cue',
          enabled: editable,
          onSubmitted: (_) => _apply(),
        ),
        if (hasDuration) ...[
          const SizedBox(height: 10),
          _field(
            _duration,
            label: 'Thời lượng (s)',
            enabled: editable,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _apply(),
          ),
        ],
        if (hasAudio) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _field(
                  _fadeIn,
                  label: 'Fade in (s)',
                  enabled: editable,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _apply(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  _fadeOut,
                  label: 'Fade out (s)',
                  enabled: editable,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _apply(),
                ),
              ),
            ],
          ),
        ],
        if (hasTrim) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _field(
                  _start,
                  label: 'Bắt đầu (s)',
                  enabled: editable,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _apply(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  _end,
                  label: 'Kết thúc (s)',
                  hint: 'Trống = hết',
                  enabled: editable,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _apply(),
                ),
              ),
            ],
          ),
        ],
        if (hasAudio) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const SizedBox(
                width: 74,
                child: Text(
                  'Âm lượng',
                  style: TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                  ),
                  child: Slider(
                    value: _volume.clamp(0.0, 1.0),
                    onChanged: editable
                        ? (value) => setState(() => _volume = value)
                        : null,
                    onChangeEnd: editable ? (_) => _apply() : null,
                    activeColor: color,
                    inactiveColor: ActDeckTheme.border,
                  ),
                ),
              ),
              SizedBox(
                width: 38,
                child: Text(
                  '${(_volume * 100).round()}%',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: ActDeckTheme.text,
                    fontSize: 11,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(
                width: 74,
                child: Text(
                  'Lặp lại',
                  style: TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
                ),
              ),
              Switch(
                value: _looped,
                onChanged: editable
                    ? (value) {
                        setState(() => _looped = value);
                        _apply();
                      }
                    : null,
                activeThumbColor: color,
              ),
            ],
          ),
        ],
        Row(
          children: [
            const SizedBox(
              width: 74,
              child: Text(
                'Phím tắt',
                style: TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: _hotkey,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
                style: const TextStyle(color: ActDeckTheme.text, fontSize: 11),
                dropdownColor: ActDeckTheme.surfaceHigh,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Không'),
                  ),
                  for (var i = 1; i <= 8; i++)
                    DropdownMenuItem<String?>(value: 'F$i', child: Text('F$i')),
                ],
                onChanged: editable
                    ? (value) {
                        setState(() => _hotkey = value);
                        _apply();
                      }
                    : null,
              ),
            ),
          ],
        ),
        if (cue.kind == 'text') ...[
          const SizedBox(height: 10),
          _field(_text, label: 'Nội dung chữ', enabled: editable, maxLines: 3),
        ],
        const SizedBox(height: 10),
        _field(
          _notes,
          label: 'Ghi chú cho người vận hành',
          enabled: editable,
          maxLines: 3,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: editable ? _apply : null,
          icon: const Icon(Icons.save_rounded, size: 16),
          label: const Text('Lưu thay đổi'),
          style: FilledButton.styleFrom(
            backgroundColor: color.withValues(alpha: 0.16),
            foregroundColor: color,
            side: BorderSide(color: color.withValues(alpha: 0.45)),
            padding: const EdgeInsets.symmetric(vertical: 11),
            textStyle: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => widget.controller.triggerCue(cue.id),
          icon: const Icon(Icons.play_arrow_rounded, size: 18),
          label: const Text('Chạy cue này'),
          style: FilledButton.styleFrom(
            backgroundColor: color.withValues(alpha: 0.16),
            foregroundColor: color,
            side: BorderSide(color: color.withValues(alpha: 0.45)),
            padding: const EdgeInsets.symmetric(vertical: 12),
            textStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: () => widget.controller.selectCue(cue.id),
          icon: const Icon(Icons.my_location_rounded, size: 15),
          label: const Text('Đưa con trỏ về cue này'),
          style: OutlinedButton.styleFrom(
            foregroundColor: ActDeckTheme.text,
            side: const BorderSide(color: ActDeckTheme.border),
            padding: const EdgeInsets.symmetric(vertical: 10),
            textStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (editable) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline_rounded, size: 15),
            label: const Text('Xóa cue'),
            style: OutlinedButton.styleFrom(
              foregroundColor: ActDeckTheme.red,
              side: BorderSide(color: ActDeckTheme.red.withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 10),
              textStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _field(
    TextEditingController controller, {
    required String label,
    bool enabled = true,
    String? hint,
    TextInputType? keyboardType,
    int maxLines = 1,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled,
      maxLines: maxLines,
      keyboardType: keyboardType,
      style: const TextStyle(color: ActDeckTheme.text, fontSize: 11.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        border: const OutlineInputBorder(),
        labelStyle: const TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
      ),
      onSubmitted: onSubmitted,
    );
  }

  static IconData _iconFor(String kind) {
    return switch (kind) {
      'video' => Icons.movie_outlined,
      'image' => Icons.image_outlined,
      'text' => Icons.notes_rounded,
      'wait' => Icons.hourglass_empty_rounded,
      'fade' => Icons.gradient_rounded,
      'stop' => Icons.stop_circle_outlined,
      'note' => Icons.sticky_note_2_outlined,
      'group' => Icons.layers_outlined,
      _ => Icons.audiotrack_rounded,
    };
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 74,
            child: Text(
              label,
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: ActDeckTheme.muted,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 8,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _EmptyInspector extends StatelessWidget {
  const _EmptyInspector();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune_rounded, color: ActDeckTheme.border, size: 30),
            SizedBox(height: 10),
            Text(
              'Chọn một cue để xem thuộc tính',
              textAlign: TextAlign.center,
              style: TextStyle(color: ActDeckTheme.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
