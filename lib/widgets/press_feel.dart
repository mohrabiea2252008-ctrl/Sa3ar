// Part: #jo-only
// How every button in the app feels. The theme hands these builders to all Material
// buttons, so no screen has to remember them: the label shrinks a little under the finger,
// springs back on release, the main buttons catch a soft light, and the phone ticks once.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// How small a button gets while pressed.
const kPressScale = 0.96;

/// Adds the press feel to a theme's button style. [primary] buttons also get the light.
ButtonStyle withFeel(ButtonStyle? base, {bool primary = false}) =>
    (base ?? const ButtonStyle()).copyWith(
      animationDuration: const Duration(milliseconds: 160),
      foregroundBuilder: (_, states, child) => _Press(
        down: states.contains(WidgetState.pressed),
        child: child ?? const SizedBox.shrink(),
      ),
      backgroundBuilder: primary
          ? (_, states, child) => _Light(
              level: states.contains(WidgetState.disabled)
                  ? 0
                  : states.contains(WidgetState.pressed)
                  ? 1
                  : states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.focused)
                  ? 0.5
                  : 0,
              child: child ?? const SizedBox.shrink(),
            )
          : null,
    );

/// Shrinks its child a little while pressed.
class _Press extends StatefulWidget {
  final bool down;
  final Widget child;
  const _Press({required this.down, required this.child});

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  @override
  void didUpdateWidget(_Press old) {
    super.didUpdateWidget(old);
    if (widget.down && !old.down)
      HapticFeedback.lightImpact(); // once per press
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: widget.down && !still ? kPressScale : 1,
      duration: Duration(milliseconds: widget.down ? 90 : 260),
      curve: widget.down ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    );
  }
}

/// Puts a soft light over its child, from 0 to 1.
class _Light extends StatelessWidget {
  final double level;
  final Widget child;
  const _Light({required this.level, required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: level),
    duration: const Duration(milliseconds: 180),
    builder: (_, v, c) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.22 * v),
            Colors.white.withValues(alpha: 0),
          ],
        ),
      ),
      child: c,
    ),
    child: child,
  );
}

/// A button that shows what happened: label, then a small spinner while it works, then a
/// green tick for a moment. [onPressed] returns false when nothing was done (no tick).
class ActionButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final FutureOr<bool> Function()? onPressed;
  final bool filled;
  const ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  @override
  State<ActionButton> createState() => _ActionButtonState();
}

/// The three looks of the button.
enum _Step { ready, busy, done }

class _ActionButtonState extends State<ActionButton> {
  _Step _step = _Step.ready;
  Timer? _back;

  @override
  void dispose() {
    _back?.cancel();
    super.dispose();
  }

  /// Runs the action once and shows a tick when it worked.
  Future<void> _go() async {
    if (_step == _Step.busy) return;
    _back?.cancel();
    var ok = false;
    try {
      final r = widget.onPressed!();
      if (r is Future<bool>) {
        setState(() => _step = _Step.busy);
        ok = await r;
      } else {
        ok = r;
      }
    } finally {
      if (mounted) setState(() => _step = ok ? _Step.done : _Step.ready);
    }
    if (!mounted || !ok) return;
    _back = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _step = _Step.ready);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
      child: switch (_step) {
        _Step.ready => Icon(widget.icon, key: const ValueKey(0), size: 18),
        _Step.busy => SizedBox.square(
          key: const ValueKey(1),
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: widget.filled ? p.chipText : p.green,
          ),
        ),
        _Step.done => Icon(
          Icons.check_circle_rounded,
          key: const ValueKey(2),
          size: 18,
          color: widget.filled ? p.chipText : const Color(0xFF22A06B),
        ),
      },
    );
    final label = Text(
      widget.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final on = widget.onPressed == null ? null : _go;
    const pad = EdgeInsets.symmetric(horizontal: 14);
    return widget.filled
        ? FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: p.chip,
              foregroundColor: p.chipText,
              padding: pad,
              shape: const StadiumBorder(),
            ),
            onPressed: on,
            icon: icon,
            label: label,
          )
        : TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: p.text,
              backgroundColor: p.green.withValues(alpha: 0.10),
              padding: pad,
              shape: const StadiumBorder(),
            ),
            onPressed: on,
            icon: icon,
            label: label,
          );
  }
}
