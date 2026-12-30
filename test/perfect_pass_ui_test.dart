// Part: #jo-only
// December 2026 second pass: what the user sees and taps.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/ai.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/core/strings.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_application_1/screens/alerts_screen.dart';
import 'package:flutter_application_1/screens/assistant_screen.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/screens/deals_screen.dart';
import 'package:flutter_application_1/screens/search_screen.dart';
import 'package:flutter_application_1/screens/sources_screen.dart';
import 'package:flutter_application_1/widgets/app_scaffold.dart';
import 'package:flutter_application_1/widgets/near_store.dart';
import 'package:flutter_application_1/widgets/product_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

Product part(String name, String category, double price, {double? was}) =>
    Product(
      id: name,
      name: name,
      category: category,
      history: [price],
      offers: [
        Offer(
          store: 'Sigma Computer',
          base: price,
          oldPrice: was,
          fees: {for (final m in PayMethod.values) m: 0},
        ),
      ],
    );

Future<void> show(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(400, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: w),
    ),
  );
  await t.pump(const Duration(seconds: 1));
}

String tr(String key) => t(key); // `t` is the tester inside the tests

Future<void> seed(List<Product> ps) async {
  appState = AppState(live: false, seed: ps);
  await appState.start();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appLocale.value = const Locale('en');
    await seed(buildCatalog());
  });

  test('every AI tool has a label in both languages', () {
    for (final lang in ['en', 'ar']) {
      appLocale.value = Locale(lang);
      for (final a in [shopChat.agent, builderChat.agent]) {
        for (final tool in a.tools) {
          expect(t('ai_tool_${tool.name}'), isNot('ai_tool_${tool.name}'));
        }
      }
    }
  });

  for (final lang in ['en', 'ar']) {
    testWidgets('turning the phone keeps the page ($lang)', (t) async {
      SharedPreferences.setMockInitialValues({});
      await seed(buildCatalog());
      appLocale.value = Locale(lang);
      addTearDown(() => appLocale.value = const Locale('en'));
      const tall = Size(411, 914), wide = Size(914, 411);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = tall;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Directionality(
            textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: const AppScaffold(),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> turn(Size s) async {
        t.view.physicalSize = s;
        await t.pump();
        await settle();
        expect(t.takeException(), isNull);
      }

      await settle();
      await turn(wide); // on Home
      expect(find.byType(SearchScreen), findsOneWidget);
      await turn(tall);
      await t.tap(find.text(tr('deals')).last);
      await settle();
      final list = find
          .descendant(
            of: find.byType(DealsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await turn(wide); // on Deals: still Deals, on screen
      expect(
        t.getTopLeft(find.byType(DealsScreen)).dx,
        inInclusiveRange(0, 200),
      );
      expect(list, findsOneWidget);
      await turn(tall);
      expect(t.getTopLeft(find.byType(DealsScreen)).dx, 0);
    });
  }

  testWidgets('the part picker lists what fits first', (t) async {
    final board = part('MSI B650M Motherboard AM5 DDR5', 'Motherboard', 6000);
    await seed([
      board,
      part('DDR3 8GB', 'RAM', 600),
      part('DDR5 16GB', 'RAM', 5000),
      part('DDR5 32GB', 'RAM', 9000),
    ]);
    buildState.clear();
    buildState.pick(Slot.motherboard, board);
    addTearDown(buildState.clear);
    await show(t, const BuilderScreen());
    final row = find.text(tr('cat_ram')).last;
    await t.ensureVisible(row);
    await t.tap(row);
    await t.pumpAndSettle();
    double y(String name) => t.getTopLeft(find.text(name)).dy;
    expect(y('DDR5 16GB'), lessThan(y('DDR5 32GB')));
    expect(y('DDR5 32GB'), lessThan(y('DDR3 8GB')));
  });

  testWidgets('shopping areas are in Arabic in the Arabic app', (t) async {
    appLocale.value = const Locale('ar');
    await show(t, const SingleChildScrollView(child: NearStoreCard()));
    expect(find.text('Maadi'), findsNothing);
    await t.tap(find.text('المعادي'));
    await t.pumpAndSettle();
    expect(find.text('المعادي، القاهرة'), findsOneWidget);
  });

  testWidgets('a tracked product opens when tapped', (t) async {
    final p = appState.products.first;
    await appState.toggleAlert(p);
    await show(t, const AlertsScreen());
    await t.tap(find.text(p.name));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Product'), findsWidgets);
  });

  testWidgets('a removed alert can be brought back with its target', (t) async {
    final p = appState.products.first;
    await appState.toggleAlert(p);
    await appState.setTarget(p, 500);
    await show(t, const AlertsScreen());
    await t.tap(find.byTooltip('Remove alert'));
    await t.pump(const Duration(seconds: 1));
    expect(appState.alerts, isEmpty);
    await t.pump(const Duration(seconds: 1)); // the bar slides in
    await t.tap(find.text('Undo'));
    await t.pump(const Duration(seconds: 1));
    expect(appState.alerts.single.id, p.id);
    expect(appState.targetFor(p), 500);
  });

  testWidgets('delivery fees typed with Arabic digits are saved', (t) async {
    await show(t, const SourcesScreen());
    await t.tap(find.byTooltip(tr('store_options')).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Edit delivery fee'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '٤٥');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(StoreProfile.overrides.values.map((o) => o.ship), contains(45));
    StoreProfile.overrides.clear();
  });

  testWidgets('Deals puts real discounts first', (t) async {
    await seed([
      part('Dell Laptop A15', 'Laptops', 20000),
      part('HP Laptop B15', 'Laptops', 21000),
      part('Asus Laptop C15', 'Laptops', 22000, was: 30000),
    ]);
    await show(t, const DealsScreen());
    final first = t.widgetList<ProductTile>(find.byType(ProductTile)).first;
    expect(first.p.name, 'Asus Laptop C15');
  });

  testWidgets('Home says so when a search matches nothing', (t) async {
    appState.setQuery('zzzzqqq');
    await show(t, SearchScreen(onSeeAll: () {}));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('No products match your filters.'), findsOneWidget);
    final y = t.getTopLeft(find.text('No products match your filters.')).dy;
    expect(y, greaterThan(t.getTopLeft(find.text('Filters')).dy));
  });

  testWidgets('a saved part that sold out is named, not silently dropped', (
    t,
  ) async {
    final cpu = part('AMD Ryzen 5 5600 AM4', 'CPU', 6000);
    await seed([cpu, part('MSI RTX 4060 8GB', 'GPU', 17000)]);
    buildState.clear();
    buildState.pick(Slot.cpu, cpu);
    await seed([part('MSI RTX 4060 8GB', 'GPU', 17000)]);
    await show(t, const BuilderScreen());
    expect(find.text('Sold out now. Choose another.'), findsOneWidget);
    buildState.clear();
    await t.pump(const Duration(seconds: 1));
  });

  group('auto-build', () {
    List<Product> base() => [
      part('AMD Ryzen 5 5600 AM4', 'CPU', 6000),
      part('Gigabyte B550M AM4', 'Motherboard', 5000),
      part('MSI RTX 4060 8GB', 'GPU', 17000),
      part('Corsair 650W 80 Plus Bronze', 'PSU', 3000),
      part('Mid Tower ATX Case', 'Case', 2000),
      part('Deepcool AK400 Cooler', 'Cooler', 1500),
      part('Kingston 1TB NVMe SSD', 'Storage', 3000),
    ];

    test('leftover money never buys less memory', () {
      final b = autoBuild(
        [
          ...base(),
          part('Corsair 16GB DDR4 3200', 'RAM', 2500),
          part('G.Skill 8GB DDR4 RGB Special', 'RAM', 9000),
        ],
        80000,
        BuildUse.gaming,
      );
      expect(specOf(Slot.ram, b[Slot.ram]!).gb, 16);
    });

    test('other parts get cheaper before memory drops below 16 GB', () {
      final b = autoBuild(
        [
          ...base(),
          part('MSI RTX 3050 6GB', 'GPU', 9000),
          part('Corsair 16GB DDR4 3200', 'RAM', 6000),
          part('Kingston 8GB DDR4 3200', 'RAM', 1500),
        ],
        38000,
        BuildUse.gaming,
      );
      expect(specOf(Slot.ram, b[Slot.ram]!).gb, 16);
      expect(buildTotal(b), lessThanOrEqualTo(38000));
    });
  });

  testWidgets('closing the AI chat mid-answer keeps the answer', (t) async {
    final gate = Completer<void>();
    var asked = 0;
    final chat = AiChat(
      AiAgent(
        system: 's',
        tools: const [],
        ask: (m, {required answerNow}) async {
          asked++;
          await gate.future;
          return const AiReply([
            {'type': 'text', 'text': 'EGP 17,000 at Sigma'},
          ], 'end_turn');
        },
      ),
      'ai_title',
      'ai_intro',
      const ['ai_sug_1'],
    );
    await show(
      t,
      Builder(
        builder: (c) => TextButton(
          onPressed: () => showAssistant(c, chat),
          child: const Text('open'),
        ),
      ),
    );
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }

    await t.tap(find.text('open'));
    await wait();
    await t.enterText(find.byType(TextField), 'rtx 4060');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await wait();
    await t.tap(find.byIcon(Icons.close_rounded));
    await wait();
    await t.tap(find.text('open'));
    await wait();
    // Still answering: a second question must wait, or the history is corrupted.
    expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    gate.complete();
    await wait();
    expect(find.text('EGP 17,000 at Sigma', findRichText: true), findsWidgets);
    expect(asked, 1);
    expect(t.takeException(), isNull);
  });
}
