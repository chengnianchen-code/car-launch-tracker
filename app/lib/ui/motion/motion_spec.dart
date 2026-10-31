import 'package:flutter/material.dart';

/// App-wide navigation motion tokens. Keep route timing and curves here.
abstract final class MotionSpec {
  static const forward = Duration(milliseconds: 360);
  static const backward = Duration(milliseconds: 320);
  static const reduced = Duration(milliseconds: 150);
  static const containerCurve = Cubic(0.05, 0.7, 0.1, 1.0);

  static Duration duration(BuildContext context, {bool reverse = false}) =>
      MediaQuery.disableAnimationsOf(context)
      ? reduced
      : reverse ? MotionSpec.backward : MotionSpec.forward;
}
