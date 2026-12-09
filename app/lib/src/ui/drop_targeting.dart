import 'dart:ui';

/// Returns the id of the act whose screen rectangle contains [point].
///
/// Used while dragging files over the cue list so a drop lands in the act
/// under the pointer instead of the act of the selected cue.
String? actIdAtPosition(Iterable<({String id, Rect rect})> acts, Offset point) {
  for (final act in acts) {
    if (act.rect.contains(point)) return act.id;
  }
  return null;
}
