import 'package:flutter/material.dart';

import '../motion/focal_rect.dart';

/// 统一的按压缩放交互：按下缩到 [pressedScale]（默认 0.97），
/// 松手/手势取消回弹到 1（easeOutBack 轻微过冲，模拟 iOS 回弹）。
///
/// 只处理缩放：用 [Listener] 监听指针（不参与手势竞技场），
/// 点击与水波纹仍由子组件的 InkWell 负责，避免手势冲突。
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;

  /// false 时不做缩放（如置灰按钮）。
  final bool enabled;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled) return;
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        FocalRectTracker.record(focalRectOf(context));
        _setPressed(true);
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: _pressed
            ? const Duration(milliseconds: 110)
            : const Duration(milliseconds: 280),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
