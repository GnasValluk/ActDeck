import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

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
          throw MissingPluginException('Không hỗ trợ ${call.method}');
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
          throw MissingPluginException('Không hỗ trợ ${call.method}');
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
    return Scaffold(
      backgroundColor: Colors.black,
      body: frame == null
          ? const _Standby()
          : switch (frame.kind) {
              'video' => _video(frame),
              'image' => _image(frame),
              'text' => _text(frame),
              _ => _audio(frame),
            },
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
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.25),
          radius: 1.1,
          colors: [
            color.withValues(alpha: 0.28),
            const Color(0xFF070A12),
            Colors.black,
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 64),
          child: Text(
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

  Widget _audio(OutputFrame frame) {
    final color = ActDeckTheme.parse(frame.color);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.3),
          radius: 1.15,
          colors: [
            color.withValues(alpha: 0.22),
            const Color(0xFF060A13),
            Colors.black,
          ],
        ),
      ),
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
          const Text(
            'Không tìm thấy media',
            style: TextStyle(color: ActDeckTheme.muted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _Standby extends StatelessWidget {
  const _Standby();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.35),
          radius: 1.15,
          colors: [Color(0xFF0E1728), Color(0xFF05080F), Colors.black],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.graphic_eq_rounded,
              color: ActDeckTheme.accent,
              size: 54,
            ),
            const SizedBox(height: 22),
            const Text(
              'ActDeck',
              style: TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 12),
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
