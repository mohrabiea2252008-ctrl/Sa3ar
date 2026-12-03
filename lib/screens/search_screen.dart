import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/app_state.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/lang_toggle.dart';
import '../widgets/pill_chip.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart' show kScroll;
import '../widgets/stat_card.dart';
import '../widgets/theme_menu.dart';

class SearchScreen extends StatefulWidget {
  final VoidCallback onSeeAll;
  const SearchScreen({super.key, required this.onSeeAll});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with SingleTickerProviderStateMixin {
  final _search = TextEditingController();
  late final AnimationController _pulseCtrl;
  Timer? _hintTimer;
  int _hintIndex = 0;

  final List<String> _smartHintsEn = [
    'Search RTX 4060 or Ryzen 7...',
    'Compare Gaming Laptops...',
    'Find cheapest DDR5 RAM...',
    'Track Prebuilt PC deals...',
  ];

  final List<String> _smartHintsAr = [
    '\u0627\u0628\u062d\u062b \u0639\u0646 RTX 4060 \u0623\u0648 Ryzen 7...',
    '\u0642\u0627\u0631\u0646 \u0623\u0633\u0639\u0627\u0631 \u0627\u0644\u0644\u0627\u0628\u062a\u0648\u0628...',
    '\u0627\u0643\u062a\u0634\u0641 \u0623\u0631\u062e\u0635 \u0631\u0627\u0645\u0627\u062a DDR5...',
    '\u062a\u0627\u0628\u0639 \u0639\u0631\u0648\u0636 \u0627\u0644\u0643\u0645\u0628\u064a\u0648\u062a\u0631 \u0627\u0644\u062c\u0627\u0647\u0632...',
  ];

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);

    _hintTimer = Timer.periodic(const Duration(milliseconds: 2800), (_) {
      if (mounted && _search.text.isEmpty) {
        setState(() => _hintIndex = (_hintIndex + 1) % _smartHintsEn.length);
      }
    });
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _pulseCtrl.dispose();
    _search.dispose();
    super.dispose();
  }

  String _getGreetingTitle(bool isAr) {
    final user = Firebase.apps.isEmpty
        ? null
        : FirebaseAuth.instance.currentUser;
    if (user != null &&
        user.displayName != null &&
        user.displayName!.trim().isNotEmpty) {
      final firstName = user.displayName!.trim().split(' ').first;
      return isAr
          ? '\u0623\u0647\u0644\u0627\u064b\u060c $firstName'
          : 'Hey, $firstName';
    }
    return isAr
        ? '\u0627\u0642\u062a\u0646\u0635 \u0623\u0641\u0636\u0644 \u0633\u0639\u0631'
        : 'Hunt Smart';
  }

  Future<void> _logout() async {
    HapticFeedback.lightImpact();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    if (Firebase.apps.isNotEmpty) await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    appState.signOut();
    Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  Widget _cat(ProductCategory c, String label, IconData icon) {
    final n = c == ProductCategory.all
        ? appState.products.length
        : appState.products.where((x) => x.category == c).length;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: PillChip(
        label: label,
        icon: icon,
        count: '$n',
        selected: appState.category == c,
        onTap: () => appState.setCategory(c),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final isAr = appLocale.value.languageCode == 'ar';
      final hints = isAr ? _smartHintsAr : _smartHintsEn;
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
                                _getGreetingTitle(isAr),
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                  color: p.text,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  FadeTransition(
                                    opacity: Tween<double>(
                                      begin: 0.3,
                                      end: 1.0,
                                    ).animate(_pulseCtrl),
                                    child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: p.green,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: p.green.withValues(
                                              alpha: 0.6,
                                            ),
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      appState.statusLine,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: p.muted,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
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
                            color: p.green,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    GestureDetector(
                      onTap: widget.onSeeAll,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              p.green.withValues(alpha: 0.16),
                              p.green.withValues(alpha: 0.05),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: p.green.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.bolt_rounded, color: p.green, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t('drops_active', {'n': '${deals.length}'}),
                                style: TextStyle(
                                  color: p.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              color: p.green,
                              size: 14,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      height: 60,
                      padding: const EdgeInsetsDirectional.only(
                        start: 20,
                        end: 6,
                      ),
                      decoration: cardDecoration(ctx, r: 30),
                      child: Row(
                        children: [
                          Expanded(
                            child: Stack(
                              alignment: AlignmentDirectional.centerStart,
                              children: [
                                if (_search.text.isEmpty)
                                  IgnorePointer(
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 400,
                                      ),
                                      transitionBuilder: (child, anim) =>
                                          FadeTransition(
                                            opacity: anim,
                                            child: SlideTransition(
                                              position: Tween<Offset>(
                                                begin: const Offset(0, 0.25),
                                                end: Offset.zero,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                          ),
                                      child: Text(
                                        hints[_hintIndex],
                                        key: ValueKey('$isAr-$_hintIndex'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.muted.withValues(alpha: 0.7),
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                TextField(
                                  controller: _search,
                                  onChanged: (val) {
                                    setState(() {});
                                    appState.setQuery(val);
                                  },
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (val) =>
                                      appState.searchOnline(val),
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                  ),
                                ),
                              ],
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
                          InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              FocusScope.of(ctx).unfocus();
                              appState.setQuery(_search.text);
                              appState.searchOnline(_search.text);
                            },
                            child: CircleAvatar(
                              radius: 24,
                              backgroundColor: p.chip,
                              child: Icon(
                                Icons.search_rounded,
                                color: p.chipText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (appState.busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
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
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        physics: const ClampingScrollPhysics(),
                        children: [
                          _cat(ProductCategory.all, t('cat_all'), Icons.apps),
                          _cat(
                            ProductCategory.laptop,
                            t('cat_laptops'),
                            Icons.laptop_mac,
                          ),
                          _cat(
                            ProductCategory.prebuilt,
                            t('cat_prebuilt'),
                            Icons.desktop_windows,
                          ),
                          _cat(
                            ProductCategory.gpu,
                            t('cat_gpu'),
                            Icons.developer_board,
                          ),
                          _cat(ProductCategory.cpu, t('cat_cpu'), Icons.memory),
                          _cat(
                            ProductCategory.ram,
                            t('cat_ram'),
                            Icons.sd_storage,
                          ),
                          _cat(
                            ProductCategory.monitor,
                            t('cat_monitor'),
                            Icons.monitor,
                          ),
                          _cat(ProductCategory.tv, t('cat_tv'), Icons.tv),
                          _cat(
                            ProductCategory.digital,
                            t('cat_digital'),
                            Icons.card_giftcard,
                          ),
                          for (final (c, key) in const [
                            (ProductCategory.motherboard, 'cat_motherboard'),
                            (ProductCategory.psu, 'cat_psu'),
                            (ProductCategory.pcCase, 'cat_case'),
                            (ProductCategory.cooler, 'cat_cooler'),
                            (ProductCategory.storage, 'cat_storage'),
                          ])
                            _cat(c, t(key), categoryIcon(c)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(t('pay_with'), style: TextStyle(color: p.muted)),
                    const SizedBox(height: 8),
                    const PayWithRow(),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: StatCard(
                            icon: Icons.inventory_2_outlined,
                            badge: t('live'),
                            value: '${appState.products.length}',
                            label: t('products_tracked'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: StatCard(
                            icon: Icons.storefront_outlined,
                            badge: t('offers_badge', {
                              'n': '${appState.offerCount}',
                            }),
                            value: '${appState.storesWorking}',
                            label: t('stores_compared'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Icon(Icons.local_fire_department, color: p.red),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t('hot_deals'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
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
                              fontWeight: FontWeight.w700,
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
                    const SizedBox(height: 24),
                    Text(
                      '${t('all_products')} (${all.length})',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              // Built lazily: only rows on screen exist, so hundreds of products scroll smoothly.
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                sliver: SliverList.builder(
                  // No prices yet: skeletons until the first store answers (never sample data).
                  itemCount: all.isEmpty && appState.isLoading ? 6 : all.length,
                  itemBuilder: (_, i) => all.isEmpty
                      ? const SkeletonTile()
                      : ProductTile(p: all[i]),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
