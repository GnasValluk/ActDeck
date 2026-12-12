import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'common.dart';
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
                const SectionLabel('INSPECTOR'),
                const Spacer(),
                if (cue != null)
                  StatusPill(
                    label: cue.isNext
                        ? tr('SẴN SÀNG', 'READY')
                        : cue.stateLabel.toUpperCase(),
                    color: cue.isNext
                        ? ActDeckTheme.accent
                        : ActDeckTheme.parse(cue.color),
                    dense: true,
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
  final _triggerDelay = TextEditingController();
  final _followDelay = TextEditingController();

  double _volume = 1.0;
  bool _looped = false;
  String? _hotkey;
  String _triggerMode = 'manual';
  String _followMode = 'none';
  double _crossfade = 0.0;
  bool _duckOthers = false;
  double _duckLevel = 0.35;
  bool _lowerThird = false;
  Set<String> _group = <String>{};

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
      _triggerDelay,
      _followDelay,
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
        a.triggerMode != b.triggerMode ||
        (a.triggerDelaySec - b.triggerDelaySec).abs() > 0.0001 ||
        a.followMode != b.followMode ||
        (a.followDelaySec - b.followDelaySec).abs() > 0.0001 ||
        (a.crossfadeSec - b.crossfadeSec).abs() > 0.0001 ||
        a.duckOthers != b.duckOthers ||
        (a.duckLevel - b.duckLevel).abs() > 0.0001 ||
        a.lowerThird != b.lowerThird ||
        a.group.join('|') != b.group.join('|') ||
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
    _triggerMode = cue.triggerMode;
    _followMode = cue.followMode;
    _crossfade = cue.crossfadeSec;
    _duckOthers = cue.duckOthers;
    _duckLevel = cue.duckLevel;
    _lowerThird = cue.lowerThird;
    _group = cue.group.toSet();
    _fadeIn.text = _fmt(cue.fadeIn);
    _fadeOut.text = _fmt(cue.fadeOut);
    _start.text = _fmt(cue.startSec);
    _end.text = cue.endSec == null ? '' : _fmt(cue.endSec!);
    _duration.text = _fmt(cue.durationSecs);
    _triggerDelay.text = _fmt(cue.triggerDelaySec);
    _followDelay.text = _fmt(cue.followDelaySec);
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
        triggerMode: _triggerMode,
        triggerDelaySec: _parse(_triggerDelay, 0),
        followMode: _followMode,
        followDelaySec: _parse(_followDelay, 0),
        crossfadeSec: _crossfade,
        duckOthers: _duckOthers,
        duckLevel: _duckLevel,
        lowerThird: _lowerThird,
        group: _group.toList(),
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: tr('Xóa cue?', 'Delete cue?'),
      message: tr(
        'Xóa "{name}" khỏi show. Media trong thư mục show vẫn được giữ lại.',
        'Remove "{name}" from the show. Media in the show folder is kept.',
         {'name': widget.cue.name},
      ),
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
        SectionLabel(tr('THUỘC TÍNH', 'PROPERTIES')),
        const SizedBox(height: 8),
        _InfoRow(
          label: tr('Thời lượng', 'Duration'),
          value: formatDuration(cue.durationSecs),
        ),
        _InfoRow(
          label: tr('Còn lại', 'Remaining'),
          value: formatDuration(cue.remainingSecs),
        ),
        _InfoRow(label: 'Trigger', value: cue.triggerLabel),
        _InfoRow(label: 'Media', value: mediaName(cue.media)),
        if (cue.kind == 'group')
          _InfoRow(
            label: tr('Thành viên', 'Members'),
            value: cue.groupNames.isEmpty ? '—' : cue.groupNames.join(', '),
          ),
        const SizedBox(height: 14),
        SectionLabel(tr('CHỈNH SỬA', 'EDIT')),
        const SizedBox(height: 9),
        _field(
          _name,
          label: tr('Tên cue', 'Cue name'),
          enabled: editable,
          onSubmitted: (_) => _apply(),
        ),
        if (hasDuration) ...[
          const SizedBox(height: 10),
          _field(
            _duration,
            label: tr('Thời lượng (s)', 'Duration (s)'),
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
                  label: tr('Bắt đầu (s)', 'Start (s)'),
                  enabled: editable,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _apply(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  _end,
                  label: tr('Kết thúc (s)', 'End (s)'),
                  hint: tr('Trống = hết', 'Empty = end'),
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
              SizedBox(
                width: 74,
                child: Text(
                  tr('Âm lượng', 'Volume'),
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10.5,
                  ),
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
                    activeColor: ActDeckTheme.accent,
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
              SizedBox(
                width: 74,
                child: Text(
                  tr('Lặp lại', 'Loop'),
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10.5,
                  ),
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
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const SizedBox(
                width: 74,
                child: Text(
                  'Crossfade',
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
                    value: _crossfade.clamp(0.0, 10.0),
                    min: 0,
                    max: 10,
                    divisions: 40,
                    onChanged: editable
                        ? (value) => setState(() => _crossfade = value)
                        : null,
                    onChangeEnd: editable ? (_) => _apply() : null,
                    activeColor: ActDeckTheme.accent,
                    inactiveColor: ActDeckTheme.border,
                  ),
                ),
              ),
              SizedBox(
                width: 38,
                child: Text(
                  '${_crossfade.toStringAsFixed(1)}s',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: ActDeckTheme.text,
                    fontSize: 10.5,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ],
        if (hasAudio || cue.kind == 'text' || cue.kind == 'video') ...[
          const SizedBox(height: 4),
          Row(
            children: [
              SizedBox(
                width: 74,
                child: Text(
                  tr('Ducking', 'Ducking'),
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10.5,
                  ),
                ),
              ),
              Switch(
                value: _duckOthers,
                onChanged: editable
                    ? (value) {
                        setState(() => _duckOthers = value);
                        _apply();
                      }
                    : null,
              ),
              Expanded(
                child: Text(
                  tr(
                    'Hạ nhạc nền khi cue này chạy',
                    'Lower background music while this cue plays',
                  ),
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 9.5,
                  ),
                ),
              ),
            ],
          ),
          if (_duckOthers)
            Row(
              children: [
                SizedBox(
                  width: 74,
                  child: Text(
                    tr('Mức hạ', 'Duck level'),
                    style: const TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 10.5,
                    ),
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
                      value: _duckLevel.clamp(0.05, 1.0),
                      min: 0.05,
                      max: 1,
                      onChanged: editable
                          ? (value) => setState(() => _duckLevel = value)
                          : null,
                      onChangeEnd: editable ? (_) => _apply() : null,
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    '${(_duckLevel * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: ActDeckTheme.text,
                      fontSize: 10.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
        ],
        Row(
          children: [
            SizedBox(
              width: 74,
              child: Text(
                tr('Phím tắt', 'Hotkey'),
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 10.5,
                ),
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<String?>(
                key: ValueKey('hotkey-${_hotkey ?? 'none'}'),
                initialValue: _hotkey,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
                style: const TextStyle(color: ActDeckTheme.text, fontSize: 11),
                dropdownColor: ActDeckTheme.surfaceHigh,
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(tr('Không', 'None')),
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
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox(
              width: 74,
              child: Text(
                tr('Kích hoạt', 'Trigger'),
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 10.5,
                ),
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('trigger-$_triggerMode'),
                initialValue: _triggerMode,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
                style: const TextStyle(color: ActDeckTheme.text, fontSize: 11),
                dropdownColor: ActDeckTheme.surfaceHigh,
                items: [
                  DropdownMenuItem(
                    value: 'manual',
                    child: Text(tr('Thủ công', 'Manual')),
                  ),
                  DropdownMenuItem(
                    value: 'auto_continue',
                    child: Text(tr('Tự GO cue kế', 'Auto-GO next cue')),
                  ),
                ],
                onChanged: editable
                    ? (value) {
                        if (value == null) return;
                        setState(() => _triggerMode = value);
                        _apply();
                      }
                    : null,
              ),
            ),
          ],
        ),
        if (_triggerMode == 'auto_continue') ...[
          const SizedBox(height: 8),
          _field(
            _triggerDelay,
            label: tr('Chờ trước khi GO cue kế (s)', 'Wait before next GO (s)'),
            enabled: editable,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _apply(),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox(
              width: 74,
              child: Text(
                tr('Sau khi xong', 'After cue'),
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 10.5,
                ),
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('follow-$_followMode'),
                initialValue: _followMode,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
                style: const TextStyle(color: ActDeckTheme.text, fontSize: 11),
                dropdownColor: ActDeckTheme.surfaceHigh,
                items: [
                  DropdownMenuItem(
                    value: 'none',
                    child: Text(tr('Dừng lại', 'Stop here')),
                  ),
                  DropdownMenuItem(
                    value: 'auto_follow',
                    child: Text(tr('Tự chạy cue kế', 'Auto-follow next cue')),
                  ),
                ],
                onChanged: editable
                    ? (value) {
                        if (value == null) return;
                        setState(() => _followMode = value);
                        _apply();
                      }
                    : null,
              ),
            ),
          ],
        ),
        if (_followMode == 'auto_follow') ...[
          const SizedBox(height: 8),
          _field(
            _followDelay,
            label: tr('Chờ rồi chạy cue kế (s)', 'Wait then auto-follow (s)'),
            enabled: editable,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _apply(),
          ),
        ],
        if (cue.kind == 'text') ...[
          const SizedBox(height: 10),
          _field(
            _text,
            label: tr('Nội dung chữ', 'Text content'),
            enabled: editable,
            maxLines: 3,
          ),
          Row(
            children: [
              SizedBox(
                width: 74,
                child: Text(
                  'Lower-third',
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10.5,
                  ),
                ),
              ),
              Switch(
                value: _lowerThird,
                onChanged: editable
                    ? (value) {
                        setState(() => _lowerThird = value);
                        _apply();
                      }
                    : null,
              ),
              Expanded(
                child: Text(
                  tr(
                    'Hiện thanh chữ dưới màn hình',
                    'Show a lower-third text bar',
                  ),
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 9.5,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (cue.kind == 'group') ...[
          const SizedBox(height: 10),
          _GroupMembers(
            controller: widget.controller,
            current: cue.id,
            selected: _group,
            enabled: editable,
            onChanged: (ids) {
              setState(() => _group = ids);
              _apply();
            },
          ),
        ],
        const SizedBox(height: 10),
        _field(
          _notes,
          label: tr('Ghi chú cho người vận hành', 'Operator notes'),
          enabled: editable,
          maxLines: 3,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: editable ? _apply : null,
          icon: const Icon(Icons.save_rounded, size: 16),
          label: Text(tr('Lưu thay đổi', 'Save changes')),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () => widget.controller.triggerCue(cue.id),
          icon: const Icon(Icons.play_arrow_rounded, size: 18),
          label: Text(tr('Chạy cue này', 'Trigger this cue')),
          style: FilledButton.styleFrom(
            backgroundColor: ActDeckTheme.accentSoft,
            foregroundColor: ActDeckTheme.accentBright,
            side: BorderSide(
              color: ActDeckTheme.accent.withValues(alpha: 0.45),
            ),
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => widget.controller.selectCue(cue.id),
          icon: const Icon(Icons.my_location_rounded, size: 15),
          label: Text(
            tr('Đưa con trỏ về cue này', 'Move the playhead to this cue'),
          ),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 11),
          ),
        ),
        if (editable) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline_rounded, size: 15),
            label: Text(tr('Xóa cue', 'Delete cue')),
            style: OutlinedButton.styleFrom(
              foregroundColor: ActDeckTheme.red,
              side: BorderSide(color: ActDeckTheme.red.withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 11),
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
      'fade' => Icons.opacity_rounded,
      'stop' => Icons.stop_circle_outlined,
      'note' => Icons.sticky_note_2_outlined,
      'group' => Icons.layers_outlined,
      _ => Icons.audiotrack_rounded,
    };
  }
}

class _GroupMembers extends StatelessWidget {
  const _GroupMembers({
    required this.controller,
    required this.current,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final EngineController controller;
  final String current;
  final Set<String> selected;
  final bool enabled;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final acts = controller.snapshot?.acts ?? const [];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: ActDeckTheme.background,
        border: Border.all(color: ActDeckTheme.border),
        borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Các cue chạy cùng lúc', 'Cues that play together'),
            style: const TextStyle(
              color: ActDeckTheme.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (final act in acts) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 2),
              child: Text(
                act.name.toUpperCase(),
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            for (final cue in act.cues)
              if (cue.id != current && cue.kind != 'group')
                SizedBox(
                  height: 30,
                  child: CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: selected.contains(cue.id),
                    onChanged: enabled
                        ? (checked) {
                            final next = {...selected};
                            if (checked == true) {
                              next.add(cue.id);
                            } else {
                              next.remove(cue.id);
                            }
                            onChanged(next);
                          }
                        : null,
                    title: Text(
                      cue.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ActDeckTheme.text,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
          ],
          if (acts.isEmpty)
            Text(
              tr('Chưa có cue nào.', 'No cues yet.'),
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
            ),
        ],
      ),
    );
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
            width: 78,
            child: Text(
              label,
              style: const TextStyle(color: ActDeckTheme.faint, fontSize: 10),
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

class _EmptyInspector extends StatelessWidget {
  const _EmptyInspector();

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.tune_rounded,
      title: tr('Chọn một cue để xem thuộc tính', 'Select a cue to inspect it'),
      message: tr(
        'Bấm vào cue trong danh sách để sửa tên, âm lượng, fade, phím tắt…',
        'Click a cue in the list to edit its name, volume, fade, hotkey and more…',
      ),
    );
  }
}
