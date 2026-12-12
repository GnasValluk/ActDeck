import 'app_locale.dart';

/// Translate an inline pair of Vietnamese and English strings.
///
/// Keeping both strings at the call site makes it obvious which UI text still
/// needs a translation and avoids a second place where keys can drift.
///
/// Placeholders in `{name}` form are substituted from [args]:
///
/// ```dart
/// tr('Đã lưu show: {path}', 'Show saved: {path}', {'path': path})
/// ```
String tr(String vi, [String? en, Map<String, Object?> args = const {}]) {
  var text = AppLocale.instance.isVietnamese ? vi : (en ?? vi);
  if (args.isNotEmpty) {
    for (final entry in args.entries) {
      text = text.replaceAll('{${entry.key}}', '${entry.value}');
    }
  }
  return text;
}

/// Pick the English plural form when the UI is in English.
String trPlural(
  int count, {
  required String vi,
  required String enOne,
  required String enMany,
  Map<String, Object?> args = const {},
}) {
  final form = count == 1 ? enOne : enMany;
  return tr(vi, form, {...args, 'n': count});
}
