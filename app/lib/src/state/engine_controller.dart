import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../i18n/i18n.dart';
import '../rust/api.dart' as rust;
import 'session_store.dart';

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
  Timer? _autosaveTimer;

  /// Session bookkeeping: which package is open and whether it needs a save.
  final SessionStore _session = SessionStore();
  String? _showPath;
  bool _dirty = false;
  int _dirtyGeneration = 0;

  /// Start order of still-active cues, used to pick what goes on stage.
  /// Snapshots only carry state, so the UI keeps the ordering itself.
  final Map<String, int> _playingOrder = {};
  int _orderCounter = 0;

  /// Real waveform peaks per cue, loaded once from Rust and cached here.
  final Map<String, List<double>> _waveforms = {};
  final Set<String> _waveformPending = {};

  /// Pairing info for the phone remote while it is running.
  rust.RemoteInfoView? _remote;

  rust.SnapshotView? get snapshot => _snapshot;
  String? get error => _error;
  String get version => _version;
  bool get showMode => _showMode;
  bool get busy => _busy;
  bool get panicActive => _snapshot?.panicActive ?? false;

  /// Wi-Fi remote status; `null` until it has been turned on once.
  rust.RemoteInfoView? get remote => _remote;

  bool get remoteActive => _remote?.active ?? false;

  /// Path of the open show package, or `null` while running the demo.
  String? get showPath => _showPath;

  /// Show edits are pending and will be written by the autosave timer.
  bool get hasUnsavedChanges => _dirty;

  Future<void> initialize() async {
    try {
      _version = await rust.appVersion();
      _snapshot = await rust.startDemo();
      _trackPlaying(_snapshot!);
      await _restoreSession();
    } catch (error) {
      _error = tr(
        'Không khởi động được Rust core: {error}',
        'Could not start the Rust core: {error}',
         {'error': error},
      );
    }
    if (_disposed) return;
    _notify();
    _timer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _submit(rust.tick, busy: false),
    );
    _autosaveTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _autosave(),
    );
  }

  /// Reopen the package from the last run. A missing or corrupt package must
  /// never stop the app from starting, so failures fall back to the demo.
  Future<void> _restoreSession() async {
    final saved = await _session.load();
    if (saved == null) return;
    try {
      _snapshot = await rust.loadShow(path: saved);
      _showPath = saved;
      _trackPlaying(_snapshot!);
    } on Object {
      await _session.clear();
    }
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

  Future<void> setOutputDisplay(int display, {String? displayId}) async {
    final ok = await _submit(
      () => rust.setOutputDisplay(display: display, displayId: displayId),
    );
    if (ok) markDirty();
  }

  Future<void> triggerCue(String cueId) => _submit(() async {
    await rust.selectCue(cueId: cueId);
    return rust.go();
  });

  void setShowMode(bool value) {
    if (_showMode == value) return;
    _showMode = value;
    _notify();
  }

  /// Open the LAN remote server. Returns the pairing info (URL, token, QR).
  Future<rust.RemoteInfoView?> startRemote() async {
    try {
      _remote = await rust.remoteStart();
      _error = _remote?.active == true ? null : _remote?.error;
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
    }
    _notify();
    return _remote;
  }

  /// Close the server and disconnect every phone.
  Future<void> stopRemote() async {
    try {
      _remote = await rust.remoteStop();
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
    }
    _notify();
  }

  void clearError() {
    _error = null;
    _notify();
  }

  Future<bool> save() => saveTo(defaultSavePath);

  Future<bool> saveTo(String path) async {
    final generation = _dirtyGeneration;
    final ok = await _submit(() => rust.saveShow(path: path));
    if (ok) {
      _showPath = path;
      if (_dirtyGeneration == generation) _dirty = false;
      await _remember(path);
    }
    return ok;
  }

  Future<bool> loadFrom(String path) async {
    final ok = await _submit(() => rust.loadShow(path: path));
    if (ok) {
      _showPath = path;
      _dirty = false;
      await _remember(path);
    }
    return ok;
  }

  /// Create an empty show package at `path` and start editing it.
  Future<bool> newShow(String name, String path) async {
    final ok = await _submit(() => rust.newShow(name: name, path: path));
    if (ok) {
      _showPath = path;
      _dirty = false;
      await _remember(path);
    }
    return ok;
  }

  Future<void> renameShow(String name) async {
    if (await _submit(() => rust.renameShow(name: name))) markDirty();
  }

  Future<void> addAct(String name) async {
    if (await _submit(() => rust.addAct(name: name))) markDirty();
  }

  Future<void> renameAct(String actId, String name) async {
    if (await _submit(() => rust.renameAct(actId: actId, name: name))) {
      markDirty();
    }
  }

  Future<void> deleteAct(String actId) async {
    if (await _submit(() => rust.deleteAct(actId: actId))) markDirty();
  }

  /// Copy a media file into the show package as a new cue.
  Future<bool> importMedia({String? actId, required String path}) async {
    final ok = await _submit(
      () => rust.importMedia(actId: actId, mediaPath: path),
    );
    if (ok) markDirty();
    return ok;
  }

  /// Add a wait/text/note/stop cue to an act.
  Future<bool> addCue({
    String? actId,
    required String kind,
    String name = '',
    double? durationSec,
    String? text,
  }) async {
    final ok = await _submit(
      () => rust.addCue(
        actId: actId,
        kind: kind,
        name: name,
        durationSec: durationSec,
        text: text,
      ),
    );
    if (ok) markDirty();
    return ok;
  }

  /// Apply inspector edits to one cue.
  Future<void> updateCue(String cueId, rust.CueEditView edit) async {
    if (await _submit(() => rust.updateCue(cueId: cueId, edit: edit))) {
      markDirty();
    }
  }

  /// Create a cue that starts all selected cues together.
  Future<bool> addGroup({
    String? actId,
    required String name,
    required List<String> cueIds,
  }) async {
    final ok = await _submit(
      () => rust.addGroup(actId: actId, name: name, cueIds: cueIds),
    );
    if (ok) markDirty();
    return ok;
  }

  /// Import cues from a CSV file into the open show package.
  Future<bool> importCsv({String? actId, required String path}) async {
    final ok = await _submit(() => rust.importCsv(actId: actId, path: path));
    if (ok) markDirty();
    return ok;
  }

  /// Write a printable run-sheet PDF and return its path.
  Future<String?> exportRunSheet(String path) async {
    try {
      final result = await rust.exportRunSheet(path: path);
      _error = null;
      return result;
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
      _notify();
      return null;
    }
  }

  Future<void> deleteCue(String cueId) async {
    if (await _submit(() => rust.deleteCue(cueId: cueId))) markDirty();
  }

  Future<void> addDeckPage(String name) async {
    if (await _submit(() => rust.addDeckPage(name: name))) markDirty();
  }

  Future<void> renameDeckPage(String pageId, String name) async {
    if (await _submit(() => rust.renameDeckPage(pageId: pageId, name: name))) {
      markDirty();
    }
  }

  Future<void> deleteDeckPage(String pageId) async {
    if (await _submit(() => rust.deleteDeckPage(pageId: pageId))) markDirty();
  }

  /// Create (`padId == null`) or update a deck pad with a cue.
  Future<void> setPad({
    required String pageId,
    String? padId,
    required String label,
    String? cueId,
  }) async {
    final ok = await _submit(
      () =>
          rust.setPad(pageId: pageId, padId: padId, label: label, cueId: cueId),
    );
    if (ok) markDirty();
  }

  Future<void> deletePad(String padId) async {
    if (await _submit(() => rust.deletePad(padId: padId))) markDirty();
  }

  /// Play a test tone and return the measured audio path diagnostics.
  Future<rust.AudioTestView> testAudioTone() => rust.testAudioTone();

  /// Keep the session pointer best-effort: a read-only config folder must not
  /// turn a successful show save into an error.
  Future<void> _remember(String path) async {
    try {
      await _session.save(path);
    } on Object {
      // Ignore; the show itself was saved.
    }
  }

  /// Flag show content that the autosave timer should persist.
  void markDirty() {
    _dirty = true;
    _dirtyGeneration++;
    _notify();
  }

  /// Write pending show edits in the background. Silent unless the save fails,
  /// which leaves `error` set for the banner.
  void _autosave() {
    final path = _showPath;
    if (_disposed || path == null || !_dirty) return;
    final generation = _dirtyGeneration;
    _submit(() => rust.saveShow(path: path), busy: false).then((ok) {
      if (ok && !_disposed && generation == _dirtyGeneration) {
        _dirty = false;
        _notify();
      }
    });
  }

  String get defaultSavePath {
    final showName = _snapshot?.showName ?? 'ActDeck Show';
    return savePathFor(showName);
  }

  /// `Documents/ActDeck/<safe name>.actdeck`, used as the default for a new
  /// show or for "save as".
  String savePathFor(String showName) {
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
    _autosaveTimer?.cancel();
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
