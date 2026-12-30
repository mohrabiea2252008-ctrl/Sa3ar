// Part: #jo-only
// App 1.2.2: the "Best Price" saving, Demo Snapshot Mode, phones, whole PCs named after
// their processor, and the loading cards.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/data/models.dart';
import 'package:flutter_application_1/engine/core.dart' as eng;
import 'package:flutter_application_1/engine/insight.dart';
import 'package:flutter_application_1/engine/live.dart' as lv;
import 'package:flutter_application_1/screens/deals_screen.dart';
import 'package:flutter_application_1/screens/search_screen.dart';
import 'package:flutter_application_1/widgets/home_hero.dart';
import 'package:flutter_application_1/widgets/product_card.dart';
import 'package:flutter_application_1/widgets/product_detail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

eng.Listing item(String store, String title, String cat, double price) =>
    eng.Listing(
      feed: store,
      store: store,
      title: title,
      url: 'https://$store.test/${title.hashCode}/${price.round()}',
      category: cat,
      price: price,
    );

final _cpu = [
  item('Maximum Hardware', 'AMD Ryzen 7 7800X3D Tray', 'CPU', 15999),
  item('Sigma Computer', 'AMD Ryzen 7 7800X3D Tray Processor', 'CPU', 16799),
  item('AHW Store', 'AMD Ryzen 7 7800X3D Processor Tray', 'CPU', 18499),
];

List<eng.Product> match(List<eng.Listing> ls) =>
    eng.ProductMatcher.group(ls, const {});

/// Fails the test if the app asks a store for anything.
class _NoStores extends lv.LiveRepository {
  int calls = 0;
  @override
  Future<List<eng.Listing>> refresh(
    void Function(lv.SourceStatus) onStatus, {
    void Function(List<eng.Listing>)? onPartial,
    bool force = false,
  }) async {
    calls++;
    return const [];
  }

  @override
  Future<List<eng.Listing>> searchOnline(
    String q, {
    void Function(List<eng.Listing>)? onResults,
    bool fast = false,
  }) async {
    calls++;
    return const [];
  }
}

Widget page(Widget child, {double width = 360, double text = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      size: Size(width, 780),
      textScaler: TextScaler.linear(text),
    ),
    child: Scaffold(body: child),
  ),
);

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    appLocale.value = const Locale('en');
  });

  group('saving', () {
    test('cheapest store against the dearest one', () {
      expect(storeSaving([('A', 100), ('B', 130), ('C', 120)]), 30);
    });
    test('one store, or the same store twice, saves nothing', () {
      expect(storeSaving([('A', 100)]), isNull);
      expect(storeSaving([('A', 100), ('A', 150)]), isNull);
      expect(storeSaving(const []), isNull);
    });
    test('a store counts with its own cheapest offer', () {
      expect(storeSaving([('A', 100), ('B', 150), ('B', 120)]), 20);
    });
    test('a price far above the rest is another product, not a saving', () {
      // Maximum Hardware sells a 115,000 EGP PC under the name of its processor.
      expect(storeSaving([('A', 16000), ('B', 115000)]), isNull);
      expect(storeSaving([('A', 16000), ('B', 18000), ('C', 115000)]), 2000);
    });
    test('equal or nearly equal prices are not advertised', () {
      expect(storeSaving([('A', 100), ('B', 100)]), isNull);
      expect(storeSaving([('A', 100), ('B', 105)]), isNull);
    });
    test('is on final prices and follows the payment method', () {
      final s = AppState(live: false, seed: match(_cpu))..start();
      final p = s.products.single;
      final offers = s.offersFor(p);
      expect(p.store, 'Maximum Hardware');
      expect(p.saves, (offers.last.total! - offers.first.total!).round());
      expect(p.saves, 2500);
      expect(offers.first.saves, p.saves);
      expect(offers.skip(1).every((o) => o.saves == null), isTrue);
    });
    test('sold out stores do not count', () {
      final s = AppState(
        live: false,
        seed: match([
          _cpu[0],
          _cpu[1],
          eng.Listing.fromJson({..._cpu[2].toJson(), 'inStock': false}),
        ]),
      )..start();
      expect(s.products.single.saves, 800);
    });
  });

  group('labels', () {
    String? cat(String t) => eng.Classifier.category(t);
    test('a PC named after its main part is a PC', () {
      for (final t in const [
        'AMD Ryzen 7 7800X3D (Christmas #20)',
        'INTEL CORE I5 12400F (Christmas #1)',
        'AHW Gaming Build 01 (i5-12400F & RTX 3050)',
        'AHW Gaming Build 06 (AMD Ryzen 3 4300G)',
        'Creator AI Pro Ultra 7 270K PLUS Build',
        'Synapse Ultra 7 265KF Ai and Gaming Ready Build',
      ]) {
        expect(cat(t), 'Prebuilt PCs', reason: t);
      }
      expect(cat('AMD Ryzen 7 7800X3D Tray Processor'), 'CPU');
      expect(
        cat('Kingston Fury 32GB DDR5 6000MHz RAM for your next build'),
        'RAM',
      );
    });
    test('phones are phones, not gift cards', () {
      const real = {
        'Apple iPhone 16 (128 GB) - White with Face ID | Tax Paid | 2 Years Official Warranty':
            'iPhone 16 128GB',
        'Apple iPhone 16 - 128GB - Teal (Official Warranty)': 'iPhone 16 128GB',
        'Apple iPhone 16 Plus - 256GB - White (Official Warranty )':
            'iPhone 16 Plus 256GB',
        'Apple iPhone 18 Pro Max (256GB / 12GB Ram / 6.9 Inch / 5G) - Burgundy':
            'iPhone 18 Pro Max 256GB',
        'Apple iPhone 16e 128GB Black': 'iPhone 16e 128GB',
        'Samsung Galaxy S25 Ultra 12GB RAM 256GB Titanium':
            'Galaxy S25 Ultra 256GB',
        'Samsung Galaxy S25 FE 512GB': 'Galaxy S25 FE 512GB',
      };
      real.forEach((title, key) {
        expect(cat(title), 'Phones', reason: title);
        expect(eng.Classifier.modelKey('Phones', title), key);
      });
      expect(
        eng.Classifier.modelKey('Phones', 'Apple iPhone 16 128GB (Renewed)'),
        'iPhone 16 128GB (renewed)',
      );
    });
    test(
      'covers are neither phones nor gift cards, and gift cards still are',
      () {
        expect(
          cat('Clear Case for iPhone 16, 128GB style, for Apple iPhone 16'),
          isNull,
        );
        expect(
          cat(
            'Armor Glass Screen Protector 0.33 MM For Apple iPhone 16 Pro Max',
          ),
          isNull,
        );
        expect(cat('Apple Gift Card 50 USD'), 'Gift cards');
        expect(cat('PSN 10\$ USA'), 'Gift cards');
      },
    );
    test('a phone or a console is delivered, a code is instant', () {
      eng.Offer offer(String t, String c, double p) =>
          match([item('2B', t, c, p)]).single.offers.single;
      expect(
        offer('Apple iPhone 16 - 128GB', 'Phones', 69999).delivery,
        'Standard delivery',
      );
      final ps5 = offer(
        'PlayStation 5 Slim – Disc Edition (Matte)',
        'Gift cards',
        1500,
      );
      expect(ps5.delivery, 'Standard delivery');
      expect(ps5.shipping, 50);
      final code = offer('PSN 50\$ USA', 'Gift cards', 3249);
      expect(code.delivery, 'Instant code');
      expect(code.shipping, 0);
    });
  });

  group('demo snapshot', () {
    final saved = [
      for (final j in jsonDecode(
        File('assets/demo/snapshot.json').readAsStringSync(),
      ) as List)
        eng.Listing.fromJson(Map<String, dynamic>.from(j as Map)),
    ];

    test('holds real dated readings that pass the app\'s own rules', () {
      expect(saved.length, greaterThan(1000));
      expect({for (final l in saved) l.store}.length, greaterThanOrEqualTo(15));
      for (final l in saved) {
        expect(l.sellable, isTrue, reason: l.title);
        expect(l.at, isNotNull);
        expect(Uri.parse(l.url).hasAuthority, isTrue, reason: l.url);
        expect(eng.Classifier.trusted(l.title, l.category, l.price), isTrue);
      }
    });

    test('answers without asking a store, then goes back to live', () async {
      final net = _NoStores();
      final s = AppState(prices: net);
      await s.setDemo(true);
      expect(s.demo, isTrue);
      expect(s.statusLine, 'Saved prices, 22/12');
      expect(s.busy, isFalse);
      final clock = Stopwatch()..start();
      for (final q in const ['RTX 3080', 'iPhone 16', 'Ryzen 7 7800X3D']) {
        s.setQuery(q);
        await s.searchOnline(q);
        expect(s.filteredProducts, isNotEmpty, reason: q);
        expect(
          s.filteredProducts.first.name.toLowerCase(),
          startsWith(q.toLowerCase()),
        );
      }
      // ignore: avoid_print
      print('3 demo searches: ${clock.elapsedMilliseconds} ms');
      await s.refresh(force: true);
      await s.refreshStore('Sigma Computer');
      expect(net.calls, 0);
      await s.setDemo(false);
      expect(s.demo, isFalse);
      expect(s.products, isEmpty); // nothing from the snapshot is left behind
      await s.refresh(); // joins the sync that leaving the demo started
      expect(net.calls, greaterThan(0));
      s.dispose();
    });

    test(
      'the live catalog comes back, and tracked prices are left alone',
      () async {
        final s = AppState(live: false, seed: match(_cpu));
        await s.start();
        await s.toggleAlert(s.products.single);
        final before = s.alerts.single.price;
        await s.setDemo(true);
        expect(s.products.length, greaterThan(500));
        s.togglePay(PayMethod.fawry);
        s.togglePay(PayMethod.card);
        expect(s.alerts.single.price, before);
        expect(s.news, isEmpty);
        await s.setDemo(false);
        expect(s.products.single.store, 'Maximum Hardware');
      },
    );
  });

  group('screens', () {
    late AppState was;
    final haptics = <String>[];
    setUp(() {
      was = appState;
      haptics.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (c) async {
            if (c.method == 'HapticFeedback.vibrate')
              haptics.add('${c.arguments}');
            return null;
          });
    });
    tearDown(() {
      appState = was;
      appLocale.value = const Locale('en');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    for (final (lang, words) in const [
      ('en', 'Best Price — Save 2,500 EGP'),
      ('ar', 'أفضل سعر — وفّر 2,500 جنيه'),
    ]) {
      testWidgets('badge on a 320 wide phone with big text ($lang)', (t) async {
        t.view.physicalSize = const Size(320, 780);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        appLocale.value = Locale(lang);
        appState = AppState(live: false, seed: match(_cpu));
        await appState.start();
        await t.pumpWidget(page(const DealsScreen(), width: 320, text: 1.5));
        await t.pump(const Duration(seconds: 1));
        expect(find.text(words), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }

    testWidgets('store page: only the cheapest store has it, and a tap ticks', (
      t,
    ) async {
      t.view.physicalSize = const Size(400, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      appState = AppState(live: false, seed: match(_cpu));
      await appState.start();
      await t.pumpWidget(
        MaterialApp(home: ProductScreen(product: appState.products.single)),
      );
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(OfferCard), findsNWidgets(3));
      expect(find.byType(BestPriceBadge), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(OfferCard).first,
          matching: find.byType(BestPriceBadge),
        ),
        findsOneWidget,
      );
      haptics.clear();
      await t.tap(find.text('Sigma Computer').last);
      await t.pump(const Duration(milliseconds: 400));
      expect(haptics, ['HapticFeedbackType.lightImpact']); // once, not twice
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('holding the header 3 seconds switches the demo, 2 do not', (
      t,
    ) async {
      t.view.physicalSize = const Size(400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      appState = AppState(live: false, seed: match(_cpu));
      await appState.start();
      await t.pumpWidget(page(SearchScreen(onSeeAll: () {}), width: 400));
      await t.pump(const Duration(seconds: 1));
      final title = t.getCenter(find.text("Today's prices"));

      Future<void> hold(Duration d) async {
        final g = await t.startGesture(title, kind: PointerDeviceKind.touch);
        await t.pump(d);
        await g.up();
        await t.pump(const Duration(milliseconds: 100));
        await t.pump(const Duration(milliseconds: 100));
      }

      await hold(const Duration(seconds: 2));
      expect(appState.demo, isFalse);
      expect(t.widget<LiveDot>(find.byType(LiveDot)).saved, isFalse);
      await hold(const Duration(milliseconds: 3100));
      expect(appState.demo, isTrue);
      expect(t.widget<LiveDot>(find.byType(LiveDot)).saved, isTrue);
      expect(find.text('Saved prices, 22/12'), findsOneWidget);
      expect(
        find.textContaining('  saved', findRichText: true),
        findsOneWidget,
      );
      await hold(const Duration(milliseconds: 3100));
      expect(appState.demo, isFalse);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    });

    testWidgets('loading cards stand still, so waiting costs no frames', (
      t,
    ) async {
      await t.pumpWidget(page(const SkeletonTile()));
      await t.pump(const Duration(seconds: 1));
      expect(t.hasRunningAnimations, isFalse);
      expect(t.takeException(), isNull);
    });
  });
}
