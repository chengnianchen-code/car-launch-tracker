import 'package:flutter/widgets.dart';

/// Returns a widget's global bounds for use as a route's visual origin.
Rect? focalRectOf(BuildContext context) {
  final render = context.findRenderObject();
  if (render is! RenderBox || !render.hasSize || !render.attached) return null;
  return render.localToGlobal(Offset.zero) & render.size;
}

/// 标记转场起点（整张卡片）：转场从它的边界展开、返回时缩回它。
/// 一张卡片里只放一个；没有 MotionOrigin 的卡片用 PressableScale 包住的整块做起点。
class MotionOrigin extends StatelessWidget {
  const MotionOrigin({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.color,
  });

  final Widget child;
  final double borderRadius;

  /// 卡片底色：容器在两段内容交替的空档里显示这个颜色，与卡片无缝衔接。
  final Color? color;

  @override
  Widget build(BuildContext context) => child;
}

/// 一次点击记录下来的起点：位置、圆角、起点内容（车图）和起点 context（返回时重新量位置）。
class FocalOrigin {
  FocalOrigin({
    required this.rect,
    this.preview,
    this.context,
    this.radius = 16,
    this.color,
  });
  final Rect rect;
  final Color? color;
  final Widget? preview;
  final BuildContext? context;
  final double radius;

  /// 返回时：起点还在屏幕上就重新量一次（列表可能滚动过），否则用记录的位置。
  Rect currentRect() {
    final c = context;
    if (c != null && c.mounted) {
      final r = focalRectOf(c);
      if (r != null && !r.isEmpty) return r;
    }
    return rect;
  }
}

/// Bounds of the latest tap, consumed by the next route push.
abstract final class FocalRectTracker {
  static FocalOrigin? _last;
  static DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);

  /// 从被点的卡片 [cardContext] 里找 MotionOrigin（整张卡片）；找不到就用 [cardContext] 本身。
  static void recordFrom(BuildContext cardContext) {
    _at = DateTime.now();
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget is MotionOrigin) {
        found = e;
        return;
      }
      e.visitChildElements(visit);
    }

    if (cardContext is Element) cardContext.visitChildElements(visit);
    final origin = found;
    if (origin != null) {
      final rect = focalRectOf(origin);
      if (rect != null) {
        final w = origin.widget as MotionOrigin;
        _last = FocalOrigin(
          rect: rect,
          preview: w.child,
          context: origin,
          radius: w.borderRadius,
          color: w.color,
        );
        return;
      }
    }
    final rect = focalRectOf(cardContext);
    _last = rect == null
        ? null
        : FocalOrigin(rect: rect, context: cardContext, radius: 20);
  }

  static void record(Rect? rect) {
    _at = DateTime.now();
    _last = rect == null ? null : FocalOrigin(rect: rect);
  }

  static FocalOrigin? take() {
    // 只用刚刚（1 秒内）那次点击，避免拿到很早以前没触发导航的点击
    final fresh = DateTime.now().difference(_at) < const Duration(seconds: 1);
    final result = fresh ? _last : null;
    _last = null;
    return result;
  }
}
