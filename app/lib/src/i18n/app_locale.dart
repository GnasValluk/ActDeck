import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import '../state/session_store.dart';

/// Languages ActDeck ships with. Vietnamese stays the default for existing
/// operators; a machine set to English starts in English.
enum AppLanguage {
  vi('vi', 'Tiếng Việt'),
  en('en', 'English');

  const AppLanguage(this.code, this.nativeName);

  final String code;
  final String nativeName;

  Locale get locale => Locale(code);

  static AppLanguage fromCode(String? code) {
    for (final language in AppLanguage.values) {
      if (language.code == code) return language;
    }
    return AppLanguage.vi;
  }

  static AppLanguage systemDefault() {
    final code = PlatformDispatcher.instance.locale.languageCode;
    return code == 'en' ? AppLanguage.en : AppLanguage.vi;
  }
}

/// App-wide language state. A single global instance keeps `tr()` usable from
/// widgets, dialogs, preflight checks and background helpers without threading
/// a `BuildContext` through every call.
class AppLocale extends ChangeNotifier {
  AppLocale._();

  static final AppLocale instance = AppLocale._();

  AppLanguage _language = AppLanguage.vi;
  bool _loaded = false;

  AppLanguage get language => _language;
  bool get isVietnamese => _language == AppLanguage.vi;
  Locale get locale => _language.locale;

  /// Restore the saved choice, or follow the OS language on first launch.
  Future<void> load() async {
    if (_loaded) return;
    final stored = await AppSettingsStore().loadLanguage();
    _language = stored ?? AppLanguage.systemDefault();
    _loaded = true;
    notifyListeners();
  }

  Future<void> setLanguage(AppLanguage language) async {
    if (_language == language) return;
    _language = language;
    _loaded = true;
    notifyListeners();
    await AppSettingsStore().saveLanguage(language);
  }

  Future<void> toggle() => setLanguage(
    _language == AppLanguage.vi ? AppLanguage.en : AppLanguage.vi,
  );
}

/// `%APPDATA%\ActDeck\settings.json` next to the session file.
class AppSettingsStore {
  AppSettingsStore({String? path}) : _path = path ?? defaultPath();

  final String _path;

  static String defaultPath() {
    final session = SessionStore.defaultPath();
    final separator = Platform.pathSeparator;
    final directory = session.substring(0, session.lastIndexOf(separator));
    return '$directory${separator}settings.json';
  }

  Future<AppLanguage?> loadLanguage() async {
    try {
      final file = File(_path);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final code = decoded['language'];
      return code is String ? AppLanguage.fromCode(code) : null;
    } on Object {
      return null;
    }
  }

  Future<void> saveLanguage(AppLanguage language) async {
    try {
      final file = File(_path);
      await file.parent.create(recursive: true);
      final temp = File('$_path.tmp');
      await temp.writeAsString(
        jsonEncode({'language': language.code}),
        flush: true,
      );
      await temp.rename(_path);
    } on Object {
      // A read-only config folder must never block changing the language.
    }
  }
}
