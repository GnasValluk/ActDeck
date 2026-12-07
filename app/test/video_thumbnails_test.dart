import 'package:flutter_test/flutter_test.dart';

import 'package:actdeck/src/media/video_thumbnails.dart';

void main() {
  group('thumbnailPositions', () {
    test('spreads frames between 5% and 95% of the clip', () {
      final positions = thumbnailPositions(const Duration(seconds: 100), 6);
      expect(positions.length, 6);
      expect(positions.first, const Duration(seconds: 5));
      expect(positions.last, const Duration(seconds: 95));
      for (var index = 1; index < positions.length; index++) {
        expect(positions[index], greaterThan(positions[index - 1]));
      }
    });

    test('uses the midpoint for a single frame', () {
      expect(thumbnailPositions(const Duration(seconds: 100), 1), [
        const Duration(seconds: 50),
      ]);
    });

    test('returns nothing without a duration or frame count', () {
      expect(thumbnailPositions(Duration.zero, 6), isEmpty);
      expect(thumbnailPositions(const Duration(seconds: 5), 0), isEmpty);
    });

    test('stays inside very short clips', () {
      final positions = thumbnailPositions(const Duration(milliseconds: 10), 6);
      expect(positions.length, 6);
      expect(
        positions.every(
          (position) =>
              position >= Duration.zero &&
              position < const Duration(milliseconds: 10),
        ),
        isTrue,
      );
    });
  });

  group('filmstripIndex', () {
    test('maps progress to the nearest frame', () {
      expect(filmstripIndex(0, 6), 0);
      expect(filmstripIndex(0.5, 6), 3);
      expect(filmstripIndex(1, 6), 5);
      expect(filmstripIndex(2, 6), 5);
      expect(filmstripIndex(-1, 6), 0);
      expect(filmstripIndex(double.nan, 6), 0);
    });

    test('handles an empty filmstrip', () {
      expect(filmstripIndex(0.5, 0), 0);
    });
  });
}
