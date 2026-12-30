// Part: #jo-only
// Idle motion (a turning ring, a sweeping beam) in one place, so it always knows when to
// rest. Hidden screens and a sleeping phone are already paused by Flutter itself.
import 'package:flutter/widgets.dart';

/// Loops [c] while [on]. If the phone asks for less motion it stands still at [rest].
/// Call it from didChangeDependencies, and again when [on] changes.
/// Find: #animation #jo-only
void loopWhile(
  BuildContext context,
  AnimationController c, {
  bool on = true,
  bool reverse = false,
  int? count,
  double rest = 0,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    c.value = rest;
  } else if (!on) {
    c.stop();
  } else if (!c.isAnimating) {
    c.repeat(reverse: reverse, count: count);
  }
}
