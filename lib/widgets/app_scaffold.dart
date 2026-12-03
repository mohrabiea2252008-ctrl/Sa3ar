import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../screens/alerts_screen.dart';
import '../screens/builder_screen.dart';
import '../screens/deals_screen.dart';
import '../screens/search_screen.dart';
import '../screens/sources_screen.dart';

class AppScaffold extends StatefulWidget {
  const AppScaffold({super.key});

  @override
  State<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends State<AppScaffold> {
  int _index = 0;

  // Built once and kept alive by the IndexedStack, so each tab keeps its scroll position.
  late final _pages = [
    SearchScreen(onSeeAll: () => _selectTab(2)),
    const BuilderScreen(),
    const DealsScreen(),
    const AlertsScreen(),
    const SourcesScreen(),
  ];

  void _selectTab(int i) {
    if (_index == i) return;
    HapticFeedback.selectionClick();
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    return Reactive(
      (ctx) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _index,
            children: [
              // Hidden tabs stay alive (scroll position) but must not join hero
              // animations: Home and Deals show the same product cards and tags.
              for (var i = 0; i < _pages.length; i++)
                HeroMode(enabled: i == _index, child: _pages[i]),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          animationDuration: const Duration(milliseconds: 350),
          onDestinationSelected: _selectTab,
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.search_outlined),
              selectedIcon: const Icon(Icons.search_rounded),
              label: t('search'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.memory_outlined),
              selectedIcon: const Icon(Icons.memory_rounded),
              label: t('build'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.sell_outlined),
              selectedIcon: const Icon(Icons.sell_rounded),
              label: t('deals'),
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: appState.alerts.isNotEmpty,
                label: Text('${appState.alerts.length}'),
                child: const Icon(Icons.notifications_none_rounded),
              ),
              selectedIcon: const Icon(Icons.notifications_rounded),
              label: t('alerts'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.hub_outlined),
              selectedIcon: const Icon(Icons.hub_rounded),
              label: t('sources'),
            ),
          ],
        ),
      ),
    );
  }
}
