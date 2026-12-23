import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart' show Product;
import '../engine/builder.dart' show CartResult, optimizeCart;
import '../engine/core.dart' as eng;
import '../widgets/adaptive.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/cart_split.dart';
import '../widgets/product_actions.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart' show Stagger, editTarget, openProduct;
import '../widgets/toast.dart';

/// Removes an alert with a way back: its target price goes with it.
void _remove(BuildContext context, Product a) {
  final target = appState.targetFor(a);
  appState.toggleAlert(a);
  toast(
    context,
    t('alert_removed'),
    icon: Icons.notifications_off_outlined,
    onUndo: () async {
      if (appState.targetFor(a) == null &&
          !appState.alerts.any((x) => x.id == a.id)) {
        await appState.toggleAlert(appState.productById(a.id) ?? a);
        if (target != null) await appState.setTarget(a, target);
      }
    },
  );
}

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final alerts = appState.alerts;

      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            sliver: SliverList.list(
              children: [
                Text.rich(
                  TextSpan(
                    text: t('your_alerts'),
                    children: [
                      if (alerts.isNotEmpty)
                        TextSpan(
                          text: '  ${alerts.length}',
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 16),
                if (alerts.isEmpty && appState.alertsLoading) ...[
                  Text(t('loading_alerts'), style: TextStyle(color: p.muted)),
                  const SizedBox(height: 12),
                  const SkeletonTile(),
                  const SkeletonTile(),
                ] else if (alerts.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    decoration: cardDecoration(ctx, r: 16),
                    child: Column(
                      children: [
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 32,
                          color: p.muted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          t('no_alerts'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 15,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: TwoUpSliverList(
              itemCount: alerts.length,
              itemBuilder: (_, i) => Stagger(
                key: ValueKey(alerts[i].id),
                index: i,
                child: _AlertCard(alerts[i]),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            sliver: SliverToBoxAdapter(child: _BuyAll(alerts)),
          ),
        ],
      );
    });
  }
}

class _AlertCard extends StatelessWidget {
  final Product a;
  const _AlertCard(this.a);

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final news = appState.news[a.id], reached = appState.targetReached(a);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: BouncyTap(
        scale: 0.98,
        onTap: () => openProduct(context, a),
        onLongPress: () => showProductActions(context, a),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 4, 12),
          decoration: cardDecoration(context, r: 16),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: ProductImage.of(a, radius: 8),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (news != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.chip,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          t('tag_$news'),
                          style: TextStyle(
                            color: p.chipText,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    Text(
                      a.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      a.store,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    BouncyTap(
                      onTap: () => editTarget(context, a),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              reached
                                  ? Icons.flag_rounded
                                  : Icons.outlined_flag_rounded,
                              size: 16,
                              color: reached ? p.green : p.muted,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                switch (appState.targetFor(a)) {
                                  null => t('set_target'),
                                  final v when reached => t('target_reached', {
                                    'p': formatEgp(v),
                                  }),
                                  final v => t('target_waiting', {
                                    'p': formatEgp(v),
                                  }),
                                },
                                style: TextStyle(
                                  color: reached ? p.green : p.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 92),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    priceText(a),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: a.forSale ? p.text : p.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: t('remove_alert'),
                onPressed: () => _remove(context, a),
                icon: Icon(Icons.close, color: p.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The whole list as one shopping trip: one store, or split over up to three.
class _BuyAll extends StatefulWidget {
  final List<Product> items;
  const _BuyAll(this.items);

  @override
  State<_BuyAll> createState() => _BuyAllState();
}

class _BuyAllState extends State<_BuyAll> {
  Object? _for;
  late CartResult _cart;
  List<eng.Product> _wanted = const [];

  @override
  Widget build(BuildContext context) {
    final sale = {
      for (final a in widget.items)
        if (a.forSale) a.id,
    };
    if (sale.length < 2) return const SizedBox.shrink();
    // Worked out again only when the list, the prices or how you pay change.
    final key = Object.hash(
      Object.hashAllUnordered(sale),
      identityHashCode(appState.catalog),
      appState.enginePay,
      appState.governorate,
    );
    if (_for != key) {
      _for = key;
      _wanted = appState.catalog.where((x) => sale.contains(x.id)).toList();
      _cart = optimizeCart(_wanted, appState.enginePay, appState.governorate);
    }
    final p = palette(context);
    final skipped = widget.items.length - sale.length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context, r: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('cart_saved_title'),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: p.text,
            ),
          ),
          const SizedBox(height: 10),
          CartSplit(_cart, items: _wanted),
          if (skipped > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                t('cart_saved_skip', {'n': '$skipped'}),
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
