// 3D depth for screen pushes and tab swipes. One perspective matrix, transform
// and opacity only (no layout work per frame), mirrored for right-to-left.
import 'package:flutter/material.dart';

/// Perspective strength shared by routes and tabs.
const _eye = 0.0012;

/// Pushed screens swing in from the reading edge; the screen below tips back.
/// Reduced motion: a plain cross-fade.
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
    final inn = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, 0.7, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.3, 1, curve: Curves.easeInCubic),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([inn, secondaryAnimation]),
      child: child,
      builder: (_, c) {
        final a = 1 - inn.value; // 1 = off screen, 0 = in place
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

/// Tab page [index] of a [PageView] driven by [controller]: pages turn on a
/// shallow cube as you swipe. Wrap each page's child in this.
class DepthTab extends StatelessWidget {
  final PageController controller;
  final int index;
  final Widget child;
  const DepthTab({
    super.key,
    required this.controller,
    required this.index,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final dir = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    return AnimatedBuilder(
      animation: controller,
      child: RepaintBoundary(child: child),
      builder: (_, c) {
        final page = controller.hasClients && controller.position.haveDimensions
            ? controller.page ?? index.toDouble()
            : index.toDouble();
        final d = (index - page).clamp(-1.0, 1.0); // <0 leaving, >0 arriving
        if (d == 0) return c!;
        return Transform(
          // Hinge on the edge shared with the neighbour, like a cube face.
          alignment: (d * dir) > 0
              ? Alignment.centerLeft
              : Alignment.centerRight,
          transform: Matrix4.identity()
            ..setEntry(3, 2, _eye)
            ..rotateY(dir * d * 0.6)
            ..scaleByDouble(1 - d.abs() * 0.08, 1 - d.abs() * 0.08, 1, 1),
          child: c,
        );
      },
    );
  }
}
