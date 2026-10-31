import 'package:flutter/material.dart';

/// 分类页首屏入场动画：列表项自下而上依次淡入 + 轻微上移。
///
/// 第 [index] 项延迟 `index × 40ms` 开始（只对前 [maxAnimated] 项做动画，
/// 之后的项直接静态展示，避免长列表整屏动画）。
/// 动画只在 State 首次创建时播一次（initState 里 forward），
/// 搜索过滤等重建不会重播。
class EntranceItem extends StatefulWidget {
  const EntranceItem({
    super.key,
    required this.index,
    required this.child,
    this.maxAnimated = 8,
  });

  final int index;
  final Widget child;
  final int maxAnimated;

  @override
  State<EntranceItem> createState() => _EntranceItemState();
}

class _EntranceItemState extends State<EntranceItem>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 400);
  static const _stagger = Duration(milliseconds: 40);

  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  late final bool _animated;

  @override
  void initState() {
    super.initState();
    _animated = widget.index < widget.maxAnimated;
    _controller = AnimationController(vsync: this, duration: _duration);
    final start = _animated ? _stagger * widget.index : Duration.zero;
    final interval = Interval(
      start.inMilliseconds / _duration.inMilliseconds,
      1.0,
      curve: Curves.easeInOutCubic,
    );
    _opacity = CurvedAnimation(parent: _controller, curve: interval);
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(_controller);
    if (_animated) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 超出动画范围的项直接静态展示
    if (!_animated) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}
