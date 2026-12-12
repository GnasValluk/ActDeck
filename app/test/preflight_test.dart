import 'package:flutter_test/flutter_test.dart';

import 'package:actdeck/src/rust/api.dart' as rust;
import 'package:actdeck/src/ui/preflight.dart';

void main() {
  group('buildPreflight', () {
    test('reports a clean show as ready', () {
      final snapshot = _snapshot(
        acts: [
          _act([
            _cue(
              id: 'a1',
              name: 'Nhạc mở màn',
              kind: 'audio',
              duration: 30,
              media: 'media/mo-man.mp3',
              mediaPath: '/shows/demo/media/mo-man.mp3',
            ),
          ], name: 'Mở màn'),
        ],
      );

      final report = buildPreflight(snapshot, fileExists: (_) => true);

      expect(report.ready, isTrue);
      expect(report.items, isEmpty);
      expect(report.cueCount, 1);
      expect(report.audioCueCount, 1);
      expect(report.totalDurationSecs, 30);
    });

    test('flags missing media as a blocking error', () {
      final snapshot = _snapshot(
        acts: [
          _act([
            _cue(
              id: 'a1',
              name: 'Nhạc mở màn',
              kind: 'audio',
              duration: 30,
              media: 'media/mo-man.mp3',
              mediaPath: '/shows/demo/media/mo-man.mp3',
            ),
          ]),
        ],
      );

      final report = buildPreflight(
        snapshot,
        fileExists: (path) => !path.endsWith('mo-man.mp3'),
      );

      expect(report.ready, isFalse);
      expect(report.errors.single.title, contains('Thiếu file'));
      expect(report.errors.single.detail, 'media/mo-man.mp3');
    });

    test('flags missing media path and unknown duration', () {
      final snapshot = _snapshot(
        acts: [
          _act([_cue(id: 'v1', name: 'Clip', kind: 'video', duration: 0)]),
        ],
      );

      final report = buildPreflight(snapshot, fileExists: (_) => true);

      expect(report.errors.single.title, contains('thiếu media'));
      expect(
        report.warnings.map((item) => item.title),
        contains('Chưa biết thời lượng: Clip'),
      );
    });

    test('blocks audio cues when no audio device is available', () {
      final snapshot = _snapshot(
        audioAvailable: false,
        audioError: 'no output device',
        acts: [
          _act([
            _cue(
              id: 'a1',
              name: 'Nhạc',
              kind: 'audio',
              duration: 10,
              media: 'media/nhac.mp3',
              mediaPath: '/shows/demo/media/nhac.mp3',
            ),
          ]),
        ],
      );

      final report = buildPreflight(snapshot, fileExists: (_) => true);

      expect(report.ready, isFalse);
      expect(report.errors.single.title, 'Không có thiết bị âm thanh');
      expect(report.errors.single.detail, contains('no output device'));
    });

    test('warns about duplicate hotkeys and empty text cues', () {
      final snapshot = _snapshot(
        acts: [
          _act([
            _cue(
              id: 'a1',
              name: 'Nhạc 1',
              kind: 'audio',
              media: 'media/1.mp3',
              mediaPath: '/shows/demo/media/1.mp3',
              hotkey: 'F1',
            ),
            _cue(
              id: 'a2',
              name: 'Nhạc 2',
              kind: 'audio',
              media: 'media/2.mp3',
              mediaPath: '/shows/demo/media/2.mp3',
              hotkey: 'f1',
            ),
            _cue(id: 't1', name: 'Chữ', kind: 'text', hotkey: 'F2'),
          ]),
        ],
      );

      final report = buildPreflight(snapshot, fileExists: (_) => true);
      final titles = report.warnings.map((item) => item.title).toList();

      expect(titles, contains('Phím tắt F1 bị trùng'));
      expect(titles, contains('Cue chữ đang trống: Chữ'));
      expect(report.ready, isTrue);
    });

    test('warns when visuals have no output screen', () {
      final snapshot = _snapshot(
        acts: [
          _act([_cue(id: 'i1', name: 'Logo', kind: 'image')]),
        ],
      );

      final report = buildPreflight(snapshot, fileExists: (_) => true);
      final titles = report.warnings.map((item) => item.title);

      expect(titles, contains('Chưa chọn màn hình output'));
    });

    test('warns when the saved display is no longer connected', () {
      final snapshot = _snapshot(
        screens: const [
          rust.ScreenView(role: 'main', display: 1, displayId: 'old-monitor'),
        ],
      );

      final report = buildPreflight(
        snapshot,
        fileExists: (_) => true,
        displayIds: {'new-monitor'},
      );

      expect(
        report.warnings.map((item) => item.title),
        contains('Màn hình output đã lưu không còn kết nối'),
      );
    });

    test('warns about an empty show', () {
      final report = buildPreflight(_snapshot(), fileExists: (_) => true);

      expect(report.cueCount, 0);
      expect(report.warnings.single.title, 'Show chưa có cue nào');
    });
  });
}

rust.SnapshotView _snapshot({
  List<rust.ActView> acts = const [],
  bool audioAvailable = true,
  String? audioError,
  List<rust.ScreenView> screens = const [],
}) {
  return rust.SnapshotView(
    showId: 'show-1',
    showName: 'Show test',
    totalCues: acts.fold(0, (sum, act) => sum + act.cues.length),
    playing: const [],
    panicActive: false,
    panicFadeSec: 2,
    lastEvent: '',
    acts: acts,
    deckPages: const [],
    outputs: rust.OutputsView(audioDevice: 'default', screens: screens),
    audioAvailable: audioAvailable,
    audioDevice: 'default',
    audioError: audioError,
    audioStartMs: 12,
    audioBufferMs: 256,
  );
}

rust.ActView _act(
  List<rust.CueView> cues, {
  String name = 'Act',
  String id = 'act-1',
}) {
  return rust.ActView(
    id: id,
    name: name,
    notes: '',
    estimatedMinutes: 0,
    cues: cues,
  );
}

rust.CueView _cue({
  required String id,
  required String name,
  required String kind,
  double duration = 0,
  String? media,
  String? mediaPath,
  String? hotkey,
  String? text,
}) {
  return rust.CueView(
    id: id,
    name: name,
    kind: kind,
    kindLabel: kind,
    color: '#F97316',
    state: 'idle',
    stateLabel: 'Chờ',
    durationSecs: duration,
    elapsedSecs: 0,
    remainingSecs: duration,
    media: media,
    mediaPath: mediaPath,
    hotkey: hotkey,
    notes: '',
    text: text,
    volume: 1,
    fadeIn: 0,
    fadeOut: 0,
    startSec: 0,
    looped: false,
    crossfadeSec: 0,
    duckOthers: false,
    duckLevel: 0.35,
    lowerThird: false,
    group: const [],
    groupNames: const [],
    lyrics: const [],
    lyricIndex: -1,
    triggerLabel: 'GO',
    triggerMode: 'manual',
    triggerDelaySec: 0,
    followMode: 'none',
    followDelaySec: 0,
    isNext: false,
  );
}
