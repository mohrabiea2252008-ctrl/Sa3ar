// Part: #ahmed-only
// The one-tap helpers for a product: copy its name, price or link, compare it, set an
// alert, add it to the open PC build. Press and hold any product card to get them.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/app_state.dart';
import '../core/build_state.dart';
import '../core/compare_state.dart';
import '../core/store_link.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../engine/core.dart' as eng;
import 'press_feel.dart';
import 'toast.dart';

/// Tracks [p] and says so, with Undo. [drop] 0.1 = "tell me at 10% less".
Future<bool> setQuickAlert(
  BuildContext context,
  Product p, {
  double? drop,
}) async {
  final undo = await appState.quickAlert(p, drop: drop);
  if (!context.mounted) return true;
  final target = appState.targetFor(p);
  toast(
    context,
    drop != null && target != null
        ? t('alert_set_drop', {'p': formatEgp(target)})
        : t(switch (p.stock) {
            Stock.gone => 'alert_set_back',
            Stock.soon => 'alert_set_arrive',
            Stock.forSale => 'alert_set_any',
          }),
    icon: Icons.notifications_active_rounded,
    onUndo: undo,
  );
  return true;
}

/// The engine's copy of a product, with all its offers.
eng.Product? _part(Product p) =>
    appState.catalog.where((x) => x.id == p.id).firstOrNull;

/// True when the product can go into a PC build.
bool isPart(Product p) =>
    p.forSale && BuildState.slotFor(_part(p)?.category ?? '') != null;

/// Puts [p] into the open build when it is a PC part. False when it is not one.
bool addToBuild(BuildContext context, Product p) {
  final part = _part(p);
  final slot = part == null ? null : BuildState.slotFor(part.category);
  if (part == null || slot == null) return false;
  final before = buildState.parts[slot];
  buildState.pick(slot, part);
  toast(
    context,
    t('added_build', {'name': buildState.nameOf(buildState.active)}),
    icon: Icons.memory_rounded,
    onUndo: () => before == null
        ? buildState.remove(slot)
        : buildState.pick(slot, before),
  );
  return true;
}

/// The alert presets that make sense for [p] right now.
class QuickAlerts extends StatelessWidget {
  final Product p;
  const QuickAlerts(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t('quick_alerts'),
          style: TextStyle(color: pal.muted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (p.forSale && p.total != null)
              ActionButton(
                icon: Icons.trending_down_rounded,
                label: t('alert_drop'),
                onPressed: () => setQuickAlert(context, p, drop: 0.1),
              ),
            ActionButton(
              icon: Icons.notifications_none_rounded,
              label: t(switch (p.stock) {
                Stock.gone => 'alert_back',
                Stock.soon => 'alert_arrive',
                Stock.forSale => 'alert_any',
              }),
              onPressed: () => setQuickAlert(context, p),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(t('alert_how'), style: TextStyle(color: pal.muted, fontSize: 11)),
      ],
    );
  }
}

/// Copy name, price and link; compare; add to the build.
class ProductTools extends StatelessWidget {
  final Product p;
  const ProductTools(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    ActionButton copy(IconData icon, String label, String text, String said) =>
        ActionButton(
          icon: icon,
          label: t(label),
          onPressed: () async {
            await copyText(context, text, t(said));
            return true;
          },
        );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ListenableBuilder(
          listenable: compareState,
          builder: (context, _) => ActionButton(
            icon: Icons.compare_arrows_rounded,
            label: t(compareState.has(p) ? 'compare_on' : 'compare'),
            onPressed: () {
              compareState.toggle(p);
              return compareState.has(p);
            },
          ),
        ),
        if (isPart(p))
          ActionButton(
            icon: Icons.memory_rounded,
            label: t('add_build'),
            onPressed: () => addToBuild(context, p),
          ),
        copy(Icons.copy_rounded, 'copy_name', p.name, 'name_copied'),
        if (p.forSale)
          copy(Icons.payments_outlined, 'copy_price', p.price, 'price_copied'),
        if (p.url.isNotEmpty)
          copy(
            Icons.link_rounded,
            'copy_link',
            '${linkFor(p.store, p.url, p.name)}',
            'link_copied',
          ),
      ],
    );
  }
}

/// The sheet behind press-and-hold on a product card.
void showProductActions(BuildContext context, Product p) {
  showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: kSheetMotion,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final pal = palette(ctx);
      // Closes first: the message then shows on the page, not under the sheet.
      Widget act(IconData icon, String label, VoidCallback go) => ListTile(
        leading: Icon(icon, color: pal.green),
        title: Text(label),
        onTap: () {
          HapticFeedback.lightImpact();
          Navigator.pop(ctx);
          if (context.mounted) go();
        },
      );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  p.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: pal.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              act(
                Icons.compare_arrows_rounded,
                t(compareState.has(p) ? 'compare_on' : 'compare'),
                () => compareState.toggle(p),
              ),
              if (p.forSale && p.total != null)
                act(
                  Icons.trending_down_rounded,
                  '${t('quick_alerts')}: ${t('alert_drop')}',
                  () => setQuickAlert(context, p, drop: 0.1),
                )
              else
                act(
                  Icons.notifications_none_rounded,
                  '${t('quick_alerts')}: '
                  '${t(p.stock == Stock.soon ? 'alert_arrive' : 'alert_back')}',
                  () => setQuickAlert(context, p),
                ),
              if (isPart(p))
                act(
                  Icons.memory_rounded,
                  t('add_build'),
                  () => addToBuild(context, p),
                ),
              act(
                Icons.copy_rounded,
                t('copy_name'),
                () => copyText(context, p.name, t('name_copied')),
              ),
              if (p.forSale)
                act(
                  Icons.payments_outlined,
                  t('copy_price'),
                  () => copyText(context, p.price, t('price_copied')),
                ),
              if (p.url.isNotEmpty)
                act(
                  Icons.link_rounded,
                  t('copy_link'),
                  () => copyText(
                    context,
                    '${linkFor(p.store, p.url, p.name)}',
                    t('link_copied'),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
