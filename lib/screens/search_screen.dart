import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/lang_toggle.dart';
import '../widgets/pill_chip.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart' show kScroll, Stagger, openProduct;
import '../widgets/home_hero.dart';
import '../widgets/theme_menu.dart';
import '../widgets/delivery_locator.dart';
import '../widgets/near_store.dart';
import 'assistant_screen.dart';
import 'scanner_screen.dart';

class SearchScreen extends StatefulWidget {
  final VoidCallback onSeeAll;
  final ValueChanged<int>? onTab; // switch bottom tab (quick actions)
  const SearchScreen({super.key, required this.onSeeAll, this.onTab});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    HapticFeedback.lightImpact();
    try {
      await signOutCloud();
    } catch (_) {} // offline: the local session still ends
    if (!mounted) return;
    appState.signOut();
    Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  Future<void> _openScanner() async {
    final q = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScannerScreen()));
    if (q != null && q.isNotEmpty && mounted) {
      _search.text = q;
      setState(() {});
      appState.searchOnline(q);
    }
  }

  Widget _cat(ProductCategory c, String label) {
    final n = c == ProductCategory.all
        ? appState.products.length
        : appState.products.where((x) => x.category == c).length;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: PillChip(
        label: label,
        count: '$n',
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
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: cardDecoration(ctx, r: 18),
          child: Row(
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
                          item.store,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                        ?badge,
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    item.price,
                    style: TextStyle(
                      color: p.green,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (item.oldPrice != null)
                    Text(
                      item.oldPrice!,
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 11,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final isAr = appLocale.value.languageCode == 'ar';
      // Store discounts and drops the app recorded itself, biggest first.
      final all = appState.filteredProducts;
      final deals = all.where((x) => x.dealPct > 0).toList()
        ..sort((a, b) => b.dealPct.compareTo(a.dealPct));

      return RefreshIndicator(
        onRefresh: () => appState.refresh(force: true),
        child: Scrollbar(
          child: CustomScrollView(
            physics: kScroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAr ? 'أسعار النهارده' : "Today's prices",
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                  color: p.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  LiveDot(live: appState.busy),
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
                        const ThemeMenu(),
                        const SizedBox(width: 4),
                        const LangToggle(),
                        const SizedBox(width: 4),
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
                        drops: deals.length,
                        stores: appState.storesWorking,
                        onDrops: widget.onSeeAll,
                      ),
                    ),
                    if (deals.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Stagger(index: 5, child: DealStack(deals: deals)),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          t('swipe_hint'),
                          style: TextStyle(color: p.muted, fontSize: 11),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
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
                    const SizedBox(height: 16),
                    const Stagger(index: 7, child: DeliveryLocator()),
                    const SizedBox(height: 16),
                    const Stagger(index: 8, child: NearStoreCard()),
                    const SizedBox(height: 24),
                    Container(
                      height: 56,
                      padding: const EdgeInsetsDirectional.only(
                        start: 16,
                        end: 4,
                      ),
                      decoration: cardDecoration(ctx, r: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _search,
                              onChanged: (val) {
                                setState(() {});
                                appState.setQuery(val);
                              },
                              textInputAction: TextInputAction.search,
                              onSubmitted: (val) {
                                if (val.trim().isNotEmpty) {
                                  appState.searchOnline(val.trim());
                                }
                              },
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: t('search_hint'),
                                hintStyle: TextStyle(
                                  color: p.muted,
                                  fontSize: 14,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: p.muted,
                                ),
                              ),
                            ),
                          ),
                          if (_search.text.isNotEmpty)
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color: p.muted,
                                size: 20,
                              ),
                              onPressed: () {
                                _search.clear();
                                setState(() {});
                                appState.setQuery('');
                              },
                            ),
                          IconButton(
                            tooltip: t('scan'),
                            onPressed: _openScanner,
                            icon: Icon(
                              Icons.document_scanner_outlined,
                              color: p.muted,
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              FocusScope.of(ctx).unfocus();
                              appState.setQuery(_search.text);
                              appState.searchOnline(_search.text);
                            },
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: p.chip,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              // Arrow, not a second magnifier: the field already has one.
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                semanticLabel: t('search'),
                                color: p.chipText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (appState.busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            color: p.green,
                          ),
                        ),
                      ),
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
                    const PayWithRow(),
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
                        GestureDetector(
                          onTap: widget.onSeeAll,
                          child: Text(
                            t('see_all'),
                            style: TextStyle(
                              color: p.green,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (deals.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          t(
                            appState.isLoading
                                ? 'loading_prices'
                                : 'no_results',
                          ),
                          style: TextStyle(color: p.muted),
                        ),
                      )
                    else
                      SizedBox(
                        height: 240,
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
                  ],
                ),
              ),
              // Built lazily: only rows on screen exist, so hundreds of products scroll smoothly.
              // Bottom 100 clears the floating nav.
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                sliver: SliverList.builder(
                  // No prices yet: skeletons until the first store answers (never sample data).
                  itemCount: all.isEmpty && appState.isLoading ? 6 : all.length,
                  itemBuilder: (ctx, i) =>
                      all.isEmpty ? const SkeletonTile() : _row(ctx, all[i], i),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
