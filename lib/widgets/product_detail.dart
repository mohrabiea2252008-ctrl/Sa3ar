// Part: #ahmed-only
// Native product page: price breakdown, deal score, fee + delivery calculator, recorded
// price history, and every store ranked by final price. Store pages only open in the
// external browser from "Open store page"; tapping a product never opens a WebView.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'adaptive.dart';

import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/store_link.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../engine/builder.dart' show DiscountCheck, Governorate, checkDiscount;
import '../engine/insight.dart' show last30Days;
import 'delivery_locator.dart';
import 'motion.dart';
import 'pill_chip.dart';
import 'price_truth.dart';
import 'product_actions.dart';
import 'product_card.dart';
import 'toast.dart';

/// Scrolling that bounces at the ends.
const kScroll = AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics());

/// Opens the product page and counts the view.
/// Find: #navigation #ahmed-only
void openProduct(BuildContext context, Product p, {String? heroTag}) {
  appState.noteView(p.id); // feeds the "Most viewed" sort
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ProductScreen(product: p, heroTag: heroTag),
    ),
  );
}

/// Delivery region picker; changes every delivery estimate in the app.
class RegionRow extends StatelessWidget {
  const RegionRow({super.key});

  // Listens itself, so it updates wherever it is placed; Wrap so no chip is cut off.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeliveryLocator(), // GPS picks the region; chips stay for manual choice
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final g in Governorate.values)
              PillChip(
                label: t('gov_${g.name}'),
                icon: Icons.local_shipping_outlined,
                selected: appState.governorate == g,
                onTap: () => appState.setGovernorate(g),
              ),
          ],
        ),
      ],
    ),
  );
}

/// The product page.
class ProductScreen extends StatelessWidget {
  final Product product;
  final String? heroTag;
  const ProductScreen({super.key, required this.product, this.heroTag});

  @override
  Widget build(BuildContext context) => Reactive((context) {
    final pal = palette(context);
    final offers = appState.offersFor(product);
    final best = offers.isEmpty ? null : offers.first;
    final head =
        best ??
        appState.productById(product.id) ??
        appState.alerts.where((x) => x.id == product.id).firstOrNull ??
        product;
    final truth = truthOf(head);
    final totals = [for (final o in offers) o.total ?? 0];
    final worst = totals.isEmpty ? 0.0 : totals.reduce(math.max);
    final sticker = offers.isEmpty
        ? null
        : offers.map((o) => o.amounts!.base).reduce(math.min);
    final tie =
        offers.length > 1 &&
        ((offers[0].total ?? 0) - (offers[1].total ?? 0)).abs() < 0.01;
    final tracked = appState.alerts.contains(product);

    // Sideways: photo, name and Track price on the left; payment, price
    // breakdown and the ranked stores scroll on the right.
    final land = isLandscape(context);
    Widget image(double? h) => SizedBox(
      height: h,
      child: ProductImage(
        url: head.imageUrl,
        category: head.category,
        referer: head.referer,
        radius: 24,
        heroTag: heroTag,
        large: true,
      ),
    );
    final top = <Widget>[
      const SizedBox(height: 14),
      Text(
        head.name,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 19,
          height: 1.25,
          color: pal.text,
        ),
      ),
      if (!head.forSale)
        _Banner(
          icon: head.stock == Stock.soon
              ? Icons.schedule_rounded
              : Icons.remove_shopping_cart_outlined,
          color: pal.sage,
          text:
              '${priceText(head)}. '
              '${t(head.stock == Stock.soon ? 'soon_note' : 'gone_note', {'store': head.store})}',
        ),
      if (head.forSale && head.verdict != null) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            VerdictChip(head.verdict!, t('verdict_${head.verdict!.name}')),
            if (truth != null) TruthBadge(truth),
            Text(
              t(switch (head.verdict!) {
                DealVerdict.allTimeLow || DealVerdict.greatDeal => 'advice_buy',
                DealVerdict.fairPrice => 'advice_fair',
                DealVerdict.inflated => 'advice_wait',
              }),
              style: TextStyle(
                color: pal.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    ];
    // Under the price, so the number people came for stays first. With no price to show,
    // the alert is what they came for: then it leads.
    final tools = [
      const SizedBox(height: 14),
      QuickAlerts(head),
      const SizedBox(height: 14),
      ProductTools(head),
    ];
    final details = <Widget>[
      if (best == null) ...tools,
      const SizedBox(height: 12),
      Text(t('pay_with'), style: TextStyle(color: pal.muted, fontSize: 12)),
      const SizedBox(height: 6),
      const PayWithRow(),
      const SizedBox(height: 10),
      Text(t('region'), style: TextStyle(color: pal.muted, fontSize: 12)),
      const SizedBox(height: 6),
      const RegionRow(),
      if (best != null) ...[
        _Summary(best),
        if (_discountBanner(context, best) case final b?) b,
        if (appState.targetFor(product) case final tg?)
          _Banner(
            icon: appState.targetReached(best)
                ? Icons.flag_rounded
                : Icons.outlined_flag_rounded,
            color: appState.targetReached(best) ? pal.green : pal.sage,
            text: t(
              appState.targetReached(best)
                  ? 'target_reached'
                  : 'target_waiting',
              {'p': formatEgp(tg)},
            ),
          ),
        ...tools,
        if (best.amounts != null) _Breakdown(best),
        if (sticker != null && sticker < (best.total ?? 0) - 0.01)
          _Banner(
            icon: Icons.lightbulb_outline_rounded,
            color: pal.lavender,
            text: t('sticker_vs_real', {
              'a': formatEgp(sticker),
              'b': best.price,
            }),
          ),
        _Banner(
          icon: Icons.verified_outlined,
          color: pal.sage,
          text: tie
              ? t('tie_wins', {'store': best.store})
              : t('lowest_final', {'store': best.store}),
        ),
      ],
      _History(head),
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Text(
          t('stores_ranked'),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 16,
            color: pal.text,
          ),
        ),
      ),
      if (offers.isEmpty && head.forSale)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(t('no_offer_method'), style: TextStyle(color: pal.muted)),
        ),
    ];
    final offerList = SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      sliver: SliverList.builder(
        itemCount: offers.length,
        itemBuilder: (_, i) => Stagger(
          index: i,
          child: OfferCard(offer: offers[i], isBest: i == 0, worst: worst),
        ),
      ),
    );
    final trackBar = Row(
      children: [
        Expanded(
          child: SizedBox(
            height: land ? 44 : 52,
            child: LiquidTrackButton(
              tracked: tracked,
              label: tracked ? t('remove_alert') : t('track_price'),
              base: pal.sage.withValues(alpha: 0.45),
              fill: pal.chip,
              onBase: pal.text,
              onFill: pal.chipText,
              onPressed: () => appState.toggleAlert(product),
            ),
          ),
        ),
        if (tracked) ...[
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: t('set_target'),
            onPressed: () => editTarget(context, product),
            icon: const Icon(Icons.flag_outlined),
          ),
        ],
      ],
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: pal.bg,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: land ? 48 : null,
        title: Text(
          t('product'),
          style: TextStyle(fontWeight: FontWeight.w700, color: pal.text),
        ),
      ),
      body: land
          ? SafeArea(
              top: false,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width * 0.36,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
                      // The photo gives way first; what still does not fit scrolls,
                      // and Track price stays under the thumb.
                      child: LayoutBuilder(
                        builder: (context, box) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    image(
                                      (box.maxHeight * 0.45).clamp(72, 320),
                                    ),
                                    ...top,
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            trackBar,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Scrollbar(
                      child: CustomScrollView(
                        key: const PageStorageKey('product-side'),
                        physics: kScroll,
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
                            sliver: SliverList.list(children: details),
                          ),
                          offerList,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Scrollbar(
              child: CustomScrollView(
                key: const PageStorageKey('product-up'),
                physics: kScroll,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    sliver: SliverList.list(
                      children: [image(200), ...top, ...details],
                    ),
                  ),
                  offerList,
                ],
              ),
            ),
      bottomNavigationBar: land
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: trackBar,
            ),
    );
  });
}

/// Fades and lifts a row in once, staggered by [index]; capped so long lists don't wait.
/// With animations turned off the row is simply there.
class Stagger extends StatelessWidget {
  final int index;
  final Widget child;
  const Stagger({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    // Rows that come in while the list is moving are simply there: an entrance is for
    // opening a screen, not for scrolling.
    tween: Tween(
      begin:
          MediaQuery.disableAnimationsOf(context) ||
              (Scrollable.maybeOf(context)
                      ?.position
                      .isScrollingNotifier
                      .value ??
                  false)
          ? 1
          : 0,
      end: 1,
    ),
    duration: Duration(milliseconds: 260 + 50 * math.min(index, 6)),
    curve: Curves.easeOutCubic,
    // Rows swing up into place in 3D (perspective + X tilt), not just fade.
    builder: (_, v, c) => Opacity(
      opacity: v,
      child: Transform(
        alignment: Alignment.topCenter,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0015)
          ..translateByDouble(0, 18 * (1 - v), 0, 1)
          ..rotateX(-0.6 * (1 - v)),
        child: c,
      ),
    ),
    child: child,
  );
}

/// The box around each part of the page.
class _Card extends StatelessWidget {
  final Widget child;
  final Color? color;
  const _Card({required this.child, this.color});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(16),
    decoration: color == null
        ? cardDecoration(context)
        : BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
    child: child,
  );
}

/// Banner from [checkDiscount] for the best offer, or null when it has nothing to say.
Widget? _discountBanner(BuildContext context, Product best) {
  final b = best.amounts?.base;
  if (b == null) return null;
  final c = checkDiscount(b, best.wasBase, best.history, best.historyTimes);
  if (c == null) return null;
  final pal = palette(context);
  return _Banner(
    icon: c.kind == DiscountCheck.real
        ? Icons.verified_rounded
        : Icons.info_outline_rounded,
    color: c.kind == DiscountCheck.real ? pal.green : pal.lavender,
    text: t('discount_${c.kind.name}', {
      'low': formatEgp(c.low),
      'high': formatEgp(c.high),
    }),
  );
}

/// Arabic or Latin digits typed by the user -> a number (null when empty).
/// Find: #validation #ahmed-only
double? parseTypedEgp(String s) {
  final digits = s
      .replaceAllMapped(
        RegExp('[\u0660-\u0669]'),
        (m) => '${m[0]!.codeUnitAt(0) - 0x660}',
      )
      .replaceAll(RegExp('[^0-9]'), '');
  return double.tryParse(digits);
}

/// Asks for the price the user waits for. An empty field clears it.
Future<void> editTarget(BuildContext context, Product p) async {
  final r = await showDialog<String>(
    context: context,
    builder: (_) => _TargetDialog(p),
  );
  if (r == null) return;
  await appState.setTarget(p, parseTypedEgp(r));
}

/// Owns its text controller: the dialog still draws the field while it fades out.
class _TargetDialog extends StatefulWidget {
  final Product p;
  const _TargetDialog(this.p);

  @override
  State<_TargetDialog> createState() => _TargetDialogState();
}

class _TargetDialogState extends State<_TargetDialog> {
  late final _c = TextEditingController(
    text: appState.targetFor(widget.p)?.round().toString() ?? '',
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(t('set_target')),
    content: TextField(
      controller: _c,
      autofocus: true,
      keyboardType: TextInputType.number,
      onSubmitted: (v) => Navigator.pop(context, v),
      decoration: InputDecoration(
        labelText: t('target_label'),
        // Sold out or not out yet: there is no price today to mention.
        helperText: widget.p.forSale
            ? t('target_help', {'p': widget.p.price})
            : null,
        helperMaxLines: 3,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _c.text),
        child: Text(t('save')),
      ),
    ],
  );
}

/// Best price at the top.
class _Summary extends StatelessWidget {
  final Product best;
  const _Summary(this.best);

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return _Card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('current_best'),
                  style: TextStyle(color: pal.muted, fontSize: 12),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: AnimatedEgp(
                    best.total ?? 0,
                    format: formatEgp,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: pal.text,
                    ),
                  ),
                ),
                Text(
                  [
                    best.store,
                    storesLabel(best.offers),
                    if (best.readAt != null) agoText(best.readAt!),
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: pal.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (DiscountBadge.of(best) case final b?) b,
        ],
      ),
    );
  }
}

/// Price, fee, delivery and promo, one by one.
/// Find: #final-price #ahmed-only
class _Breakdown extends StatelessWidget {
  final Product best;
  const _Breakdown(this.best);

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final a = best.amounts!;
    final colors = [pal.green, pal.lavender, pal.sage];
    final method = best.paidWith == null ? '' : payLabel(best.paidWith!);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('price_breakdown'),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: pal.text,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox.square(
                dimension: 124,
                // Re-animates when the parts change (new payment method or region).
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('${a.base}|${a.fee}|${a.delivery}'),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, progress, child) => CustomPaint(
                    painter: DonutPainter(
                      [a.base, a.fee, a.delivery],
                      colors,
                      progress,
                      pal.bg,
                    ),
                    child: child,
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            child: AnimatedEgp(
                              best.total ?? 0,
                              format: formatEgp,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: pal.text,
                              ),
                            ),
                          ),
                          Flexible(
                            child: FittedBox(
                              child: Text(
                                t('final_total'),
                                style: TextStyle(
                                  color: pal.muted,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    _Legend(colors[0], t('price_base'), best.base),
                    _Legend(colors[1], t('pay_fee', {'m': method}), best.fee),
                    _Legend(colors[2], t('price_delivery'), best.delivery),
                    _Legend(
                      pal.green.withValues(alpha: 0.35),
                      t('promo'),
                      '- ${best.promo}',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One line of the chart's key.
class _Legend extends StatelessWidget {
  final Color color;
  final String label, value;
  const _Legend(this.color, this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: pal.muted, fontSize: 12),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: pal.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A coloured message line.
class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Banner({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return _Card(
      color: color.withValues(alpha: 0.45),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: pal.text),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: pal.text, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// The 30-day price chart and its verdict.
class _History extends StatelessWidget {
  final Product p;
  const _History(this.p);

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final (prices: vs, times: ts) = last30Days(p.history, p.historyTimes);
    final hi = vs.isEmpty ? 0.0 : vs.reduce(math.max);
    final drop = vs.length < 2 || hi <= 0 ? 0.0 : (hi - vs.last) / hi * 100;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${t('price_history')} · ${t('history_30')} ${t('recorded_by_app')}',
            style: TextStyle(color: pal.muted, fontSize: 12),
          ),
          if (drop >= 1) ...[
            const SizedBox(height: 4),
            Text(
              t('below_high', {'pct': '${drop.round()}'}),
              style: TextStyle(
                color: pal.green,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 10),
          PriceChart(values: vs, times: ts),
          if (p.forSale && truthOf(p) == null) ...[
            const SizedBox(height: 6),
            Text(
              t('truth_wait'),
              style: TextStyle(color: pal.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

/// Price history: touch or drag to read the price at any point.
/// Find: #price-history #ahmed-only
class PriceChart extends StatefulWidget {
  final List<double> values;
  final List<DateTime?> times;
  const PriceChart({super.key, required this.values, this.times = const []});

  @override
  State<PriceChart> createState() => _PriceChartState();
}

class _PriceChartState extends State<PriceChart> {
  int? _sel;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final v = widget.values;
    if (v.length < 2) {
      return Text(
        t('history_empty'),
        style: TextStyle(color: pal.muted, fontSize: 12),
      );
    }
    final i = math.min(v.length - 1, _sel ?? v.length - 1);
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final when = i < widget.times.length ? widget.times[i] : null;
    final loc = MaterialLocalizations.of(context);
    final stat = TextStyle(color: pal.muted, fontSize: 11);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Wrap, not Row: "Lowest" and "Highest" move to a new line on narrow screens.
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              when == null
                  ? '${i + 1}/${v.length}'
                  : '${loc.formatShortMonthDay(when)} ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(when))}',
              style: stat,
            ),
            Text.rich(
              TextSpan(
                style: stat,
                children: [
                  TextSpan(text: '${t('lowest')} '),
                  TextSpan(
                    text: formatEgp(lo),
                    style: TextStyle(
                      color: pal.green,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Text.rich(
              TextSpan(
                style: stat,
                children: [
                  TextSpan(text: '${t('highest')} '),
                  TextSpan(
                    text: formatEgp(hi),
                    style: TextStyle(
                      color: pal.red,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 120,
          child: LayoutBuilder(
            builder: (context, c) {
              void pick(double dx) {
                final k = (dx / math.max(1, c.maxWidth) * (v.length - 1))
                    .round()
                    .clamp(0, v.length - 1);
                if (k != _sel) {
                  HapticFeedback.selectionClick();
                  setState(() => _sel = k);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition.dx),
                onHorizontalDragStart: (d) {
                  setState(() => _dragging = true);
                  pick(d.localPosition.dx);
                },
                onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                child: CustomPaint(
                  size: Size(c.maxWidth, 120),
                  painter: ChartPainter(
                    v,
                    i,
                    pal.green,
                    pal.card,
                    label: formatEgp(v[i]),
                    labelColor: pal.chipText,
                    labelBg: pal.chip,
                    glow: _dragging,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(t('points', {'n': '${v.length}'}), style: stat),
      ],
    );
  }
}

/// Smooth (Catmull-Rom → cubic Bézier) price line with a scrub dot and a floating price label.
/// Find: #custom-drawing #ahmed-only
class ChartPainter extends CustomPainter {
  final List<double> v;
  final int selected;
  final Color line, dot, labelColor, labelBg;
  final String label;
  final bool glow;
  ChartPainter(
    this.v,
    this.selected,
    this.line,
    this.dot, {
    this.label = '',
    this.labelColor = Colors.white,
    this.labelBg = Colors.black,
    this.glow = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    const top = 28.0; // room for the floating label
    Offset pt(int i) => Offset(
      size.width * i / (v.length - 1),
      size.height - (v[i] - lo) / span * (size.height - top - 8) - 4,
    );
    final pts = [for (var i = 0; i < v.length; i++) pt(i)];
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[math.max(0, i - 1)], p1 = pts[i];
      final p2 = pts[i + 1], p3 = pts[math.min(pts.length - 1, i + 2)];
      // Clamp control points to the segment's y-range so the curve never dips below the real low.
      double cy(double y) =>
          y.clamp(math.min(p1.dy, p2.dy), math.max(p1.dy, p2.dy));
      path.cubicTo(
        p1.dx + (p2.dx - p0.dx) / 6,
        cy(p1.dy + (p2.dy - p0.dy) / 6),
        p2.dx - (p3.dx - p1.dx) / 6,
        cy(p2.dy - (p3.dy - p1.dy) / 6),
        p2.dx,
        p2.dy,
      );
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: 0.22), line.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final p = pts[selected];
    canvas.drawLine(
      Offset(p.dx, top),
      Offset(p.dx, size.height),
      Paint()..color = line.withValues(alpha: 0.25),
    );
    canvas.drawCircle(
      p,
      glow ? 16 : 11,
      Paint()
        ..color = line.withValues(alpha: glow ? 0.28 : 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(p, 6, Paint()..color = dot);
    canvas.drawCircle(p, 4.2, Paint()..color = line);

    if (label.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: labelColor,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final w = tp.width + 14, h = tp.height + 8;
    final x = (p.dx - w / 2).clamp(0.0, size.width - w);
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(x, 0, w, h),
      const Radius.circular(8),
    );
    canvas.drawRRect(box, Paint()..color = labelBg);
    tp.paint(canvas, Offset(x + 7, 4));
  }

  @override
  bool shouldRepaint(covariant ChartPainter old) =>
      old.selected != selected ||
      old.v != v ||
      old.line != line ||
      old.glow != glow ||
      old.label != label;
}

/// Draws the ring of price parts.
/// Find: #custom-drawing #ahmed-only
class DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final double progress; // 0..1, the ring draws itself
  final Color track;
  DonutPainter(this.values, this.colors, this.progress, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    final total = values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = math.pi * 2 * values[i] / total;
      canvas.drawArc(
        rect,
        start,
        math.max(0.02, (sweep - 0.06) * progress),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = colors[i % colors.length],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant DonutPainter old) =>
      old.progress != progress || old.values != values || old.track != track;
}

/// One store's offer: badges, price bar (shorter = cheaper), and an itemized breakdown.
class OfferCard extends StatelessWidget {
  final Product offer;
  final bool isBest;
  final double worst; // dearest final total among the offers
  const OfferCard({
    super.key,
    required this.offer,
    required this.isBest,
    required this.worst,
  });

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final total = offer.total ?? 0;
    final method = offer.paidWith == null ? '' : payLabel(offer.paidWith!);
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: pal.muted)),
          ),
          Text(
            value,
            style: TextStyle(color: pal.text, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: cardDecoration(context).copyWith(
        color: isBest ? pal.sage.withValues(alpha: 0.35) : pal.card,
        border: Border.all(
          color: isBest ? pal.green : pal.muted.withValues(alpha: 0.2),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        // Its own key: without one it reads the page's saved scroll position as "open".
        child: ExpansionTile(
          key: PageStorageKey('offer-${offer.store}-${offer.url}'),
          shape: const Border(),
          collapsedShape: const Border(),
          onExpansionChanged: (_) => HapticFeedback.lightImpact(),
          title: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                offer.store,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, color: pal.text),
              ),
              offer.verified
                  ? _Tag(t('verified'), pal.green, pal.card)
                  : _Tag(t('marketplace'), pal.lavender, pal.text),
              if (isBest)
                offer.saves == null
                    ? _Tag(t('best'), pal.chip, pal.chipText)
                    : BestPriceBadge(offer.saves!),
              if (offer.discount != null)
                _Tag('-${offer.discount}%', pal.red, Colors.white),
              if (!offer.stockKnown)
                _Tag(
                  t('stock_unconfirmed'),
                  pal.muted.withValues(alpha: 0.25),
                  pal.text,
                ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (offer.deliveryNote.isNotEmpty)
                Text(
                  '${offer.deliveryNote} · ${offer.delivery}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: pal.muted, fontSize: 12),
                ),
              if (worst > 0) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (total / worst).clamp(0.05, 1.0)),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => LinearProgressIndicator(
                      value: v,
                      minHeight: 4,
                      backgroundColor: pal.sage.withValues(alpha: 0.3),
                      color: isBest ? pal.green : pal.sage,
                    ),
                  ),
                ),
              ],
            ],
          ),
          trailing: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.28,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedEgp(
                total,
                format: formatEgp,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: pal.text,
                ),
              ),
            ),
          ),
          children: [
            row(t('price_base'), offer.base),
            row(t('pay_fee', {'m': method}), offer.fee),
            row(t('price_delivery'), offer.delivery),
            row(t('promo'), '- ${offer.promo}'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                '${t('vat_note')} ${t('fees_note')}',
                style: TextStyle(color: pal.muted, fontSize: 11),
              ),
            ),
            if (offer.url.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(t('open_store')),
                      onPressed: () => openLink(
                        context,
                        linkFor(offer.store, offer.url, offer.name),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.link, size: 18),
                      label: Text(t('copy_link')),
                      onPressed: () => copyText(
                        context,
                        '${linkFor(offer.store, offer.url, offer.name)}',
                        t('link_copied'),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// A small label.
class _Tag extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const _Tag(this.text, this.bg, this.fg);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: fg,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.3,
      ),
    ),
  );
}
