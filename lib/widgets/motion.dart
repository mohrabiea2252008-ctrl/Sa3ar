// Part: #ahmed-only
// Interaction moments from the motion study (December 2026). Each one says what starts it,
// what changes, its haptic, and what happens with animations turned off. The state never
// depends on the animation: turned off, every widget shows its end state at once.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bouncy_tap.dart';

/// True when the user asked the phone for less motion.
bool _still(BuildContext c) => MediaQuery.disableAnimationsOf(c);

/// Hold to confirm a destructive action.
/// Trigger: press and hold. Change: [builder] gets 0..1 progress as a fill. Commit: one
/// medium haptic when the hold completes. Letting go early drains back, nothing happens.
/// A short tap calls [onTapHint] (explain "hold"). Screen readers confirm with a double tap.
/// Reduced motion: the hold is still needed (it is the safety), the drain is instant.
class HoldToConfirm extends StatefulWidget {
  final Widget Function(BuildContext context, double progress) builder;
  final VoidCallback onConfirmed;
  final VoidCallback? onTapHint;
  final String semanticLabel;
  final Duration hold;
  const HoldToConfirm({
    super.key,
    required this.builder,
    required this.onConfirmed,
    required this.semanticLabel,
    this.onTapHint,
    this.hold = const Duration(milliseconds: 900),
  });

  @override
  State<HoldToConfirm> createState() => _HoldToConfirmState();
}

class _HoldToConfirmState extends State<HoldToConfirm>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.hold,
  )..addStatusListener(_done);
  bool _fired = false;

  /// The hold is complete: do it once.
  void _done(AnimationStatus s) {
    if (s != AnimationStatus.completed || _fired) return;
    _fired = true;
    HapticFeedback.mediumImpact();
    widget.onConfirmed();
  }

  /// Finger down: start filling.
  void _down() {
    _fired = false;
    HapticFeedback.selectionClick();
    _c.forward();
  }

  /// Finger up too early: empty again, and show the hint after a quick tap.
  void _up() {
    if (_fired) return;
    if (_c.value < 0.15) widget.onTapHint?.call();
    if (_still(context)) {
      _c.value = 0;
    } else {
      _c.animateBack(0, duration: const Duration(milliseconds: 220));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.semanticLabel,
    onTap: widget.onConfirmed,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _down(),
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      child: AnimatedBuilder(
        animation: _c,
        builder: (ctx, _) => widget.builder(ctx, _c.value),
      ),
    ),
  );
}

/// The "Track price" button: tracking fills it with a rising liquid and rings the bell.
/// Trigger: [tracked] turns true. Change: liquid rises 0 -> 1, the bell swings three
/// times and stops. Haptic: light, on the tap (BouncyTap fires it). Untracking drains
/// quickly. Reduced motion: filled or empty at once, no swing.
class LiquidTrackButton extends StatefulWidget {
  final bool tracked;
  final String label;
  final VoidCallback onPressed;
  final Color fill, base, onBase, onFill;
  const LiquidTrackButton({
    super.key,
    required this.tracked,
    required this.label,
    required this.onPressed,
    required this.fill,
    required this.base,
    required this.onBase,
    required this.onFill,
  });

  @override
  State<LiquidTrackButton> createState() => _LiquidTrackButtonState();
}

class _LiquidTrackButtonState extends State<LiquidTrackButton>
    with TickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: widget.tracked ? 1 : 0,
  );
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  @override
  void didUpdateWidget(LiquidTrackButton old) {
    super.didUpdateWidget(old);
    if (old.tracked == widget.tracked) return;
    if (_still(context)) {
      _fill.value = widget.tracked ? 1 : 0;
      return;
    }
    if (widget.tracked) {
      _fill.forward();
      _ring.forward(from: 0); // plays once, never repeats
    } else {
      _fill.animateBack(0, duration: const Duration(milliseconds: 260));
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: widget.tracked,
    // Presses like every other button, and ticks on the tap.
    child: BouncyTap(
      onTap: widget.onPressed,
      child: AnimatedBuilder(
        animation: Listenable.merge([_fill, _ring]),
        builder: (ctx, _) {
          final level = Curves.easeOutCubic.transform(_fill.value);
          final on = level > 0.5;
          // Damped swing: three back-and-forths that settle at rest.
          final swing =
              math.sin(_ring.value * math.pi * 6) * 0.35 * (1 - _ring.value);
          return ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: CustomPaint(
              painter: _Liquid(
                level,
                _fill.isAnimating ? _fill.value : 0,
                widget.fill,
                widget.base,
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Transform.rotate(
                      angle: swing,
                      alignment: Alignment.topCenter,
                      child: Icon(
                        on
                            ? Icons.notifications_active
                            : Icons.notifications_none,
                        color: on ? widget.onFill : widget.onBase,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: on ? widget.onFill : widget.onBase,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// Draws the filling liquid.
class _Liquid extends CustomPainter {
  final double level, phase;
  final Color fill, base;
  _Liquid(this.level, this.phase, this.fill, this.base);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    if (level <= 0) return;
    final top = size.height * (1 - level);
    // The surface waves while it rises and lies flat once full.
    final amp = level >= 1 ? 0.0 : 4.0 * (1 - level);
    final path = Path()..moveTo(0, size.height);
    for (double x = 0; x <= size.width; x += 4) {
      path.lineTo(
        x,
        top + math.sin(x / size.width * math.pi * 4 + phase * 9) * amp,
      );
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_Liquid o) =>
      o.level != level || o.phase != phase || o.fill != fill || o.base != base;
}

/// A button that becomes its own progress bar while the work runs.
/// Trigger: [progress] non-null. Change: the fill grows with real progress (stores done),
/// never a fake timer. No haptic per step. Reduced motion: the fill jumps, no tween.
class ProgressButton extends StatelessWidget {
  final double? progress;
  final Widget child;
  final VoidCallback? onPressed;
  final Color color, track, fg;
  const ProgressButton({
    super.key,
    required this.progress,
    required this.child,
    required this.onPressed,
    required this.color,
    required this.track,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Semantics(
      value: p == null ? null : '${(p * 100).round()}%',
      child: BouncyTap(
        onTap: onPressed,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: ColoredBox(
            color: p == null ? color : track,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 96),
              child: Stack(
                children: [
                  if (p != null)
                    Positioned.fill(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: p.clamp(0.0, 1.0)),
                        duration: _still(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 400),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: v,
                          child: ColoredBox(color: color),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                      child: IconTheme.merge(
                        data: IconThemeData(color: fg, size: 18),
                        child: child,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
