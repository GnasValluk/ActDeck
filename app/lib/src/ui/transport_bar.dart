import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'format.dart';

class TransportBar extends StatelessWidget {
  const TransportBar({super.key, required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final playing = controller.stageCue;
    final next = controller.selectedCue;
    final time = playing?.remainingSecs ?? next?.durationSecs ?? 0;
    final timeLabel = playing != null
        ? tr('CÒN LẠI', 'REMAINING')
        : tr('CUE KẾ', 'NEXT CUE');
    final progress = playing == null || playing.durationSecs <= 0
        ? 0.0
        : playing.elapsedSecs / playing.durationSecs;

    return Container(
      height: 98,
      decoration: const BoxDecoration(
        color: ActDeckTheme.panel,
        border: Border(top: BorderSide(color: ActDeckTheme.border)),
      ),
      child: Column(
        children: [
          SmoothProgress(
            value: progress,
            color: playing == null
                ? ActDeckTheme.border
                : ActDeckTheme.parse(playing.color),
            height: 2,
            background: ActDeckTheme.border.withValues(alpha: 0.5),
            duration: const Duration(milliseconds: 220),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  SizedBox(
                    width: 236,
                    child: _NowPlaying(
                      timeLabel: timeLabel,
                      time: formatDuration(time),
                      playing: playing,
                      next: next,
                    ),
                  ),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _RoundButton(
                          icon: Icons.skip_previous_rounded,
                          tooltip: tr('Cue trước (←)', 'Previous cue (←)'),
                          onTap: controller.previous,
                        ),
                        const SizedBox(width: 14),
                        _GoButton(controller: controller),
                        const SizedBox(width: 14),
                        _RoundButton(
                          icon: Icons.skip_next_rounded,
                          tooltip: tr('Cue tiếp theo (→)', 'Next cue (→)'),
                          onTap: controller.next,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 236,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        _PanicButton(controller: controller),
                        const SizedBox(width: 10),
                        const KeyCap('ESC'),
                      ],
                    ),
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

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({
    required this.timeLabel,
    required this.time,
    required this.playing,
    required this.next,
  });

  final String timeLabel;
  final String time;
  final rust.CueView? playing;
  final rust.CueView? next;

  @override
  Widget build(BuildContext context) {
    final live = playing != null;
    final subtitle = live
        ? playing!.name
        : (next != null
              ? tr('Tiếp: {name}', 'Next: {name}',  {'name': next!.name})
              : tr('Hết danh sách', 'End of list'));
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (live) ...[
              LiveDot(color: ActDeckTheme.parse(playing!.color), size: 5),
              const SizedBox(width: 5),
            ],
            Text(timeLabel, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
        const SizedBox(height: 2),
        AnimatedSwitcher(
          duration: ActDeckTheme.fast,
          switchInCurve: ActDeckTheme.curve,
          switchOutCurve: Curves.easeIn,
          child: Text(
            time,
            key: ValueKey(time),
            style: TextStyle(
              color: live ? ActDeckTheme.textStrong : ActDeckTheme.muted,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              letterSpacing: -0.8,
              height: 1,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: live ? ActDeckTheme.text : ActDeckTheme.faint,
            fontSize: 10.5,
            fontWeight: live ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _GoButton extends StatelessWidget {
  const _GoButton({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final locked = controller.panicActive;
    final nextName =
        controller.selectedCue?.name ?? tr('Hết danh sách', 'End of list');
    final color = locked ? ActDeckTheme.red : ActDeckTheme.accent;
    final foreground = locked ? Colors.white : ActDeckTheme.onAccent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PressScale(
          onTap: controller.go,
          scale: 0.965,
          child: AnimatedContainer(
            duration: ActDeckTheme.medium,
            curve: ActDeckTheme.curve,
            width: 188,
            height: 54,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(ActDeckTheme.radius),
              border: Border.all(
                color: locked
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.12),
              ),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.28),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  locked ? Icons.lock_rounded : Icons.play_arrow_rounded,
                  color: foreground,
                  size: 24,
                ),
                const SizedBox(width: 8),
                AnimatedSwitcher(
                  duration: ActDeckTheme.fast,
                  child: Text(
                    locked ? 'PANIC' : 'GO',
                    key: ValueKey(locked),
                    style: TextStyle(
                      color: foreground,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 210,
          child: Text(
            nextName,
            maxLines: 1,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: ActDeckTheme.faint,
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: HoverBuilder(
        builder: (context, hovered) => PressScale(
          onTap: onTap,
          scale: 0.94,
          child: AnimatedContainer(
            duration: ActDeckTheme.fast,
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: hovered ? ActDeckTheme.surfaceHigh : ActDeckTheme.surface,
              borderRadius: BorderRadius.circular(ActDeckTheme.radius),
              border: Border.all(
                color: hovered
                    ? ActDeckTheme.borderStrong
                    : ActDeckTheme.border,
              ),
            ),
            child: Icon(
              icon,
              color: hovered ? ActDeckTheme.text : ActDeckTheme.muted,
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}

class _PanicButton extends StatelessWidget {
  const _PanicButton({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final active = controller.panicActive;
    return Tooltip(
      message: tr(
        'Dừng tất cả ngay lập tức (Esc)',
        'Stop everything immediately (Esc)',
      ),
      child: PressScale(
        onTap: controller.panic,
        scale: 0.96,
        child: AnimatedContainer(
          duration: ActDeckTheme.medium,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: active
                ? ActDeckTheme.red
                : ActDeckTheme.red.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm + 1),
            border: Border.all(
              color: ActDeckTheme.red.withValues(alpha: active ? 1 : 0.5),
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.stop_circle_rounded,
                size: 18,
                color: active ? Colors.white : ActDeckTheme.red,
              ),
              const SizedBox(width: 7),
              Text(
                'PANIC',
                style: TextStyle(
                  color: active ? Colors.white : ActDeckTheme.red,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
