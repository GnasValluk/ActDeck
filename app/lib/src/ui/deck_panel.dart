import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../rust/api.dart' as rust;
import '../state/engine_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'edit_dialogs.dart';

class DeckPanel extends StatefulWidget {
  const DeckPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  State<DeckPanel> createState() => _DeckPanelState();
}

class _DeckPanelState extends State<DeckPanel> {
  int _pageIndex = 0;
  bool _editing = false;

  Future<void> _addPage() async {
    final name = await promptText(
      context,
      title: tr('Trang deck mới', 'New deck page'),
      label: tr('Tên trang', 'Page name'),
      initial: tr('Trang {n}', 'Page {n}',  {'n': _pages.length + 1}),
    );
    if (name == null) return;
    await widget.controller.addDeckPage(name.trim());
    if (!mounted) return;
    setState(() {
      _pageIndex = 1 << 30; // clamped to the last page once the snapshot lands
      _editing = true;
    });
  }

  Future<void> _renamePage(rust.DeckPageView page) async {
    final name = await promptText(
      context,
      title: tr('Đổi tên trang', 'Rename page'),
      label: tr('Tên trang', 'Page name'),
      initial: page.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await widget.controller.renameDeckPage(page.id, name.trim());
  }

  Future<void> _deletePage(rust.DeckPageView page) async {
    final confirmed = await confirmAction(
      context,
      title: tr('Xóa trang deck?', 'Delete deck page?'),
      message: tr(
        'Xóa "{name}" cùng {count} pad trên trang này.',
        'Delete "{name}" and the {count} pads on this page.',
         {'name': page.name, 'count': page.pads.length},
      ),
    );
    if (!confirmed) return;
    await widget.controller.deleteDeckPage(page.id);
    if (!mounted) return;
    setState(() => _pageIndex = 0);
  }

  Future<void> _editPad(rust.DeckPageView page, [rust.PadView? pad]) async {
    final result = await showDialog<_PadResult>(
      context: context,
      builder: (_) => _PadDialog(controller: widget.controller, pad: pad),
    );
    if (result == null) return;
    if (result.delete) {
      if (pad != null) await widget.controller.deletePad(pad.id);
      return;
    }
    final cueId = result.cueId;
    if (cueId == null) return;
    await widget.controller.setPad(
      pageId: page.id,
      padId: pad?.id,
      label: result.label,
      cueId: cueId,
    );
  }

  List<rust.DeckPageView> get _pages =>
      widget.controller.snapshot?.deckPages ?? const <rust.DeckPageView>[];

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    if (pages.isEmpty) {
      return EmptyState(
        icon: Icons.grid_view_rounded,
        title: tr('Chưa có trang deck nào', 'No deck pages yet'),
        message: tr(
          'Thêm trang và gán cue vào pad để chạy nhanh khi đang diễn.',
          'Add a page and assign cues to pads for fast triggering mid-show.',
        ),
        action: FilledButton.icon(
          onPressed: _addPage,
          icon: const Icon(Icons.add_rounded, size: 16),
          label: Text(tr('Tạo trang deck', 'Create deck page')),
        ),
      );
    }
    final pageIndex = _pageIndex.clamp(0, pages.length - 1);
    final page = pages[pageIndex];
    final hasPads = page.pads.isNotEmpty;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: Row(
            children: [
              const SectionLabel('SOUNDBOARD'),
              const SizedBox(width: 16),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var index = 0; index < pages.length; index++)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _PageChip(
                            label: pages[index].name,
                            selected: index == pageIndex,
                            onTap: () => setState(() => _pageIndex = index),
                          ),
                        ),
                      if (_editing)
                        PopupMenuButton<String>(
                          tooltip: tr('Trang hiện tại', 'Current page'),
                          color: ActDeckTheme.surfaceHigh,
                          icon: const Icon(
                            Icons.more_horiz_rounded,
                            size: 17,
                            color: ActDeckTheme.muted,
                          ),
                          onSelected: (value) {
                            if (value == 'rename') _renamePage(page);
                            if (value == 'delete') _deletePage(page);
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'rename',
                              child: Text(tr('Đổi tên trang', 'Rename page')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              enabled: pages.length > 1,
                              child: Text(tr('Xóa trang', 'Delete page')),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: _addPage,
                tooltip: tr('Thêm trang', 'Add page'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.add_circle_outline_rounded,
                  size: 17,
                  color: ActDeckTheme.muted,
                ),
              ),
              const SizedBox(width: 2),
              TextButton.icon(
                onPressed: () => setState(() => _editing = !_editing),
                icon: Icon(
                  _editing ? Icons.check_rounded : Icons.edit_outlined,
                  size: 15,
                ),
                label: Text(
                  _editing ? tr('Xong', 'Done') : tr('Sửa deck', 'Edit deck'),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: _editing
                      ? ActDeckTheme.accentBright
                      : ActDeckTheme.muted,
                  textStyle: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                tr('{n} pad', '{n} pads',  {'n': page.pads.length}),
                style: const TextStyle(color: ActDeckTheme.faint, fontSize: 10),
              ),
            ],
          ),
        ),
        Expanded(
          child: !hasPads && !_editing
              ? EmptyState(
                  icon: Icons.add_to_photos_outlined,
                  title: tr(
                    'Trang "{name}" chưa có pad',
                    'Page "{name}" has no pads yet',
                     {'name': page.name},
                  ),
                  message: tr(
                    'Gán cue vào pad để chạy bằng một cú bấm.',
                    'Assign a cue to a pad to trigger it with one click.',
                  ),
                  action: FilledButton.icon(
                    onPressed: () => setState(() => _editing = true),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(tr('Thêm pad', 'Add pad')),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth > 980
                        ? 4
                        : constraints.maxWidth > 640
                        ? 3
                        : 2;
                    final count = page.pads.length + (_editing ? 1 : 0);
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 1.5,
                      ),
                      itemCount: count,
                      itemBuilder: (context, index) {
                        if (index >= page.pads.length) {
                          return _AddPadCard(onTap: () => _editPad(page));
                        }
                        final pad = page.pads[index];
                        return _PadCard(
                          pad: pad,
                          index: index,
                          editing: _editing,
                          onTap: _editing
                              ? () => _editPad(page, pad)
                              : pad.cueId == null
                              ? null
                              : () => widget.controller.triggerCue(pad.cueId!),
                        );
                      },
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Row(
            children: [
              Icon(
                _editing ? Icons.tune_rounded : Icons.touch_app_rounded,
                size: 13,
                color: ActDeckTheme.faint,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _editing
                      ? tr(
                          'Bấm pad để đổi cue hoặc xóa. Bấm "Xong" để chạy show.',
                          'Click a pad to change its cue or delete it. Click "Done" to perform.',
                        )
                      : tr(
                          'Bấm pad để chạy ngay. Phím tắt hiển thị góc phải.',
                          'Click a pad to trigger it. Shortcuts appear on the right.',
                        ),
                  style: const TextStyle(
                    color: ActDeckTheme.faint,
                    fontSize: 9.5,
                  ),
                ),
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
    return PressScale(
      onTap: onTap,
      scale: 0.96,
      child: AnimatedContainer(
        duration: ActDeckTheme.medium,
        curve: ActDeckTheme.curve,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? ActDeckTheme.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected
                ? ActDeckTheme.accent.withValues(alpha: 0.45)
                : ActDeckTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? ActDeckTheme.accentBright : ActDeckTheme.faint,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PadCard extends StatefulWidget {
  const _PadCard({
    required this.pad,
    required this.index,
    required this.editing,
    required this.onTap,
  });

  final rust.PadView pad;
  final int index;
  final bool editing;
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
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PressScale(
        onTap: widget.onTap,
        scale: 0.975,
        child: AnimatedScale(
          scale: _hovered && widget.onTap != null ? 1.008 : 1,
          duration: ActDeckTheme.fast,
          curve: ActDeckTheme.curve,
          child: AnimatedContainer(
            duration: ActDeckTheme.fast,
            curve: ActDeckTheme.curve,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                color.withValues(
                  alpha: playing ? 0.22 : (_hovered ? 0.12 : 0.07),
                ),
                ActDeckTheme.surface,
              ),
              borderRadius: BorderRadius.circular(ActDeckTheme.radius),
              border: Border.all(
                color: widget.editing
                    ? ActDeckTheme.accent.withValues(
                        alpha: _hovered ? 0.8 : 0.5,
                      )
                    : playing
                    ? color
                    : _hovered
                    ? color.withValues(alpha: 0.4)
                    : ActDeckTheme.border,
                width: playing ? 1.4 : 1,
              ),
              boxShadow: playing
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.16),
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
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${widget.index + 1}'.padLeft(2, '0'),
                        style: TextStyle(
                          color: color,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (widget.editing)
                      const Icon(
                        Icons.edit_rounded,
                        size: 14,
                        color: ActDeckTheme.accent,
                      )
                    else if (playing)
                      LiveDot(color: color, size: 5)
                    else if (widget.pad.key != null)
                      KeyCap(widget.pad.key!, accent: _hovered),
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
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  playing
                      ? tr('ĐANG CHẠY', 'PLAYING')
                      : widget.pad.cueId == null
                      ? tr('Chưa gán cue', 'No cue assigned')
                      : widget.pad.cueName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: playing ? color : ActDeckTheme.faint,
                    fontSize: 9.5,
                    fontWeight: playing ? FontWeight.w800 : FontWeight.w500,
                    letterSpacing: playing ? 0.6 : 0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddPadCard extends StatefulWidget {
  const _AddPadCard({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_AddPadCard> createState() => _AddPadCardState();
}

class _AddPadCardState extends State<_AddPadCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PressScale(
        onTap: widget.onTap,
        scale: 0.975,
        child: AnimatedContainer(
          duration: ActDeckTheme.fast,
          curve: ActDeckTheme.curve,
          decoration: BoxDecoration(
            color: _hovered ? ActDeckTheme.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(ActDeckTheme.radius),
            border: Border.all(
              color: ActDeckTheme.accent.withValues(
                alpha: _hovered ? 0.7 : 0.35,
              ),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add_rounded,
                size: 24,
                color: _hovered
                    ? ActDeckTheme.accentBright
                    : ActDeckTheme.accent,
              ),
              const SizedBox(height: 6),
              Text(
                tr('Thêm pad', 'Add pad'),
                style: TextStyle(
                  color: _hovered
                      ? ActDeckTheme.accentBright
                      : ActDeckTheme.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PadResult {
  const _PadResult({this.cueId, this.label = '', this.delete = false});

  final String? cueId;
  final String label;
  final bool delete;
}

class _PadDialog extends StatefulWidget {
  const _PadDialog({required this.controller, this.pad});

  final EngineController controller;
  final rust.PadView? pad;

  @override
  State<_PadDialog> createState() => _PadDialogState();
}

class _PadDialogState extends State<_PadDialog> {
  late final TextEditingController _label;
  String? _cueId;

  @override
  void initState() {
    super.initState();
    _label = TextEditingController(text: widget.pad?.label ?? '');
    _cueId = widget.pad?.cueId ?? _firstCueId;
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  String? get _firstCueId {
    for (final act in widget.controller.snapshot?.acts ?? const []) {
      for (final cue in act.cues) {
        if (cue.kind != 'group') return cue.id;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final acts = widget.controller.snapshot?.acts ?? const [];
    final cues = [
      for (final act in acts)
        for (final cue in act.cues)
          if (cue.kind != 'group') (act: act.name, cue: cue),
    ];
    return AlertDialog(
      backgroundColor: ActDeckTheme.surface,
      title: Text(
        widget.pad == null
            ? tr('Thêm pad', 'Add pad')
            : tr('Sửa pad', 'Edit pad'),
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (cues.isEmpty)
              Text(
                tr(
                  'Show chưa có cue nào để gán. Thêm media vào cue list trước.',
                  'This show has no cues to assign. Add media to the cue list first.',
                ),
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              )
            else ...[
              DropdownButtonFormField<String>(
                initialValue: _cueId,
                isDense: true,
                decoration: const InputDecoration(labelText: 'Cue'),
                style: const TextStyle(color: ActDeckTheme.text, fontSize: 12),
                dropdownColor: ActDeckTheme.surfaceHigh,
                items: [
                  for (final entry in cues)
                    DropdownMenuItem(
                      value: entry.cue.id,
                      child: Text(
                        '${entry.act} · ${entry.cue.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  setState(() {
                    _cueId = value;
                    if (_label.text.trim().isEmpty) {
                      for (final entry in cues) {
                        if (entry.cue.id == value) {
                          _label.text = entry.cue.name;
                          break;
                        }
                      }
                    }
                  });
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _label,
                decoration: InputDecoration(
                  labelText: tr('Nhãn trên pad', 'Pad label'),
                  helperText: tr(
                    'Trống = dùng tên cue.',
                    'Empty = use the cue name.',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                tr(
                  'Bấm pad sẽ chạy cue ngay, kể cả khi show đang diễn.',
                  'Clicking the pad triggers its cue immediately, even mid-show.',
                ),
                style: const TextStyle(
                  color: ActDeckTheme.muted,
                  fontSize: 10.5,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.pad != null && cues.isNotEmpty)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const _PadResult(delete: true)),
            style: TextButton.styleFrom(foregroundColor: ActDeckTheme.red),
            child: Text(tr('Xóa pad', 'Delete pad')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Hủy', 'Cancel')),
        ),
        FilledButton(
          onPressed: _cueId == null
              ? null
              : () => Navigator.of(
                  context,
                ).pop(_PadResult(cueId: _cueId, label: _label.text)),
          child: Text(tr('Lưu pad', 'Save pad')),
        ),
      ],
    );
  }
}
