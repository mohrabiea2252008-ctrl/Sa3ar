// Part: #jo-only
// Every screen and sheet, in both languages, upright and sideways, on small and large
// phones, with bigger text and with the keyboard open. An overflow or an exception fails.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/screens/alerts_screen.dart';
import 'package:flutter_application_1/screens/assistant_screen.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/screens/deals_screen.dart';
import 'package:flutter_application_1/screens/login_screen.dart';
import 'package:flutter_application_1/screens/phone_login_screen.dart';
import 'package:flutter_application_1/screens/scanner_screen.dart';
import 'package:flutter_application_1/screens/search_screen.dart';
import 'package:flutter_application_1/screens/sources_screen.dart';
import 'package:flutter_application_1/screens/unlock_screen.dart';
import 'package:flutter_application_1/screens/welcome_screen.dart';
import 'package:flutter_application_1/widgets/adaptive.dart';
import 'package:flutter_application_1/widgets/app_scaffold.dart';
import 'package:flutter_application_1/widgets/product_detail.dart';
import 'package:flutter_application_1/widgets/sort_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

const phones = [
  Size(320, 568), // the smallest phone still sold
  Size(360, 740),
  Size(412, 915),
  Size(568, 320),
  Size(740, 360),
  Size(915, 412),
];

Widget _sheet(Future<void> Function(BuildContext) open) => Scaffold(
  body: Builder(
    builder: (c) =>
        TextButton(onPressed: () => open(c), child: const Text('go')),
  ),
);

final screens = <String, Widget Function()>{
  'welcome': () => const WelcomeScreen(),
  'home': () => const AppScaffold(),
  'search': () => Scaffold(
    body: SearchScreen(onSeeAll: () {}, onTab: (_) {}),
  ),
  'builder': () => const Scaffold(body: BuilderScreen()),
  'deals': () => const Scaffold(body: DealsScreen()),
  'alerts': () => const Scaffold(body: AlertsScreen()),
  'sources': () => const Scaffold(body: SourcesScreen()),
  'login': () => const LoginScreen(),
  'phone login': () => const PhoneLoginScreen(),
  'unlock': () => const UnlockScreen(),
  'scanner': () => const ScannerScreen(),
  'product': () => ProductScreen(product: appState.products.first),
  'chat': () => _sheet((c) => showAssistant(c, shopChat)),
  'filter': () => _sheet(showSortFilter),
};

Future<void> _walk(WidgetTester t, String name, Size size, Locale loc) async {
  final sideways = size.width > size.height;
  for (final (scale, keys) in const [(1.0, 0.0), (1.3, 0.0), (1.0, 1.0)]) {
    final where =
        '$name ${size.width.round()}x${size.height.round()} '
        '${loc.languageCode} text x$scale${keys > 0 ? ' keyboard' : ''}';
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.view.viewInsets = keys > 0
        ? FakeViewPadding(bottom: sideways ? size.height * 0.5 : 260)
        : FakeViewPadding.zero;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    appLocale.value = loc;
    await t.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.dark(),
        builder: (_, child) => Directionality(
          textDirection: loc.languageCode == 'ar'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: LandscapeButtons(child: child!),
        ),
        home: screens[name]!(),
      ),
    );
    await t.pump(const Duration(milliseconds: 700));
    if (find.text('go').evaluate().isNotEmpty) {
      await t.tap(find.text('go'), warnIfMissed: false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
    }
    Object? e = t.takeException();
    expect(e, isNull, reason: '$where\n${_said(e)}');
    // Down the page as well: long screens build their lower half on scroll.
    final list = find.byType(Scrollable);
    for (final s in list.evaluate().toList().reversed.take(3)) {
      final st = (s as StatefulElement).state as ScrollableState;
      if (!st.mounted || !st.position.hasContentDimensions) continue;
      final max = st.position.maxScrollExtent;
      if (max <= 0 || max == double.infinity) continue;
      for (var y = 0.0; y < max && y < 4000; y += 400) {
        if (!st.mounted) break;
        st.position.jumpTo(y);
        await t.pump(const Duration(milliseconds: 60));
      }
      e = t.takeException();
      expect(e, isNull, reason: '$where, scrolled\n${_said(e)}');
    }
  }
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
  // Closing the screen must be clean too.
  final Object? e = t.takeException();
  expect(e, isNull, reason: '$name closing\n${_said(e)}');
}

// Find: #unit-test #jo-only
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
    await appState.toggleAlert(appState.products.first);
  });
  tearDown(() => appLocale.value = const Locale('en'));

  for (final name in screens.keys) {
    for (final size in phones) {
      for (final loc in const [Locale('en'), Locale('ar')]) {
        testWidgets('$name ${size.width.round()}x${size.height.round()} '
            '${loc.languageCode}', (t) async {
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final was = FlutterError.onError;
          _note();
          try {
            await _walk(t, name, size, loc);
          } finally {
            FlutterError.onError = was;
          }
        });
      }
    }
  }
}

/// The file and line of every widget that overflowed, for the failure message.
final _where = <String>[];
String _said(Object? e) => _where.join('\n');

/// Notes where each error came from, then lets the test see it as usual.
void _note() {
  _where.clear();
  final was = FlutterError.onError;
  FlutterError.onError = (d) {
    final m = RegExp(r'lib/[^\s:]+:\d+').firstMatch(d.toString());
    _where.add('at ${m?.group(0)}: ${d.summary}');
    was?.call(d);
  };
}
