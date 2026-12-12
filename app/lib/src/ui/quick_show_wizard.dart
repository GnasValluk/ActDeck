import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../state/engine_controller.dart';
import '../theme.dart';
import 'media_import.dart';
import 'quick_show_plan.dart';

/// Outcome of creating a show from a folder, reported in a snackbar.
class QuickShowResult {
  const QuickShowResult({
    required this.cues,
    required this.acts,
    required this.failed,
    this.cancelled = false,
  });

  final int cues;
  final int acts;
  final int failed;
  final bool cancelled;
}

/// "Tạo show nhanh": pick a folder, scan it, then create a show package with
/// one cue per media file. Sub-folders can become separate acts.
Future<void> showQuickShowWizard(
  BuildContext context,
  EngineController controller,
) async {
  final result = await showDialog<QuickShowResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _QuickShowDialog(controller: controller),
  );
  if (result == null || !context.mounted) return;

  final buffer = StringBuffer(
    result.cancelled
        ? tr(
            'Đã dừng nhập sau {cues} cue trong {acts} act',
            'Import stopped after {cues} cues in {acts} acts',
             {'cues': result.cues, 'acts': result.acts},
          )
        : tr(
            'Đã tạo show với {cues} cue trong {acts} act',
            'Created a show with {cues} cues in {acts} acts',
             {'cues': result.cues, 'acts': result.acts},
          ),
  );
  if (result.failed > 0) {
    buffer.write(
      trPlural(
        result.failed,
        vi: ' · bỏ qua {n} file lỗi',
        enOne: ' · skipped 1 failed file',
        enMany: ' · skipped {n} failed files',
      ),
    );
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(buffer.toString()),
      backgroundColor: result.failed > 0
          ? ActDeckTheme.warningSurface
          : ActDeckTheme.successSurface,
    ),
  );
}

class _QuickShowDialog extends StatefulWidget {
  const _QuickShowDialog({required this.controller});

  final EngineController controller;

  @override
  State<_QuickShowDialog> createState() => _QuickShowDialogState();
}

class _QuickShowDialogState extends State<_QuickShowDialog> {
  final _nameController = TextEditingController();
  final _pathController = TextEditingController();

  String? _root;
  List<String> _files = const [];
  bool _scanning = false;
  bool _perFolder = true;
  bool _creating = false;
  bool _cancelRequested = false;
  int _done = 0;
  int _total = 0;
  String? _error;
  String _autoPath = '';
  String? _lastSuggestion;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_syncPath);
  }

  @override
  void dispose() {
    _nameController.removeListener(_syncPath);
    _nameController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  /// Keep the package path in sync with the show name until the operator
  /// edits the path by hand.
  void _syncPath() {
    final next = widget.controller.savePathFor(_nameController.text.trim());
    if (_pathController.text.isEmpty || _pathController.text == _autoPath) {
      _pathController.text = next;
      _autoPath = next;
    }
  }

  Future<void> _pickFolder() async {
    final path = await getDirectoryPath(
      confirmButtonText: tr('Chọn thư mục', 'Choose folder'),
    );
    if (path == null || path.isEmpty) return;
    setState(() {
      _scanning = true;
      _error = null;
    });
    List<String> files;
    try {
      files = await Isolate.run(() => expandMediaPaths([path]));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = tr(
          'Không đọc được thư mục: {error}',
          'Could not read the folder: {error}',
           {'error': error},
        );
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _root = path;
      _files = files;
      _scanning = false;
      _done = 0;
      _total = files.length;
      final suggestion = _folderName(path);
      final current = _nameController.text.trim();
      if (current.isEmpty || current == _lastSuggestion) {
        _lastSuggestion = suggestion;
        _nameController.text = suggestion;
      }
    });
  }

  Future<void> _create() async {
    final root = _root;
    if (root == null || _files.isEmpty || _creating) return;
    final name = _nameController.text.trim();
    final path = _pathController.text.trim();
    if (path.isEmpty) {
      setState(
        () => _error = tr(
          'Chưa chọn thư mục lưu show.',
          'Choose a folder to save the show first.',
        ),
      );
      return;
    }

    final groups = planQuickShow(_files, root: root, perFolder: _perFolder);
    if (groups.isEmpty) return;

    setState(() {
      _creating = true;
      _cancelRequested = false;
      _error = null;
      _done = 0;
      _total = _files.length;
    });

    final ok = await widget.controller.newShow(name, path);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _creating = false;
        _error =
            widget.controller.error ??
            tr('Không tạo được show.', 'Could not create the show.');
      });
      return;
    }

    var imported = 0;
    var failed = 0;
    var createdActs = 0;
    for (var index = 0; index < groups.length; index++) {
      if (_cancelRequested) break;
      final group = groups[index];
      String? actId;
      if (index == 0) {
        final acts = widget.controller.snapshot?.acts ?? const [];
        actId = acts.isEmpty ? null : acts.first.id;
        if (actId != null) {
          await widget.controller.renameAct(actId, group.name);
          createdActs++;
        }
      } else {
        await widget.controller.addAct(group.name);
        final acts = widget.controller.snapshot?.acts ?? const [];
        actId = acts.isEmpty ? null : acts.last.id;
        if (actId != null) createdActs++;
      }
      if (actId == null) {
        failed += group.count;
        continue;
      }
      for (final file in group.files) {
        if (_cancelRequested) break;
        final added = await widget.controller.importMedia(
          actId: actId,
          path: file,
        );
        if (added) {
          imported++;
        } else {
          failed++;
        }
        if (!mounted) return;
        setState(() => _done++);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      QuickShowResult(
        cues: imported,
        acts: createdActs,
        failed: failed,
        cancelled: _cancelRequested,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final root = _root;
    final perFolderGroups = root == null
        ? const <QuickShowGroup>[]
        : planQuickShow(_files, root: root, perFolder: true);
    final groups = root == null
        ? const <QuickShowGroup>[]
        : planQuickShow(_files, root: root, perFolder: _perFolder);
    final hasMultipleFolders = perFolderGroups.length > 1;

    return PopScope(
      canPop: !_creating,
      child: AlertDialog(
        backgroundColor: ActDeckTheme.surface,
        title: Row(
          children: [
            const Icon(
              Icons.auto_awesome_motion_rounded,
              color: ActDeckTheme.accent,
              size: 20,
            ),
            const SizedBox(width: 10),
            Text(tr('Tạo show nhanh', 'Quick show')),
          ],
        ),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'Chọn một thư mục nhạc/hình. ActDeck sẽ quét media bên trong '
                        'và tạo sẵn cue list, mỗi thư mục con có thể thành một act.',
                    'Pick a music/image folder. ActDeck scans the media inside '
                        'and builds a cue list, with each sub-folder as an act.',
                  ),
                  style: const TextStyle(
                    color: ActDeckTheme.muted,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _creating || _scanning ? null : _pickFolder,
                      icon: const Icon(Icons.folder_open_rounded, size: 16),
                      label: Text(
                        root == null
                            ? tr('Chọn thư mục media', 'Choose media folder')
                            : tr('Chọn thư mục khác', 'Choose another folder'),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ActDeckTheme.text,
                        side: const BorderSide(color: ActDeckTheme.border),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Tooltip(
                        message: root ?? '',
                        child: Text(
                          root ?? tr('Chưa chọn thư mục', 'No folder selected'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: root == null
                                ? ActDeckTheme.muted
                                : ActDeckTheme.text,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_scanning) ...[
                  const SizedBox(height: 14),
                  const LinearProgressIndicator(
                    minHeight: 3,
                    color: ActDeckTheme.accent,
                    backgroundColor: ActDeckTheme.border,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('Đang quét thư mục…', 'Scanning the folder…'),
                    style: const TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
                if (root != null && !_scanning) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: ActDeckTheme.panel,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: ActDeckTheme.border),
                    ),
                    child: Text(
                      _files.isEmpty
                          ? tr(
                              'Không tìm thấy file media nào trong thư mục này.',
                              'No media files found in this folder.',
                            )
                          : tr(
                              'Tìm thấy {files} file media · sẽ tạo {acts} act',
                              'Found {files} media files · will create {acts} acts',
                               {
                                'files': _files.length,
                                'acts': groups.length,
                              },
                            ),
                      style: TextStyle(
                        color: _files.isEmpty
                            ? ActDeckTheme.red
                            : ActDeckTheme.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_files.isNotEmpty && hasMultipleFolders) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      value: _perFolder,
                      onChanged: _creating
                          ? null
                          : (value) => setState(() => _perFolder = value),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        tr(
                          'Mỗi thư mục con là một act',
                          'Each sub-folder becomes an act',
                        ),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        _perFolder
                            ? tr(
                                'Media trong từng thư mục xếp thành act riêng.',
                                'Media in each folder becomes its own act.',
                              )
                            : tr(
                                'Gộp tất cả vào một act theo thứ tự tên file.',
                                'Merge everything into one act ordered by file name.',
                              ),
                        style: const TextStyle(
                          color: ActDeckTheme.muted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                  if (_files.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 168),
                      decoration: BoxDecoration(
                        color: ActDeckTheme.panel,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: ActDeckTheme.border),
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: groups.length,
                        itemBuilder: (context, index) {
                          final group = groups[index];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.folder_rounded,
                                  size: 15,
                                  color: ActDeckTheme.accent,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Tooltip(
                                    message: group.files
                                        .map(_fileName)
                                        .take(8)
                                        .join('\n'),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          group.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: ActDeckTheme.text,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          _previewFiles(group),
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
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  trPlural(
                                    group.count,
                                    vi: '{n} cue',
                                    enOne: '1 cue',
                                    enMany: '{n} cues',
                                  ),
                                  style: const TextStyle(
                                    color: ActDeckTheme.muted,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: _nameController,
                  enabled: !_creating,
                  decoration: InputDecoration(
                    labelText: tr('Tên show', 'Show name'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pathController,
                  enabled: !_creating,
                  decoration: InputDecoration(
                    labelText: tr('Thư mục .actdeck', '.actdeck folder'),
                    helperText: tr(
                      'Media sẽ được copy vào thư mục này.',
                      'Media will be copied into this folder.',
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: ActDeckTheme.red,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
                if (_creating) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: _total == 0 ? null : _done / _total,
                    minHeight: 4,
                    color: ActDeckTheme.accent,
                    backgroundColor: ActDeckTheme.border,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _cancelRequested
                        ? tr(
                            'Đang dừng sau file hiện tại…',
                            'Stopping after the current file…',
                          )
                        : tr(
                            'Đang nhập media {done}/{total}…',
                            'Importing media {done}/{total}…',
                             {'done': _done, 'total': _total},
                          ),
                    style: const TextStyle(
                      color: ActDeckTheme.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
                if (root != null && _files.isNotEmpty && !_creating) ...[
                  const SizedBox(height: 12),
                  Text(
                    tr(
                      'Show đang mở sẽ được thay thế. Show cũ đã được autosave '
                          'nên vẫn mở lại được.',
                      'The open show will be replaced. The old show was autosaved, '
                          'so you can still open it again.',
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
        ),
        actions: [
          TextButton(
            onPressed: _creating
                ? () => setState(() => _cancelRequested = true)
                : () => Navigator.of(context).pop(),
            child: Text(
              _creating ? tr('Dừng nhập', 'Stop import') : tr('Hủy', 'Cancel'),
            ),
          ),
          FilledButton(
            onPressed: _creating || _files.isEmpty ? null : _create,
            child: Text(
              _creating
                  ? tr('Đang tạo…', 'Creating…')
                  : tr(
                      'Tạo show ({n} cue)',
                      'Create show ({n} cues)',
                       {'n': _files.length},
                    ),
            ),
          ),
        ],
      ),
    );
  }

  String _previewFiles(QuickShowGroup group) {
    final names = group.files.take(3).map(_fileName).join(' · ');
    final rest = group.count - 3;
    return rest > 0 ? '$names · +$rest' : names;
  }
}

String _folderName(String path) {
  var normalized = path.replaceAll(r'\', '/');
  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}

String _fileName(String path) {
  final normalized = path.replaceAll(r'\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}
