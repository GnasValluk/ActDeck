import 'package:flutter_test/flutter_test.dart';

import 'package:actdeck/src/ui/quick_show_plan.dart';

void main() {
  group('naturalCompare', () {
    test('sorts numbered files by value, not text', () {
      final files = ['10 - Song.mp3', '2 - Song.mp3', '1 - Song.mp3'];
      files.sort(naturalCompare);
      expect(files, ['1 - Song.mp3', '2 - Song.mp3', '10 - Song.mp3']);
    });

    test('ignores case and leading zeros for tie-breaking', () {
      expect(naturalCompare('Track 02.mp3', 'track 2.mp3'), greaterThan(0));
      expect(naturalCompare('Intro.mp3', 'intro.mp3'), 0);
      expect(naturalCompare('a2', 'a10'), lessThan(0));
    });
  });

  group('planQuickShow', () {
    test('one act per folder, root files first', () {
      final groups = planQuickShow(
        const [
          r'C:\show\Act 10\b.mp3',
          r'C:\show\Act 2\c.wav',
          r'C:\show\intro.mp3',
          r'C:\show\Act 2\a.mp3',
        ],
        root: r'C:\show',
        perFolder: true,
      );

      expect(groups.map((group) => group.name), ['show', 'Act 2', 'Act 10']);
      expect(groups[0].files, [r'C:\show\intro.mp3']);
      // Natural order inside the act: a.mp3 before c.wav.
      expect(groups[1].files, [r'C:\show\Act 2\a.mp3', r'C:\show\Act 2\c.wav']);
    });

    test('single act mode keeps natural cue order', () {
      final groups = planQuickShow(
        const [
          '/music/10 outro.flac',
          '/music/2 verse.flac',
          '/music/a intro.flac',
        ],
        root: '/music',
        perFolder: false,
      );

      expect(groups.length, 1);
      expect(groups.single.name, 'music');
      expect(groups.single.files, [
        '/music/2 verse.flac',
        '/music/10 outro.flac',
        '/music/a intro.flac',
      ]);
    });

    test('nested folders keep their relative name', () {
      final groups = planQuickShow(
        const ['/music/Album/Disc 1/01.mp3'],
        root: '/music',
        perFolder: true,
      );

      expect(groups.single.name, 'Album/Disc 1');
    });

    test('returns nothing for an empty scan', () {
      expect(planQuickShow(const [], root: '/music', perFolder: true), isEmpty);
    });

    test('handles a trailing separator on the root', () {
      final groups = planQuickShow(
        const ['/music/Album/01.mp3'],
        root: '/music/',
        perFolder: true,
      );
      expect(groups.single.name, 'Album');
    });
  });
}
