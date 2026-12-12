import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../state/engine_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'format.dart';
import 'media_import.dart';
import 'quick_show_wizard.dart';

class LibraryPanel extends StatelessWidget {
  const LibraryPanel({super.key, required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    return Container(
      color: ActDeckTheme.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 8, 10),
            child: Row(
              children: [
                SectionLabel(tr('THƯ VIỆN MEDIA', 'MEDIA LIBRARY')),
                const Spacer(),
                IconButton(
                  tooltip: tr('Thêm media vào show', 'Add media to the show'),
                  onPressed: () => addMediaToAct(context, controller),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? _EmptyLibrary(controller: controller)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(9, 0, 9, 10),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final selected =
                          controller.selectedCue?.media == entry.path;
                      return _MediaTile(
                        entry: entry,
                        selected: selected,
                        onTap: () => controller.selectCue(entry.cueId),
                      );
                    },
                  ),
          ),
          _ProjectCard(controller: controller),
        ],
      ),
    );
  }

  List<_MediaEntry> _entries() {
    final snapshot = controller.snapshot;
    if (snapshot == null) return const [];
    final seen = <String>{};
    final entries = <_MediaEntry>[];
    for (final act in snapshot.acts) {
      for (final cue in act.cues) {
        final media = cue.media;
        if (media == null || media.isEmpty || !seen.add(media)) continue;
        entries.add(
          _MediaEntry(
            path: media,
            name: mediaName(media),
            kind: cue.kind,
            cueId: cue.id,
            cueName: cue.name,
          ),
        );
      }
    }
    return entries;
  }
}

class _MediaEntry {
  const _MediaEntry({
    required this.path,
    required this.name,
    required this.kind,
    required this.cueId,
    required this.cueName,
  });

  final String path;
  final String name;
  final String kind;
  final String cueId;
  final String cueName;
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final _MediaEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (entry.kind) {
      'video' => ActDeckTheme.blue,
      'image' => ActDeckTheme.purple,
      'text' => ActDeckTheme.yellow,
      _ => ActDeckTheme.accent,
    };
    final icon = switch (entry.kind) {
      'video' => Icons.movie_outlined,
      'image' => Icons.image_outlined,
      'text' => Icons.notes_rounded,
      _ => Icons.audiotrack_rounded,
    };
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: selected
            ? ActDeckTheme.accentSoft
            : (hovered ? ActDeckTheme.surfaceHigh : Colors.transparent),
        borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
        child: InkWell(
          borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
          onTap: onTap,
          hoverColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ActDeckTheme.radiusSm),
              border: Border.all(
                color: selected
                    ? ActDeckTheme.accent.withValues(alpha: 0.35)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, color: color, size: 15),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected
                              ? ActDeckTheme.accentBright
                              : ActDeckTheme.text,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        entry.cueName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ActDeckTheme.faint,
                          fontSize: 9.5,
                        ),
                      ),
                    ],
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

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.folder_copy_outlined,
      title: tr('Chưa có media', 'No media yet'),
      message: tr(
        'Thêm file hoặc tạo nhanh từ một thư mục.',
        'Add files or build a show from a folder.',
      ),
      action: Column(
        children: [
          OutlinedButton.icon(
            onPressed: () => addMediaToAct(context, controller),
            icon: const Icon(Icons.add_rounded, size: 15),
            label: Text(tr('Thêm file', 'Add files')),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: () => showQuickShowWizard(context, controller),
            icon: const Icon(Icons.auto_awesome_motion_rounded, size: 15),
            label: Text(tr('Tạo nhanh từ thư mục', 'Quick show from a folder')),
          ),
        ],
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.controller});

  final EngineController controller;

  @override
  Widget build(BuildContext context) {
    final outputs = controller.snapshot?.outputs;
    return Container(
      margin: const EdgeInsets.all(9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ActDeckTheme.surface,
        borderRadius: BorderRadius.circular(ActDeckTheme.radius),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(tr('OUTPUT', 'OUTPUT')),
          const SizedBox(height: 9),
          _OutputRow(
            icon: Icons.speaker_rounded,
            label: outputs?.audioDevice ?? 'default',
          ),
          const SizedBox(height: 6),
          _OutputRow(
            icon: Icons.tv_rounded,
            label: outputs == null || outputs.screens.isEmpty
                ? tr('Chưa chọn màn hình', 'No display selected')
                : tr(
                    '{n} màn hình · display {id}',
                    '{n} displays · display {id}',
                     {
                      'n': outputs.screens.length,
                      'id': outputs.screens.first.display,
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _OutputRow extends StatelessWidget {
  const _OutputRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 13, color: ActDeckTheme.faint),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: ActDeckTheme.muted, fontSize: 10.5),
          ),
        ),
      ],
    );
  }
}
