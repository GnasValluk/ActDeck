import 'package:flutter/material.dart';

import '../state/engine_controller.dart';
import '../theme.dart';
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
            padding: const EdgeInsets.fromLTRB(16, 18, 12, 10),
            child: Row(
              children: [
                const Text(
                  'THƯ VIỆN MEDIA',
                  style: TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Thêm media vào show',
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
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 3),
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
      'image' => const Color(0xFFA78BFA),
      'text' => ActDeckTheme.yellow,
      _ => ActDeckTheme.accent,
    };
    final icon = switch (entry.kind) {
      'video' => Icons.movie_outlined,
      'image' => Icons.image_outlined,
      'text' => Icons.notes_rounded,
      _ => Icons.audiotrack_rounded,
    };
    return Material(
      color: selected ? color.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, color: color, size: 16),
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
                      style: const TextStyle(
                        color: ActDeckTheme.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      entry.cueName,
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
            ],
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.folder_copy_outlined,
              color: ActDeckTheme.border,
              size: 32,
            ),
            const SizedBox(height: 10),
            const Text(
              'Chưa có media',
              style: TextStyle(color: ActDeckTheme.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => addMediaToAct(context, controller),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Thêm file'),
              style: OutlinedButton.styleFrom(
                foregroundColor: ActDeckTheme.accent,
                side: BorderSide(
                  color: ActDeckTheme.accent.withValues(alpha: 0.4),
                ),
                textStyle: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => showQuickShowWizard(context, controller),
              icon: const Icon(Icons.auto_awesome_motion_rounded, size: 15),
              label: const Text('Tạo nhanh từ thư mục'),
              style: TextButton.styleFrom(
                foregroundColor: ActDeckTheme.muted,
                textStyle: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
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
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ActDeckTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ActDeckTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'OUTPUT',
            style: TextStyle(
              color: ActDeckTheme.muted,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 8),
          _OutputRow(
            icon: Icons.speaker_rounded,
            label: outputs?.audioDevice ?? 'default',
          ),
          const SizedBox(height: 5),
          _OutputRow(
            icon: Icons.tv_rounded,
            label: outputs == null || outputs.screens.isEmpty
                ? 'Chưa chọn màn hình'
                : '${outputs.screens.length} màn hình · display ${outputs.screens.first.display}',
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
        Icon(icon, size: 14, color: ActDeckTheme.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: ActDeckTheme.text, fontSize: 11),
          ),
        ),
      ],
    );
  }
}
