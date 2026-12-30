// Part: #jo-only
// A pill that appears over a long list once it is well scrolled. One tap goes to the top.
import 'package:flutter/material.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import 'bouncy_tap.dart';

/// Scrolls [c] to the top: a glide when near, a jump then a glide when far.
void scrollToTop(ScrollController? c, {bool still = false}) {
  if (c == null || !c.hasClients) return;
  for (final p in c.positions) {
    if (still) {
      p.jumpTo(0);
      continue;
    }
    if (p.pixels > 2400) p.jumpTo(2400); // no long fly-by over hundreds of rows
    p.animateTo(
      0,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }
}

/// Shows a "back to top" pill over a long list.
class BackToTop extends StatefulWidget {
  /// Wraps a scroll view that uses the nearest [PrimaryScrollController].
  final Widget child;
  const BackToTop({super.key, required this.child});

  @override
  State<BackToTop> createState() => _BackToTopState();
}

class _BackToTopState extends State<BackToTop> {
  bool _show = false;

  /// Shows the pill after a long scroll.
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
    final show = n.metrics.pixels > 1200;
    if (show != _show) setState(() => _show = show);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
        Positioned(
          bottom: 12,
          left: 0,
          right: 0,
          child: Center(
            child: IgnorePointer(
              ignoring: !_show,
              child: AnimatedSlide(
                offset: Offset(0, _show ? 0 : 2),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _show ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: ExcludeSemantics(
                    excluding: !_show,
                    child: BouncyTap(
                      onTap: () => scrollToTop(
                        PrimaryScrollController.maybeOf(context),
                        still: MediaQuery.disableAnimationsOf(context),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.chip,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_upward_rounded,
                              size: 18,
                              color: p.chipText,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              t('back_to_top'),
                              style: TextStyle(
                                color: p.chipText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
