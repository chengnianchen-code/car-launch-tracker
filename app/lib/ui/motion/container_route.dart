import 'package:flutter/material.dart';

import 'focal_rect.dart';
import 'motion_spec.dart';

/// 全 App 唯一的页面转场（参考 OPPO 笔记）：
/// 一个被裁剪的容器从被点的整张卡片展开到全屏，圆角从卡片圆角变到 0；
/// 卡片内容先淡出、目标页再淡入（不同时出现，无重影）；背景页不变暗不移动。
/// 返回完全镜像：缩回整张卡片（重新量一次位置），目标页先淡出、卡片内容再淡入。
class ContainerRoute<T> extends PageRoute<T> {
  /// 正在动画的容器位置（只有在动画进行中的那条路由会写），给帧测试用。
  static final ValueNotifier<Rect?> debugRect = ValueNotifier<Rect?>(null);

  /// 同一帧里起点卡片内容和目标页的不透明度（帧测试用来断言二者从不同时可见）。
  static (double, double) debugOpacity = (0, 0);

  ContainerRoute({
    required this.builder,
    BuildContext? context,
    Rect? startRect,
    FocalOrigin? origin,
    double? cornerRadius,
  }) : _reduceMotion =
           context != null && MediaQuery.disableAnimationsOf(context),
       _origin =
           origin ??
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
        center: full.center,
        width: size.width * .6,
        height: size.height * .6,
      );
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
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => MotionRouteAnimation(animation: animation, child: builder(context));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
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
          ContainerRoute.debugRect.value = screen;
          return page!; // 动画结束：就是普通全屏页面，没有任何额外层
        }
        if (status == AnimationStatus.dismissed) {
          ContainerRoute.debugRect.value = startRectFor(size);
          return page!;
        }
        final start = (reversing ? _reverseStart : null) ?? startRectFor(size);
        // 前进与返回共用对称曲线，容器从整张起点卡片展开，再完整缩回原位。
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
        // 先出后进（fade-through），两段内容任何一帧都不同时可见，没有重影：
        // t∈[0,.2] 起点卡片内容淡出 → 只剩卡片底色的容器 → t∈[.2,.45] 目标页淡入。
        // 返回时反过来：目标页先淡出，容器缩到接近卡片大小后卡片内容再淡入。
        final previewOpacity = preview == null
            ? 0.0
            : (1 - t / .2).clamp(0.0, 1.0);
        final pageOpacity = preview == null
            ? (t / .2).clamp(0.0, 1.0)
            : ((t - .2) / .25).clamp(0.0, 1.0);
        if (status == AnimationStatus.forward || reversing) {
          ContainerRoute.debugOpacity = (previewOpacity, pageOpacity);
        }
        // 起点卡片按原尺寸布局、等比缩放到容器宽度，贴容器顶部
        final previewScale = start.width > 0 ? rect.width / start.width : 1.0;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: ColoredBox(
                  color:
                      _origin?.color ??
                      Theme.of(context).scaffoldBackgroundColor,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FadeTransition(
                        opacity: AlwaysStoppedAnimation(pageOpacity),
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
                                child: page,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (preview != null && previewOpacity > 0)
                        Positioned(
                          left: 0,
                          top: 0,
                          width: start.width * previewScale,
                          height: start.height * previewScale,
                          child: IgnorePointer(
                            child: FadeTransition(
                              opacity: AlwaysStoppedAnimation(previewOpacity),
                              child: FittedBox(
                                fit: BoxFit.fill,
                                alignment: Alignment.topLeft,
                                child: SizedBox.fromSize(
                                  size: start.size,
                                  child: preview,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Exposes the route's single controller to detail content for staggered fades.
class MotionRouteAnimation extends InheritedWidget {
  const MotionRouteAnimation({
    super.key,
    required this.animation,
    required super.child,
  });

  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MotionRouteAnimation>()
      ?.animation;

  @override
  bool updateShouldNotify(MotionRouteAnimation oldWidget) =>
      animation != oldWidget.animation;
}
