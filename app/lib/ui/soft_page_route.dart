import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'motion/motion_spec.dart';
import 'motion/focal_rect.dart';

/// Expands the destination from one visual focal point. CupertinoPageRoute keeps
/// the platform's interactive back gesture; absent origins default to center.
class FocalPageRoute<T> extends CupertinoPageRoute<T> {
  FocalPageRoute({
    required super.builder,
    BuildContext? context,
    Rect? focalRect,
  }) : _reduceMotion =
           context != null && MediaQuery.disableAnimationsOf(context),
       focalRect = focalRect ?? FocalRectTracker.take();

  final Rect? focalRect;
  final bool _reduceMotion;

  @override
  AnimationController createAnimationController() {
    final controller = super.createAnimationController();
    // A route pushed from another animation's completion callback can be
    // inserted late in the current frame. Seed a tiny positive value so its
    // first painted transition frame is already moving from the focal point.
    controller.value = 0.001;
    return controller;
  }

  @override
  Duration get transitionDuration =>
      _reduceMotion ? MotionSpec.reduced : MotionSpec.expand;

  @override
  Duration get reverseTransitionDuration =>
      _reduceMotion ? MotionSpec.reduced : MotionSpec.reverse;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final media = MediaQuery.of(context);
    final reduced = _reduceMotion || media.disableAnimations;
    final curved = CurvedAnimation(
      parent: animation,
      curve: reduced ? Curves.linear : MotionSpec.emphasized,
      reverseCurve: reduced ? Curves.linear : MotionSpec.emphasizedIn,
    );
    final size = media.size;
    final start = reduced
        ? Rect.fromLTWH(size.width / 2, size.height / 2, 0, 0)
        : (focalRect ??
              Rect.fromCenter(
                center: Offset(size.width / 2, size.height / 2),
                width: 2,
                height: 2,
              ));
    final end = Offset.zero & size;
    final content = reduced
        ? FadeTransition(opacity: curved, child: child)
        : AnimatedBuilder(
            animation: curved,
            child: child,
            builder: (context, child) {
              final t = curved.value;
              final rect = Rect.lerp(start, end, t)!;
              final scale = 0.985 + 0.015 * t;
              return ClipPath(
                clipper: _FocalClipper(rect),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: child,
                ),
              );
            },
          );
    if (secondaryAnimation.status == AnimationStatus.dismissed) return content;
    return AnimatedBuilder(
      animation: secondaryAnimation,
      child: content,
      builder: (context, child) {
        final t = secondaryAnimation.value;
        return ColorFiltered(
          colorFilter: ColorFilter.mode(
            Colors.black.withValues(alpha: 0.16 * t),
            BlendMode.darken,
          ),
          child: Transform.scale(scale: 1 - 0.015 * t, child: child),
        );
      },
    );
  }
}

/// Kept as a source compatible alias while call sites migrate.
@Deprecated('Use FocalPageRoute')
class SoftPageRoute<T> extends FocalPageRoute<T> {
  SoftPageRoute({required super.builder, super.context, super.focalRect});
}

class _FocalClipper extends CustomClipper<Path> {
  const _FocalClipper(this.rect);
  final Rect rect;

  @override
  Path getClip(Size size) =>
      Path()
        ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(28)));

  @override
  bool shouldReclip(_FocalClipper oldClipper) => oldClipper.rect != rect;
}
