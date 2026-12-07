import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../rust/api.dart' as rust;

/// Owns the Rust engine connection and the small amount of UI-only state.
///
/// All engine calls are serialized through a queue so a periodic `tick` can
/// never interleave with a GO / PANIC from the operator.
class EngineController extends ChangeNotifier {
  rust.SnapshotView? _snapshot;
  String? _error;
  String _version = '';
  bool _showMode = false;
  bool _busy = false;
  bool _disposed = false;
  Future<void>? _tail;
  Timer? _timer;

  /// Start order of still-active cues, used to pick what goes on stage.
  /// Snapshots only carry state, so the UI keeps the ordering itself.
  final Map<String, int> _playingOrder = {};
  int _orderCounter = 0;

  /// Real waveform peaks per cue, loaded once from Rust and cached here.
  final Map<String, List<double>> _waveforms = {};
  final Set<String> _waveformPending = {};

  rust.SnapshotView? get snapshot => _snapshot;
  String? get error => _error;
  String get version => _version;
  bool get showMode => _showMode;
  bool get busy => _busy;
  bool get panicActive => _snapshot?.panicActive ?? false;

  Future<void> initialize() async {
    try {
      _version = await rust.appVersion();
      _snapshot = await rust.startDemo();
      _trackPlaying(_snapshot!);
    } catch (error) {
      _error = 'Không khởi động được Rust core: $error';
    }
    if (_disposed) return;
    _notify();
    _timer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _submit(rust.tick, busy: false),
    );
  }

  Future<void> go() => _submit(rust.go);

  Future<void> next() => _submit(rust.nextCue);

  Future<void> previous() => _submit(rust.previousCue);

  Future<void> panic() => _submit(rust.panicAll);

  Future<void> selectCue(String cueId) =>
      _submit(() => rust.selectCue(cueId: cueId));

  /// Zero-based display index saved in the show (second monitor by default).
  int get outputDisplay {
    final screens = _snapshot?.outputs.screens ?? const [];
    return screens.isEmpty ? 1 : screens.first.display;
  }

  String? get outputDisplayId {
    final screens = _snapshot?.outputs.screens ?? const [];
    return screens.isEmpty ? null : screens.first.displayId;
  }

  Future<void> setOutputDisplay(int display, {String? displayId}) => _submit(
    () => rust.setOutputDisplay(display: display, displayId: displayId),
  );

  Future<void> triggerCue(String cueId) => _submit(() async {
    await rust.selectCue(cueId: cueId);
    return rust.go();
  });

  void setShowMode(bool value) {
    if (_showMode == value) return;
    _showMode = value;
    _notify();
  }

  void clearError() {
    _error = null;
    _notify();
  }

  Future<bool> save() => saveTo(defaultSavePath);

  Future<bool> saveTo(String path) => _submit(() => rust.saveShow(path: path));

  Future<bool> loadFrom(String path) =>
      _submit(() => rust.loadShow(path: path));

  String get defaultSavePath {
    final showName = _snapshot?.showName ?? 'ActDeck Show';
    final safe = showName
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final documents = _documentsDirectory();
    final separator = Platform.pathSeparator;
    final fileName = safe.isEmpty ? 'show' : safe;
    return [documents, 'ActDeck', '$fileName.actdeck'].join(separator);
  }

  String get defaultOpenPath => defaultSavePath;

  String _documentsDirectory() {
    final environment = Platform.environment;
    final home = environment['USERPROFILE'] ?? environment['HOME'];
    if (home == null || home.isEmpty) {
      return '${Directory.current.path}${Platform.pathSeparator}Documents';
    }
    return '$home${Platform.pathSeparator}Documents';
  }

  rust.CueView? cueById(String? id) {
    if (id == null) return null;
    for (final act in _snapshot?.acts ?? const <rust.ActView>[]) {
      for (final cue in act.cues) {
        if (cue.id == id) return cue;
      }
    }
    return null;
  }

  rust.CueView? get selectedCue => cueById(_snapshot?.nextCueId);

  /// Peaks for a cue's waveform, or `null` while Rust is still decoding it.
  List<double>? waveformFor(String cueId) => _waveforms[cueId];

  /// Ask Rust to compute a cue's waveform once. Empty results are cached too,
  /// so a cue without audio media is not retried on every tick.
  void ensureWaveform(String cueId) {
    if (_disposed ||
        _waveforms.containsKey(cueId) ||
        !_waveformPending.add(cueId)) {
      return;
    }
    rust
        .cueWaveform(cueId: cueId, buckets: 52)
        .then((peaks) {
          _waveformPending.remove(cueId);
          if (_disposed) return;
          _waveforms[cueId] = peaks;
          _notify();
        })
        .catchError((Object _) {
          _waveformPending.remove(cueId);
        });
  }

  /// The cue that should be visible on the projector right now.
  ///
  /// Several cues can be active at once (background music under a video, for
  /// example). The stage shows the most recently started visual cue; audio is
  /// only a fallback when nothing visual is running.
  rust.CueView? get stageCue {
    final snapshot = _snapshot;
    if (snapshot == null) return null;

    rust.CueView? latestVisual;
    var visualOrder = -1;
    rust.CueView? latestAudio;
    var audioOrder = -1;

    for (final act in snapshot.acts) {
      for (final cue in act.cues) {
        if (cue.state != 'playing' && cue.state != 'paused') continue;
        final order = _playingOrder[cue.id] ?? 0;
        if (_isVisualKind(cue.kind) && order >= visualOrder) {
          latestVisual = cue;
          visualOrder = order;
        }
        if ((cue.kind == 'audio' || cue.kind == 'fade') &&
            order >= audioOrder) {
          latestAudio = cue;
          audioOrder = order;
        }
      }
    }
    return latestVisual ?? latestAudio;
  }

  /// Remember when each cue started so the newest visual cue wins the stage.
  void _trackPlaying(rust.SnapshotView snapshot) {
    final active = <String>{};
    for (final act in snapshot.acts) {
      for (final cue in act.cues) {
        if (cue.state != 'playing' && cue.state != 'paused') continue;
        active.add(cue.id);
        _playingOrder.putIfAbsent(cue.id, () => ++_orderCounter);
      }
    }
    _playingOrder.removeWhere((id, _) => !active.contains(id));
  }

  static bool _isVisualKind(String kind) =>
      kind == 'video' || kind == 'image' || kind == 'text';

  Future<bool> _submit(
    Future<rust.SnapshotView> Function() action, {
    bool busy = true,
  }) {
    if (_disposed) return Future.value(false);
    final completer = Completer<bool>();
    final next = (_tail ?? Future<void>.value()).then((_) async {
      if (_disposed) {
        completer.complete(false);
        return;
      }
      if (busy) {
        _busy = true;
        _notify();
      }
      try {
        final result = await action();
        if (_disposed) {
          completer.complete(false);
          return;
        }
        _snapshot = result;
        _trackPlaying(result);
        _error = null;
        completer.complete(true);
      } catch (error) {
        _error = error.toString().replaceFirst('Exception: ', '');
        completer.complete(false);
      } finally {
        if (busy) _busy = false;
        _notify();
      }
    });
    _tail = next;
    return completer.future;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
