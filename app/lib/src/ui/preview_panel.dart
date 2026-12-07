import 'dart:io';

import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'format.dart';

class PreviewPanel extends StatelessWidget {
  const PreviewPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final cue = controller.stageCue;
    final next = controller.selectedCue;
    return Container(
      color: ActDeckTheme.panel,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'PREVIEW / OUTPUT',
                style: TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
              const Spacer(),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: cue == null ? ActDeckTheme.border : ActDeckTheme.red,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                cue == null ? 'STANDBY' : 'LIVE',
                style: TextStyle(
                  color: cue == null ? ActDeckTheme.muted : ActDeckTheme.red,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF03060C),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: ActDeckTheme.border),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const _StageBackdrop(),
                  if (cue == null)
                    _Standby(next: next)
                  else
                    _PlayingPreview(cue: cue),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: _OverlayChip(
                      label: cue == null ? '1920×1080 · 60' : '1920×1080 · 60',
                      icon: Icons.monitor_rounded,
                    ),
                  ),
                  if (cue != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _CueProgress(cue: cue),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StageBackdrop extends StatelessWidget {
  const _StageBackdrop();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 1.15,
          colors: [
            const Color(0xFF111D31),
            const Color(0xFF05080F),
            Colors.black,
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: CustomPaint(painter: _GridPainter()),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1B2B44).withValues(alpha: 0.32)
      ..strokeWidth = 0.6;
    const step = 28.0;
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Standby extends StatelessWidget {
  const _Standby({this.next});

  final rust.CueView? next;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.hdr_off_rounded,
            color: ActDeckTheme.muted.withValues(alpha: 0.55),
            size: 28,
          ),
          const SizedBox(height: 8),
          const Text(
            'STANDBY',
            style: TextStyle(
              color: ActDeckTheme.muted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: 4),
            Text(
              'Tiếp theo: ${next!.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayingPreview extends StatelessWidget {
  const _PlayingPreview({required this.cue});

  final rust.CueView cue;

  @override
  Widget build(BuildContext context) {
    final color = ActDeckTheme.parse(cue.color);
    final visual =
        cue.kind == 'video' || cue.kind == 'image' || cue.kind == 'text';
    if (cue.kind == 'audio' || cue.kind == 'fade') {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 34, 18, 34),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Waveform(seed: cue.name, color: color),
            const SizedBox(height: 12),
            Text(
              cue.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    if (!visual) {
      return Center(
        child: Text(
          cue.name,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    if (cue.kind == 'image' && cue.mediaPath != null) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: Image.file(
          File(cue.mediaPath!),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _VisualPlaceholder(cue: cue, color: color),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _VisualPlaceholder(cue: cue, color: color),
      ),
    );
  }
}

class _VisualPlaceholder extends StatelessWidget {
  const _VisualPlaceholder({required this.cue, required this.color});

  final rust.CueView cue;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          cue.kind == 'text' ? Icons.notes_rounded : Icons.movie_outlined,
          color: color,
          size: 34,
        ),
        const SizedBox(height: 8),
        if (cue.text != null && cue.text!.isNotEmpty)
          Text(
            cue.text!,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: ActDeckTheme.text,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          )
        else
          Text(
            cue.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    );
  }
}

class _Waveform extends StatelessWidget {
  const _Waveform({required this.seed, required this.color});

  final String seed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const count = 52;
    var state = 0x9E3779B9;
    for (final unit in seed.codeUnits) {
      state = (state * 31 + unit) & 0x7FFFFFFF;
    }
    final heights = <double>[];
    for (var i = 0; i < count; i++) {
      state = (state * 1664525 + 1013904223) & 0x7FFFFFFF;
      final value = 0.12 + ((state >> 8) % 1000) / 1000 * 0.88;
      heights.add(value);
    }

    return SizedBox(
      height: 56,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (final height in heights)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Align(
                  alignment: Alignment.center,
                  child: Container(
                    height: 56 * height,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CueProgress extends StatelessWidget {
  const _CueProgress({required this.cue});

  final rust.CueView cue;

  @override
  Widget build(BuildContext context) {
    final duration = cue.durationSecs;
    final progress = duration <= 0
        ? 0.0
        : (cue.elapsedSecs / duration).clamp(0.0, 1.0);
    final color = ActDeckTheme.parse(cue.color);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0xE6000000)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  cue.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ActDeckTheme.text,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${formatDuration(cue.remainingSecs)} còn lại',
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 9,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayChip extends StatelessWidget {
  const _OverlayChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 9, color: ActDeckTheme.muted),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: ActDeckTheme.muted,
              fontSize: 8,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
