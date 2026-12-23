// Two products side by side: prices, stores and what their titles say about the specs.
// The tray at the bottom of the tabs holds the picks until both are chosen.
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/compare_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../engine/insight.dart';
import '../widgets/adaptive.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/price_truth.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart' show kScroll, openProduct;
import '../widgets/toast.dart';

/// Slides up while something is picked: one pick asks for a second, two open the screen.
class CompareTray extends StatelessWidget {
  const CompareTray({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: compareState,
    builder: (context, _) {
      final items = compareState.items;
      final still = MediaQuery.disableAnimationsOf(context);
      return AnimatedSwitcher(
        duration: Duration(milliseconds: still ? 0 : 260),
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: a.drive(
              Tween(
                begin: const Offset(0, 0.6),
                end: Offset.zero,
              ).chain(CurveTween(curve: Curves.easeOutBack)),
            ),
            child: c,
          ),
        ),
        child: items.isEmpty ? const SizedBox.shrink() : _tray(context, items),
      );
    },
  );

  Widget _tray(BuildContext context, List<Product> items) {
    final p = palette(context);
    return Container(
      key: const ValueKey('tray'),
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.green.withValues(alpha: 0.4)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          for (final x in items)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: SizedBox.square(
                dimension: 40,
                child: ProductImage.of(x, radius: 8),
              ),
            ),
          Expanded(
            child: items.length < 2
                ? Text(
                    t('compare_pick'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.text),
                  )
                : FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: p.chip,
                      foregroundColor: p.chipText,
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CompareScreen(),
                      ),
                    ),
                    child: Text(
                      t('compare'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          ),
          IconButton(
            tooltip: t('close'),
            onPressed: compareState.clear,
            icon: Icon(Icons.close_rounded, color: p.muted),
          ),
        ],
      ),
    );
  }
}

/// One row of the table: what it is, the first product, the second.
typedef CompareRow = (String, String, String);

/// Everything the screen shows about [a] and [b]. Specs only when they are the same kind.
List<CompareRow> compareRows(Product a, Product b) {
  String kind(Product p) =>
      appState.catalog.where((x) => x.id == p.id).firstOrNull?.category ?? '';
  final ta = truthOf(a), tb = truthOf(b);
  final sa = specsOf(kind(a), a.name), sb = specsOf(kind(b), b.name);
  return [
    (t('cmp_price'), priceText(a), priceText(b)),
    (t('cmp_store'), a.store, b.store),
    (t('cmp_stores'), '${a.offers}', '${b.offers}'),
    if (ta != null || tb != null)
      (
        t('cmp_deal'),
        ta == null ? '–' : t('truth_${ta.name}'),
        tb == null ? '–' : t('truth_${tb.name}'),
      ),
    if (a.category == b.category)
      for (final k in {...sa.keys, ...sb.keys})
        (t('spec_$k'), sa[k] ?? '–', sb[k] ?? '–'),
  ];
}

class CompareScreen extends StatelessWidget {
  const CompareScreen({super.key});

  /// The table as text, for a chat.
  static String textOf(Product a, Product b) => [
    '1) ${a.name}',
    '2) ${b.name}',
    '',
    for (final (k, x, y) in compareRows(a, b)) '$k: $x | $y',
  ].join('\n');

  @override
  Widget build(BuildContext context) => Reactive(
    (context) => ListenableBuilder(
      listenable: compareState,
      builder: (context, _) {
        final p = palette(context);
        final items = compareState.items;
        final two = items.length == 2;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: p.bg,
            surfaceTintColor: Colors.transparent,
            toolbarHeight: isLandscape(context) ? 48 : null,
            title: Text(
              t('compare_title'),
              style: TextStyle(fontWeight: FontWeight.w700, color: p.text),
            ),
            actions: [
              if (two)
                IconButton(
                  tooltip: t('compare_copy'),
                  onPressed: () => copyText(
                    context,
                    textOf(items[0], items[1]),
                    t('compare_copied'),
                  ),
                  icon: Icon(Icons.copy_rounded, color: p.text),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: two
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: _table(context, items[0], items[1]),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        t('compare_empty'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: p.muted, height: 1.5),
                      ),
                    ),
            ),
          ),
        );
      },
    ),
  );

  Widget _table(BuildContext context, Product a, Product b) {
    final p = palette(context);
    final rows = compareRows(a, b);
    return ListView(
      physics: kScroll,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _Head(a, other: b)),
            const SizedBox(width: 12),
            Expanded(child: _Head(b, other: a)),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: cardDecoration(context, r: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              for (final (i, r) in rows.indexed)
                _Line(r, last: i == rows.length - 1),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          t(a.category == b.category ? 'compare_note' : 'compare_kinds'),
          style: TextStyle(color: p.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class _Head extends StatelessWidget {
  final Product x, other;
  const _Head(this.x, {required this.other});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final mine = x.total, theirs = other.total;
    final less = mine == null || theirs == null ? null : theirs - mine;
    return BouncyTap(
      onTap: () => openProduct(context, x),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: cardDecoration(context, r: 16).copyWith(
          border: Border.all(
            color: (less ?? 0) > 0.5 ? p.green : p.muted.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: isShort(context) ? 72 : 110,
              width: double.infinity,
              child: ProductImage.of(x, radius: 10),
            ),
            const SizedBox(height: 8),
            Text(
              x.name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.text,
                fontSize: 13,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              priceText(x),
              style: TextStyle(
                color: p.text,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (less != null && less > -0.5)
              Text(
                less < 0.5
                    ? t('compare_same')
                    : t('compare_cheaper', {'n': formatEgp(less)}),
                style: TextStyle(
                  color: mintText(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final CompareRow row;
  final bool last;
  const _Line(this.row, {required this.last});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final (k, a, b) = row;
    final style = TextStyle(
      color: p.text,
      fontSize: 13,
      fontWeight: a == b ? FontWeight.w400 : FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(color: p.muted.withValues(alpha: 0.15)),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(color: p.muted, fontSize: 12)),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(a, style: style)),
              const SizedBox(width: 12),
              Expanded(child: Text(b, style: style)),
            ],
          ),
        ],
      ),
    );
  }
}
