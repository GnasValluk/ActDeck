/// Pure planning helpers for the "quick show from a media folder" wizard.
///
/// The wizard scans a folder, then uses these functions to decide which files
/// become cues and how they are grouped into acts. Keeping the logic free of
/// Flutter and file system calls makes it easy to test.
library;

import '../i18n/i18n.dart';

/// One act the wizard will create, with its cues in play order.
class QuickShowGroup {
  const QuickShowGroup({required this.name, required this.files});

  /// Act name shown in the app.
  final String name;

  /// Absolute media paths, already sorted naturally.
  final List<String> files;

  int get count => files.length;
}

/// Compare paths the way a person expects: `2 - Song` comes before
/// `10 - Song`, while text is compared case-insensitively.
int naturalCompare(String a, String b) {
  final left = a.toLowerCase();
  final right = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < left.length && j < right.length) {
    final ca = left.codeUnitAt(i);
    final cb = right.codeUnitAt(j);
    final digitA = _isDigit(ca);
    final digitB = _isDigit(cb);
    if (digitA && digitB) {
      final startA = i;
      while (i < left.length && _isDigit(left.codeUnitAt(i))) {
        i++;
      }
      final startB = j;
      while (j < right.length && _isDigit(right.codeUnitAt(j))) {
        j++;
      }
      final runA = _trimLeadingZeros(left.substring(startA, i));
      final runB = _trimLeadingZeros(right.substring(startB, j));
      if (runA.length != runB.length) return runA.length - runB.length;
      final value = runA.compareTo(runB);
      if (value != 0) return value;
      // Same number: fewer leading zeros first, for a stable order.
      final zeros = (i - startA) - (j - startB);
      if (zeros != 0) return zeros;
      continue;
    }
    if (ca != cb) return ca.compareTo(cb);
    i++;
    j++;
  }
  return (left.length - i) - (right.length - j);
}

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

String _trimLeadingZeros(String digits) {
  var start = 0;
  while (start < digits.length - 1 && digits.codeUnitAt(start) == 0x30) {
    start++;
  }
  return digits.substring(start);
}

/// Group scanned media files into acts.
///
/// * [perFolder] `true`: every folder (relative to [root]) becomes one act, so
///   a folder of albums turns into one act per album.
/// * [perFolder] `false`: everything lands in a single act named after [root].
///
/// Files directly inside [root] form the first act; sub-folders follow in
/// natural order. Cue order inside an act is natural too.
List<QuickShowGroup> planQuickShow(
  Iterable<String> files, {
  required String root,
  required bool perFolder,
}) {
  final rootPath = _normalize(root);
  final fallbackName = _nameOrFallback(_basename(rootPath));

  final rootFiles = <String>[];
  final byFolder = <String, List<String>>{};
  for (final file in files) {
    final relative = _relative(file, rootPath);
    final folder = perFolder ? _folderOf(relative) : '';
    if (folder.isEmpty) {
      rootFiles.add(file);
    } else {
      byFolder.putIfAbsent(folder, () => []).add(file);
    }
  }

  final groups = <QuickShowGroup>[];
  if (rootFiles.isNotEmpty) {
    groups.add(
      QuickShowGroup(name: fallbackName, files: _sorted(rootFiles, rootPath)),
    );
  }
  for (final entry in byFolder.entries) {
    groups.add(
      QuickShowGroup(name: entry.key, files: _sorted(entry.value, rootPath)),
    );
  }
  if (groups.length > 1) {
    final rootGroup = groups.removeAt(0);
    groups.sort((a, b) => naturalCompare(a.name, b.name));
    if (rootFiles.isNotEmpty) groups.insert(0, rootGroup);
  }
  return groups;
}

List<String> _sorted(List<String> files, String rootPath) {
  final copy = [...files];
  copy.sort(
    (a, b) => naturalCompare(_relative(a, rootPath), _relative(b, rootPath)),
  );
  return copy;
}

String _nameOrFallback(String name) =>
    name.isEmpty ? tr('Tiết mục 1', 'Act 1') : name;

/// Path separators normalized to `/`, without a trailing slash.
String _normalize(String path) {
  var normalized = path.replaceAll(r'\', '/');
  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

String _basename(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(slash + 1);
}

String _folderOf(String relativePath) {
  final slash = relativePath.lastIndexOf('/');
  return slash < 0 ? '' : relativePath.substring(0, slash);
}

String _relative(String file, String rootPath) {
  final path = _normalize(file);
  if (rootPath.isEmpty) return path;
  if (path.length > rootPath.length &&
      path.codeUnitAt(rootPath.length) == 0x2f &&
      path.substring(0, rootPath.length).toLowerCase() ==
          rootPath.toLowerCase()) {
    return path.substring(rootPath.length + 1);
  }
  return path;
}
