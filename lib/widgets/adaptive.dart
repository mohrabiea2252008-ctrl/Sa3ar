// Part: #ahmed-only
// Orientation-aware layout helpers. Turning the phone sideways does more than
// stretch the portrait screen: navigation moves to a side rail, the AI button
// moves into that rail, and product lists show two per row.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'press_feel.dart' show withFeel;

/// True when the screen is wider than it is tall (a phone turned sideways,
/// or most tablets and desktop windows).
bool isLandscape(BuildContext context) =>
    MediaQuery.orientationOf(context) == Orientation.landscape;

/// Side rail instead of the bottom pill: landscape, or any screen 840+ wide.
bool useSideRail(BuildContext context) =>
    isLandscape(context) || MediaQuery.sizeOf(context).width >= 840;

/// A landscape phone is short: rail labels show only for the selected tab.
bool isShort(BuildContext context) => MediaQuery.sizeOf(context).height < 520;

/// A sideways phone too narrow for two cards of text next to each other (the rail takes
/// about 80 of it).
bool isNarrow(BuildContext context) => MediaQuery.sizeOf(context).width < 640;

/// A lazily built list that shows one item per row in portrait and two per
/// row in landscape, when the screen has room for two. Rows stay lazy, so long result lists still scroll
/// smoothly; a row's height follows its taller item.
///
/// Turning the phone keeps the reader's place: the item that was at the top of the
/// screen is at the top again, although one row now holds two items.
/// Find: #responsive #ahmed-only
class TwoUpSliverList extends StatefulWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double gap;
  const TwoUpSliverList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.gap = 12,
  });

  @override
  State<TwoUpSliverList> createState() => _TwoUpSliverListState();
}

class _TwoUpSliverListState extends State<TwoUpSliverList> {
  final _list = GlobalKey();
  bool? _two;
  int? _goTo;

  /// The list's layout object, once it is on screen.
  RenderSliverMultiBoxAdaptor? get _sliver {
    final r = _list.currentContext?.findRenderObject();
    return r is RenderSliverMultiBoxAdaptor && r.geometry != null ? r : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final two = isLandscape(context) && !isNarrow(context);
    if (_two != null && _two != two) {
      final top = _topRow();
      if (top != null) {
        _goTo = _two! ? top * 2 : top;
        WidgetsBinding.instance.addPostFrameCallback((_) => _place(0));
      }
    }
    _two = two;
  }

  /// The first row at the top of the screen, or null when the list starts lower down.
  int? _topRow() {
    final s = _sliver;
    if (s == null || s.constraints.scrollOffset <= 0) return null;
    for (var c = s.firstChild; c != null; c = s.childAfter(c)) {
      final d = c.parentData! as SliverMultiBoxAdaptorParentData;
      if ((d.layoutOffset ?? 0) + c.size.height > s.constraints.scrollOffset) {
        return d.index;
      }
    }
    return null;
  }

  /// Rows have different heights and only those near the screen are built, so this
  /// jumps to where the row should be, looks, and corrects.
  void _place(int tries) {
    final goTo = _goTo, s = _sliver;
    if (!mounted || goTo == null || s == null) return;
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null) return;
    final row = _two! ? goTo ~/ 2 : goTo;
    double? at;
    var height = 0.0, n = 0;
    for (var c = s.firstChild; c != null; c = s.childAfter(c)) {
      final d = c.parentData! as SliverMultiBoxAdaptorParentData;
      if (d.index == row) at = d.layoutOffset;
      height += c.size.height;
      n++;
    }
    final start = s.constraints.precedingScrollExtent;
    final guess = at ?? row * (n == 0 ? 96 : height / n);
    final to = (start + guess).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final there = at != null && (position.pixels - to).abs() < 1;
    if (there || tries >= 6) {
      _goTo = null;
      return;
    }
    position.jumpTo(to);
    WidgetsBinding.instance.addPostFrameCallback((_) => _place(tries + 1));
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final itemCount = widget.itemCount, itemBuilder = widget.itemBuilder;
    final gap = widget.gap;
    if (!_two!) {
      return SliverList.builder(
        key: _list,
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
    }
    return SliverList.builder(
      key: _list,
      itemCount: (itemCount + 1) ~/ 2,
      itemBuilder: (ctx, row) {
        final a = row * 2, b = a + 1;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: itemBuilder(ctx, a)),
            SizedBox(width: gap),
            Expanded(
              child: b < itemCount ? itemBuilder(ctx, b) : const SizedBox(),
            ),
          ],
        );
      },
    );
  }
}

/// Button shape for the current orientation. Portrait keeps the screen's own
/// shape; landscape switches every button to one compact pill, so turning the
/// phone visibly changes the buttons and not only where they sit.
OutlinedBorder adaptiveShape(BuildContext context, OutlinedBorder portrait) =>
    isLandscape(context) ? const StadiumBorder() : portrait;

/// Button height for the current orientation: [portrait] upright, 40 sideways
/// (a landscape phone is short, so buttons get denser).
Size adaptiveMinSize(BuildContext context, double portrait) =>
    Size.fromHeight(isLandscape(context) ? 40 : portrait);

/// The sideways look for buttons that do not set their own style: text
/// buttons become tinted pills and icon buttons get a round tinted backing.
/// Wraps the whole app (main.dart), so dialogs and sheets follow too.
/// Find: #responsive #ahmed-only
class LandscapeButtons extends StatelessWidget {
  final Widget child;
  const LandscapeButtons({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!isLandscape(context)) return child;
    final theme = Theme.of(context);
    final accent =
        theme.textButtonTheme.style?.foregroundColor?.resolve({}) ??
        theme.colorScheme.primary;
    const pill = StadiumBorder();
    const dense = VisualDensity.compact;
    return Theme(
      data: theme.copyWith(
        visualDensity: dense,
        textButtonTheme: TextButtonThemeData(
          style: withFeel(
            TextButton.styleFrom(
              foregroundColor: accent,
              backgroundColor: accent.withValues(alpha: 0.10),
              shape: pill,
              visualDensity: dense,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: withFeel(
            const ButtonStyle(
              shape: WidgetStatePropertyAll(pill),
              visualDensity: dense,
            ),
            primary: true,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: withFeel(
            OutlinedButton.styleFrom(
              foregroundColor: accent,
              shape: pill,
              visualDensity: dense,
            ),
          ),
        ),
        iconButtonTheme: IconButtonThemeData(
          style: withFeel(
            IconButton.styleFrom(
              backgroundColor: theme.colorScheme.onSurface.withValues(
                alpha: 0.07,
              ),
              shape: const CircleBorder(),
              visualDensity: dense,
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}
