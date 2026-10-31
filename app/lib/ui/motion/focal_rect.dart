import 'package:flutter/material.dart';

/// Returns a widget's global bounds for use as a route's visual origin.
Rect? focalRectOf(BuildContext context) {
  final render = context.findRenderObject();
  if (render is! RenderBox || !render.hasSize || !render.attached) return null;
  return render.localToGlobal(Offset.zero) & render.size;
}

/// Bounds of the latest PressableScale tap, consumed by the next route push.
abstract final class FocalRectTracker {
  static Rect? _lastTap;
  static void record(Rect? rect) => _lastTap = rect;
  static Rect? take() {
    final result = _lastTap;
    _lastTap = null;
    return result;
  }
}
