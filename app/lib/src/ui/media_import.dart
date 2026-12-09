import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../state/engine_controller.dart';
import 'edit_dialogs.dart';

const _mediaTypes = XTypeGroup(
  label: 'Media',
  extensions: [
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
  ],
);

/// Pick one or more media files and append them as cues.
///
/// On the built-in demo (no package on disk yet) this first asks for a show
/// name so the files have somewhere to be copied into.
Future<void> addMediaToAct(
  BuildContext context,
  EngineController controller, {
  String? actId,
}) async {
  var ready = controller.showPath != null;
  if (!ready) {
    ready = await showNewShowDialog(context, controller);
  }
  if (!ready || !context.mounted) return;

  final files = await openFiles(acceptedTypeGroups: const [_mediaTypes]);
  if (files.isEmpty) return;

  var added = 0;
  for (final file in files) {
    final ok = await controller.importMedia(actId: actId, path: file.path);
    if (!ok) break;
    added++;
  }
  if (!context.mounted) return;

  final error = controller.error;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error ??
            (added == 1
                ? 'Đã thêm 1 media vào show'
                : 'Đã thêm $added media vào show'),
      ),
      backgroundColor: error != null
          ? const Color(0xFF7F1D1D)
          : const Color(0xFF14532D),
    ),
  );
}
