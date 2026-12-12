import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../state/engine_controller.dart';
import '../theme.dart';
import 'edit_dialogs.dart';

/// File extensions ActDeck can turn into cues.
const mediaExtensions = [
  'mp3',
  'wav',
  'flac',
  'm4a',
  'aac',
  'ogg',
  'opus',
  'mp4',
  'mov',
  'mkv',
  'webm',
  'avi',
  'jpg',
  'jpeg',
  'png',
  'webp',
  'bmp',
  'gif',
  'txt',
  'srt',
  'vtt',
];

const _mediaTypes = XTypeGroup(label: 'Media', extensions: mediaExtensions);

/// Case-insensitive check that a path ends in a supported media extension.
bool isSupportedMediaPath(String path, {bool allowDirectories = true}) {
  if (allowDirectories && _isDirectory(path)) return true;
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return false;
  final extension = path.substring(dot + 1).toLowerCase();
  return mediaExtensions.contains(extension);
}

bool _isDirectory(String path) {
  try {
    return FileSystemEntity.isDirectorySync(path);
  } on FileSystemException {
    return false;
  }
}

/// Expand dropped paths (files and folders) into media files, skipping
/// everything else. Folders are searched recursively and each level is sorted
/// so a whole album folder keeps a predictable order.
List<String> expandMediaPaths(Iterable<String> paths) {
  final files = <String>[];
  for (final path in paths) {
    if (_isDirectory(path)) {
      files.addAll(_mediaFilesIn(path));
    } else if (isSupportedMediaPath(path, allowDirectories: false)) {
      files.add(path);
    }
  }
  return files;
}

List<String> _mediaFilesIn(String directory) {
  final found = <String>[];
  try {
    final entities = Directory(directory).listSync(recursive: true);
    for (final entity in entities) {
      if (entity is File &&
          isSupportedMediaPath(entity.path, allowDirectories: false)) {
        found.add(entity.path);
      }
    }
  } on FileSystemException {
    return const [];
  }
  found.sort(_byPath);
  return found;
}

int _byPath(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

/// Pick one or more media files and append them as cues.
Future<void> addMediaToAct(
  BuildContext context,
  EngineController controller, {
  String? actId,
}) async {
  final files = await openFiles(acceptedTypeGroups: const [_mediaTypes]);
  if (files.isEmpty || !context.mounted) return;
  await importMediaPaths(
    context,
    controller,
    actId: actId,
    paths: files.map((file) => file.path),
  );
}

/// Copy media paths into the show package as cues and report the result.
///
/// Also used by drag & drop: on the built-in demo (no package on disk yet)
/// this first asks for a show name so the files have somewhere to be copied.
Future<void> importMediaPaths(
  BuildContext context,
  EngineController controller, {
  String? actId,
  required Iterable<String> paths,
}) async {
  final files = expandMediaPaths(paths);
  if (files.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Không tìm thấy file media nào trong nội dung được thả'),
        backgroundColor: ActDeckTheme.errorSurface,
      ),
    );
    return;
  }

  var ready = controller.showPath != null;
  if (!ready) {
    ready = await showNewShowDialog(context, controller);
  }
  if (!ready || !context.mounted) return;

  var added = 0;
  for (final file in files) {
    final ok = await controller.importMedia(actId: actId, path: file);
    if (!ok) break;
    added++;
  }
  if (!context.mounted) return;

  final error = controller.error;
  final skipped = files.length - added;
  final buffer = StringBuffer();
  if (error != null) {
    buffer.write(error);
  } else if (added == 1) {
    buffer.write('Đã thêm 1 media vào show');
  } else {
    buffer.write('Đã thêm $added media vào show');
  }
  if (error == null && skipped > 0) {
    buffer.write(' · bỏ qua $skipped file');
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(buffer.toString()),
      backgroundColor: error != null
          ? ActDeckTheme.errorSurface
          : ActDeckTheme.successSurface,
    ),
  );
}
