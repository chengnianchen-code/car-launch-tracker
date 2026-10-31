import 'package:flutter/material.dart';

import 'focal_rect.dart';
import 'motion_spec.dart';

/// 全 App 唯一的页面转场（参考 OPPO 笔记的打开/关闭）：
/// 一个被裁剪的容器从被点卡片的车图位置展开到全屏，圆角从卡片圆角变到 0；
/// 起点车图铺满容器并很快淡出，目标页在展开中淡入；背景页不变暗不移动，只是被盖住。
/// 返回完全镜像：缩回原车图位置（重新量一次位置），圆角恢复。
class ContainerRoute<T> extends PageRoute<T> {
  /// 正在动画的容器位置（只有在动画进行中的那条路由会写），给帧测试用。
  static final ValueNotifier<Rect?> debugRect = ValueNotifier<Rect?>(null);

  ContainerRoute({
    required this.builder,
    BuildContext? context,
    Rect? startRect,
    FocalOrigin? origin,
    double? cornerRadius,
  })  : _reduceMotion =
            context != null && MediaQuery.disableAnimationsOf(context),
        _origin = origin ??
            FocalRectTracker.take() ??
            (startRect != null ? FocalOrigin(rect: startRect) : null),
        _radius = cornerRadius;

  final WidgetBuilder builder;
  final bool _reduceMotion;
  final FocalOrigin? _origin;
  final double? _radius;
  Rect? _reverseStart;

  double get cornerRadius => _radius ?? _origin?.radius ?? 20;

  Rect startRectFor(Size size) {
    final o = _origin;
    if (o == null) {
      final full = Offset.zero & size;
      return Rect.fromCenter(
          center: full.center, width: size.width * .6, height: size.height * .6);
    }
    return o.rect;
  }

  @override
  Duration get transitionDuration =>
      _reduceMotion ? MotionSpec.reduced : MotionSpec.forward;
  @override
  Duration get reverseTransitionDuration =>
      _reduceMotion ? MotionSpec.reduced : MotionSpec.backward;
  @override
  bool get opaque => true;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;

  @override
  bool didPop(T? result) {
    // 返回前重新量一次起点（列表可能滚过）
    _reverseStart = _origin?.currentRect();
    return super.didPop(result);
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      builder(context);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (_reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }
    final size = MediaQuery.sizeOf(context);
    final screen = Offset.zero & size;
    final preview = _origin?.preview;
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, page) {
        final status = animation.status;
        final reversing = status == AnimationStatus.reverse;
        if (status == AnimationStatus.completed) {
          return page!; // 动画结束：就是普通全屏页面，没有任何额外层
        }
        final start = (reversing ? _reverseStart : null) ?? startRectFor(size);
        // 返回是前进的空间镜像，但时间上同样「快起慢停」：
        // 用翻转曲线，容器一松手就开始收，最后轻轻落回原车图位置
        final t = reversing
            ? MotionSpec.containerCurve.flipped.transform(animation.value)
            : MotionSpec.containerCurve.transform(animation.value);
        final rect = Rect.lerp(start, screen, t)!;
        if (status == AnimationStatus.forward || reversing) {
          ContainerRoute.debugRect.value = rect;
        }
        final radius = cornerRadius * (1 - t);
        // 目标页按全屏布局，整体等比缩放到「铺满」容器（cover），顶部对齐
        final scale = (rect.width / size.width) > (rect.height / size.height)
            ? rect.width / size.width
            : rect.height / size.height;
        // 交叉淡化只在「容器还接近起点大小」的前 30% 进行：
        // 打开时起点车图很快让位给目标页，返回时车图只在最后落位前才浮现，
        // 不会出现大容器里叠着一张放大车图的重影。
        final pageOpacity = ((t - .04) / .30).clamp(0.0, 1.0);
        final previewOpacity = (1 - t / .30).clamp(0.0, 1.0);
        // 起点车图保持原比例、贴容器顶部：与目标页顶部头图的位置和大小基本重合
        final aspect = start.width > 0 ? start.height / start.width : 1.0;
        final previewHeight = (rect.width * aspect).clamp(0.0, rect.height);
        return Stack(children: [
          Positioned.fromRect(
            rect: rect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Stack(fit: StackFit.expand, children: [
                  Opacity(
                    opacity: pageOpacity,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: 0,
                      minHeight: 0,
                      maxWidth: double.infinity,
                      maxHeight: double.infinity,
                      child: SizedBox(
                        width: size.width * scale,
                        height: size.height * scale,
                        child: FittedBox(
                          fit: BoxFit.fill,
                          alignment: Alignment.topCenter,
                          child: SizedBox(
                              width: size.width,
                              height: size.height,
                              child: page),
                        ),
                      ),
                    ),
                  ),
                  if (preview != null && previewOpacity > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: previewHeight,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: previewOpacity,
                          child: preview,
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ]);
      },
    );
  }
}
