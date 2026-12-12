import 'package:flutter/material.dart';

import '../theme.dart';

/// Small uppercase section label with the brand tick. Used across panels.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key, this.trailing, this.padding});

  final String label;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 3,
            height: 10,
            decoration: BoxDecoration(
              color: ActDeckTheme.accent,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 8),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

/// Compact rounded status chip.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.pulse = false,
    this.dense = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool pulse;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: ActDeckTheme.medium,
      curve: ActDeckTheme.curve,
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse)
            LiveDot(color: color, size: dense ? 5 : 6)
          else if (icon != null)
            Icon(icon, size: dense ? 10 : 11, color: color),
          if (pulse || icon != null) SizedBox(width: dense ? 5 : 6),
          AnimatedSwitcher(
            duration: ActDeckTheme.medium,
            switchInCurve: ActDeckTheme.curve,
            switchOutCurve: Curves.easeIn,
            child: Text(
              label,
              key: ValueKey(label),
              style: TextStyle(
                color: color,
                fontSize: dense ? 8.5 : 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.55,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tiny dot that gently breathes when [pulse] is true.
class LiveDot extends StatefulWidget {
  const LiveDot({
    super.key,
    required this.color,
    this.size = 7,
    this.pulse = true,
  });

  final Color color;
  final double size;
  final bool pulse;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant LiveDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.pulse && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final value = widget.pulse ? _controller.value : 1.0;
        return SizedBox(
          width: size * 1.9,
          height: size * 1.9,
          child: Center(
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.16 + 0.24 * value),
                    blurRadius: 3 + 7 * value,
                    spreadRadius: 1 + 2 * value,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tracks hover state and hands it to a builder.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({
    super.key,
    required this.builder,
    this.cursor = SystemMouseCursors.click,
  });

  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(context, _hovered),
    );
  }
}

/// Gives tap targets a restrained press-in scale.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.972,
    this.duration = const Duration(milliseconds: 110),
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final Duration duration;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _pressed = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: widget.duration,
        curve: ActDeckTheme.curve,
        child: widget.child,
      ),
    );
  }
}

/// Fade + rise entrance used when a panel or list appears.
class Entrance extends StatelessWidget {
  const Entrance({
    super.key,
    required this.child,
    this.duration = ActDeckTheme.slow,
    this.offset = 10,
  });

  final Widget child;
  final Duration duration;
  final double offset;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: ActDeckTheme.curve,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * offset),
          child: child,
        ),
      ),
    );
  }
}

/// Friendly empty state shared by the panels.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: ActDeckTheme.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ActDeckTheme.border),
              ),
              child: Icon(icon, color: ActDeckTheme.faint, size: 21),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 5),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ActDeckTheme.faint,
                  fontSize: 10.5,
                  height: 1.45,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// Physical-looking keyboard cap.
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key, this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: accent ? ActDeckTheme.accentSoft : ActDeckTheme.background,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: accent ? ActDeckTheme.accentDeep : ActDeckTheme.borderStrong,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent ? ActDeckTheme.accentBright : ActDeckTheme.muted,
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Thin, smoothly-running progress line that does not fight the 200 ms tick.
class SmoothProgress extends StatelessWidget {
  const SmoothProgress({
    super.key,
    required this.value,
    required this.color,
    this.height = 2.5,
    this.background = ActDeckTheme.border,
    this.duration = const Duration(milliseconds: 240),
  });

  final double value;
  final Color color;
  final double height;
  final Color background;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final target = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: background),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: target),
              duration: duration,
              curve: Curves.linear,
              builder: (context, animated, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: animated.clamp(0.0, 1.0),
                child: ColoredBox(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
