import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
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

class _CueInspector extends StatelessWidget {
  const _CueInspector({
    required this.controller,
    required this.cue,
    required this.actName,
  });

  final EngineController controller;
  final rust.CueView cue;
  final String actName;

  @override
  Widget build(BuildContext context) {
    final color = ActDeckTheme.parse(cue.color);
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
                    '${cue.kindLabel} · $actName',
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
        _InfoRow(label: 'Âm lượng', value: '${(cue.volume * 100).round()}%'),
        _InfoRow(
          label: 'Fade',
          value: 'in ${_seconds(cue.fadeIn)}s · out ${_seconds(cue.fadeOut)}s',
        ),
        _InfoRow(label: 'Trigger', value: cue.triggerLabel),
        if (cue.hotkey != null) _InfoRow(label: 'Phím tắt', value: cue.hotkey!),
        _InfoRow(label: 'Lặp', value: cue.looped ? 'Có' : 'Không'),
        _InfoRow(label: 'Media', value: mediaName(cue.media)),
        if (cue.text != null && cue.text!.isNotEmpty) ...[
          const SizedBox(height: 10),
          _SectionLabel('NỘI DUNG'),
          const SizedBox(height: 6),
          _NoteBox(text: cue.text!),
        ],
        if (cue.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          _SectionLabel('GHI CHÚ'),
          const SizedBox(height: 6),
          _NoteBox(text: cue.notes),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => controller.triggerCue(cue.id),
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
          onPressed: () => controller.selectCue(cue.id),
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
      ],
    );
  }

  static String _seconds(double value) {
    if (value <= 0) return '0';
    return value.toStringAsFixed(value >= 10 ? 0 : 1);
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

class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: ActDeckTheme.background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: ActDeckTheme.text,
          fontSize: 11,
          height: 1.45,
        ),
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
