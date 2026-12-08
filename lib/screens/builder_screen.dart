// PC builder tab: 8 slots, live compatibility checks, budget auto-build, and
// "one store vs split cart" with payment fees and regional delivery.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/build_state.dart';
import '../core/locale_notifier.dart';
import '../core/share_build.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart' show ProductCategory;
import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import '../widgets/pill_chip.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart';
import '../widgets/ai_orb.dart';
import '../widgets/bouncy_tap.dart';
import 'assistant_screen.dart';

const _slotCat = {
  Slot.cpu: ProductCategory.cpu,
  Slot.motherboard: ProductCategory.motherboard,
  Slot.gpu: ProductCategory.gpu,
  Slot.ram: ProductCategory.ram,
  Slot.storage: ProductCategory.storage,
  Slot.psu: ProductCategory.psu,
  Slot.pcCase: ProductCategory.pcCase,
  Slot.cooler: ProductCategory.cooler,
};

const _slotKey = {
  Slot.cpu: 'cat_cpu',
  Slot.motherboard: 'cat_motherboard',
  Slot.gpu: 'cat_gpu',
  Slot.ram: 'cat_ram',
  Slot.storage: 'cat_storage',
  Slot.psu: 'cat_psu',
  Slot.pcCase: 'cat_case',
  Slot.cooler: 'cat_cooler',
};

Widget _partImage(eng.Product p, ProductCategory c) {
  final o = p.offers.where((o) => o.inStock).firstOrNull;
  final u = Uri.tryParse(o?.url ?? '');
  return ProductImage(
    url: cleanImageUrl(p.imageUrl ?? o?.imageUrl),
    category: c,
    referer: u == null || !u.hasScheme ? '' : '${u.origin}/',
    radius: 12,
  );
}

class BuilderScreen extends StatelessWidget {
  const BuilderScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      appState,
      buildState,
      appLocale,
      appThemeMode,
    ]),
    builder: (context, _) {
      final pal = palette(context);
      final parts = buildState.parts;
      return RefreshIndicator(
        onRefresh: () => appState.refresh(force: true),
        child: Scrollbar(
          child: CustomScrollView(
            physics: kScroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                sliver: SliverList.list(
                  children: [
                    Text(
                      t('builder_title'),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: pal.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(t('builder_sub'), style: TextStyle(color: pal.muted)),
                    const SizedBox(height: 16),
                    const _AiBuildButton(),
                    const SizedBox(height: 12),
                    _Totals(parts: parts),
                    const SizedBox(height: 12),
                    const _BudgetCard(),
                    const SizedBox(height: 12),
                    _Checks(checks: buildState.checks),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                sliver: SliverList.builder(
                  itemCount: Slot.values.length,
                  itemBuilder: (_, i) {
                    final s = Slot.values[i];
                    final p = parts[s];
                    // Keyed by part, so a new pick (or a generated build) animates in.
                    return Stagger(
                      key: ValueKey('${s.name}|${p?.id}'),
                      index: i,
                      child: _SlotCard(slot: s, part: p),
                    );
                  },
                ),
              ),
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 28),
                sliver: SliverToBoxAdapter(child: _CartCard()),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Totals extends StatelessWidget {
  final Map<Slot, eng.Product> parts;
  const _Totals({required this.parts});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final watts = buildState.watts;
    final rec = buildState.recommendedWatts;
    final psu = parts[Slot.psu] == null
        ? null
        : specOf(Slot.psu, parts[Slot.psu]!).psuWatts;
    final cap = (psu ?? rec).toDouble();
    final load = (watts / math.max(1, cap)).clamp(0.0, 1.0);
    final over = psu != null && watts > psu;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('build_total'),
                      style: TextStyle(color: pal.muted, fontSize: 12),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: AnimatedEgp(
                        buildState.delivered,
                        format: formatEgp,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: pal.text,
                        ),
                      ),
                    ),
                    if (parts.isNotEmpty)
                      Text(
                        t('parts_subtotal', {'n': formatEgp(buildState.total)}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: pal.muted, fontSize: 12),
                      ),
                    if (parts.isNotEmpty &&
                        buildState.delivered > buildState.budget + 0.5)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          t('over_budget', {
                            'b': formatEgp(buildState.budget),
                            'm': formatEgp(buildState.minimum),
                          }),
                          style: TextStyle(
                            color: pal.red,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                t('parts_count', {'n': '${parts.length}'}),
                style: TextStyle(color: pal.muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                Icons.bolt_rounded,
                size: 18,
                color: over ? pal.red : pal.green,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  t('wattage'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: pal.muted, fontSize: 12),
                ),
              ),
              Text(
                psu == null ? '$watts W' : '$watts / $psu W',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: pal.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: load),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => LinearProgressIndicator(
                value: v,
                minHeight: 8,
                backgroundColor: pal.sage.withValues(alpha: 0.3),
                color: over
                    ? pal.red
                    : v > 0.72
                    ? pal.lavender
                    : pal.green,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            t('psu_rec', {'w': '$rec'}),
            style: TextStyle(color: pal.muted, fontSize: 12),
          ),
          if (parts[Slot.cpu] != null && parts[Slot.gpu] != null)
            _Balance(
              cpu: _priceOf(parts[Slot.cpu]!),
              gpu: _priceOf(parts[Slot.gpu]!),
            ),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: pal.text,
                minimumSize: const Size.fromHeight(44),
                side: BorderSide(color: pal.text.withValues(alpha: 0.16)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(vibe(context).radius(12)),
                ),
              ),
              onPressed: () => shareCurrentBuild(context),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: Text(t('share_whatsapp')),
            ),
          ],
        ],
      ),
    );
  }
}

double _priceOf(eng.Product p) =>
    buildState.cart.split?.pick[p]?.base ?? cheapest(p) ?? 0;

/// CPU/GPU balance meter: the marker is the GPU's share of their price, the
/// tinted band is the balanced range for gaming.
class _Balance extends StatelessWidget {
  final double cpu, gpu;
  const _Balance({required this.cpu, required this.gpu});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final b = gpuBalance(cpu, gpu);
    final ok = b.key == 'balance_ok';
    final small = TextStyle(color: pal.muted, fontSize: 11);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('balance'), style: TextStyle(color: pal.muted, fontSize: 12)),
          const SizedBox(height: 8),
          SizedBox(
            height: 12,
            child: LayoutBuilder(
              builder: (_, c) {
                final w = c.maxWidth;
                BoxDecoration bar(Color color) => BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                );
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: b.share),
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => Stack(
                    children: [
                      Positioned.fill(
                        top: 2,
                        bottom: 2,
                        child: DecoratedBox(
                          decoration: bar(pal.sage.withValues(alpha: 0.3)),
                        ),
                      ),
                      PositionedDirectional(
                        start: w * 0.55,
                        width: w * 0.23,
                        top: 2,
                        bottom: 2,
                        child: DecoratedBox(
                          decoration: bar(pal.green.withValues(alpha: 0.35)),
                        ),
                      ),
                      PositionedDirectional(
                        start: (w * v - 2).clamp(0.0, math.max(0.0, w - 4)),
                        width: 4,
                        top: 0,
                        bottom: 0,
                        child: DecoratedBox(
                          decoration: bar(ok ? pal.green : pal.lavender),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('CPU', style: small),
              const Spacer(),
              Text('GPU', style: small),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            t(b.key),
            style: TextStyle(
              color: ok ? pal.text : pal.lavender,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetCard extends StatefulWidget {
  const _BudgetCard();

  @override
  State<_BudgetCard> createState() => _BudgetCardState();
}

class _BudgetCardState extends State<_BudgetCard> {
  late final _ctrl = TextEditingController(
    text: buildState.budget.round().toString(),
  );
  final _focus = FocusNode();

  // The saved budget loads after this field is created; show it unless the user is typing.
  void _sync() {
    final b = buildState.budget.round().toString();
    if (!_focus.hasFocus && _ctrl.text != b) _ctrl.text = b;
  }

  @override
  void initState() {
    super.initState();
    buildState.addListener(_sync);
  }

  @override
  void dispose() {
    buildState.removeListener(_sync);
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _generate() {
    final b = double.tryParse(_ctrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
    if (b != null && b > 0) buildState.setBudget(b);
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    buildState.generate();
  }

  // Listens itself: as a const child it is not rebuilt when the parent rebuilds.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([appState, buildState]),
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final pal = palette(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('budget_title'),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: pal.text,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            focusNode: _focus,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _generate(),
            decoration: InputDecoration(
              labelText: t('budget_egp'),
              prefixIcon: const Icon(Icons.payments_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<BuildUse>(
              showSelectedIcon: false,
              segments: [
                for (final (u, key, icon) in const [
                  (
                    BuildUse.gaming,
                    'use_gaming',
                    Icons.sports_esports_outlined,
                  ),
                  (BuildUse.work, 'use_work', Icons.work_outline),
                  (BuildUse.security, 'use_security', Icons.shield_outlined),
                ])
                  ButtonSegment(
                    value: u,
                    icon: Icon(icon, size: 18),
                    label: FittedBox(child: Text(t(key), maxLines: 1)),
                  ),
              ],
              selected: {buildState.use},
              onSelectionChanged: (s) {
                HapticFeedback.selectionClick();
                buildState.setUse(s.first);
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.chip,
                    foregroundColor: pal.chipText,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _generate,
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(t('generate')),
                ),
              ),
              if (buildState.parts.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: t('clear_build'),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    buildState.clear();
                  },
                  icon: Icon(Icons.delete_sweep_outlined, color: pal.muted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Checks extends StatelessWidget {
  final List<Check> checks;
  const _Checks({required this.checks});

  @override
  Widget build(BuildContext context) {
    if (checks.isEmpty) return const SizedBox.shrink();
    final pal = palette(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: cardDecoration(context),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        child: Column(
          children: [
            for (final c in checks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      switch (c.level) {
                        CheckLevel.ok =>
                          c.key.startsWith('tip_')
                              ? Icons.tips_and_updates_outlined
                              : Icons.check_circle_rounded,
                        CheckLevel.warn => Icons.error_outline_rounded,
                        CheckLevel.error => Icons.cancel_rounded,
                      },
                      size: 20,
                      color: switch (c.level) {
                        CheckLevel.ok => pal.green,
                        CheckLevel.warn => pal.muted,
                        CheckLevel.error => pal.red,
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t(c.key, c.args),
                        style: TextStyle(color: pal.text, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                t('specs_note'),
                style: TextStyle(color: pal.muted, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotCard extends StatelessWidget {
  final Slot slot;
  final eng.Product? part;
  const _SlotCard({required this.slot, required this.part});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final p = part;
    final price = p == null ? null : cheapest(p);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.card,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _pickPart(context, slot),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 52,
                  child: p == null
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            categoryIcon(_slotCat[slot]!),
                            color: pal.green,
                          ),
                        )
                      : _partImage(p, _slotCat[slot]!),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t(_slotKey[slot]!),
                        style: TextStyle(color: pal.muted, fontSize: 12),
                      ),
                      Text(
                        p?.name ?? t('choose_part'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p == null ? pal.green : pal.text,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (price != null)
                  Text(
                    formatEgp(price),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: pal.text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )
                else
                  Icon(Icons.add_circle_outline, color: pal.green),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _pickPart(BuildContext context, Slot slot) {
  HapticFeedback.selectionClick();
  final options = buildState.options(slot);
  showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: kSheetMotion,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (ctx, scroll) {
        final pal = palette(ctx);
        final current = buildState.parts[slot];
        return CustomScrollView(
          controller: scroll,
          physics: kScroll,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        t(_slotKey[slot]!),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: pal.text,
                        ),
                      ),
                    ),
                    if (current != null)
                      TextButton.icon(
                        onPressed: () {
                          buildState.remove(slot);
                          Navigator.pop(ctx);
                        },
                        icon: const Icon(Icons.close),
                        label: Text(t('remove')),
                      ),
                  ],
                ),
              ),
            ),
            if (options.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.all(20),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    t('no_parts', {'cat': t(_slotKey[slot]!)}),
                    style: TextStyle(color: pal.muted),
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                12,
                0,
                12,
                16 + MediaQuery.viewPaddingOf(ctx).bottom,
              ),
              sliver: SliverList.builder(
                itemCount: options.length,
                itemBuilder: (_, i) {
                  final p = options[i];
                  final ok = buildState.fits(slot, p);
                  return Opacity(
                    opacity: ok ? 1 : 0.45,
                    child: ListTile(
                      selected: current?.id == p.id,
                      leading: SizedBox.square(
                        dimension: 44,
                        child: _partImage(p, _slotCat[slot]!),
                      ),
                      title: Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: ok
                          ? Text(storesLabel(p.available.length))
                          : Text(
                              t('incompatible'),
                              style: TextStyle(color: pal.red),
                            ),
                      trailing: Text(
                        formatEgp(cheapest(p)!),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        buildState.pick(slot, p);
                        Navigator.pop(ctx);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _CartCard extends StatelessWidget {
  const _CartCard();

  // Listens itself: as a const child it is not rebuilt when the parent rebuilds.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([appState, buildState]),
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final pal = palette(context);
    final hasParts = buildState.parts.isNotEmpty;
    final r = hasParts ? buildState.cart : const CartResult(null, null);
    Widget plan(
      String title,
      CartPlan p, {
      bool highlight = false,
    }) => Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? pal.sage.withValues(alpha: 0.35) : pal.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlight ? pal.green : pal.muted.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: pal.text,
                  ),
                ),
              ),
              AnimatedEgp(
                p.total,
                format: formatEgp,
                style: TextStyle(fontWeight: FontWeight.w800, color: pal.text),
              ),
            ],
          ),
          for (final e in p.perStore.entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${e.key} · ${p.pick.values.where((o) => o.store == e.key).length}×',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: pal.muted, fontSize: 12),
                    ),
                  ),
                  Text(
                    formatEgp(e.value),
                    style: TextStyle(color: pal.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('cart_title'),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: pal.text,
            ),
          ),
          const SizedBox(height: 10),
          Text(t('pay_with'), style: TextStyle(color: pal.muted, fontSize: 12)),
          const SizedBox(height: 6),
          const PayWithRow(),
          const SizedBox(height: 10),
          Text(t('region'), style: TextStyle(color: pal.muted, fontSize: 12)),
          const SizedBox(height: 6),
          const RegionRow(),
          const SizedBox(height: 6),
          if (!hasParts)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(t('cart_empty'), style: TextStyle(color: pal.muted)),
            )
          else if (r.split == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                t('cart_unavailable'),
                style: TextStyle(color: pal.muted),
              ),
            )
          else ...[
            if (r.saved > 0)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: pal.green,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.savings_outlined,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t('you_save', {'n': formatEgp(r.saved)}),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (r.single != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  t('single_best'),
                  style: TextStyle(
                    color: pal.green,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (r.split!.stores.length > 1)
              plan(
                t('split_stores', {'n': '${r.split!.stores.length}'}),
                r.split!,
                highlight: r.saved > 0,
              ),
            if (r.single != null)
              plan(
                t('single_store', {'store': r.single!.stores.first}),
                r.single!,
                highlight: r.saved == 0,
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(t('no_single'), style: TextStyle(color: pal.muted)),
              ),
          ],
        ],
      ),
    );
  }
}

/// Opens the AI builder chat: describe the PC, the AI fills this builder.
class _AiBuildButton extends StatelessWidget {
  const _AiBuildButton();

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return BouncyTap(
      scale: 0.97,
      onTap: () => showAssistant(context, builderChat),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            colors: [pal.chip, pal.deep],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            const AiOrb(size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('ai_build_btn'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    t('ai_bsug_1'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}
