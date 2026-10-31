import 'package:flutter/material.dart';

/// App-wide navigation motion tokens. Keep route timing and curves here.
abstract final class MotionSpec {
  static const expand = Duration(milliseconds: 420);
  static const reverse = Duration(milliseconds: 340);
  static const reduced = Duration(milliseconds: 150);
  static const gather = Duration(milliseconds: 200);
  static const emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const emphasizedIn = Cubic(0.3, 0.0, 0.8, 0.15);
  static const gatherCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  static Duration duration(BuildContext context, {bool reverse = false}) =>
      MediaQuery.disableAnimationsOf(context)
      ? reduced
      : reverse
      ? MotionSpec.reverse
      : MotionSpec.expand;
}
