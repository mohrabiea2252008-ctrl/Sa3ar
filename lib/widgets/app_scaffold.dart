import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../screens/alerts_screen.dart';
import '../screens/builder_screen.dart';
import '../screens/deals_screen.dart';
import '../screens/search_screen.dart';
import '../screens/sources_screen.dart';
import '../core/theme.dart';
import 'aurora.dart';
import 'ai_orb.dart';
import 'depth_transition.dart';
import '../screens/assistant_screen.dart';

class AppScaffold extends StatefulWidget {
  const AppScaffold({super.key});

  @override
  State<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends State<AppScaffold> {
  int _index = 0;
  final _pager = PageController();

  // Built once and kept alive in the PageView, so each tab keeps its scroll position.
  late final _pages = [
    SearchScreen(onSeeAll: () => _selectTab(2), onTab: _selectTab),
    const BuilderScreen(),
    const DealsScreen(),
    const AlertsScreen(),
    const SourcesScreen(),
  ];

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  /// Tap on a tab: glide there (neighbours) or jump (far tabs, no 3-page fly-by).
  void _selectTab(int i) {
    if (_index == i) return;
    if (!_pager.hasClients ||
        (i - _index).abs() > 1 ||
        MediaQuery.disableAnimationsOf(context)) {
      _pager.hasClients ? _pager.jumpToPage(i) : _onPage(i);
      return;
    }
    final v = vibe(context);
    _pager.animateToPage(i, duration: v.ms(140), curve: v.curve);
  }

  // One haptic per committed tab change, whether it came from a tap or a swipe.
  void _onPage(int i) {
    if (_index == i) return;
    HapticFeedback.selectionClick();
    setState(() => _index = i);
  }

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
      // Tablets / landscape: side rail and a centred column instead of the bottom pill.
      final wide = MediaQuery.sizeOf(ctx).width >= 840;
      final items = _items;
      final pages = PageView(
        controller: _pager,
        onPageChanged: _onPage,
        physics: _SpringPagePhysics(vibe(ctx).spring),
        children: [
          for (var i = 0; i < _pages.length; i++)
            // Only the visible tab joins hero animations: Home and Deals show
            // the same product cards and tags.
            HeroMode(
              enabled: i == _index,
              child: _KeepAlive(
                child: DepthTab(
                  controller: _pager,
                  index: i,
                  // Room for the floating nav so the last row is not hidden under it.
                  child: MediaQuery.removePadding(
                    context: ctx,
                    removeBottom: !wide,
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: wide ? 0 : 84 + MediaQuery.paddingOf(ctx).bottom,
                      ),
                      child: _pages[i],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
      return AuroraBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          extendBody: true,
          body: SafeArea(
            bottom: false,
            child: wide
                ? Row(
                    children: [
                      NavigationRail(
                        backgroundColor: Colors.transparent,
                        selectedIndex: _index,
                        onDestinationSelected: _selectTab,
                        labelType: NavigationRailLabelType.all,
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
                            constraints: const BoxConstraints(maxWidth: 760),
                            child: pages,
                          ),
                        ),
                      ),
                    ],
                  )
                : pages,
          ),
          // Home has Ask AI in its quick actions and the builder has its own button.
          floatingActionButton: _index <= 1
              ? null
              : Semantics(
                  button: true,
                  label: 'Ask Sa3ar AI',
                  child: GestureDetector(
                    onTap: () => showAssistant(ctx, shopChat),
                    child: const AiOrb(size: 58),
                  ),
                ),
          bottomNavigationBar: wide
              ? null
              : PillNav(
                  index: _index,
                  onTap: _selectTab,
                  items: items,
                  controller: _pager,
                ),
        ),
      );
    });
  }
}

/// Page snaps ride a spring from the current UI style (settle, bounce or snap).
class _SpringPagePhysics extends PageScrollPhysics {
  final SpringDescription _spring;
  const _SpringPagePhysics(this._spring, {super.parent});

  @override
  _SpringPagePhysics applyTo(ScrollPhysics? ancestor) =>
      _SpringPagePhysics(_spring, parent: buildParent(ancestor));

  @override
  SpringDescription get spring => _spring;
}

/// Keeps a tab's state (scroll position, text fields) when it leaves the screen.
class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
