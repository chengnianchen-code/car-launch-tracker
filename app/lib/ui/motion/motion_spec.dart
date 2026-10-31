import 'package:flutter/material.dart';

/// App-wide navigation motion tokens. Keep route timing and curves here.
abstract final class MotionSpec {
  static const forward = Duration(milliseconds: 400);
  static const backward = Duration(milliseconds: 400);
  static const reduced = Duration(milliseconds: 150);

  /// 打开与收起使用同一条对称曲线，容器平滑启动并平滑落回原位。
  static const containerCurve = Curves.easeInOutCubic;

  static Duration duration(BuildContext context, {bool reverse = false}) =>
      MediaQuery.disableAnimationsOf(context)
      ? reduced
      : reverse
      ? MotionSpec.backward
      : MotionSpec.forward;
}
