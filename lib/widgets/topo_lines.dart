// Part: #jo-only
// Slow topographic contour rings, drawn over the aurora on the welcome screen.
// Idea from a React Bits "topography" background: thin lines only, no fill,
// so the buttons and text keep their contrast.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The thin map lines behind the first page.
class TopoLines extends StatefulWidget {
  const TopoLines({super.key});

  @override
  State<TopoLines> createState() => _TopoLinesState();
}

class _TopoLinesState extends State<TopoLines>
    with SingleTickerProviderStateMixin {
  // One slow loop. The ticker pauses by itself when the route is covered
  // (TickerMode) and is stopped entirely under reduced motion.
  late final _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 48),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: TopoPainter(
            still ? const AlwaysStoppedAnimation(0.2) : _ctrl,
            palette(context).green,
            isDark(context),
          ),
        ),
      ),
    );
  }
}

/// Draws the lines.
class TopoPainter extends CustomPainter {
  final Animation<double> t;
  final Color color;
  final bool dark;
  TopoPainter(this.t, this.color, this.dark) : super(repaint: t);

  static const _rings = 14;
  static const _steps = 96;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t.value * 2 * math.pi;
    final w = size.width, h = size.height;
    // The "hill" sits top-right and drifts a little, so the rings never
    // look like a fixed target.
    final c = Offset(
      w * (0.78 + 0.04 * math.sin(phase)),
      h * (0.24 + 0.03 * math.cos(phase)),
    );
    final gap = math.max(w, h) / 22;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < _rings; i++) {
      final base = gap * (i + 1.4);
      // Inner rings are a little stronger, outer ones fade into the page.
      final a = (dark ? 0.16 : 0.12) * (1 - i / (_rings + 2));
      stroke.color = color.withValues(alpha: a);
      final path = Path();
      for (var s = 0; s <= _steps; s++) {
        final th = s / _steps * 2 * math.pi;
        final r =
            base *
            (1 +
                0.07 * math.sin(3 * th + phase + i * 0.35) +
                0.045 * math.sin(5 * th - 1.3 * phase + i * 0.22));
        final pt = c + Offset(math.cos(th) * r, math.sin(th) * r * 0.82);
        s == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(TopoPainter o) =>
      o.t != t || o.color != color || o.dark != dark;
}

/// The wordmark wipes in left to right and rises a few pixels, like the
/// logo-reveal reels. It runs once; under reduced motion it is just there.
class WordmarkReveal extends StatefulWidget {
  final Widget child;
  final Duration delay;
  const WordmarkReveal({
    super.key,
    required this.child,
    this.delay = const Duration(milliseconds: 900),
  });

  @override
  State<WordmarkReveal> createState() => _WordmarkRevealState();
}

class _WordmarkRevealState extends State<WordmarkReveal>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wipe = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: wipe,
      child: widget.child,
      builder: (_, child) {
        final v = wipe.value;
        if (v >= 1) return child!;
        return Transform.translate(
          offset: Offset(0, 10 * (1 - v)),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => LinearGradient(
              colors: const [Colors.white, Colors.white, Colors.transparent],
              // A soft edge that sweeps across the whole word.
              stops: [
                0,
                (v * 1.25 - 0.12).clamp(0.0, 1.0),
                (v * 1.25).clamp(0.0, 1.0),
              ],
            ).createShader(r),
            child: child,
          ),
        );
      },
    );
  }
}
