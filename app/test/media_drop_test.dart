import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:actdeck/src/ui/drop_targeting.dart';
import 'package:actdeck/src/ui/media_import.dart';

void main() {
  group('isSupportedMediaPath', () {
    test('accepts known extensions case-insensitively', () {
      expect(isSupportedMediaPath('song.MP3'), isTrue);
      expect(isSupportedMediaPath(r'C:\shows\clip.mp4'), isTrue);
      expect(isSupportedMediaPath('/tmp/lyrics.txt'), isTrue);
    });

    test('rejects unknown or extensionless files', () {
      expect(isSupportedMediaPath('notes.pdf'), isFalse);
      expect(isSupportedMediaPath('README'), isFalse);
      expect(isSupportedMediaPath('trailing.'), isFalse);
    });

    test('accepts directories when asked', () {
      final dir = Directory.systemTemp.createTempSync('actdeck_dir_');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(isSupportedMediaPath(dir.path), isTrue);
      expect(isSupportedMediaPath(dir.path, allowDirectories: false), isFalse);
    });
  });

  group('expandMediaPaths', () {
    test('keeps media files and skips everything else', () {
      expect(expandMediaPaths(const ['a.mp3', 'b.pdf', 'c.png']), [
        'a.mp3',
        'c.png',
      ]);
    });

    test('walks folders recursively in sorted order', () {
      final root = Directory.systemTemp.createTempSync('actdeck_drop_');
      addTearDown(() => root.deleteSync(recursive: true));
      Directory('${root.path}${Platform.pathSeparator}Act 2').createSync();
      File('${root.path}${Platform.pathSeparator}b.mp3').writeAsStringSync('b');
      File('${root.path}${Platform.pathSeparator}A.mp3').writeAsStringSync('a');
      File(
        '${root.path}${Platform.pathSeparator}Act 2'
        '${Platform.pathSeparator}c.wav',
      ).writeAsStringSync('c');
      File(
        '${root.path}${Platform.pathSeparator}cover.pdf',
      ).writeAsStringSync('x');

      final found = expandMediaPaths([root.path]);
      expect(found.length, 3);
      // Sorted by full path, so the sub-folder's file sits between root files.
      expect(found.map(_basename), ['A.mp3', 'c.wav', 'b.mp3']);
    });
  });

  group('actIdAtPosition', () {
    const acts = [
      (id: 'act-1', rect: Rect.fromLTWH(0, 0, 100, 100)),
      (id: 'act-2', rect: Rect.fromLTWH(0, 110, 100, 50)),
    ];

    test('returns the act under the pointer', () {
      expect(actIdAtPosition(acts, const Offset(50, 50)), 'act-1');
      expect(actIdAtPosition(acts, const Offset(50, 130)), 'act-2');
    });

    test('returns null for gaps and outside points', () {
      expect(actIdAtPosition(acts, const Offset(50, 105)), isNull);
      expect(actIdAtPosition(acts, const Offset(-4, 20)), isNull);
    });
  });
}

String _basename(String path) {
  final normalized = path.replaceAll(r'\', '/');
  return normalized.substring(normalized.lastIndexOf('/') + 1);
}
