// Part: #jo-only
// Layout checks on a small phone (no network): any RenderFlex overflow fails the test.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/data/models.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/screens/deals_screen.dart';
import 'package:flutter_application_1/screens/login_screen.dart';
import 'package:flutter_application_1/widgets/app_scaffold.dart';
import 'package:flutter_application_1/widgets/aurora.dart';
import 'package:flutter_application_1/screens/search_screen.dart';
import 'package:flutter_application_1/screens/welcome_screen.dart';
import 'package:flutter_application_1/engine/builder.dart'
    show Governorate, BuildUse;
import 'package:flutter_application_1/widgets/product_card.dart';
import 'package:flutter_application_1/widgets/product_detail.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/catalog.dart';

Future<void> _pump(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() async {
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  test('offers are ranked by final price and carry their numbers', () {
    final p = appState.products.firstWhere((e) => e.offers > 1);
    final offers = appState.offersFor(p);
    expect(offers.length, p.offers);
    expect(offers.first.price, p.price);
    for (var i = 1; i < offers.length; i++) {
      expect(offers[i].total! >= offers[i - 1].total!, isTrue);
    }
    final a = offers.first.amounts!;
    expect(offers.first.total, a.base + a.fee + a.delivery - a.promo);
  });

  test('a recorded drop counts as a deal', () {
    const p = Product(name: 'X', price: 'EGP 1', store: 'S', drop: 12);
    expect(p.dealPct, 12);
    const q = Product(
      name: 'X',
      price: 'EGP 1',
      store: 'S',
      discount: 5,
      drop: 3,
    );
    expect(q.dealPct, 5);
  });

  testWidgets('product page: two columns sideways, one column upright', (
    tester,
  ) async {
    final p = appState.products.firstWhere((e) => e.offers > 1);
    Finder trackInBottomBar() => find.descendant(
      of: find.byType(SafeArea),
      matching: find.text('Track price'),
    );

    // Upright: Track price is pinned in the bottom bar, one scrolling column.
    await _pump(tester, ProductScreen(product: p), const Size(400, 860));
    expect(find.text('Track price'), findsOneWidget);
    expect(find.byType(CustomScrollView), findsOneWidget);
    final upright = tester.getTopLeft(find.text('Track price'));
    expect(upright.dy, greaterThan(700));

    // Sideways: Track price moves up into the left column beside the stores.
    await _pump(tester, ProductScreen(product: p), const Size(900, 420));
    expect(trackInBottomBar(), findsOneWidget);
    final side = tester.getTopLeft(find.text('Track price'));
    expect(side.dx, lessThan(900 * 0.36));
    expect(find.text('Pay with'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Pay with')).dx,
      greaterThan(900 * 0.36),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a product opens the native detail page (small phone)', (
    tester,
  ) async {
    final p = appState.products.firstWhere((e) => e.offers > 1);
    await _pump(tester, ProductTile(p: p), const Size(320, 568));
    await tester.tap(find.byType(ProductTile));
    await tester.pumpAndSettle();
    expect(find.byType(ProductScreen), findsOneWidget);
    // Track button is pinned at the bottom, always reachable.
    await tester.tap(find.text('Track price'));
    await tester.pumpAndSettle();
    expect(appState.alerts, contains(p));
    // Everything below scrolls without overflowing.
    final detail = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Stores ranked by final price'),
      300,
      scrollable: detail,
    );
    await tester.drag(
      detail,
      const Offset(0, -300),
    ); // the offers sit below the header
    await tester.pumpAndSettle();
    expect(find.byType(OfferCard, skipOffstage: false), findsWidgets);
  });

  testWidgets('changing the delivery region reprices the product', (
    tester,
  ) async {
    final p = appState.products.firstWhere((e) => e.offers > 1);
    final cairo = appState.offersFor(p).first.total!;
    appState.setGovernorate(Governorate.upperEgypt);
    final upper = appState.offersFor(p).first.total!;
    // Same or higher: digital items have no delivery.
    expect(upper, greaterThanOrEqualTo(cairo));
    final physical = appState.products.firstWhere(
      (e) => e.amounts != null && e.amounts!.delivery > 0,
    );
    double delivery() => appState.products
        .firstWhere((e) => e.id == physical.id)
        .amounts!
        .delivery;
    appState.setGovernorate(Governorate.cairoGiza);
    final a = delivery();
    appState.setGovernorate(Governorate.upperEgypt);
    final b = delivery();
    expect(b, closeTo(a + 90, 0.01)); // Upper Egypt surcharge
  });

  testWidgets('price history header wraps instead of overflowing', (
    tester,
  ) async {
    await _pump(
      tester,
      const SizedBox(
        width: 200,
        child: PriceChart(values: [128500, 99999, 124000, 131000]),
      ),
      const Size(320, 400),
    );
    expect(find.textContaining('Lowest'), findsOneWidget);
    expect(find.textContaining('Highest'), findsOneWidget);
  });

  testWidgets('deals list renders on a small phone', (tester) async {
    await _pump(tester, const DealsScreen(), const Size(320, 568));
    expect(find.text('Deals'), findsOneWidget);
  });

  testWidgets(
    'welcome screen fits a short phone (scrolls instead of overflowing)',
    (tester) async {
      await _pump(tester, const WelcomeScreen(), const Size(320, 480));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Browse as guest'), findsOneWidget);
    },
  );

  testWidgets(
    'welcome screen changes its buttons when the phone turns sideways',
    (tester) async {
      // Portrait: full labels, feature chips with text.
      await _pump(tester, const WelcomeScreen(), const Size(400, 860));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Continue with email'), findsOneWidget);
      expect(find.text('Scan to compare'), findsOneWidget);

      // Landscape phone: short labels, features become round icons.
      await _pump(tester, const WelcomeScreen(), const Size(860, 400));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Continue with email'), findsNothing);
      expect(find.text('Scan to compare'), findsNothing);
      expect(find.byTooltip('Scan to compare'), findsOneWidget);
      expect(find.text('Browse as guest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('home/search screen renders on a small phone', (tester) async {
    await _pump(tester, SearchScreen(onSeeAll: () {}), const Size(320, 568));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1100));
    await tester.pump(const Duration(seconds: 1));
    // The closest-store card sits above Hot deals, so scroll until it shows.
    await tester.scrollUntilVisible(
      find.text('Hot deals'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Hot deals'), findsOneWidget);
  });

  testWidgets('PC builder fits a small phone and scrolls to Where to buy', (
    tester,
  ) async {
    await _pump(tester, const BuilderScreen(), const Size(320, 568));
    expect(find.text('PC builder'), findsOneWidget);
    await tester.ensureVisible(find.text('Auto-fill best build'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Auto-fill best build'));
    await tester.pump(const Duration(seconds: 1));
    expect(buildState.parts, isNotEmpty); // demo catalog has GPUs, CPUs and RAM
    await tester.scrollUntilVisible(
      find.text('Where to buy'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(BuilderScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('phone login fits a short phone', (tester) async {
    await _pump(tester, const LoginScreen(), const Size(320, 480));
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('five tabs: Search, Build, Deals, Alerts, Sources', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const AppScaffold()),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PillNav), findsOneWidget);
    for (final l in const ['Search', 'Build', 'Deals', 'Alerts', 'Sources']) {
      expect(
        find.descendant(of: find.byType(PillNav), matching: find.text(l)),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('Build'));
    await tester.pump(); // the page slide starts on this frame
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('PC builder'), findsOneWidget);
  });

  testWidgets('first launch with no cache: skeletons, never sample products', (
    tester,
  ) async {
    appState = AppState(); // live, nothing fetched yet
    expect(appState.products, isEmpty);
    await _pump(tester, const DealsScreen(), const Size(360, 740));
    expect(find.byType(SkeletonTile), findsWidgets);
    expect(find.byType(ProductTile), findsNothing);
    expect(find.text('No products match your filters.'), findsNothing);
  });

  testWidgets(
    'builder mode chips visibly switch (const card used to stay stale)',
    (tester) async {
      buildState.setUse(BuildUse.work);
      await _pump(tester, const BuilderScreen(), const Size(360, 1400));
      SegmentedButton<BuildUse> seg() =>
          tester.widget(find.byType(SegmentedButton<BuildUse>));
      expect(seg().selected, {BuildUse.work});
      await tester.tap(find.text('Cybersecurity'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(seg().selected, {BuildUse.security});
      expect(buildState.use, BuildUse.security);
    },
  );

  testWidgets(
    'opening a product from Home works while Deals (same cards) is alive',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const AppScaffold()),
      );
      await tester.pump(const Duration(seconds: 1));
      // Home's product rows (Omar's design) carry their own `search_` hero tags.
      final row = find.byWidgetPredicate(
        (w) => w is Hero && '${w.tag}'.startsWith('search_'),
      );
      for (var i = 0; i < 6 && row.evaluate().isEmpty; i++) {
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -500),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.ensureVisible(row.first); // not under the floating nav
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(row.first);
      await tester.pumpAndSettle(); // used to throw "multiple heroes share the same tag"
      expect(find.byType(ProductScreen), findsOneWidget);
    },
  );
}
