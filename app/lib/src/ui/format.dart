String formatDuration(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.round() : 0;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final secs = total % 60;
  final mmss =
      '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  return hours > 0 ? '$hours:$mmss' : mmss;
}

String mediaName(String? path) {
  if (path == null || path.isEmpty) return '—';
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index >= 0 ? normalized.substring(index + 1) : normalized;
}

String initialsFor(String text) {
  final parts = text.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  return parts.take(2).map((p) => p[0].toUpperCase()).join();
}

/// Height multiplier (0.12..1.0) for each waveform bar. Real peaks from Rust
/// win; while they load (or for cues without audio) a deterministic placeholder
/// derived from [seed] keeps the panel from jumping.
List<double> waveformHeights(List<double>? peaks, String seed) {
  if (peaks != null && peaks.isNotEmpty) {
    return [for (final peak in peaks) 0.12 + peak.clamp(0.0, 1.0) * 0.88];
  }

  const count = 52;
  var state = 0x9E3779B9;
  for (final unit in seed.codeUnits) {
    state = (state * 31 + unit) & 0x7FFFFFFF;
  }
  final heights = <double>[];
  for (var i = 0; i < count; i++) {
    state = (state * 1664525 + 1013904223) & 0x7FFFFFFF;
    heights.add(0.12 + ((state >> 8) % 1000) / 1000 * 0.88);
  }
  return heights;
}
