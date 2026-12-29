// Part: #ahmed-only
// Makes a card or chip spring under the finger, with one light buzz per tap.
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import 'press_feel.dart' show kPressScale;

/// Anything tappable that is not a Material button: cards, chips, tiles. It shrinks under
/// the finger, springs back a touch past its size, lights up under a mouse, and fades when
/// [onTap] is null. One light tick per tap, on the tap itself (a scroll never ticks).
/// Find: #animation #ahmed-only
class BouncyTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  const BouncyTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = kPressScale,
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

  /// Springs to pressed (1) or released (0).
  void _to(double target) => _ctrl.animateWith(
    SpringSimulation(
      // Release overshoots a little, like easeOutBack; playful more, gaming not at all.
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: 700,
        ratio: target == 1
            ? 1
            : switch (vibe(context).vibe) {
                Vibe.formal => 0.72,
                Vibe.playful => 0.5,
                Vibe.gaming => 1,
              },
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

  /// Finger down.
  void _down(TapDownDetails _) {
    if (widget.onTap != null) _to(1);
  }

  /// Finger up: one light buzz, then the action.
  void _up(TapUpDetails _) {
    _to(0);
    if (widget.onTap == null) return;
    HapticFeedback.lightImpact();
    widget.onTap!();
  }

  /// Held long enough: the long-press action.
  void _hold() {
    _to(0);
    HapticFeedback.mediumImpact();
    widget.onLongPress!();
  }

  /// The finger slid away: no action.
  void _cancel() => _to(0);

  @override
  Widget build(BuildContext context) {
    final v = vibe(context);
    // The call site's scale is the formal depth; other styles scale it.
    final depth = (1 - widget.scale) * (v.playful ? 3 : (v.gaming ? 1.3 : 1));
    final anim = _ctrl.drive(Tween<double>(begin: 1, end: 1 - depth));
    final still = MediaQuery.disableAnimationsOf(context);
    final on = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      child: MouseRegion(
        cursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: on ? (_) => setState(() => _hover = true) : null,
        onExit: on ? (_) => setState(() => _hover = false) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _down,
          onTapUp: _up,
          onTapCancel: _cancel,
          onLongPress: widget.onLongPress == null ? null : _hold,
          child: ScaleTransition(
            scale: still ? const AlwaysStoppedAnimation(1) : anim,
            // Always the same tree: adding a layer on hover would reset the child.
            child: Opacity(
              opacity: _hover && on ? 0.88 : 1,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }

  bool _hover = false;
}
