import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';

class DeckPanel extends StatefulWidget {
  const DeckPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  State<DeckPanel> createState() => _DeckPanelState();
}

class _DeckPanelState extends State<DeckPanel> {
  int _pageIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages =
        widget.controller.snapshot?.deckPages ?? const <rust.DeckPageView>[];
    if (pages.isEmpty) {
      return const Center(
        child: Text(
          'Chưa có trang deck nào.',
          style: TextStyle(color: ActDeckTheme.muted),
        ),
      );
    }
    final pageIndex = _pageIndex.clamp(0, pages.length - 1);
    final page = pages[pageIndex];

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Row(
            children: [
              const Icon(
                Icons.grid_view_rounded,
                size: 15,
                color: ActDeckTheme.muted,
              ),
              const SizedBox(width: 8),
              const Text(
                'SOUNDBOARD',
                style: TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(width: 14),
              for (var index = 0; index < pages.length; index++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _PageChip(
                    label: pages[index].name,
                    selected: index == pageIndex,
                    onTap: () => setState(() => _pageIndex = index),
                  ),
                ),
              const Spacer(),
              Text(
                '${page.pads.length} pad',
                style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth > 980
                  ? 4
                  : constraints.maxWidth > 640
                  ? 3
                  : 2;
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.5,
                ),
                itemCount: page.pads.length,
                itemBuilder: (context, index) {
                  final pad = page.pads[index];
                  return _PadCard(
                    pad: pad,
                    index: index,
                    onTap: pad.cueId == null
                        ? null
                        : () => widget.controller.triggerCue(pad.cueId!),
                  );
                },
              );
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Row(
            children: [
              Icon(
                Icons.touch_app_rounded,
                size: 13,
                color: ActDeckTheme.muted,
              ),
              SizedBox(width: 6),
              Text(
                'Bấm pad để chạy ngay. Phím tắt hiển thị góc phải.',
                style: TextStyle(color: ActDeckTheme.muted, fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PageChip extends StatelessWidget {
  const _PageChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? ActDeckTheme.accent.withValues(alpha: 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? ActDeckTheme.accent : ActDeckTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? ActDeckTheme.accent : ActDeckTheme.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PadCard extends StatefulWidget {
  const _PadCard({required this.pad, required this.index, required this.onTap});

  final rust.PadView pad;
  final int index;
  final VoidCallback? onTap;

  @override
  State<_PadCard> createState() => _PadCardState();
}

class _PadCardState extends State<_PadCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = ActDeckTheme.parse(widget.pad.color);
    final playing = widget.pad.isPlaying;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color.alphaBlend(
                  color.withValues(alpha: playing ? 0.34 : 0.18),
                  ActDeckTheme.panel,
                ),
                ActDeckTheme.panel,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: playing
                  ? color
                  : _hovered
                  ? color.withValues(alpha: 0.45)
                  : ActDeckTheme.border,
              width: playing ? 1.4 : 1,
            ),
            boxShadow: playing
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.22),
                      blurRadius: 20,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${widget.index + 1}'.padLeft(2, '0'),
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (widget.pad.key != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: ActDeckTheme.background,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: ActDeckTheme.border),
                      ),
                      child: Text(
                        widget.pad.key!,
                        style: const TextStyle(
                          color: ActDeckTheme.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                widget.pad.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ActDeckTheme.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  if (playing) ...[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      playing ? 'ĐANG CHẠY' : widget.pad.cueName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: playing ? color : ActDeckTheme.muted,
                        fontSize: 10,
                        fontWeight: playing ? FontWeight.w800 : FontWeight.w500,
                        letterSpacing: playing ? 0.5 : 0,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
