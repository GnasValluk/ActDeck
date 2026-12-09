import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;

import '../state/engine_controller.dart';
import '../theme.dart';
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
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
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
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _addAct,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Thêm act'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ActDeckTheme.text,
                      side: const BorderSide(color: ActDeckTheme.border),
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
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
      title: 'Thêm act',
      label: 'Tên tiết mục',
      initial: 'Tiết mục ${(controller.snapshot?.acts.length ?? 0) + 1}',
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
            top: actIndex == 0 ? 0 : 16,
            bottom: 8,
            left: 2,
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ActDeckTheme.surfaceHigh,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: ActDeckTheme.border),
                ),
                child: Text(
                  '${actIndex + 1}',
                  style: const TextStyle(
                    color: ActDeckTheme.accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Text(
                act.name,
                style: const TextStyle(
                  color: ActDeckTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if ((act.estimatedMinutes) > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '~${act.estimatedMinutes} phút',
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10,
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
                      color: ActDeckTheme.muted,
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              if (!controller.showMode) ...[
                const SizedBox(width: 6),
                _ActMenu(
                  onAddMedia: () =>
                      addMediaToAct(context, controller, actId: act.id),
                  onAddCue: (kind) =>
                      addSpecialCue(context, controller, kind, actId: act.id),
                  onRename: () => _renameAct(context),
                  onDelete: () => _deleteAct(context),
                ),
              ],
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: highlighted
                ? ActDeckTheme.accent.withValues(alpha: 0.07)
                : ActDeckTheme.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: highlighted
                  ? ActDeckTheme.accent.withValues(alpha: 0.65)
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
      title: 'Đổi tên act',
      label: 'Tên tiết mục',
      initial: act.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await controller.renameAct(act.id, name.trim());
  }

  Future<void> _deleteAct(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: 'Xóa act?',
      message:
          'Xóa "${act.name}" cùng toàn bộ ${act.cues.length} cue bên trong. '
          'Không thể hoàn tác.',
    );
    if (!confirmed) return;
    await controller.deleteAct(act.id);
  }
}

class _ActMenu extends StatelessWidget {
  const _ActMenu({
    required this.onAddMedia,
    required this.onAddCue,
    required this.onRename,
    required this.onDelete,
  });

  final VoidCallback onAddMedia;
  final ValueChanged<String> onAddCue;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Tùy chọn act',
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
          case 'rename':
            onRename();
          case 'delete':
            onDelete();
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'media',
          child: Text('Thêm media…', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: 'wait',
          child: Text('Thêm cue chờ…', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuItem(
          value: 'text',
          child: Text('Thêm chữ / lời…', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuItem(
          value: 'note',
          child: Text('Thêm ghi chú…', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuItem(
          value: 'stop',
          child: Text('Thêm cue dừng', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: 'rename',
          child: Text('Đổi tên act', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Text('Xóa act', style: TextStyle(fontSize: 12.5)),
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
      color: ActDeckTheme.accent.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: const Row(
        children: [
          Icon(
            Icons.move_to_inbox_rounded,
            size: 15,
            color: ActDeckTheme.accent,
          ),
          SizedBox(width: 8),
          Text(
            'Thả để thêm vào cuối act này',
            style: TextStyle(
              color: ActDeckTheme.accent,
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
    return InkWell(
      onTap: enabled ? onAdd : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(
              highlighted
                  ? Icons.move_to_inbox_rounded
                  : Icons.playlist_add_rounded,
              size: 17,
              color: highlighted ? ActDeckTheme.accent : ActDeckTheme.muted,
            ),
            const SizedBox(width: 9),
            Text(
              enabled
                  ? (highlighted
                        ? 'Thả để thêm cue vào act này'
                        : 'Kéo thả media vào đây hoặc bấm để thêm cue')
                  : 'Chưa có cue',
              style: TextStyle(
                color: highlighted ? ActDeckTheme.accent : ActDeckTheme.muted,
                fontSize: 11.5,
                fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CueRow extends StatelessWidget {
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
  Widget build(BuildContext context) {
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
        ? color.withValues(alpha: 0.13)
        : isNext
        ? ActDeckTheme.surfaceHigh.withValues(alpha: 0.55)
        : Colors.transparent;

    return InkWell(
      onTap: () => controller.selectCue(cue.id),
      onDoubleTap: () => controller.triggerCue(cue.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: background,
          border: Border(
            bottom: isLast
                ? BorderSide.none
                : const BorderSide(color: ActDeckTheme.border, width: 0.6),
            left: BorderSide(
              color: isNext || isPlaying ? color : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      index.toString().padLeft(2, '0'),
                      style: TextStyle(
                        color: isPlaying ? color : ActDeckTheme.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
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
                                      ? ActDeckTheme.muted
                                      : ActDeckTheme.text,
                                  fontSize: 13,
                                  fontWeight: isNext || isPlaying
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isNext) ...[
                              const SizedBox(width: 8),
                              _Pill(
                                label: 'TIẾP THEO',
                                color: ActDeckTheme.accent,
                              ),
                            ],
                            if (cue.hotkey != null) ...[
                              const SizedBox(width: 8),
                              _KeyCap(label: cue.hotkey!),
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
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatDuration(duration),
                              style: const TextStyle(
                                color: ActDeckTheme.muted,
                                fontSize: 10,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            if (cue.media != null) ...[
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  mediaName(cue.media),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: ActDeckTheme.muted,
                                    fontSize: 10,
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
                    _StateChip(
                      label: isPlaying
                          ? 'ĐANG CHẠY ${formatDuration(remaining)}'
                          : 'TẠM DỪNG',
                      color: isPlaying ? color : ActDeckTheme.yellow,
                      pulse: isPlaying,
                    )
                  else if (isNext)
                    const _StateChip(
                      label: 'SẴN SÀNG',
                      color: ActDeckTheme.accent,
                    )
                  else if (isDone)
                    const _StateChip(label: 'XONG', color: ActDeckTheme.muted)
                  else
                    IconButton(
                      tooltip: 'Chạy cue này',
                      onPressed: () => controller.triggerCue(cue.id),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      color: ActDeckTheme.muted,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                    ),
                ],
              ),
            ),
            if (isPlaying)
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: color.withValues(alpha: 0.1),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
          ],
        ),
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
      'fade' => Icons.gradient_rounded,
      'stop' => Icons.stop_circle_outlined,
      'note' => Icons.sticky_note_2_outlined,
      'group' => Icons.layers_outlined,
      _ => Icons.audiotrack_rounded,
    };
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Icon(icon, size: 15, color: color),
    );
  }
}

class _StateChip extends StatelessWidget {
  const _StateChip({
    required this.label,
    required this.color,
    this.pulse = false,
  });

  final String label;
  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 8,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: ActDeckTheme.background,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: ActDeckTheme.muted,
          fontSize: 8,
          fontWeight: FontWeight.w700,
        ),
      ),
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
        children: [
          Icon(
            dragging ? Icons.move_to_inbox_rounded : Icons.keyboard_rounded,
            size: 13,
            color: dragging ? ActDeckTheme.accent : ActDeckTheme.muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              dragging
                  ? 'Thả file media (hoặc cả thư mục) để thêm cue vào act đang trỏ tới'
                  : 'Kéo thả file vào đây để thêm cue · Space = GO · '
                        '← → = chọn cue · Esc = PANIC · F1–F8 = pad · '
                        'F9 = kiểm tra · Ctrl+S = lưu',
              style: TextStyle(
                color: dragging ? ActDeckTheme.accent : ActDeckTheme.muted,
                fontSize: 10,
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
        ? (anyAct ? 'act cuối cùng' : 'một act mới')
        : '“$actName”';
    return Container(
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: ActDeckTheme.background.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ActDeckTheme.accent.withValues(alpha: 0.8),
          width: 1.6,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        decoration: BoxDecoration(
          color: ActDeckTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ActDeckTheme.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 24,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.move_to_inbox_rounded,
              color: ActDeckTheme.accent,
              size: 26,
            ),
            const SizedBox(height: 8),
            Text(
              'Thả để thêm cue vào $target',
              style: const TextStyle(
                color: ActDeckTheme.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            const Text(
              'Audio, video, ảnh, chữ · thư mục sẽ được quét media bên trong',
              style: TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}
