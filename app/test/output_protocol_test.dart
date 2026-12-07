import 'package:actdeck/src/output/output_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OutputFrame round-trips through JSON', () {
    const frame = OutputFrame(
      cueId: 'cue-1',
      kind: 'video',
      name: 'Intro video',
      state: 'playing',
      color: '#F97316',
      text: 'Xin chào',
      mediaPath: 'D:/show/media/intro.mp4',
      durationSecs: 12.5,
      elapsedSecs: 3.25,
      volume: 0.8,
    );

    final decoded = OutputFrame.fromJson(frame.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.cueId, 'cue-1');
    expect(decoded.kind, 'video');
    expect(decoded.state, 'playing');
    expect(decoded.mediaPath, 'D:/show/media/intro.mp4');
    expect(decoded.durationSecs, 12.5);
    expect(decoded.volume, 0.8);
  });

  test('OutputFrame ignores elapsed time in its change key', () {
    const first = OutputFrame(
      cueId: 'cue-1',
      kind: 'audio',
      name: 'Bed',
      state: 'playing',
      color: '#22C55E',
      elapsedSecs: 1,
    );
    const second = OutputFrame(
      cueId: 'cue-1',
      kind: 'audio',
      name: 'Bed',
      state: 'playing',
      color: '#22C55E',
      elapsedSecs: 9,
    );
    expect(first.key, second.key);
  });

  test('OutputFrame rejects payloads without a cue id', () {
    expect(OutputFrame.fromJson(<String, dynamic>{}), isNull);
    expect(OutputFrame.fromJson('not a map'), isNull);
  });
}
