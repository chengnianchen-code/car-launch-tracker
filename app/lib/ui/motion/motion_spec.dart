import 'package:flutter/material.dart';

/// App-wide navigation motion tokens. Keep route timing and curves here.
abstract final class MotionSpec {
  static const forward = Duration(milliseconds: 520);
  static const backward = Duration(milliseconds: 460);
  static const reduced = Duration(milliseconds: 150);

  /// 平滑 ease-out（easeOutCubic）。返回用它的 flipped，时间上同样先快后慢。
  static const containerCurve = Cubic(0.215, 0.61, 0.355, 1.0);

  static Duration duration(BuildContext context, {bool reverse = false}) =>
      MediaQuery.disableAnimationsOf(context)
      ? reduced
      : reverse
      ? MotionSpec.backward
      : MotionSpec.forward;
}
