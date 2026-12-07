import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// A poster frame plus evenly spaced frames used to draw the preview filmstrip.
@immutable
class VideoThumbnailSet {
  const VideoThumbnailSet({required this.poster, required this.frames});

  final Uint8List poster;
  final List<Uint8List> frames;
}

/// Positions (5%..95% of the clip) used for the filmstrip frames.
///
/// Keeping the ends away from 0 and 100% avoids black intro/outro frames and
/// the EOF state where libmpv has no frame to capture.
List<Duration> thumbnailPositions(Duration duration, int count) {
  if (count <= 0 || duration <= Duration.zero) return const [];
  if (count == 1) {
    return [Duration(milliseconds: duration.inMilliseconds ~/ 2)];
  }
  final start = duration.inMilliseconds * 0.05;
  final end = duration.inMilliseconds * 0.95;
  final last = math.max(0, duration.inMilliseconds - 1);
  return [
    for (var index = 0; index < count; index++)
      Duration(
        milliseconds: (start + (end - start) * index / (count - 1))
            .round()
            .clamp(0, last),
      ),
  ];
}

/// Index of the filmstrip frame nearest to [progress] (0..1).
int filmstripIndex(double progress, int count) {
  if (count <= 0) return 0;
  final clamped = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
  return (clamped * (count - 1)).round();
}

/// Generates video thumbnails on demand with media_kit (libmpv).
///
/// The app already links libmpv for the output window, so reusing it avoids a
/// second video decoder stack. Frames are captured from a dedicated player, one
/// video at a time, and cached per media path. Generation never blocks the UI:
/// libmpv decodes on its own threads and the store notifies when frames land.
///
/// libmpv only decodes while its video texture is composited, so the preview
/// mounts [VideoThumbnailHost] once to keep a 1x1 texture alive.
class VideoThumbnailStore extends ChangeNotifier {
  VideoThumbnailStore({this.frameCount = 6, this.maxEntries = 12});

  /// Number of frames in a filmstrip (including the poster).
  final int frameCount;

  /// Upper bound on cached videos so a large show cannot grow without limit.
  final int maxEntries;

  final Map<String, VideoThumbnailSet> _cache = {};
  final Set<String> _pending = {};
  final Set<String> _failed = {};
  Future<void> _queue = Future<void>.value();
  Player? _player;
  VideoController? _controller;
  bool _disposed = false;

  /// Decoding player's video output, once [ensurePlayer] has been called.
  VideoController? get controller => _controller;

  /// Thumbnails for [path], or `null` while they are still being generated.
  VideoThumbnailSet? thumbnailsFor(String path) => _cache[path];

  /// Whether [path] is queued or currently being decoded.
  bool isLoading(String path) => _pending.contains(path);

  /// Create the decoding player.
  ///
  /// Call this from a widget that also mounts [VideoThumbnailHost]: libmpv only
  /// produces frames while the video texture is being painted.
  VideoController ensurePlayer() {
    final existing = _controller;
    if (existing != null) return existing;

    final player = Player();
    final controller = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        // CPU frames are reliable to capture and match the output window's
        // software path; thumbnails are small and generated once.
        enableHardwareAcceleration: false,
        hwdec: 'no',
      ),
    );
    _player = player;
    _controller = controller;
    unawaited(player.setVolume(0));
    player.stream.error.listen(
      (error) => debugPrint('ActDeck thumbnails: player error $error'),
    );
    return controller;
  }

  /// Generate thumbnails for [path] once. Safe to call from `build`.
  ///
  /// [durationHint] is used only when the container does not expose a duration.
  void ensure(String path, {double durationHint = 0}) {
    if (_disposed ||
        path.isEmpty ||
        _cache.containsKey(path) ||
        _failed.contains(path) ||
        !_pending.add(path)) {
      return;
    }
    _queue = _queue.then((_) => _generate(path, durationHint));
  }

  Future<void> _generate(String path, double durationHint) async {
    try {
      // libmpv resolves relative paths against its own working directory, not
      // the app's, so always hand it an absolute path.
      final absolute = File(path).absolute.path;
      if (!File(absolute).existsSync()) {
        _failed.add(path);
        return;
      }

      ensurePlayer();
      final player = _player!;
      await player.open(Media(absolute), play: true);
      final duration = await _waitForDuration(player, durationHint);
      // libmpv only initializes its video output once the first frame has been
      // rendered; pausing before that leaves the VO without a frame, and
      // `screenshot-raw` then returns an error.
      await _controller?.waitUntilFirstFrameRendered.timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
      await player.pause();

      final positions = thumbnailPositions(duration, frameCount);
      if (positions.isEmpty) {
        _failed.add(path);
        return;
      }

      final frames = <Uint8List>[];
      for (final position in positions) {
        await _seek(player, position);
        final frame = await _capture(player);
        if (frame != null) frames.add(frame);
      }
      if (frames.isEmpty) {
        _failed.add(path);
        return;
      }

      _cache[path] = VideoThumbnailSet(
        // A frame slightly into the clip is a better poster than the intro.
        poster: frames[math.min(1, frames.length - 1)],
        frames: frames,
      );
      _trimCache();
      debugPrint('ActDeck thumbnails: $path ${frames.length} frames');
    } catch (error) {
      _failed.add(path);
      debugPrint('ActDeck thumbnails: $path failed: $error');
    } finally {
      _pending.remove(path);
      if (!_disposed) notifyListeners();
    }
  }

  Future<Duration> _waitForDuration(Player player, double durationHint) async {
    for (var attempt = 0; attempt < 25; attempt++) {
      final duration = player.state.duration;
      if (duration > Duration.zero) return duration;
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    return Duration(
      milliseconds:
          (durationHint.isFinite && durationHint > 0 ? durationHint * 1000 : 0)
              .round(),
    );
  }

  /// Seek while paused and wait for libmpv to decode the frame at [position].
  Future<void> _seek(Player player, Duration position) async {
    await player.seek(position);
    for (var attempt = 0; attempt < 25; attempt++) {
      final current = player.state.position;
      if ((current - position).abs() <= const Duration(milliseconds: 250)) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    // The video texture paints a frame or two after the seek lands.
    await Future<void>.delayed(const Duration(milliseconds: 120));
  }

  /// Screenshot the current frame, retrying while libmpv is still decoding.
  Future<Uint8List?> _capture(Player player) async {
    for (var attempt = 0; attempt < 25; attempt++) {
      try {
        final bytes = await player
            .screenshot(format: 'image/jpeg')
            .timeout(const Duration(seconds: 5));
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } on TimeoutException {
        debugPrint('ActDeck thumbnails: screenshot timed out');
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    return null;
  }

  void _trimCache() {
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final player = _player;
    _player = null;
    _controller = null;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }
}

/// Keeps a 1x1 video texture painted so libmpv decodes frames for [store].
///
/// `Player.screenshot` captures the frame libmpv rendered into its video
/// output, and mpv only renders while that output is composited. The host sits
/// underneath the app's opaque background, so it never becomes visible.
class VideoThumbnailHost extends StatefulWidget {
  const VideoThumbnailHost({super.key, required this.store});

  final VideoThumbnailStore store;

  @override
  State<VideoThumbnailHost> createState() => _VideoThumbnailHostState();
}

class _VideoThumbnailHostState extends State<VideoThumbnailHost> {
  late final VideoController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.store.ensurePlayer();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Video(
        controller: _controller,
        controls: NoVideoControls,
        fit: BoxFit.cover,
      ),
    );
  }
}
