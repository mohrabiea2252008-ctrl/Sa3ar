import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

class BouncyTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  const BouncyTap({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.95,
  });

  @override
  State<BouncyTap> createState() => _BouncyTapState();
}

class _BouncyTapState extends State<BouncyTap>
    with SingleTickerProviderStateMixin {
  // 0 = resting, 1 = fully pressed; driven by a spring, so a release mid-press
  // carries its velocity instead of restarting a curve.
  late final AnimationController _ctrl = AnimationController.unbounded(
    vsync: this,
  );

  void _to(double target) => _ctrl.animateWith(
    SpringSimulation(
      // Playful lets the card overshoot a little on release; other styles settle flat.
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: 700,
        ratio: vibe(context).playful ? 0.5 : 1,
      ),
      _ctrl.value,
      target,
      _ctrl.velocity,
    ),
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (widget.onTap != null) {
      HapticFeedback.selectionClick();
      _to(1);
    }
  }

  void _up(TapUpDetails _) {
    _to(0);
    widget.onTap?.call();
  }

  void _cancel() => _to(0);

  @override
  Widget build(BuildContext context) {
    final v = vibe(context);
    // The call site's scale is the formal depth; other styles scale it.
    final depth = (1 - widget.scale) * (v.playful ? 3 : (v.gaming ? 1.3 : 1));
    final anim = _ctrl.drive(Tween<double>(begin: 1, end: 1 - depth));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _down,
      onTapUp: _up,
      onTapCancel: _cancel,
      child: MediaQuery.disableAnimationsOf(context)
          ? widget.child
          : ScaleTransition(scale: anim, child: widget.child),
    );
  }
}
