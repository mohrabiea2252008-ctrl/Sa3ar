// "One store or split it?" Shows both ways to buy a list of products, delivery and payment
// fees included, and how many pounds apart they are. Used by the PC builder and by the
// saved list in Alerts.
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/store_link.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import 'product_card.dart' show AnimatedEgp;

class CartSplit extends StatefulWidget {
  final CartResult result;

  /// What is being bought: still listed, with links, when no plan can be made.
  final List<eng.Product> items;
  const CartSplit(this.result, {super.key, this.items = const []});

  @override
  State<CartSplit> createState() => _CartSplitState();
}

class _CartSplitState extends State<CartSplit> {
  bool? _one; // null = follow the cheaper way

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final r = widget.result;
    final split = r.split, single = r.single;
    if (split == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t('cart_unavailable'), style: TextStyle(color: p.muted)),
          _Each(widget.items),
        ],
      );
    }
    final both = single != null && split.stores.length > 1;
    final one = both ? (_one ?? r.saved <= 0) : single != null;
    ButtonSegment<bool> way(bool v, IconData icon, String key) => ButtonSegment(
      value: v,
      icon: Icon(icon, size: 18),
      label: Text(t(key), maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (both) ...[
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              way(false, Icons.call_split_rounded, 'cart_split'),
              way(true, Icons.storefront_rounded, 'cart_one'),
            ],
            selected: {one},
            onSelectionChanged: (s) => setState(() => _one = s.first),
          ),
          const SizedBox(height: 10),
        ],
        if (both && r.saved > 0)
          _Saved(
            text: t(one ? 'cart_costs' : 'cart_saves', {
              'n': formatEgp(r.saved),
            }),
            good: !one,
          )
        else if (single != null)
          Text(
            t('single_best'),
            style: TextStyle(
              color: mintText(context),
              fontWeight: FontWeight.w700,
            ),
          )
        else
          Text(t('no_single'), style: TextStyle(color: p.muted)),
        AnimatedSize(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 260,
          ),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _Plan(one ? single : split),
        ),
      ],
    );
  }
}

class _Saved extends StatelessWidget {
  final String text;
  final bool good;
  const _Saved({required this.text, required this.good});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final fg = good ? p.chipText : p.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: good ? p.chip : p.muted.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            good ? Icons.savings_outlined : Icons.info_outline_rounded,
            color: fg,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: fg, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Every part at its cheapest shop, for when the chosen way to pay cannot buy them all.
class _Each extends StatelessWidget {
  final List<eng.Product> items;
  const _Each(this.items);

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final rows = [
      for (final x in items)
        if (cheapestOffer(x) case final o?)
          _BuyRow(
            onTap: () => openLink(context, productLink(o, x.name)),
            label: '${o.store} · ${x.name}',
            style: TextStyle(color: p.muted, fontSize: 12),
            price: formatEgp(o.base),
            pill: t('buy'),
            says: t('buy_from', {'name': x.name, 'store': o.store}),
          ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          t('cart_each'),
          style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
        ),
        ...rows,
      ],
    );
  }
}

/// The chosen plan: each store, what to buy there and its price, then delivery.
class _Plan extends StatelessWidget {
  final CartPlan plan;
  const _Plan(this.plan);

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final small = TextStyle(color: p.muted, fontSize: 12);
    final shelf = plan.pick.values.fold<double>(0, (a, o) => a + o.base);
    Widget line(String a, String b, [TextStyle? style]) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              a,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style ?? small,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            b,
            style: (style ?? small).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.sage.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.green.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  plan.stores.length == 1
                      ? t('single_store', {'store': plan.stores.first})
                      : t('split_stores', {'n': '${plan.stores.length}'}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.text),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: AnimatedEgp(
                    plan.total,
                    format: formatEgp,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          for (final s in plan.stores) ...[
            const SizedBox(height: 6),
            _BuyRow(
              onTap: () => openLink(
                context,
                storeLink(s, [
                  for (final e in plan.pick.entries)
                    if (e.value.store == s) (e.value, e.key.name),
                ]),
              ),
              label: s,
              style: TextStyle(
                color: p.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              pill: t('go_store'),
              says: '${t('go_store')}: $s',
            ),
            for (final e in plan.pick.entries)
              if (e.value.store == s)
                _BuyRow(
                  onTap: () =>
                      openLink(context, productLink(e.value, e.key.name)),
                  label: e.key.name,
                  style: small,
                  price: formatEgp(e.value.base),
                  pill: t('buy'),
                  says: t('buy_from', {'name': e.key.name, 'store': s}),
                ),
          ],
          const SizedBox(height: 4),
          line(t('cart_ship'), formatEgp(plan.total - shelf)),
        ],
      ),
    );
  }
}

/// A line of the plan that leads to the shop: its text, the price, and a small pill that
/// says what a tap does. The whole line is the button.
class _BuyRow extends StatelessWidget {
  final VoidCallback onTap;
  final String label, pill, says;
  final String? price;
  final TextStyle style;
  const _BuyRow({
    required this.onTap,
    required this.label,
    required this.style,
    required this.pill,
    required this.says,
    this.price,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final ink = mintText(context);
    return Semantics(
      button: true,
      label: price == null ? says : '$says, $price',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                if (price != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    price!,
                    style: style.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pill,
                          style: TextStyle(
                            color: ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.open_in_new, size: 14, color: ink),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
