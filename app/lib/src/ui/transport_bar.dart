import 'package:flutter/material.dart';

import '../state/engine_controller.dart';
import '../theme.dart';
import 'format.dart';

class TransportBar extends StatelessWidget {
  const TransportBar({super.key, required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final playing = controller.playingCue;
    final next = controller.selectedCue;
    final time = playing?.remainingSecs ?? next?.durationSecs ?? 0;
    final timeLabel = playing != null ? 'CÒN LẠI' : 'CUE KẾ';

    return Container(
      height: 94,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: ActDeckTheme.panel,
        border: Border(top: BorderSide(color: ActDeckTheme.border)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 178,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  timeLabel,
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  formatDuration(time),
                  style: TextStyle(
                    color: playing != null
                        ? ActDeckTheme.text
                        : ActDeckTheme.muted,
                    fontSize: 27,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    letterSpacing: -0.8,
                  ),
                ),
                Text(
                  playing != null
                      ? playing.name
                      : (next != null ? 'Tiếp: ${next.name}' : 'Hết danh sách'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const _Divider(),
          const Spacer(),
          _RoundButton(
            icon: Icons.skip_previous_rounded,
            tooltip: 'Cue trước (←)',
            onTap: controller.previous,
          ),
          const SizedBox(width: 12),
          _GoButton(controller: controller),
          const SizedBox(width: 12),
          _RoundButton(
            icon: Icons.skip_next_rounded,
            tooltip: 'Cue tiếp theo (→)',
            onTap: controller.next,
          ),
          const Spacer(),
          const _Divider(),
          const SizedBox(width: 16),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _PanicButton(controller: controller),
              const SizedBox(height: 5),
              const Text(
                'ESC = dừng tất cả',
                style: TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GoButton extends StatelessWidget {
  const _GoButton({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final locked = controller.panicActive;
    final nextName = controller.selectedCue?.name ?? 'Hết danh sách';
    final color = locked ? ActDeckTheme.red : ActDeckTheme.accent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 194,
          height: 54,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: controller.go,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: locked
                        ? [const Color(0xFF7F1D1D), const Color(0xFF991B1B)]
                        : [const Color(0xFFF97316), const Color(0xFFEA580C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.35),
                      blurRadius: 22,
                      offset: const Offset(0, 5),
                    ),
                  ],
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      locked ? Icons.lock_rounded : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: 26,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      locked ? 'PANIC' : 'GO',
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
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
              color: ActDeckTheme.muted,
              fontSize: 9.5,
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
      child: Material(
        color: ActDeckTheme.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ActDeckTheme.border),
            ),
            child: Icon(icon, color: ActDeckTheme.text, size: 22),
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
    return OutlinedButton.icon(
      onPressed: controller.panic,
      icon: const Icon(Icons.stop_circle_rounded, size: 19),
      label: const Text('PANIC'),
      style: OutlinedButton.styleFrom(
        foregroundColor: ActDeckTheme.red,
        side: BorderSide(
          color: ActDeckTheme.red.withValues(alpha: 0.55),
          width: 1.2,
        ),
        backgroundColor: ActDeckTheme.red.withValues(alpha: 0.08),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        textStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 44,
      color: ActDeckTheme.border,
      margin: const EdgeInsets.symmetric(horizontal: 18),
    );
  }
}
