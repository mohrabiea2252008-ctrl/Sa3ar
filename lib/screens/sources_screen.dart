// Part: #omar-and-jo
// The Sources tab: every store, how many offers it gave, why it failed, and its
// delivery fee. Users can add their own store here.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/app_state.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/adaptive.dart';
import '../widgets/motion.dart';
import '../widgets/near_store.dart';
import '../widgets/stat_card.dart';
import '../widgets/toast.dart';

/// The Sources tab: every store and how its last sync went.
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  /// Syncs every store now.
  Future<void> _refresh() => appState.refresh(force: true);

  /// Asks for a name and a link, then adds the store.
  Future<void> _addStore() async {
    final r = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _AddStoreDialog(),
    );
    if (r == null || !mounted) return;

    final err = await appState.addStore(r.$1, r.$2);
    if (!mounted) return;
    toast(
      context,
      err ?? t('store_added'),
      icon: err == null
          ? Icons.check_circle_rounded
          : Icons.info_outline_rounded,
    );
  }

  /// Opens the menu of one store: edit its fees, or remove it if the user added
  /// it.
  void _storeOptions(StoreSource s) {
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: kSheetMotion,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.local_shipping_outlined,
                  color: palette(ctx).green,
                ),
                title: Text(t('edit_fees')),
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.pop(ctx);
                  _editFees(s);
                },
              ),
              if (s.custom)
                HoldToConfirm(
                  semanticLabel: t('remove_store'),
                  onTapHint: () => toast(
                    context,
                    t('hold_to_remove'),
                    icon: Icons.touch_app_outlined,
                  ),
                  onConfirmed: () {
                    appState.removeStore(s);
                    Navigator.pop(ctx);
                  },
                  builder: (c, v) => Stack(
                    children: [
                      Positioned.fill(
                        child: FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: v,
                          child: ColoredBox(
                            color: palette(c).red.withValues(alpha: 0.18),
                          ),
                        ),
                      ),
                      ListTile(
                        leading: Icon(
                          Icons.delete_outline,
                          color: palette(c).red,
                        ),
                        title: Text(t('remove_store')),
                        subtitle: Text(t('hold_to_remove')),
                      ),
                    ],
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.close),
                title: Text(t('cancel')),
                onTap: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lets the user type a store's real delivery fee.
  Future<void> _editFees(StoreSource s) async {
    final cur = appState.feesFor(s.name);
    final r = await showDialog<(double, double)>(
      context: context,
      builder: (_) => _FeesDialog(ship: cur.$1, freeOver: cur.$2),
    );
    if (r != null) await appState.setStoreFees(s.name, r.$1, r.$2);
  }

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final stores = appState.stores;

      return RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              sliver: SliverList.list(
                children: [
                  Text(
                    t('live_sources'),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                  Text(
                    t(appState.demo ? 'saved_prices' : 'live_prices'),
                    style: TextStyle(color: p.muted),
                  ),
                  const SizedBox(height: 16),
                  // Where to buy in person: nearest tech area and each chain's branches.
                  const NearStoreCard(),
                  const SizedBox(height: 16),
                  // Sideways the numbers and the sync card share one row.
                  if (isLandscape(ctx) && !isNarrow(ctx))
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _stats()),
                        const SizedBox(width: 12),
                        Expanded(child: _syncCard(ctx)),
                      ],
                    )
                  else ...[
                    _stats(),
                    const SizedBox(height: 16),
                    _syncCard(ctx),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              sliver: TwoUpSliverList(
                itemCount: stores.length,
                itemBuilder: (_, i) => _SourceCard(
                  store: stores[i],
                  onOptions: () => _storeOptions(stores[i]),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  /// The three numbers at the top.
  Widget _stats() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, (value, key)) in [
        (appState.storesWorking, 'stores_working'),
        (appState.offerCount, 'offers'),
        (appState.hiddenOutOfStock, 'out_of_stock_hidden'),
      ].indexed) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: StatCard(value: '$value', label: t(key)),
        ),
      ],
    ],
  );

  /// How many stores answered, when, a sync-everything button, and "add a store".
  Widget _syncCard(BuildContext context) {
    final p = palette(context);
    final total = appState.storeTotal;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('sync_summary', {
              'n': '${appState.storesUpdated}',
              'total': '$total',
            }),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: p.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            appState.statusLine,
            style: TextStyle(color: p.muted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Becomes its own progress bar: one step per store that finished.
              ProgressButton(
                progress: appState.syncProgress,
                onPressed: appState.refreshing ? null : _refresh,
                color: p.sage.withValues(alpha: 0.75),
                track: p.sage.withValues(alpha: 0.25),
                fg: p.text,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sync_rounded),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        appState.refreshing
                            ? t('sync_progress', {
                                'n':
                                    '${((appState.syncProgress ?? 0) * total).round()}',
                                'total': '$total',
                              })
                            : t('sync_all'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _addStore,
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.green,
                  side: BorderSide(color: p.muted),
                  minimumSize: const Size(0, 44),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.add_business_outlined),
                label: Text(t('add_store')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One store card.
class _SourceCard extends StatelessWidget {
  final StoreSource store;
  final VoidCallback onOptions;

  const _SourceCard({required this.store, required this.onOptions});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final state = appState.status[store.name]?.state;
    final busy = appState.syncing.contains(store.name) || state == 'running';
    // A green check only for a store that actually answered with prices.
    final (mark, markColor) = switch (state) {
      'ok' => (Icons.check_circle, p.green),
      'error' || 'no data' => (Icons.error_outline_rounded, p.muted),
      _ => (Icons.radio_button_unchecked, p.muted),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context),
      child: Row(
        children: [
          Icon(mark, color: markColor, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 4),
                if (store.issue.isNotEmpty) ...[
                  _IssueBadge(store.issue),
                  const SizedBox(height: 4),
                ],
                Text(
                  store.details,
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  store.delivery,
                  style: TextStyle(color: p.green, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: t('refresh_store'),
            color: p.green,
            onPressed: busy ? null : () => appState.refreshStore(store.name),
            icon: busy
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.green,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: t('store_options'),
            onPressed: onOptions,
            icon: Icon(Icons.tune, color: p.green),
          ),
        ],
      ),
    );
  }
}

/// Why a store gave no prices: "Timed out", "Store blocked the request"...
class _IssueBadge extends StatelessWidget {
  final String text;
  const _IssueBadge(this.text);

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.red.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: p.red,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The box that asks for a new store.
class _AddStoreDialog extends StatefulWidget {
  const _AddStoreDialog();

  @override
  State<_AddStoreDialog> createState() => _AddStoreDialogState();
}

class _AddStoreDialogState extends State<_AddStoreDialog> {
  final _controller = TextEditingController();
  final _url = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t('add_store_title')),
      scrollable: true, // keyboard + small screen: scroll instead of overflow
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(labelText: t('store_name')),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: t('store_url')),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, (_controller.text, _url.text)),
          child: Text(t('add')),
        ),
      ],
    );
  }
}

/// The box that asks for delivery fees.
class _FeesDialog extends StatefulWidget {
  final double ship, freeOver;
  const _FeesDialog({required this.ship, required this.freeOver});

  @override
  State<_FeesDialog> createState() => _FeesDialogState();
}

class _FeesDialogState extends State<_FeesDialog> {
  late final _ship = TextEditingController(text: '${widget.ship.round()}');
  late final _free = TextEditingController(text: '${widget.freeOver.round()}');

  @override
  void dispose() {
    _ship.dispose();
    _free.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t('edit_fees')),
      scrollable: true, // keyboard + small screen: scroll instead of overflow
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _ship,
            keyboardType: TextInputType.number,
            inputFormatters: [latinDigitsInput],
            decoration: InputDecoration(labelText: t('ship_fee')),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _free,
            keyboardType: TextInputType.number,
            inputFormatters: [latinDigitsInput],
            decoration: InputDecoration(labelText: t('free_over')),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            (double.tryParse(_ship.text.replaceAll(',', '')) ?? widget.ship)
                .clamp(0, 100000)
                .toDouble(),
            (double.tryParse(_free.text.replaceAll(',', '')) ?? widget.freeOver)
                .clamp(0, 10000000)
                .toDouble(),
          )),
          child: Text(t('save')),
        ),
      ],
    );
  }
}
