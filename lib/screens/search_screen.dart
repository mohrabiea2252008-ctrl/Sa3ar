import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/adaptive.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/lang_toggle.dart';
import '../widgets/pill_chip.dart';
import '../widgets/sort_filter.dart';
import '../widgets/sync_bar.dart';
import '../widgets/price_truth.dart';
import '../widgets/product_actions.dart';
import '../widgets/product_card.dart';
import '../widgets/search_box.dart';
import '../widgets/product_detail.dart' show kScroll, Stagger, openProduct;
import '../widgets/home_hero.dart';
import '../widgets/theme_menu.dart';
import '../widgets/toast.dart';
import '../widgets/delivery_locator.dart';
import '../widgets/keep_place.dart';
import '../widgets/near_store.dart';
import 'assistant_screen.dart';
import 'scanner_screen.dart';
import 'unlock_screen.dart' show BioLockButton;

class SearchScreen extends StatefulWidget {
  final VoidCallback onSeeAll;
  final ValueChanged<int>? onTab; // switch bottom tab (quick actions)
  const SearchScreen({super.key, required this.onSeeAll, this.onTab});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with KeepPlace<SearchScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    try {
      await signOutCloud();
    } catch (_) {} // offline: the local session still ends
    if (!mounted) return;
    appState.signOut();
    Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  Future<void> _toggleDemo() async {
    final on = !appState.demo;
    try {
      await appState.setDemo(on);
    } catch (_) {
      return; // stays live
    }
    if (!mounted) return;
    final at = appState.demoAt;
    toast(
      context,
      t(on ? 'demo_on' : 'demo_off', {
        'd': at == null ? '' : '${at.day}/${at.month}/${at.year}',
      }),
      icon: on ? Icons.inventory_2_outlined : Icons.wifi_rounded,
    );
  }

  Future<void> _openScanner() async {
    final q = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScannerScreen()));
    if (q != null && q.isNotEmpty && mounted) {
      _search.text = q;
      appState.rememberSearch(q);
      appState.searchOnline(q);
    }
  }

  Widget _cat(ProductCategory c, String label) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: PillChip(
        label: label,
        count: '${appState.countFor(c)}',
        selected: appState.category == c,
        onTap: () => appState.setCategory(c),
      ),
    );
  }

  /// Omar's product row: accent price, badge beside the store, own hero tag
  /// (so it never clashes with the Deals tab's tiles).
  Widget _row(BuildContext ctx, Product item, int i) {
    final p = palette(ctx);
    final badge = DiscountBadge.of(item);
    final tag = 'search_${item.id}_$i';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: BouncyTap(
        onTap: () => openProduct(ctx, item, heroTag: tag),
        onLongPress: () => showProductActions(ctx, item),
        child: RepaintBoundary(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: cardDecoration(ctx, r: 18),
            child: LayoutBuilder(
              builder: (_, box) => withBestPrice(
                item,
                Row(
                  children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: ProductImage.of(item, heroTag: tag),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 6),
                          // Wrap, not Row: on narrow phones the badge (up to 148 wide)
                          // drops below the store instead of overflowing or losing its %.
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                [item.store, ?staleText(item)].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.muted, fontSize: 12),
                              ),
                              ?badge,
                            ],
                          ),
                          DealTrust(item),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    PriceColumn(item, row: box.maxWidth, color: p.green),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      // Store discounts and drops the app recorded itself, biggest first.
      final all = appState.filteredProducts;
      final deals = appState.hotDeals;

      final top = appState.topDeals;
      // First launch, or a search the stores have not answered yet.
      final waiting =
          appState.isLoading || (appState.searchingOnline && !appState.demo);

      return RefreshIndicator(
        onRefresh: () => appState.refresh(force: true),
        child: Scrollbar(
          child: CustomScrollView(
            physics: kScroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                // Built whole, not lazily: after a turn any of these blocks can be found
                // and brought back to where it was.
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            // Hidden: hold the header for 3 seconds before a talk.
                            child: _HoldThree(
                              onHeld: _toggleDemo,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t('todays_prices'),
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w600,
                                      color: p.text,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      LiveDot(
                                        live: appState.busy,
                                        saved: appState.demo,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          appState.statusLine,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.muted,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const ThemeMenu(),
                          const SizedBox(width: 4),
                          const LangToggle(),
                          const SizedBox(width: 4),
                          // Accounts only: a guest has nothing to lock.
                          if (cloudUser != null) const BioLockButton(),
                          IconButton(
                            tooltip: t('logout'),
                            onPressed: _logout,
                            icon: Icon(
                              Icons.logout_rounded,
                              color: p.muted,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      // Omar's timing: later indices enter as the portal intro clears.
                      Stagger(
                        index: 4,
                        child: BalanceHeader(
                          tracked: appState.products.length,
                          drops: top.length,
                          stores: appState.storesWorking,
                          onDrops: widget.onSeeAll,
                        ),
                      ),
                      if (top.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        block(
                          'deals',
                          'page',
                          Stagger(index: 5, child: DealStack(deals: top)),
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: Text(
                            t('swipe_hint'),
                            style: TextStyle(color: p.muted, fontSize: 11),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      block(
                        'actions',
                        'page',
                        Stagger(
                          index: 6,
                          child: QuickActions(
                            actions: [
                              (
                                Icons.document_scanner_outlined,
                                t('scan'),
                                _openScanner,
                              ),
                              (
                                Icons.forum_outlined,
                                t('ask_ai'),
                                () => showAssistant(ctx, shopChat),
                              ),
                              (
                                Icons.memory_outlined,
                                t('qa_build'),
                                () => widget.onTab?.call(1),
                              ),
                              (
                                Icons.sell_outlined,
                                t('qa_deals'),
                                widget.onSeeAll,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Stagger(index: 7, child: DeliveryLocator()),
                      const SizedBox(height: 16),
                      block(
                        'near',
                        'page',
                        const Stagger(index: 8, child: NearStoreCard()),
                      ),
                      const SizedBox(height: 24),
                      block(
                        'search',
                        'page',
                        SearchBox(controller: _search, onScan: _openScanner),
                      ),
                      const SyncBar(),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 40,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          physics: const ClampingScrollPhysics(),
                          children: [
                            for (final (c, key) in const [
                              (ProductCategory.all, 'cat_all'),
                              (ProductCategory.laptop, 'cat_laptops'),
                              (ProductCategory.prebuilt, 'cat_prebuilt'),
                              (ProductCategory.gpu, 'cat_gpu'),
                              (ProductCategory.cpu, 'cat_cpu'),
                              (ProductCategory.ram, 'cat_ram'),
                              (ProductCategory.monitor, 'cat_monitor'),
                              (ProductCategory.tv, 'cat_tv'),
                              (ProductCategory.phone, 'cat_phone'),
                              (ProductCategory.digital, 'cat_digital'),
                              (ProductCategory.motherboard, 'cat_motherboard'),
                              (ProductCategory.psu, 'cat_psu'),
                              (ProductCategory.pcCase, 'cat_case'),
                              (ProductCategory.cooler, 'cat_cooler'),
                              (ProductCategory.storage, 'cat_storage'),
                            ])
                              _cat(c, t(key)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        t('pay_with'),
                        style: TextStyle(color: p.muted, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      block('pay', 'page', const PayWithRow()),
                      const SizedBox(height: 32),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              t('hot_deals'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: widget.onSeeAll,
                            child: Text(t('see_all')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (deals.isEmpty && appState.isLoading)
                        const SkeletonTile()
                      else if (deals.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            t('no_deals'),
                            style: TextStyle(color: p.muted),
                          ),
                        )
                      else
                        SizedBox(
                          height: HotDealCard.rowHeight(ctx),
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            physics: const ClampingScrollPhysics(),
                            itemCount: deals.length,
                            itemBuilder: (_, i) => HotDealCard(p: deals[i]),
                          ),
                        ),
                      const SizedBox(height: 32),
                      Text.rich(
                        TextSpan(
                          text: t('all_products'),
                          children: [
                            TextSpan(
                              text: '  ${all.length}',
                              style: TextStyle(
                                color: p.muted,
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Sort (cheapest, most expensive, popular...) and price range.
                      block('sort', 'page', const SortChips()),
                      const SizedBox(height: 12),
                      if (all.isEmpty && !waiting)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            t('no_results'),
                            style: TextStyle(color: p.muted),
                          ),
                        ),
                      if (all.isEmpty &&
                          !appState.isLoading &&
                          appState.narrowed)
                        const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ClearAllFilters(),
                        ),
                    ],
                  ),
                ),
              ),
              // Built lazily: only rows on screen exist, so hundreds of products scroll smoothly.
              // Bottom 100 clears the floating nav.
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                // Landscape: two results per row.
                sliver: TwoUpSliverList(
                  // No prices yet: skeletons until the first store answers (never sample data).
                  itemCount: all.isEmpty && waiting ? 6 : all.length,
                  itemBuilder: (ctx, i) => all.isEmpty
                      ? const SkeletonTile()
                      : i < 6
                      ? Stagger(index: i, child: _row(ctx, all[i], i))
                      : _row(ctx, all[i], i),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// Runs [onHeld] after a 3-second press on [child]. A shorter press does nothing.
class _HoldThree extends StatelessWidget {
  final VoidCallback onHeld;
  final Widget child;
  const _HoldThree({required this.onHeld, required this.child});

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true, // a presenter's switch, not part of the page
    gestures: {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: const Duration(seconds: 3),
            ),
            (r) => r.onLongPress = () {
              HapticFeedback.mediumImpact();
              onHeld();
            },
          ),
    },
    child: child,
  );
}
