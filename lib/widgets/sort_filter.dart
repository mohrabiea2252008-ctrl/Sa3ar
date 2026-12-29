// Part: #ahmed-only
// Sort chips above the product list, plus a sheet with the price range.
// Sideways the sheet puts the sort choices beside the price slider.
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'adaptive.dart';
import 'pill_chip.dart';

/// The sort choices with their icon and text.
const _sorts = [
  (SortBy.relevance, Icons.auto_awesome_rounded, 'sort_relevance'),
  (SortBy.priceLow, Icons.arrow_upward_rounded, 'sort_price_low'),
  (SortBy.priceHigh, Icons.arrow_downward_rounded, 'sort_price_high'),
  (SortBy.popular, Icons.storefront_rounded, 'sort_popular'),
  (SortBy.viewed, Icons.visibility_rounded, 'sort_viewed'),
  (SortBy.discount, Icons.local_offer_rounded, 'sort_discount'),
];

/// Quick "Under …" price caps, EGP.
const _caps = [5000.0, 10000.0, 20000.0, 50000.0, 70000.0];

/// A short price such as "15K".
String _k(double v) => v >= 1000
    ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}K'
    : '${v.round()}';

/// Row of sort chips with a "Filters" button at the start.
/// Find: #sort #ahmed-only
class SortChips extends StatelessWidget {
  const SortChips({super.key});

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: appState, builder: (ctx, _) => _row(ctx));

  /// The row of chips.
  Widget _row(BuildContext context) {
    final ranged = appState.minPrice != null || appState.maxPrice != null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      // Chips slide on to the edge of the screen instead of being cut at the page margin.
      clipBehavior: Clip.none,
      padding: const EdgeInsetsDirectional.only(end: 20),
      child: Row(
        spacing: 8,
        children: [
          PillChip(
            label: ranged ? _rangeLabel() : t('filters'),
            icon: Icons.tune_rounded,
            selected: ranged,
            onTap: () => showSortFilter(context),
          ),
          // Before the sorts: whole on the narrowest phone, without scrolling.
          if (appState.narrowed) const ClearAllFilters(short: true),
          // The chosen sort sits first, so it is always in view.
          for (final (s, icon, key) in [
            ..._sorts.where((x) => x.$1 == appState.sortBy),
            ..._sorts.where((x) => x.$1 != appState.sortBy),
          ])
            PillChip(
              label: t(key),
              icon: icon,
              selected: appState.sortBy == s,
              onTap: () => appState.setSort(s),
            ),
        ],
      ),
    );
  }
}

/// One tap back to the full list: category, sort and price range.
class ClearAllFilters extends StatelessWidget {
  /// "Clear" with a cross, for the filter bar.
  final bool short;
  const ClearAllFilters({super.key, this.short = false});

  @override
  Widget build(BuildContext context) => Semantics(
    label: short ? t('filters_clear_all') : null,
    child: PillChip(
      label: t(short ? 'filters_clear' : 'filters_clear_all'),
      icon: short ? Icons.close_rounded : Icons.filter_alt_off_rounded,
      selected: true,
      onTap: appState.clearAll,
    ),
  );
}

/// The chosen price range in words.
String _rangeLabel() {
  final lo = appState.minPrice, hi = appState.maxPrice;
  if (lo != null && hi != null) return '${_k(lo)}–${_k(hi)}';
  if (hi != null) return t('price_under', {'v': _k(hi)});
  return t('price_over', {'v': _k(lo!)});
}

/// Opens the sort and filter sheet.
/// Find: #filter #ahmed-only
Future<void> showSortFilter(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const _SortFilterSheet(),
);

/// The sheet itself.
class _SortFilterSheet extends StatefulWidget {
  const _SortFilterSheet();

  @override
  State<_SortFilterSheet> createState() => _SortFilterSheetState();
}

class _SortFilterSheetState extends State<_SortFilterSheet> {
  late final (double, double)? _span = appState.priceSpan;
  late RangeValues _range;
  late SortBy _sort = appState.sortBy;

  @override
  void initState() {
    super.initState();
    final s = _span;
    _range = s == null
        ? const RangeValues(0, 1)
        : RangeValues(
            (appState.minPrice ?? s.$1).clamp(s.$1, s.$2),
            (appState.maxPrice ?? s.$2).clamp(s.$1, s.$2),
          );
  }

  /// Applies what was chosen.
  void _apply() {
    final s = _span;
    appState.setSort(_sort);
    if (s != null) {
      // A handle left at the end means "no limit" on that side.
      appState.setPriceRange(
        _range.start <= s.$1 ? null : _range.start,
        _range.end >= s.$2 ? null : _range.end,
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final land = isLandscape(context);
    final s = _span;

    final sortPart = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(t('sort_by'), style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (v, icon, key) in _sorts)
              PillChip(
                label: t(key),
                icon: icon,
                selected: _sort == v,
                onTap: () => setState(() => _sort = v),
              ),
          ],
        ),
      ],
    );

    final pricePart = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(t('price_range'), style: TextStyle(color: p.muted, fontSize: 13)),
        if (s == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(t('loading_prices'), style: TextStyle(color: p.muted)),
          )
        else ...[
          const SizedBox(height: 4),
          Text(
            '${formatEgp(_range.start)}  –  ${formatEgp(_range.end)}',
            style: TextStyle(
              color: p.text,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          RangeSlider(
            values: _range,
            min: s.$1,
            max: s.$2 > s.$1 ? s.$2 : s.$1 + 1,
            onChanged: (r) => setState(() => _range = r),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cap in _caps)
                if (cap > s.$1 && cap < s.$2) // only caps that cut something
                  PillChip(
                    label: t('price_under', {'v': _k(cap)}),
                    selected:
                        _range.start <= s.$1 &&
                        (_range.end - cap.clamp(s.$1, s.$2)).abs() < 1,
                    onTap: () => setState(
                      () => _range = RangeValues(s.$1, cap.clamp(s.$1, s.$2)),
                    ),
                  ),
            ],
          ),
        ],
      ],
    );

    final buttons = Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: () {
              appState.clearFilters();
              Navigator.pop(context);
            },
            child: Text(t('filters_clear')),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            onPressed: _apply,
            child: Text(t('filters_apply')),
          ),
        ),
      ],
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            land
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: sortPart),
                      const SizedBox(width: 24),
                      Expanded(child: pricePart),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [sortPart, const SizedBox(height: 20), pricePart],
                  ),
            const SizedBox(height: 16),
            buttons,
          ],
        ),
      ),
    );
  }
}
