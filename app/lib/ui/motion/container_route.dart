import 'package:flutter/material.dart';

import 'focal_rect.dart';
import 'motion_spec.dart';

/// Expands a destination page inside a rounded container originating at a tap.
class ContainerRoute<T> extends PageRoute<T> {
  ContainerRoute({required this.builder, BuildContext? context, Rect? startRect, this.cornerRadius = 24})
      : _reduceMotion = context != null && MediaQuery.disableAnimationsOf(context),
        _startRect = startRect ?? FocalRectTracker.take();

  final WidgetBuilder builder;
  final double cornerRadius;
  final bool _reduceMotion;
  final Rect? _startRect;

  Rect rectAt(double progress, Size size) {
    final full = Offset.zero & size;
    final start = _startRect ?? Rect.fromCenter(center: full.center, width: 2, height: 2);
    return Rect.lerp(start, full, progress)!;
  }

  @override
  Duration get transitionDuration => _reduceMotion ? MotionSpec.reduced : MotionSpec.forward;
  @override
  Duration get reverseTransitionDuration => _reduceMotion ? MotionSpec.reduced : MotionSpec.backward;
  @override
  bool get opaque => true;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => builder(context);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final size = MediaQuery.sizeOf(context);
    final screen = Offset.zero & size;
    final start = _startRect ?? Rect.fromCenter(center: screen.center, width: 2, height: 2);
    final curve = CurvedAnimation(parent: animation, curve: MotionSpec.containerCurve, reverseCurve: MotionSpec.containerCurve);
    if (_reduceMotion || MediaQuery.disableAnimationsOf(context)) return FadeTransition(opacity: animation, child: child);
    return AnimatedBuilder(animation: curve, child: child, builder: (context, page) {
      final t = curve.value;
      final rect = Rect.lerp(start, screen, t)!;
      final radius = cornerRadius * (1 - t);
      return Stack(children: [
        Positioned.fromRect(rect: rect, child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(fit: StackFit.expand, children: [
            if (t < .30) Opacity(opacity: 1 - t / .30, child: ColoredBox(color: Theme.of(context).colorScheme.surface)),
            Opacity(
              opacity: ((t - .12) / .48).clamp(0.0, 1.0),
              child: Transform.scale(
                alignment: Alignment.topLeft,
                scale: (rect.width / size.width).clamp(.001, 1.0),
                child: SizedBox(width: size.width, height: size.height, child: page),
              ),
            ),
          ]),
        )),
      ]);
    });
  }
}
