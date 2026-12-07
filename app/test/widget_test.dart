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

  group('waveformHeights', () {
    test('maps real peaks into bar heights', () {
      final heights = waveformHeights(const [1.0, 0.5, 0.0], 'x');
      expect(heights.length, 3);
      expect(heights[0], closeTo(1.0, 1e-9));
      expect(heights[1], closeTo(0.56, 1e-9));
      expect(heights[2], closeTo(0.12, 1e-9));
    });

    test('falls back to a deterministic placeholder', () {
      final first = waveformHeights(null, 'Nhạc mở màn');
      final second = waveformHeights(const [], 'Nhạc mở màn');
      expect(first.length, 52);
      expect(first, second);
      expect(first.every((h) => h >= 0.12 && h <= 1.0), isTrue);
      expect(waveformHeights(null, 'khác'), isNot(first));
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
