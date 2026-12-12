/// Shared contract between the operator window and the output window.
///
/// The output window has its own Flutter engine, so it cannot read the Rust
/// snapshot directly. The operator window forwards one small JSON frame per
/// cue change over a [WindowMethodChannel] instead.
library;

import 'dart:convert';

const outputRole = 'output';
const outputChannelName = 'actdeck/output';

/// Arguments used to boot the second window. Kept as JSON so the display can
/// be chosen before the child engine starts.
class OutputWindowArguments {
  const OutputWindowArguments({this.display = 1, this.displayId});

  final int display;
  final String? displayId;

  String encode() => jsonEncode({
    'role': outputRole,
    'display': display,
    'displayId': displayId,
  });

  /// Accepts the legacy plain `"output"` role as well as JSON arguments.
  static OutputWindowArguments? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw == outputRole) return const OutputWindowArguments();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['role'] != outputRole) return null;
      return OutputWindowArguments(
        display: (decoded['display'] as num?)?.toInt() ?? 1,
        displayId: decoded['displayId'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// One cue as rendered by the output window.
class OutputFrame {
  const OutputFrame({
    required this.cueId,
    required this.kind,
    required this.name,
    required this.state,
    required this.color,
    this.text,
    this.mediaPath,
    this.durationSecs = 0,
    this.elapsedSecs = 0,
    this.volume = 1,
    this.lowerThird = false,
    this.lyrics = const [],
    this.lyricIndex = -1,
  });

  final String cueId;
  final String kind;
  final String name;
  final String state;
  final String color;
  final String? text;
  final String? mediaPath;
  final double durationSecs;
  final double elapsedSecs;
  final double volume;

  /// Render text as a lower-third bar instead of a full-screen slide.
  final bool lowerThird;

  /// Non-empty lines of a text cue; the highlighted line is [lyricIndex].
  final List<String> lyrics;
  final int lyricIndex;

  /// Stable identity for change detection. Elapsed time is intentionally
  /// excluded so the video is not reopened on every UI tick, but the active
  /// lyric line is included so the highlight updates.
  String get key =>
      '$cueId|$kind|$state|$mediaPath|$lowerThird|$lyricIndex|${text?.length}';

  Map<String, dynamic> toJson() => {
    'cueId': cueId,
    'kind': kind,
    'name': name,
    'state': state,
    'color': color,
    'text': text,
    'mediaPath': mediaPath,
    'durationSecs': durationSecs,
    'elapsedSecs': elapsedSecs,
    'volume': volume,
    'lowerThird': lowerThird,
    'lyrics': lyrics,
    'lyricIndex': lyricIndex,
  };

  static OutputFrame? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = raw.cast<String, dynamic>();
    final cueId = map['cueId'] as String?;
    if (cueId == null) return null;
    return OutputFrame(
      cueId: cueId,
      kind: map['kind'] as String? ?? 'audio',
      name: map['name'] as String? ?? '',
      state: map['state'] as String? ?? 'idle',
      color: map['color'] as String? ?? '#F9A524',
      text: map['text'] as String?,
      mediaPath: map['mediaPath'] as String?,
      durationSecs: (map['durationSecs'] as num?)?.toDouble() ?? 0,
      elapsedSecs: (map['elapsedSecs'] as num?)?.toDouble() ?? 0,
      volume: (map['volume'] as num?)?.toDouble() ?? 1,
      lowerThird: map['lowerThird'] as bool? ?? false,
      lyrics:
          (map['lyrics'] as List?)?.whereType<String>().toList() ?? const [],
      lyricIndex: (map['lyricIndex'] as num?)?.toInt() ?? -1,
    );
  }
}
