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

  rust.CueView? get playingCue {
    final snapshot = _snapshot;
    if (snapshot == null) return null;
    for (final act in snapshot.acts) {
      for (final cue in act.cues) {
        if (cue.state == 'playing' || cue.state == 'paused') return cue;
      }
    }
    return null;
  }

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
