import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Sa3ar AI's button: a solid accent disc with a chat glyph. While [busy] a thin
/// ring turns around it, so motion only ever means "thinking".
class AiOrb extends StatefulWidget {
  final double size;
  final bool busy;
  const AiOrb({super.key, this.size = 56, this.busy = false});

  @override
  State<AiOrb> createState() => _AiOrbState();
}

class _AiOrbState extends State<AiOrb> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.busy) _c.repeat();
  }

  @override
  void didUpdateWidget(AiOrb old) {
    super.didUpdateWidget(old);
    if (widget.busy && !_c.isAnimating) _c.repeat();
    if (!widget.busy) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [p.chip, p.deep],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: s * 0.25,
                  offset: Offset(0, s * 0.08),
                ),
              ],
            ),
            child: Icon(
              Icons.forum_outlined,
              color: Colors.white,
              size: s * 0.42,
            ),
          ),
          if (widget.busy)
            RotationTransition(
              turns: _c,
              child: CircularProgressIndicator(
                value: 0.25,
                strokeWidth: math.max(2, s * 0.05),
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
        ],
      ),
    );
  }
}
