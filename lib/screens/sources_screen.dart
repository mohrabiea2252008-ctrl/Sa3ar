import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/near_store.dart';
import '../widgets/stat_card.dart';

class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  Future<void> _refresh() => appState.refresh(force: true);

  Future<void> _addStore() async {
    final r = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _AddStoreDialog(),
    );
    if (r == null || !mounted) return;

    final err = await appState.addStore(r.$1, r.$2);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(err ?? t('store_added'))));
  }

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
                  Navigator.pop(ctx);
                  _editFees(s);
                },
              ),
              if (s.custom)
                ListTile(
                  leading: Icon(Icons.delete_outline, color: palette(ctx).red),
                  title: Text(t('remove_store')),
                  onTap: () {
                    appState.removeStore(s);
                    Navigator.pop(ctx);
                  },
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
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text(
              t('live_sources'),
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
            Text(t('live_prices'), style: TextStyle(color: p.muted)),
            const SizedBox(height: 16),
            // Where to buy in person: nearest tech area and each chain's branches.
            const NearStoreCard(),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: StatCard(
                    value: '${appState.storesWorking}',
                    label: t('stores_working'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatCard(
                    value: '${appState.offerCount}',
                    label: t('offers'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatCard(
                    value: '${appState.hiddenOutOfStock}',
                    label: t('out_of_stock_hidden'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Sync banner: how many stores answered, when, and a sync-everything button.
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              decoration: cardDecoration(context),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('sync_summary', {
                            'n': '${appState.storesUpdated}',
                            'total': '${appState.storeTotal}',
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
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: appState.refreshing ? null : _refresh,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.sage.withValues(alpha: 0.5),
                      foregroundColor: p.text,
                      minimumSize: const Size(0, 44),
                      shape: const StadiumBorder(),
                    ),
                    icon: appState.refreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded),
                    label: Text(
                      appState.refreshing ? t('refreshing') : t('sync_all'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 54,
              child: OutlinedButton.icon(
                onPressed: _addStore,
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.green,
                  side: BorderSide(color: p.muted),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.add_business_outlined),
                label: Text(t('add_store')),
              ),
            ),
            const SizedBox(height: 16),
            for (final s in stores)
              _SourceCard(store: s, onOptions: () => _storeOptions(s)),
          ],
        ),
      );
    });
  }
}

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
            tooltip: t('remove_store'),
            onPressed: onOptions,
            icon: Icon(Icons.tune, color: p.green),
          ),
        ],
      ),
    );
  }
}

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
            decoration: InputDecoration(labelText: t('ship_fee')),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _free,
            keyboardType: TextInputType.number,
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
            (double.tryParse(_ship.text) ?? widget.ship)
                .clamp(0, 100000)
                .toDouble(),
            (double.tryParse(_free.text) ?? widget.freeOver)
                .clamp(0, 10000000)
                .toDouble(),
          )),
          child: Text(t('save')),
        ),
      ],
    );
  }
}
