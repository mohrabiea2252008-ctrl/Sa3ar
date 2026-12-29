// Part: #ahmed-only
// The frame around the five tabs. The bar is at the bottom upright and at the side
// when the phone is turned. It also offers fingerprint unlock after a real sign-in.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/strings.dart';
import '../screens/alerts_screen.dart';
import '../screens/builder_screen.dart';
import '../screens/deals_screen.dart';
import '../screens/search_screen.dart';
import '../screens/unlock_screen.dart' show offerBioLock;
import '../screens/sources_screen.dart';
import 'adaptive.dart';
import 'aurora.dart';
import 'ai_orb.dart';
import 'back_to_top.dart';
import 'bouncy_tap.dart';
import 'product_detail.dart' show openProduct;
import 'toast.dart';
import '../screens/compare_screen.dart';
import '../screens/assistant_screen.dart';

/// The frame around the five tabs. This is what `/home` opens.
/// Find: #responsive #ahmed-only
class AppScaffold extends StatefulWidget {
  const AppScaffold({super.key});

  @override
  State<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends State<AppScaffold> {
  static const _tabs = 5;
  // Opens on the tab the app was left on.
  late int _index = appState.tab.clamp(0, _tabs - 1);
  // One per tab: "tap the tab again to go to the top" needs to find that tab's list.
  final _scrolls = List.generate(_tabs, (_) => ScrollController());

  // Tabs opened so far. A tab is built the first time it is opened, then kept.
  late final _opened = {_index};

  // Turning the phone moves the pages between two layouts. The key moves the same
  // stack over, so every tab keeps its place and its typed text.
  final _pagesKey = GlobalKey();

  // Built once and kept in the stack, so each tab keeps its scroll position.
  late final _pages = [
    SearchScreen(onSeeAll: () => _selectTab(2), onTab: _selectTab),
    const BuilderScreen(),
    const DealsScreen(),
    const AlertsScreen(),
    const SourcesScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // First time in with a real account: offer fingerprint unlock once.
    appState.addListener(_news);
    if (cloudUser != null) {
      Future.delayed(const Duration(milliseconds: 1600), () {
        if (mounted) offerBioLock(context);
      });
    }
  }

  /// A tracked product came back, arrived or reached its target: say so once.
  void _news() {
    final n = appState.fresh;
    if (n == null) return;
    appState.fresh = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final (p, kind) = n;
      toast(
        context,
        t('news_$kind', {'name': p.name}),
        icon: Icons.notifications_active_rounded,
        action: (
          t('open'),
          () {
            final ctx = rootNav.currentContext ?? (mounted ? context : null);
            if (ctx != null) openProduct(ctx, p);
          },
        ),
      );
    });
  }

  @override
  void dispose() {
    appState.removeListener(_news);
    for (final c in _scrolls) {
      c.dispose();
    }
    super.dispose();
  }

  /// Tap on a tab: it is there on the next frame, from what is already loaded. The tab
  /// already open: back to the top of its list.
  /// Find: #navigation #ahmed-only
  void _selectTab(int i) {
    if (_index == i) {
      scrollToTop(_scrolls[i], still: MediaQuery.disableAnimationsOf(context));
      return;
    }
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus
        ?.unfocus(); // the keyboard belongs to the old tab
    setState(() {
      _index = i;
      _opened.add(i);
    });
    appState.setTab(i);
  }

  /// The five tabs with their icons.
  List<PillNavItem> get _items => [
    PillNavItem(Icons.search_outlined, Icons.search_rounded, t('search')),
    PillNavItem(Icons.memory_outlined, Icons.memory_rounded, t('build')),
    PillNavItem(Icons.sell_outlined, Icons.sell_rounded, t('deals')),
    PillNavItem(
      Icons.notifications_none_rounded,
      Icons.notifications_rounded,
      t('alerts'),
      badge: appState.alerts.length,
    ),
    PillNavItem(Icons.hub_outlined, Icons.hub_rounded, t('sources')),
  ];

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      // Landscape or 840+ wide: side rail instead of the bottom pill, the AI
      // button moves into the rail, and lists go two per row (TwoUpSliverList).
      final wide = useSideRail(ctx);
      final short = isShort(ctx);
      final showAi = _index > 1;
      final items = _items;
      final pages = IndexedStack(
        key: _pagesKey,
        index: _index,
        sizing: StackFit.expand,
        children: [
          for (var i = 0; i < _pages.length; i++)
            if (!_opened.contains(i))
              const SizedBox.shrink()
            else
              // Only the visible tab joins hero animations: Home and Deals show
              // the same product cards and tags.
              HeroMode(
                enabled: i == _index,
                // Hidden tabs keep their state, but their animations pause and they wait
                // with redrawing (see Reactive) until they are opened again.
                child: TickerMode(
                  enabled: i == _index,
                  child: RepaintBoundary(
                    // Room for the floating nav so the last row is not hidden under it.
                    child: MediaQuery.removePadding(
                      context: ctx,
                      removeBottom: !wide,
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: wide
                              ? 0
                              : 84 + MediaQuery.paddingOf(ctx).bottom,
                        ),
                        child: PrimaryScrollController(
                          controller: _scrolls[i],
                          child: BackToTop(child: _pages[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      );
      return _BackToHome(
        home: _index == 0,
        onBack: () => _selectTab(0),
        child: AuroraBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: SafeArea(
              bottom: false,
              child: _WithCompare(
                bottom: wide ? 12 : 88 + MediaQuery.paddingOf(ctx).bottom,
                beside: showAi && !wide
                    ? 74
                    : 0, // room for the round AI button
                child: wide
                    ? Row(
                        children: [
                          NavigationRail(
                            backgroundColor: Colors.transparent,
                            // The keyboard leaves less height than five tabs need.
                            scrollable: true,
                            selectedIndex: _index,
                            onDestinationSelected: _selectTab,
                            labelType: short
                                ? NavigationRailLabelType.selected
                                : NavigationRailLabelType.all,
                            groupAlignment: short ? 0 : -1,
                            trailing: showAi
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Semantics(
                                      button: true,
                                      label: t('ask_ai'),
                                      child: BouncyTap(
                                        onTap: () =>
                                            showAssistant(ctx, shopChat),
                                        child: AiOrb(size: short ? 40 : 48),
                                      ),
                                    ),
                                  )
                                : null,
                            destinations: [
                              for (final it in items)
                                NavigationRailDestination(
                                  icon: Badge(
                                    isLabelVisible: it.badge > 0,
                                    label: Text('${it.badge}'),
                                    child: Icon(it.icon),
                                  ),
                                  selectedIcon: Icon(it.selectedIcon),
                                  label: Text(it.label),
                                ),
                            ],
                          ),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isLandscape(ctx) ? 1100 : 760,
                                ),
                                child: pages,
                              ),
                            ),
                          ),
                        ],
                      )
                    : pages,
              ),
            ),
            // Home has Ask AI in its quick actions and the builder has its own button.
            floatingActionButton: !showAi || wide
                ? null
                : Semantics(
                    button: true,
                    label: t('ask_ai'),
                    child: BouncyTap(
                      onTap: () => showAssistant(ctx, shopChat),
                      child: const AiOrb(size: 58),
                    ),
                  ),
            bottomNavigationBar: wide
                ? null
                : PillNav(index: _index, onTap: _selectTab, items: items),
          ),
        ),
      );
    });
  }
}

/// Shows the compare tray over the tabs while something is picked.
class _WithCompare extends StatelessWidget {
  final double bottom, beside;
  final Widget child;
  const _WithCompare({
    required this.bottom,
    required this.beside,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      PositionedDirectional(
        start: 16,
        end: 16 + beside,
        bottom: bottom,
        child: const Center(child: CompareTray()),
      ),
    ],
  );
}

/// The phone's Back button on another tab goes to Home; on Home it leaves the app.
/// Find: #navigation #ahmed-only
class _BackToHome extends StatelessWidget {
  const _BackToHome({
    required this.home,
    required this.onBack,
    required this.child,
  });
  final bool home;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: home,
    onPopInvokedWithResult: (left, _) {
      if (!left) onBack();
    },
    child: child,
  );
}
