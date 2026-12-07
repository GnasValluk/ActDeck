import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:actdeck/src/theme.dart';
import 'package:actdeck/src/ui/format.dart';

void main() {
  group('formatDuration', () {
    test('formats minutes and seconds', () {
      expect(formatDuration(0), '00:00');
      expect(formatDuration(9.6), '00:10');
      expect(formatDuration(75), '01:15');
      expect(formatDuration(3661), '1:01:01');
    });

    test('handles invalid input', () {
      expect(formatDuration(-4), '00:00');
      expect(formatDuration(double.nan), '00:00');
    });
  });

  group('mediaName', () {
    test('extracts the last path segment', () {
      expect(mediaName('media/mua-mo-man.mp3'), 'mua-mo-man.mp3');
      expect(mediaName(r'media\song.mp3'), 'song.mp3');
      expect(mediaName(null), '—');
    });
  });

  group('theme colors', () {
    test('parses RGB and ARGB hex', () {
      expect(ActDeckTheme.parse('#F97316'), const Color(0xFFF97316));
      expect(ActDeckTheme.parse('#80F97316'), const Color(0x80F97316));
      expect(
        ActDeckTheme.parse('bad', fallback: const Color(0xFF000000)),
        const Color(0xFF000000),
      );
    });
  });
}
