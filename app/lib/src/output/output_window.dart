import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../i18n/i18n.dart';
import '../theme.dart';
import 'display_utils.dart';
import 'output_protocol.dart';

/// Boot the second fullscreen window. Called from `main()` when the engine
/// was started by `desktop_multi_window`.
Future<void> runOutputWindow({
  OutputWindowArguments arguments = const OutputWindowArguments(),
}) async {
  runApp(_OutputApp(arguments: arguments));
  // Fullscreen after the first frame so the native window exists.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(
      _enterFullscreen(
        displayIndex: arguments.display,
        displayId: arguments.displayId,
      ),
    );
  });
}

Future<void> _enterFullscreen({
  required int displayIndex,
  String? displayId,
}) async {
  try {
    await windowManager.ensureInitialized();
    final displays = sortedDisplays(await screenRetriever.getAllDisplays());
    if (displays.isEmpty) return;

    final primary = await screenRetriever.getPrimaryDisplay();
    final target =
        pickDisplay(displays, index: displayIndex, displayId: displayId) ??
        displays.firstWhere(
          (display) => display.id != primary.id,
          orElse: () => displays.first,
        );
    final position = target.visiblePosition ?? Offset.zero;
    final size = target.size;
    // A fullscreen window ignores setBounds on some platforms, so drop out of
    // fullscreen before moving to another display.
    await windowManager.setFullScreen(false);
    await windowManager.setBounds(
      Rect.fromLTWH(position.dx, position.dy, size.width, size.height),
    );
    await windowManager.setTitle('ActDeck Output');
    await windowManager.setFullScreen(true);
  } catch (error) {
    debugPrint('ActDeck output: fullscreen failed: $error');
    // If the window manager is unavailable the window still shows; it just
    // stays windowed instead of taking over the projector.
  }
}

class _OutputApp extends StatelessWidget {
  const _OutputApp({required this.arguments});

  final OutputWindowArguments arguments;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ActDeck Output',
      debugShowCheckedModeBanner: false,
      theme: ActDeckTheme.dark(),
      home: OutputScreen(arguments: arguments),
    );
  }
}

/// Fullscreen renderer for the currently playing cue.
///
/// Owns its own `media_kit` player because each Flutter engine has its own
/// plugin registry. Frames arrive over [outputChannelName] from the operator
/// window.
class OutputScreen extends StatefulWidget {
  const OutputScreen({super.key, required this.arguments});

  final OutputWindowArguments arguments;

  @override
  State<OutputScreen> createState() => _OutputScreenState();
}

class _OutputScreenState extends State<OutputScreen> {
  static const _channel = WindowMethodChannel(
    outputChannelName,
    mode: ChannelMode.unidirectional,
  );

  late final Player _player;
  late final VideoController _videoController;
  OutputFrame? _frame;
  String? _loadedMedia;
  String? _lastState;

  @override
  void initState() {
    super.initState();
    _player = Player();
    // The secondary Flutter engine does not composite media_kit's ANGLE
    // hardware texture on Windows (the window stays black), so decode into a
    // CPU texture here. Playback of one 1080p clip is still smooth.
    _videoController = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: false,
      ),
    );
    _player.stream.error.listen((error) {
      debugPrint('ActDeck output: player error $error');
    });
    unawaited(_registerChannel());
  }

  Future<void> _registerChannel() async {
    await _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'frame':
          debugPrint('ActDeck output: got frame ${call.arguments}');
          _apply(OutputFrame.fromJson(call.arguments));
          return null;
        default:
          throw MissingPluginException(
            tr(
              'Không hỗ trợ {method}',
              'Unsupported {method}',
               {'method': call.method},
            ),
          );
      }
    });
    debugPrint('ActDeck output: channel ready');

    final controller = await WindowController.fromCurrentEngine();
    await controller.setWindowMethodHandler((call) async {
      switch (call.method) {
        case 'window_close':
          await _player.stop();
          await windowManager.destroy();
          return null;
        case 'display':
          final args =
              (call.arguments as Map?)?.cast<String, dynamic>() ?? const {};
          await _enterFullscreen(
            displayIndex: (args['index'] as num?)?.toInt() ?? 0,
            displayId: args['id'] as String?,
          );
          return null;
        default:
          throw MissingPluginException(
            tr(
              'Không hỗ trợ {method}',
              'Unsupported {method}',
               {'method': call.method},
            ),
          );
      }
    });
  }

  void _apply(OutputFrame? frame) {
    if (!mounted) return;

    final isVideo = frame?.kind == 'video' && frame?.mediaPath != null;
    if (isVideo) {
      final path = frame!.mediaPath!;
      final start = Duration(milliseconds: (frame.elapsedSecs * 1000).round());
      if (path != _loadedMedia) {
        _loadedMedia = path;
        _lastState = frame.state;
        // Opening the output mid-cue must not restart the clip from zero.
        final file = File(path);
        debugPrint(
          'ActDeck output: open video $path exists=${file.existsSync()} '
          'start=${start.inMilliseconds}ms',
        );
        unawaited(
          _player.open(
            Media(file.absolute.path, start: start),
            play: frame.state == 'playing',
          ),
        );
      } else if (frame.state != _lastState) {
        final previous = _lastState;
        _lastState = frame.state;
        if (frame.state == 'playing') {
          // A finished video that is triggered again has to rewind first.
          if (previous == 'done' || previous == 'idle') {
            unawaited(_player.seek(start));
          }
          unawaited(_player.play());
        } else {
          unawaited(_player.pause());
        }
      }
      unawaited(_player.setVolume((frame.volume.clamp(0.0, 1.0)) * 100));
    } else {
      if (_loadedMedia != null) {
        _loadedMedia = null;
        _lastState = null;
        unawaited(_player.stop());
      }
    }

    setState(() => _frame = frame);
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    final content = frame == null
        ? const _Standby(key: ValueKey('standby'))
        : KeyedSubtree(
            key: ValueKey('${frame.cueId}|${frame.kind}'),
            child: switch (frame.kind) {
              'video' => _video(frame),
              'image' => _image(frame),
              'text' => _text(frame),
              _ => _audio(frame),
            },
          );
    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedSwitcher(
        duration: ActDeckTheme.medium,
        switchInCurve: ActDeckTheme.curve,
        switchOutCurve: Curves.easeIn,
        child: content,
      ),
    );
  }

  Widget _video(OutputFrame frame) {
    if (frame.mediaPath == null) return _fallback(frame);
    return Video(
      controller: _videoController,
      controls: NoVideoControls,
      fit: BoxFit.contain,
      fill: Colors.black,
    );
  }

  Widget _image(OutputFrame frame) {
    final path = frame.mediaPath;
    if (path == null) return _fallback(frame);
    return Center(
      child: Image.file(
        File(path),
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(frame),
      ),
    );
  }

  Widget _text(OutputFrame frame) {
    final color = ActDeckTheme.parse(frame.color);
    final text = (frame.text == null || frame.text!.isEmpty)
        ? frame.name
        : frame.text!;
    if (frame.lowerThird) {
      return _lowerThird(frame, color, text);
    }
    final lyrics = frame.lyrics;
    return ColoredBox(
      color: const Color(0xFF060607),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 64),
          child: lyrics.length > 1
              ? _LyricsColumn(
                  lines: lyrics,
                  active: frame.lyricIndex,
                  color: color,
                )
              : Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 56,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
        ),
      ),
    );
  }

  /// A lower-third bar in the bottom-left corner, over a dimmed backdrop.
  Widget _lowerThird(OutputFrame frame, Color color, String text) {
    return ColoredBox(
      color: const Color(0xFF060607),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Container(
          margin: const EdgeInsets.all(56),
          padding: const EdgeInsets.fromLTRB(30, 18, 48, 22),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.82),
            border: Border(left: BorderSide(color: color, width: 5)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                frame.name.toUpperCase(),
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 42,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _audio(OutputFrame frame) {
    final color = ActDeckTheme.parse(frame.color);
    return ColoredBox(
      color: const Color(0xFF060607),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.graphic_eq_rounded, color: color, size: 64),
            const SizedBox(height: 24),
            Text(
              frame.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 38,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              frame.kind == 'fade' ? 'FADE' : 'AUDIO',
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback(OutputFrame frame) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.broken_image_outlined,
            color: ActDeckTheme.muted,
            size: 48,
          ),
          const SizedBox(height: 16),
          Text(
            frame.name,
            style: const TextStyle(color: ActDeckTheme.muted, fontSize: 24),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Không tìm thấy media', 'Media not found'),
            style: const TextStyle(color: ActDeckTheme.muted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _LyricsColumn extends StatelessWidget {
  const _LyricsColumn({
    required this.lines,
    required this.active,
    required this.color,
  });

  final List<String> lines;
  final int active;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final fontSize = lines.length <= 4
        ? 52.0
        : (lines.length <= 6 ? 42.0 : 34.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              style: TextStyle(
                color: i == active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.28),
                fontSize: i == active ? fontSize : fontSize * 0.78,
                height: 1.2,
                fontWeight: i == active ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: -0.4,
                shadows: i == active
                    ? [
                        Shadow(
                          color: color.withValues(alpha: 0.45),
                          blurRadius: 24,
                        ),
                      ]
                    : const [],
              ),
              child: Text(lines[i], textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }
}

class _Standby extends StatelessWidget {
  const _Standby({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF060607),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: ActDeckTheme.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: ActDeckTheme.border),
              ),
              child: const Icon(
                Icons.graphic_eq_rounded,
                color: ActDeckTheme.accent,
                size: 38,
              ),
            ),
            const SizedBox(height: 26),
            const Text(
              'ActDeck',
              style: TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: 46,
              height: 2,
              decoration: BoxDecoration(
                color: ActDeckTheme.accent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'STANDBY',
              style: TextStyle(
                color: ActDeckTheme.muted.withValues(alpha: 0.8),
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
