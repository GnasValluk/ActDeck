import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../i18n/i18n.dart';

/// Order displays the same way in the operator and output windows so a saved
/// index points at the same physical screen in both engines.
List<Display> sortedDisplays(List<Display> displays) {
  final sorted = [...displays];
  sorted.sort((a, b) {
    final pa = a.visiblePosition ?? Offset.zero;
    final pb = b.visiblePosition ?? Offset.zero;
    final byX = pa.dx.compareTo(pb.dx);
    return byX != 0 ? byX : pa.dy.compareTo(pb.dy);
  });
  return sorted;
}

/// Find the display to use: prefer the stable OS id, then the saved index.
Display? pickDisplay(
  List<Display> displays, {
  required int index,
  String? displayId,
}) {
  if (displayId != null && displayId.isNotEmpty) {
    for (final display in displays) {
      if (display.id == displayId) return display;
    }
  }
  if (index >= 0 && index < displays.length) return displays[index];
  return null;
}

String displayLabel(Display display) {
  final width = display.size.width.round();
  final height = display.size.height.round();
  return '${display.name ?? tr('Màn hình', 'Display')} · $width×$height';
}
