import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../rust/api.dart' as rust;

import '../state/engine_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'drop_targeting.dart';
import 'edit_dialogs.dart';
import 'format.dart';
import 'media_import.dart';
import 'special_cues.dart';

class CueListPanel extends StatefulWidget {
  const CueListPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  State<CueListPanel> createState() => _CueListPanelState();
}

class _CueListPanelState extends State<CueListPanel> {
  /// Act widgets need a stable render object so a drag can be mapped to the act
  /// under the pointer.
  final Map<String, GlobalKey> _actKeys = {};
  bool _dragging = false;
  String? _hoverActId;

  EngineController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    if (snapshot == null) return const SizedBox.shrink();

    final actIds = snapshot.acts.map((act) => act.id).toSet();
    _actKeys.removeWhere((id, _) => !actIds.contains(id));

    return DropTarget(
      enable: !controller.showMode,
      onDragEntered: (details) => _onDragUpdate(details.globalPosition),
      onDragUpdated: (details) => _onDragUpdate(details.globalPosition),
      onDragExited: (_) {
        if (_dragging) {
          setState(() {
            _dragging = false;
            _hoverActId = null;
          });
        }
      },
      onDragDone: _onDrop,
      child: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 26),
            children: [
              for (
                var actIndex = 0;
                actIndex < snapshot.acts.length;
                actIndex++
              )
                _ActSection(
                  key: _keyFor(snapshot.acts[actIndex].id),
                  controller: controller,
                  actIndex: actIndex,
                  act: snapshot.acts[actIndex],
                  highlighted:
                      _dragging && _hoverActId == snapshot.acts[actIndex].id,
                ),
              if (!controller.showMode) ...[
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _addAct,
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: Text(tr('Thêm act', 'Add act')),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              _CueHint(dragging: _dragging),
            ],
          ),
          if (_dragging && !controller.showMode)
            Positioned.fill(
              child: IgnorePointer(
                child: _DropOverlay(
                  actName: _hoverActName,
                  anyAct: actIds.isNotEmpty,
                ),
              ),
            ),
        ],
      ),
    );
  }

  GlobalKey _keyFor(String actId) => _actKeys.putIfAbsent(actId, GlobalKey.new);

  String? get _hoverActName {
    final id = _hoverActId;
    if (id == null) return null;
    for (final act in controller.snapshot?.acts ?? const <rust.ActView>[]) {
      if (act.id == id) return act.name;
    }
    return null;
  }

  List<({String id, Rect rect})> _actRects() {
    final rects = <({String id, Rect rect})>[];
    for (final act in controller.snapshot?.acts ?? const <rust.ActView>[]) {
      final box = _actKeys[act.id]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      rects.add((id: act.id, rect: box.localToGlobal(Offset.zero) & box.size));
    }
    return rects;
  }

  void _onDragUpdate(Offset globalPosition) {
    final actId = actIdAtPosition(_actRects(), globalPosition);
    if (_dragging && actId == _hoverActId) return;
    setState(() {
      _dragging = true;
      _hoverActId = actId;
    });
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    final actId = actIdAtPosition(_actRects(), details.globalPosition);
    setState(() {
      _dragging = false;
      _hoverActId = null;
    });
    if (!mounted || details.files.isEmpty) return;
    await importMediaPaths(
      context,
      controller,
      actId: actId,
      paths: details.files.map((file) => file.path),
    );
  }

  Future<void> _addAct() async {
    final name = await promptText(
      context,
      title: tr('Thêm act', 'Add act'),
      label: tr('Tên tiết mục', 'Act name'),
      initial: tr(
        'Tiết mục {n}',
        'Act {n}',
         {'n': (controller.snapshot?.acts.length ?? 0) + 1},
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await controller.addAct(name.trim());
  }
}

class _ActSection extends StatelessWidget {
  const _ActSection({
    super.key,
    required this.controller,
    required this.actIndex,
    required this.act,
    this.highlighted = false,
  });

  final EngineController controller;
  final int actIndex;
  final rust.ActView act;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(
            top: actIndex == 0 ? 0 : 18,
            bottom: 8,
            left: 2,
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: ActDeckTheme.medium,
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: highlighted
                      ? ActDeckTheme.accent
                      : ActDeckTheme.accentSoft,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: ActDeckTheme.accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  '${actIndex + 1}',
                  style: TextStyle(
                    color: highlighted
                        ? ActDeckTheme.onAccent
                        : ActDeckTheme.accentBright,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  act.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ActDeckTheme.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              if ((act.estimatedMinutes) > 0) ...[
                const SizedBox(width: 8),
                Text(
                  tr(
                    '~{n} phút',
                    '~{n} min',
                     {'n': act.estimatedMinutes},
                  ),
                  style: const TextStyle(
                    color: ActDeckTheme.faint,
                    fontSize: 9.5,
                  ),
                ),
              ],
              const Spacer(),
              if ((act.notes).isNotEmpty)
                Flexible(
                  child: Text(
                    act.notes,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: ActDeckTheme.faint,
                      fontSize: 9.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              if (!controller.showMode) ...[
                const SizedBox(width: 4),
                _ActMenu(
                  onAddMedia: () =>
                      addMediaToAct(context, controller, actId: act.id),
                  onAddCue: (kind) =>
                      addSpecialCue(context, controller, kind, actId: act.id),
                  onAddGroup: () =>
                      addGroupCue(context, controller, actId: act.id),
                  onImportCsv: () =>
                      importCsvCues(context, controller, actId: act.id),
                  onRename: () => _renameAct(context),
                  onDelete: () => _deleteAct(context),
                ),
              ],
            ],
          ),
        ),
        AnimatedContainer(
          duration: ActDeckTheme.medium,
          curve: ActDeckTheme.curve,
          decoration: BoxDecoration(
            color: highlighted ? ActDeckTheme.accentSoft : ActDeckTheme.surface,
            borderRadius: BorderRadius.circular(ActDeckTheme.radius),
            border: Border.all(
              color: highlighted
                  ? ActDeckTheme.accent.withValues(alpha: 0.7)
                  : ActDeckTheme.border,
              width: highlighted ? 1.4 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (act.cues.isEmpty)
                _EmptyAct(
                  enabled: !controller.showMode,
                  highlighted: highlighted,
                  onAdd: () =>
                      addMediaToAct(context, controller, actId: act.id),
                ),
              if (highlighted && act.cues.isNotEmpty) ...[const _DropRow()],
              for (var cueIndex = 0; cueIndex < act.cues.length; cueIndex++)
                _CueRow(
                  controller: controller,
                  cue: act.cues[cueIndex],
                  index: cueIndex + 1,
                  isLast: cueIndex == act.cues.length - 1,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _renameAct(BuildContext context) async {
    final name = await promptText(
      context,
      title: tr('Đổi tên act', 'Rename act'),
      label: tr('Tên tiết mục', 'Act name'),
      initial: act.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await controller.renameAct(act.id, name.trim());
  }

  Future<void> _deleteAct(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: tr('Xóa act?', 'Delete act?'),
      message: tr(
        'Xóa "{name}" cùng toàn bộ {count} cue bên trong. Không thể hoàn tác.',
        'Delete "{name}" and all {count} cues inside it. This cannot be undone.',
         {'name': act.name, 'count': act.cues.length},
      ),
    );
    if (!confirmed) return;
    await controller.deleteAct(act.id);
  }
}

class _ActMenu extends StatelessWidget {
  const _ActMenu({
    required this.onAddMedia,
    required this.onAddCue,
    required this.onAddGroup,
    required this.onImportCsv,
    required this.onRename,
    required this.onDelete,
  });

  final VoidCallback onAddMedia;
  final ValueChanged<String> onAddCue;
  final VoidCallback onAddGroup;
  final VoidCallback onImportCsv;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: tr('Tùy chọn act', 'Act options'),
      icon: const Icon(Icons.more_horiz_rounded, size: 17),
      color: ActDeckTheme.surfaceHigh,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      onSelected: (value) {
        switch (value) {
          case 'media':
            onAddMedia();
          case 'wait':
          case 'text':
          case 'note':
          case 'stop':
            onAddCue(value);
          case 'group':
            onAddGroup();
          case 'csv':
            onImportCsv();
          case 'rename':
            onRename();
          case 'delete':
            onDelete();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'media',
          child: Text(
            tr('Thêm media…', 'Add media…'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'wait',
          child: Text(
            tr('Thêm cue chờ…', 'Add wait cue…'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem(
          value: 'text',
          child: Text(
            tr('Thêm chữ / lời…', 'Add text / lyrics…'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem(
          value: 'note',
          child: Text(
            tr('Thêm ghi chú…', 'Add note…'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem(
          value: 'stop',
          child: Text(
            tr('Thêm cue dừng', 'Add stop cue'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem(
          value: 'group',
          child: Text(
            tr('Thêm nhóm cue…', 'Add cue group…'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem(
          value: 'csv',
          child: Text(
            tr('Import CSV…', 'Import CSV…'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'rename',
          child: Text(
            tr('Đổi tên act', 'Rename act'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            tr('Xóa act', 'Delete act'),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      ],
    );
  }
}

class _DropRow extends StatelessWidget {
  const _DropRow();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: ActDeckTheme.accentSoft,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          const Icon(
            Icons.move_to_inbox_rounded,
            size: 15,
            color: ActDeckTheme.accentBright,
          ),
          const SizedBox(width: 8),
          Text(
            tr(
              'Thả để thêm vào cuối act này',
              'Drop to add to the end of this act',
            ),
            style: const TextStyle(
              color: ActDeckTheme.accentBright,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyAct extends StatelessWidget {
  const _EmptyAct({
    required this.enabled,
    required this.onAdd,
    this.highlighted = false,
  });

  final bool enabled;
  final VoidCallback onAdd;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: hovered && enabled
            ? Colors.white.withValues(alpha: 0.02)
            : Colors.transparent,
        child: InkWell(
          onTap: enabled ? onAdd : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Row(
              children: [
                Icon(
                  highlighted
                      ? Icons.move_to_inbox_rounded
                      : Icons.playlist_add_rounded,
                  size: 17,
                  color: highlighted
                      ? ActDeckTheme.accentBright
                      : ActDeckTheme.faint,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    enabled
                        ? (highlighted
                              ? tr(
                                  'Thả để thêm cue vào act này',
                                  'Drop to add cues to this act',
                                )
                              : tr(
                                  'Kéo thả media vào đây hoặc bấm để thêm cue',
                                  'Drag media here or click to add a cue',
                                ))
                        : tr('Chưa có cue', 'No cues yet'),
                    style: TextStyle(
                      color: highlighted
                          ? ActDeckTheme.accentBright
                          : ActDeckTheme.faint,
                      fontSize: 11,
                      fontWeight: highlighted
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
                if (enabled && !highlighted)
                  const Icon(
                    Icons.add_rounded,
                    size: 15,
                    color: ActDeckTheme.faint,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CueRow extends StatefulWidget {
  const _CueRow({
    required this.controller,
    required this.cue,
    required this.index,
    required this.isLast,
  });

  final EngineController controller;
  final rust.CueView cue;
  final int index;
  final bool isLast;

  @override
  State<_CueRow> createState() => _CueRowState();
}

class _CueRowState extends State<_CueRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cue = widget.cue;
    final color = ActDeckTheme.parse(cue.color);
    final state = cue.state;
    final isNext = cue.isNext;
    final isPlaying = state == 'playing';
    final isPaused = state == 'paused';
    final isDone = state == 'done';
    final duration = cue.durationSecs;
    final elapsed = cue.elapsedSecs;
    final remaining = cue.remainingSecs;
    final progress = duration <= 0 ? 0.0 : (elapsed / duration).clamp(0.0, 1.0);

    final background = isPlaying
        ? color.withValues(alpha: 0.09)
        : isNext
        ? ActDeckTheme.accent.withValues(alpha: 0.055)
        : _hovered
        ? Colors.white.withValues(alpha: 0.028)
        : Colors.transparent;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onDoubleTap: () => widget.controller.triggerCue(cue.id),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => widget.controller.selectCue(cue.id),
            hoverColor: Colors.transparent,
            splashColor: color.withValues(alpha: 0.06),
            child: AnimatedContainer(
              duration: ActDeckTheme.fast,
              curve: ActDeckTheme.curve,
              decoration: BoxDecoration(
                color: background,
                border: Border(
                  bottom: widget.isLast
                      ? BorderSide.none
                      : const BorderSide(
                          color: ActDeckTheme.border,
                          width: 0.7,
                        ),
                  left: BorderSide(
                    color: isPlaying
                        ? color
                        : (isNext ? ActDeckTheme.accent : Colors.transparent),
                    width: 3,
                  ),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          child: Text(
                            widget.index.toString().padLeft(2, '0'),
                            style: TextStyle(
                              color: isPlaying
                                  ? color
                                  : (isNext
                                        ? ActDeckTheme.accent
                                        : ActDeckTheme.faint),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        _KindIcon(kind: cue.kind, color: color),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      cue.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isDone
                                            ? ActDeckTheme.faint
                                            : ActDeckTheme.text,
                                        fontSize: 12.5,
                                        fontWeight: isNext || isPlaying
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (isNext) ...[
                                    const SizedBox(width: 8),
                                    StatusPill(
                                      label: tr('TIẾP THEO', 'NEXT'),
                                      color: ActDeckTheme.accent,
                                      dense: true,
                                    ),
                                  ],
                                  if (cue.hotkey != null) ...[
                                    const SizedBox(width: 8),
                                    KeyCap(cue.hotkey!, accent: isNext),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Text(
                                    cue.kindLabel,
                                    style: TextStyle(
                                      color: color,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const _MetaDot(),
                                  Text(
                                    formatDuration(duration),
                                    style: const TextStyle(
                                      color: ActDeckTheme.faint,
                                      fontSize: 9.5,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  if (cue.media != null) ...[
                                    const _MetaDot(),
                                    Flexible(
                                      child: Text(
                                        mediaName(cue.media),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: ActDeckTheme.faint,
                                          fontSize: 9.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (isPlaying || isPaused)
                          StatusPill(
                            label: isPlaying
                                ? tr(
                                    'ĐANG CHẠY {time}',
                                    'PLAYING {time}',
                                     {'time': formatDuration(remaining)},
                                  )
                                : tr('TẠM DỪNG', 'PAUSED'),
                            color: isPlaying ? color : ActDeckTheme.yellow,
                            pulse: isPlaying,
                            dense: true,
                          )
                        else if (isNext)
                          StatusPill(
                            label: tr('SẴN SÀNG', 'READY'),
                            color: ActDeckTheme.accent,
                            dense: true,
                          )
                        else if (isDone)
                          StatusPill(
                            label: tr('XONG', 'DONE'),
                            color: ActDeckTheme.faint,
                            dense: true,
                          )
                        else
                          HoverBuilder(
                            builder: (context, hoveredPlay) => PressScale(
                              onTap: () => widget.controller.triggerCue(cue.id),
                              scale: 0.9,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: hoveredPlay
                                      ? color.withValues(alpha: 0.16)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                  color: hoveredPlay
                                      ? color
                                      : ActDeckTheme.faint,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isPlaying || isPaused)
                    SmoothProgress(
                      value: progress,
                      color: color,
                      height: 2,
                      background: color.withValues(alpha: 0.1),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaDot extends StatelessWidget {
  const _MetaDot();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 7),
      child: Text(
        '·',
        style: TextStyle(color: ActDeckTheme.faint, fontSize: 9.5),
      ),
    );
  }
}

class _KindIcon extends StatelessWidget {
  const _KindIcon({required this.kind, required this.color});

  final String kind;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final icon = switch (kind) {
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
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.16)),
      ),
      child: Icon(icon, size: 15, color: color),
    );
  }
}

class _CueHint extends StatelessWidget {
  const _CueHint({this.dragging = false});

  final bool dragging;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            dragging ? Icons.move_to_inbox_rounded : Icons.keyboard_rounded,
            size: 13,
            color: dragging ? ActDeckTheme.accent : ActDeckTheme.faint,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              dragging
                  ? tr(
                      'Thả file media (hoặc cả thư mục) để thêm cue vào act đang trỏ tới',
                      'Drop media files (or a folder) to add cues to the highlighted act',
                    )
                  : tr(
                      'Kéo thả file vào đây để thêm cue · Space = GO · '
                          '← → = chọn cue · Esc = PANIC · F1–F8 = pad · '
                          'F9 = kiểm tra · Ctrl+S = lưu',
                      'Drag files here to add cues · Space = GO · '
                          '← → = select cue · Esc = PANIC · F1–F8 = pad · '
                          'F9 = preflight · Ctrl+S = save',
                    ),
              style: TextStyle(
                color: dragging ? ActDeckTheme.accent : ActDeckTheme.faint,
                fontSize: 9.5,
                height: 1.4,
                fontWeight: dragging ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.actName, required this.anyAct});

  final String? actName;
  final bool anyAct;

  @override
  Widget build(BuildContext context) {
    final target = actName == null
        ? (anyAct
              ? tr('act cuối cùng', 'the last act')
              : tr('một act mới', 'a new act'))
        : '“$actName”';
    return Container(
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: ActDeckTheme.background.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(ActDeckTheme.radiusLg),
        border: Border.all(
          color: ActDeckTheme.accent.withValues(alpha: 0.8),
          width: 1.6,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        decoration: BoxDecoration(
          color: ActDeckTheme.surface,
          borderRadius: BorderRadius.circular(ActDeckTheme.radius),
          border: Border.all(color: ActDeckTheme.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x77000000),
              blurRadius: 28,
              spreadRadius: 2,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: ActDeckTheme.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.move_to_inbox_rounded,
                color: ActDeckTheme.accentBright,
                size: 22,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Thả để thêm cue vào {target}',
                'Drop to add cues to {target}',
                 {'target': target},
              ),
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Audio, video, ảnh, chữ · thư mục sẽ được quét media bên trong',
                'Audio, video, images, text · folders are scanned for media',
              ),
              style: const TextStyle(color: ActDeckTheme.faint, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}
