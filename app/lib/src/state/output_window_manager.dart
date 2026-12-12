import 'dart:async';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';

import '../i18n/i18n.dart';
import '../output/output_protocol.dart';
import '../rust/api.dart' as rust;

/// Creates and owns the fullscreen output window.
///
/// The window is a separate Flutter engine, so all state travels over a
/// [WindowMethodChannel]. Frames are only sent when the cue changes, which
/// keeps the 200 ms engine tick cheap.
class OutputWindowManager extends ChangeNotifier {
  static const _channel = WindowMethodChannel(
    outputChannelName,
    mode: ChannelMode.unidirectional,
  );

  WindowController? _controller;
  StreamSubscription<void>? _windowsSubscription;
  String? _lastKey;
  String? _error;
  int _display = 1;
  String? _displayId;

  bool get isOpen => _controller != null;
  String? get error => _error;
  int get display => _display;

  OutputWindowManager() {
    _windowsSubscription = onWindowsChanged.listen((_) => _checkAlive());
  }

  Future<void> toggle() => isOpen ? close() : open();

  Future<bool> open({int? display, String? displayId}) async {
    if (display != null) _display = display;
    if (displayId != null) _displayId = displayId;
    if (isOpen) return true;
    try {
      final arguments = OutputWindowArguments(
        display: _display,
        displayId: _displayId,
      );
      final controller = await WindowController.create(
        WindowConfiguration(
          arguments: arguments.encode(),
          hiddenAtLaunch: false,
        ),
      );
      _controller = controller;
      _lastKey = null;
      _error = null;
      notifyListeners();
      return true;
    } catch (error) {
      _error = tr(
        'Không mở được cửa sổ output: {error}',
        'Could not open the output window: {error}',
         {'error': error},
      );
      notifyListeners();
      return false;
    }
  }

  /// Remember the chosen display and move an already open output window.
  Future<void> selectDisplay(int index, String? id) async {
    _display = index;
    _displayId = id;
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.invokeMethod<void>('display', {
        'index': index,
        'id': id,
      });
    } catch (error) {
      debugPrint('ActDeck output: set display failed: $error');
    }
  }

  Future<void> close() async {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    _lastKey = null;
    notifyListeners();

    try {
      await controller.invokeMethod<void>('window_close');
    } catch (_) {
      // The child engine may not have registered its handler yet.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      try {
        await controller.invokeMethod<void>('window_close');
      } catch (_) {
        await controller.hide();
      }
    }
  }

  /// Push the currently playing cue to the output window.
  void syncCue(rust.CueView? cue) {
    if (!isOpen) return;
    final frame = cue == null
        ? null
        : OutputFrame(
            cueId: cue.id,
            kind: cue.kind,
            name: cue.name,
            state: cue.state,
            color: cue.color,
            text: cue.text,
            mediaPath: cue.mediaPath,
            durationSecs: cue.durationSecs,
            elapsedSecs: cue.elapsedSecs,
            volume: cue.volume,
            lowerThird: cue.lowerThird,
            lyrics: cue.lyrics,
            lyricIndex: cue.lyricIndex,
          );
    final key = frame?.key ?? 'idle';
    if (key == _lastKey) return;
    _lastKey = key;
    unawaited(_send(frame));
  }

  Future<void> _send(OutputFrame? frame) async {
    try {
      await _channel.invokeMethod<void>('frame', frame?.toJson());
      debugPrint('ActDeck output: sent frame ${frame?.name ?? 'idle'}');
    } catch (error) {
      debugPrint('ActDeck output: send failed: $error');
      // Output engine not ready yet. Clearing the key lets the next tick retry.
      _lastKey = null;
    }
  }

  Future<void> _checkAlive() async {
    if (_controller == null) return;
    try {
      final windows = await WindowController.getAll();
      final alive = windows.any(
        (window) => OutputWindowArguments.tryParse(window.arguments) != null,
      );
      if (!alive) {
        _controller = null;
        _lastKey = null;
        notifyListeners();
      }
    } catch (_) {
      // Window enumeration is best-effort only.
    }
  }

  @override
  void dispose() {
    _windowsSubscription?.cancel();
    unawaited(close());
    super.dispose();
  }
}
