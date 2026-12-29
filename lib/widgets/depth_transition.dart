// Part: #ahmed-only
// 3D depth for screen pushes. One perspective matrix, transform
// and opacity only (no layout work per frame), mirrored for right-to-left.
import 'package:flutter/material.dart';

/// Perspective strength.
const _eye = 0.0012;

/// Pushed screens swing in from the reading edge; the screen below tips back.
/// Reduced motion: a plain cross-fade.
/// Find: #animation #ahmed-only
class DepthPageTransitionsBuilder extends PageTransitionsBuilder {
  const DepthPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }
    final dir = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    // Routes run 300 ms; the motion uses the first 70% (~210 ms) and then holds,
    // so screens land crisply instead of drifting in.
    // Curves are applied by hand: this runs on every rebuild of the route, and a
    // CurvedAnimation made here would never be disposed.
    const enter = Interval(0, 0.7, curve: Curves.easeOutCubic);
    const leave = Interval(0.3, 1, curve: Curves.easeInCubic);
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (_, c) {
        final curve = animation.status == AnimationStatus.reverse
            ? leave
            : enter;
        final a = 1 - curve.transform(animation.value); // 1 = off, 0 = in place
        final b = const Interval(
          0,
          0.7,
          curve: Curves.easeOutCubic,
        ).transform(secondaryAnimation.value);
        return FadeTransition(
          opacity: AlwaysStoppedAnimation(1 - a * 0.6),
          child: Transform(
            alignment: dir > 0 ? Alignment.centerLeft : Alignment.centerRight,
            transform: Matrix4.identity()
              ..setEntry(3, 2, _eye)
              ..translateByDouble(dir * a * 80, 0, 0, 1)
              ..rotateY(dir * (-a * 0.45 + b * 0.12))
              ..scaleByDouble(1 - b * 0.06, 1 - b * 0.06, 1, 1),
            child: c,
          ),
        );
      },
    );
  }
}
