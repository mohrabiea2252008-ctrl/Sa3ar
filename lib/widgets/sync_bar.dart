// Part: #ahmed-only
// Thin progress bar under the search box while stores sync. It shows how many
// stores finished and only moves when one does, instead of an endless slide
// that redraws the screen 60 times a second for the whole sync.
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';

/// The thin line that fills while stores sync.
class SyncBar extends StatelessWidget {
  final EdgeInsetsGeometry padding;
  const SyncBar({super.key, this.padding = const EdgeInsets.only(top: 8)});

  @override
  Widget build(BuildContext context) =>
      // Its own listener: as a const child of a screen it would not rebuild otherwise.
      ListenableBuilder(listenable: appState, builder: (ctx, _) => _bar(ctx));

  /// The line, or nothing when no sync is running.
  Widget _bar(BuildContext context) {
    if (!appState.busy) return const SizedBox.shrink();
    final c = palette(context).green;
    final done = appState.syncProgress;
    return Padding(
      padding: padding,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: done == null
            // A store search has no count to show; it is short.
            ? LinearProgressIndicator(minHeight: 3, color: c)
            : TweenAnimationBuilder<double>(
                tween: Tween(end: done.clamp(0.04, 1.0)),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => LinearProgressIndicator(
                  minHeight: 3,
                  value: v,
                  color: c,
                  backgroundColor: c.withValues(alpha: 0.15),
                ),
              ),
      ),
    );
  }
}
