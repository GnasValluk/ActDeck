import 'package:flutter/material.dart';

import '../rust/api.dart' as rust;

import '../state/engine_controller.dart';
import '../theme.dart';
import 'edit_dialogs.dart';
import 'format.dart';
import 'media_import.dart';

class CueListPanel extends StatelessWidget {
  const CueListPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    if (snapshot == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        for (var actIndex = 0; actIndex < snapshot.acts.length; actIndex++)
          _ActSection(
            controller: controller,
            actIndex: actIndex,
            act: snapshot.acts[actIndex],
          ),
        if (!controller.showMode) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _addAct(context),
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
        const _CueHint(),
      ],
    );
  }

  Future<void> _addAct(BuildContext context) async {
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
    required this.controller,
    required this.actIndex,
    required this.act,
  });

  final EngineController controller;
  final int actIndex;
  final rust.ActView act;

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
                  onRename: () => _renameAct(context),
                  onDelete: () => _deleteAct(context),
                ),
              ],
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: ActDeckTheme.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: ActDeckTheme.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (act.cues.isEmpty)
                _EmptyAct(
                  enabled: !controller.showMode,
                  onAdd: () =>
                      addMediaToAct(context, controller, actId: act.id),
                ),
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
    required this.onRename,
    required this.onDelete,
  });

  final VoidCallback onAddMedia;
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

class _EmptyAct extends StatelessWidget {
  const _EmptyAct({required this.enabled, required this.onAdd});

  final bool enabled;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onAdd : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            const Icon(
              Icons.playlist_add_rounded,
              size: 17,
              color: ActDeckTheme.muted,
            ),
            const SizedBox(width: 9),
            Text(
              enabled ? 'Thêm media để tạo cue đầu tiên' : 'Chưa có cue',
              style: const TextStyle(color: ActDeckTheme.muted, fontSize: 11.5),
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
  const _CueHint();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(Icons.keyboard_rounded, size: 13, color: ActDeckTheme.muted),
          SizedBox(width: 6),
          Expanded(
            child: Text(
              'Space = GO · ← → = chọn cue · Esc = PANIC · F1–F8 = pad · Ctrl+S = lưu',
              style: TextStyle(color: ActDeckTheme.muted, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}
