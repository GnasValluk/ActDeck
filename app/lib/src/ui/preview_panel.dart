import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../media/video_thumbnails.dart';
import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'format.dart';

class PreviewPanel extends StatelessWidget {
  const PreviewPanel({
    super.key,
    required this.controller,
    required this.thumbnails,
  });

  final EngineController controller;
  final VideoThumbnailStore thumbnails;

  @override
  Widget build(BuildContext context) {
    final cue = controller.stageCue;
    final next = controller.selectedCue;
    // Decode the live video and the cue queued for the next GO, so its poster
    // and filmstrip are ready before it reaches the stage.
    for (final preview in [cue, next]) {
      final videoPath = preview?.kind == 'video' ? preview!.mediaPath : null;
      if (videoPath != null && videoPath.isNotEmpty) {
        thumbnails.ensure(videoPath, durationHint: preview!.durationSecs);
      }
    }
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
                    _Standby(next: next, thumbnails: thumbnails)
                  else
                    _PlayingPreview(
                      cue: cue,
                      controller: controller,
                      thumbnails: thumbnails,
                    ),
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
  const _Standby({this.next, required this.thumbnails});

  final rust.CueView? next;
  final VideoThumbnailStore thumbnails;

  @override
  Widget build(BuildContext context) {
    final cue = next;
    final path = cue != null && cue.kind == 'video' ? cue.mediaPath : null;
    final thumbs = path == null ? null : thumbnails.thumbnailsFor(path);
    if (cue != null && thumbs != null) {
      return _VideoStage(
        cue: cue,
        thumbs: thumbs,
        color: ActDeckTheme.parse(cue.color),
        standby: true,
      );
    }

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
          if (cue != null) ...[
            const SizedBox(height: 4),
            Text(
              'Tiếp theo: ${cue.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10),
            ),
          ],
          if (path != null && thumbnails.isLoading(path)) ...[
            const SizedBox(height: 8),
            const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: ActDeckTheme.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayingPreview extends StatelessWidget {
  const _PlayingPreview({
    required this.cue,
    required this.controller,
    required this.thumbnails,
  });

  final rust.CueView cue;
  final EngineController controller;
  final VideoThumbnailStore thumbnails;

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
            _Waveform(
              seed: cue.name,
              color: color,
              peaks: controller.waveformFor(cue.id),
            ),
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

    final path = cue.mediaPath;
    final thumbs = path == null ? null : thumbnails.thumbnailsFor(path);
    if (cue.kind == 'video' && thumbs != null) {
      return _VideoStage(cue: cue, thumbs: thumbs, color: color);
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _VisualPlaceholder(
          cue: cue,
          color: color,
          loading: path != null && thumbnails.isLoading(path),
        ),
      ),
    );
  }
}

class _VisualPlaceholder extends StatelessWidget {
  const _VisualPlaceholder({
    required this.cue,
    required this.color,
    this.loading = false,
  });

  final rust.CueView cue;
  final Color color;
  final bool loading;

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
        if (loading) ...[
          const SizedBox(height: 10),
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: ActDeckTheme.muted,
            ),
          ),
        ],
      ],
    );
  }
}

/// Poster frame with a filmstrip of evenly spaced frames along the clip.
class _VideoStage extends StatelessWidget {
  const _VideoStage({
    required this.cue,
    required this.thumbs,
    required this.color,
    this.standby = false,
  });

  final rust.CueView cue;
  final VideoThumbnailSet thumbs;
  final Color color;
  final bool standby;

  @override
  Widget build(BuildContext context) {
    final duration = cue.durationSecs;
    final progress = duration <= 0
        ? 0.0
        : (cue.elapsedSecs / duration).clamp(0.0, 1.0);
    final selected = standby
        ? -1
        : filmstripIndex(progress, thumbs.frames.length);

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(
          thumbs.poster,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          // The source frames are full resolution; decoding them at preview
          // size keeps the image cache small.
          cacheWidth: 640,
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x66000000),
                Colors.transparent,
                Color(0xD9000000),
              ],
              stops: [0, 0.42, 1],
            ),
          ),
        ),
        if (standby)
          Positioned(
            right: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: color.withValues(alpha: 0.5)),
              ),
              child: Text(
                'TIẾP THEO',
                style: TextStyle(
                  color: color,
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
        if (standby)
          Positioned(
            left: 10,
            right: 10,
            bottom: 40,
            child: Text(
              cue.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                shadows: [Shadow(blurRadius: 6, color: Colors.black)],
              ),
            ),
          ),
        Positioned(
          left: 8,
          right: 8,
          bottom: standby ? 8 : 46,
          child: _Filmstrip(
            frames: thumbs.frames,
            selected: selected,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _Filmstrip extends StatelessWidget {
  const _Filmstrip({
    required this.frames,
    required this.selected,
    required this.color,
  });

  final List<Uint8List> frames;
  final int selected;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 26,
      child: Row(
        children: [
          for (var index = 0; index < frames.length; index++) ...[
            if (index > 0) const SizedBox(width: 3),
            Expanded(
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: index == selected
                        ? color
                        : Colors.white.withValues(alpha: 0.22),
                    width: index == selected ? 1.6 : 0.8,
                  ),
                ),
                child: Image.memory(
                  frames[index],
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth: 160,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Waveform extends StatelessWidget {
  const _Waveform({required this.seed, required this.color, this.peaks});

  final String seed;
  final Color color;
  final List<double>? peaks;

  @override
  Widget build(BuildContext context) {
    final heights = waveformHeights(peaks, seed);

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
