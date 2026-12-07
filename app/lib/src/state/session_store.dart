import 'dart:convert';
import 'dart:io';

/// Remembers which show package is open so the next launch can reopen it after
/// a crash. Deliberately tiny: the show itself lives in its `.actdeck` package,
/// which Rust autosaves.
class SessionStore {
  SessionStore({String? path}) : _path = path ?? defaultPath();

  final String _path;

  String get path => _path;

  /// `%APPDATA%\ActDeck\session.json` on Windows, `~/.config/ActDeck` elsewhere.
  static String defaultPath() {
    final environment = Platform.environment;
    final base = _firstFilled([
      environment['APPDATA'],
      environment['XDG_CONFIG_HOME'],
    ]);
    final home = _firstFilled([
      environment['USERPROFILE'],
      environment['HOME'],
    ]);
    final root =
        base ??
        (home == null ? Directory.current.path : _join(home, '.config'));
    return _join(_join(root, 'ActDeck'), 'session.json');
  }

  /// Path of the show that was open when the app last ran, if any.
  Future<String?> load() async {
    try {
      final file = File(_path);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final show = decoded['show'];
      return show is String && show.trim().isNotEmpty ? show : null;
    } on Object {
      return null;
    }
  }

  Future<void> save(String showPath) async {
    final file = File(_path);
    await file.parent.create(recursive: true);
    final temp = File('$_path.tmp');
    await temp.writeAsString(jsonEncode({'show': showPath}), flush: true);
    await temp.rename(_path);
  }

  Future<void> clear() async {
    try {
      await File(_path).delete();
    } on FileSystemException {
      // Already gone: nothing to clean up.
    }
  }

  static String? _firstFilled(List<String?> values) {
    for (final value in values) {
      if (value != null && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  static String _join(String parent, String child) =>
      '$parent${Platform.pathSeparator}$child';
}
