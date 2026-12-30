// Part: #jo-only
// December 2026 second pass: settings that were lost on restart, "just updated"
// while offline, dropped searches, the AI chat, the PC builder and typed Arabic digits.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/ai.dart';
import 'package:flutter_application_1/core/ai_tools.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/cloud.dart';
import 'package:flutter_application_1/core/location.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/data/models.dart' as ui;
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/screens/phone_login_screen.dart';
import 'package:flutter_application_1/widgets/near_store.dart';
import 'package:flutter_application_1/widgets/product_detail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthResponse, User;

import 'fixtures/catalog.dart';

Listing item(
  String title,
  double price, {
  String store = 'Sigma Computer',
  String category = 'GPU',
  int? at,
}) => Listing(
  feed: store,
  store: store,
  title: title,
  url: 'https://$store/$title',
  category: category,
  price: price,
  at: at,
);

/// The store engine without a network.
class FakePrices extends LiveRepository {
  List<Listing> cached = [];
  List<Listing> synced = [];
  String state = 'ok'; // what every store answers in a sync
  int syncs = 0;
  final asked = <String>[];
  Map<String, List<Listing>> answers = {};
  Completer<void>? gate;

  @override
  Future<List<Listing>> loadCache() async => cached;

  @override
  Future<List<Listing>> refresh(
    void Function(SourceStatus) onStatus, {
    void Function(List<Listing>)? onPartial,
    bool force = false,
  }) async {
    syncs++;
    onStatus(SourceStatus('Sigma Computer')..state = state);
    return synced;
  }

  @override
  Future<List<Listing>> searchOnline(
    String q, {
    void Function(List<Listing>)? onResults,
    bool fast = false,
  }) async {
    asked.add(q);
    await gate?.future;
    final r = answers[q] ?? const [];
    if (r.isNotEmpty) onResults?.call(r);
    return r;
  }
}

Product part(String name, String category, double price) => Product(
  id: name,
  name: name,
  category: category,
  history: [price],
  offers: [
    Offer(
      store: 'Sigma Computer',
      base: price,
      fees: {for (final m in PayMethod.values) m: 0},
    ),
  ],
);

Future<void> settle([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

Future<void> pumpApp(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(400, 1600);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appLocale.value = const Locale('en');
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  group('settings survive a restart', () {
    test('delivery region and payment method', () async {
      final a = AppState(prices: FakePrices());
      await a.start();
      a.setGovernorate(Governorate.delta);
      a.togglePay(ui.PayMethod.fawry);
      await settle();
      a.dispose();
      final b = AppState(prices: FakePrices());
      await b.start();
      expect(b.governorate, Governorate.delta);
      expect(b.payMethod, ui.PayMethod.fawry);
      b.dispose();
    });

    test('"any payment method" is remembered too', () async {
      final a = AppState(prices: FakePrices());
      await a.start();
      a.togglePay(a.payMethod!); // off
      await settle();
      a.dispose();
      final b = AppState(prices: FakePrices());
      await b.start();
      expect(b.payMethod, isNull);
      b.dispose();
    });
  });

  group('sync', () {
    test('an offline sync does not claim the prices are new', () async {
      final old = DateTime.now().subtract(const Duration(hours: 5));
      SharedPreferences.setMockInitialValues({
        'updated_v1': old.toIso8601String(),
      });
      final f = FakePrices()
        ..state = 'error'
        ..cached = [item('MSI RTX 4060 8GB', 17000)]
        ..synced = [item('MSI RTX 4060 8GB', 17000)];
      final s = AppState(prices: f);
      await s.start();
      await s.refresh();
      expect(s.lastUpdated!.difference(old).inSeconds.abs(), lessThan(2));
      expect(s.products.single.history, isEmpty); // nothing was read today
      s.dispose();
    });

    test('a sync that reached a store is recorded', () async {
      final f = FakePrices()..synced = [item('MSI RTX 4060 8GB', 17000)];
      final s = AppState(prices: f);
      await s.start();
      await s.refresh();
      expect(DateTime.now().difference(s.lastUpdated!).inMinutes, 0);
      expect(s.products.single.history, [17000]);
      s.dispose();
    });

    test('old prices are shown in hours and days, not 1440 minutes', () async {
      final s = AppState(live: false, seed: buildCatalog());
      await s.start();
      s.lastUpdated = DateTime.now().subtract(const Duration(hours: 3));
      expect(s.statusLine, contains('3 h'));
      s.lastUpdated = DateTime.now().subtract(const Duration(days: 2));
      expect(s.statusLine, contains('2 days'));
    });
  });

  group('online search', () {
    test('a second search waits its turn instead of being dropped', () async {
      final f = FakePrices()
        ..gate = Completer<void>()
        ..answers = {
          'ryzen 7600': [
            item('AMD Ryzen 5 7600 Processor', 9000, category: 'CPU'),
          ],
        };
      final s = AppState(prices: f);
      await s.start();
      final one = s.searchOnline('rtx 4060');
      final two = s.searchOnline('ryzen 7600');
      f.gate!.complete();
      await one;
      expect(await two, 1);
      expect(f.asked, ['rtx 4060', 'ryzen 7600']);
      s.dispose();
    });

    test('results are in the catalog when the search returns', () async {
      final f = FakePrices()
        ..answers = {
          'rtx 4060': [item('MSI RTX 4060 8GB', 17000)],
        };
      final s = AppState(prices: f);
      await s.start();
      await s.searchOnline('rtx 4060');
      expect(
        s.searchProducts('rtx 4060'),
        hasLength(1),
      ); // the scanner reads it now
      s.dispose();
    });

    test('a search that found nothing can be tried again', () async {
      final f = FakePrices();
      final s = AppState(prices: f);
      await s.start();
      await s.searchOnline('rtx 4060');
      await s.searchOnline('rtx 4060');
      expect(f.asked, hasLength(2));
      s.dispose();
    });

    test('a price read just now beats an older saved one', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final f = FakePrices()
        ..cached = [item('MSI RTX 4060 8GB', 17000, at: now - 86400000)]
        ..answers = {
          'rtx 4060': [item('MSI RTX 4060 8GB', 15500)],
        };
      final s = AppState(prices: f);
      await s.start();
      await s.searchOnline('rtx 4060');
      expect(s.products.single.amounts!.base, 15500);
      s.dispose();
    });
  });

  test('signing out clears target prices; untracking clears its own', () async {
    final s = AppState(live: false, seed: buildCatalog());
    await s.start();
    final a = s.products[0], b = s.products[1];
    await s.toggleAlert(a);
    await s.setTarget(a, 100);
    await s.toggleAlert(a);
    expect(s.targetFor(a), isNull);
    await s.toggleAlert(b);
    await s.setTarget(b, 100);
    s.signOut();
    expect(s.targets, isEmpty);
  });

  test('tracked prices follow the payment method and the region', () async {
    final s = AppState(
      prices: FakePrices()..cached = [item('MSI RTX 4060 8GB', 17000)],
    );
    await s.start();
    final p = s.products.single;
    await s.toggleAlert(p);
    for (final change in [
      () => s.setGovernorate(Governorate.upperEgypt),
      () => s.togglePay(ui.PayMethod.fawry),
    ]) {
      final before = s.alerts.single.total;
      change();
      expect(
        s.products.single.total,
        isNot(before),
        reason: 'test needs a fee',
      );
      expect(s.alerts.single.total, s.products.single.total);
    }
    s.dispose();
  });

  group('AI', () {
    AiReply text(String s) => AiReply([
      {'type': 'text', 'text': s},
    ], 'end_turn');
    const empty = AiReply([], 'end_turn');

    test('the AI gets the price and store of every part it lists', () async {
      appState = AppState(live: false, seed: buildCatalog());
      await appState.start();
      buildState.clear();
      final tool = builderAgent().tools.firstWhere((x) => x.name == 'build_pc');
      final r = await tool.run({
        'budget_egp': 60000,
        'use': 'gaming',
      }) as Map<String, Object?>;
      final parts = r['parts'] as Map;
      expect(parts, isNotEmpty);
      var sum = 0.0;
      for (final e in buildState.parts.entries) {
        final p = parts[e.key.name] as Map;
        expect(p['price_egp'], cheapest(e.value)!.round(), reason: '$p');
        expect(p['store'], isNotEmpty);
        sum += p['price_egp'] as int;
      }
      expect(r['parts_total_egp'], sum);
      buildState.clear();
    });

    test('an empty reply is asked again and never stored', () async {
      final sent = <List<Map<String, dynamic>>>[];
      final replies = [empty, text('EGP 17,000'), text('ok')];
      final a = AiAgent(
        system: 's',
        tools: const [],
        ask: (m, {required answerNow}) async {
          sent.add([...m]);
          return replies.removeAt(0);
        },
      );
      expect(await a.send('rtx 4060'), 'EGP 17,000');
      await a.send('next');
      expect(
        sent.last.any(
          (m) =>
              (m['content'] as Object) is List &&
              (m['content'] as List).isEmpty,
        ),
        isFalse,
      );
    });

    test(
      'two empty replies end in a clear error, history stays valid',
      () async {
        final sizes = <int>[];
        final replies = [empty, empty, text('ok')];
        final a = AiAgent(
          system: 's',
          tools: const [],
          ask: (m, {required answerNow}) async {
            sizes.add(m.length);
            return replies.removeAt(0);
          },
        );
        await expectLater(a.send('one'), throwsA(isA<AiException>()));
        expect(await a.send('two'), 'ok');
        expect(sizes.last, 1);
      },
    );

    test('a long chat drops its oldest turns, not everything', () async {
      var last = <Map<String, dynamic>>[];
      final a = AiAgent(
        system: 's',
        tools: const [],
        ask: (m, {required answerNow}) async {
          last = [...m];
          return text('ok');
        },
      );
      for (var i = 0; i < 40; i++) {
        await a.send('q$i');
        expect(last.length, lessThanOrEqualTo(56));
        expect(last.first['role'], 'user');
        expect(last.first['content'], isA<String>());
        if (i > 15) expect(last.length, greaterThan(30)); // context is kept
      }
    });

    test('"cheapest" looks at every match, not the first 80', () async {
      appState = AppState(
        live: false,
        seed: [
          for (var i = 0; i < 120; i++)
            part('Laptop model $i', 'Laptops', 30000.0 + i),
          part('HP Notebook 15', 'Laptops', 9000), // matches by category only
        ],
      );
      await appState.start();
      expect(aiSearch('laptop', sort: 'cheapest').first.name, 'HP Notebook 15');
    });
  });

  group('PC builder', () {
    test('a failed generate keeps the build the user made', () async {
      final cpu = part('AMD Ryzen 5 5600 AM4', 'CPU', 6000);
      appState = AppState(live: false, seed: [cpu]);
      await appState.start();
      buildState.clear();
      buildState.pick(Slot.cpu, cpu);
      appState = AppState(live: false, seed: const []);
      await appState.start();
      buildState.generate(); // nothing to build from
      appState = AppState(live: false, seed: [cpu]);
      await appState.start();
      expect(buildState.parts[Slot.cpu]?.id, cpu.id);
      buildState.clear();
    });

    test('boards with a longer suffix still show their socket', () {
      expect(Spec.boardSocket('gigabyte b650em gaming'), 'AM5');
      expect(Spec.boardSocket('asrock b760itx wifi'), 'LGA1700');
      expect(Spec.boardSocket('msi pro b650m-a'), 'AM5');
    });

    test('an LGA1700 board without a DDR type gives a warning', () {
      final c = checkBuild({
        Slot.motherboard: part('MSI PRO B760M-E', 'Motherboard', 5000),
        Slot.ram: part('Corsair 16GB DDR5 6000', 'RAM', 4000),
      });
      expect(
        c.where(
          (x) => x.level == CheckLevel.warn && x.key.startsWith('chk_ddr'),
        ),
        hasLength(1),
      );
    });

    test('auto-build never pairs a CPU upgrade with a PSU too small', () {
      final cat = [
        part('AMD Ryzen 5 5600 AM4', 'CPU', 6000),
        part('AMD Ryzen 9 5950X AM4', 'CPU', 16000),
        part('Gigabyte B550M AM4', 'Motherboard', 5000),
        part('Corsair 16GB DDR4 3200', 'RAM', 2500),
        part('MSI RTX 4070 Super 12GB', 'GPU', 30000),
        part('Kingston 1TB NVMe SSD', 'Storage', 3000),
        part('Corsair 550W 80 Plus Bronze', 'PSU', 2500),
        part('Corsair 850W 80 Plus Gold', 'PSU', 60000),
        part('Mid Tower ATX Case', 'Case', 2000),
        part('Deepcool AK400 Cooler', 'Cooler', 1500),
      ];
      final b = autoBuild(cat, 70000, BuildUse.gaming);
      final watts = systemWatts(b);
      expect(
        specOf(Slot.psu, b[Slot.psu]!).psuWatts!,
        greaterThanOrEqualTo(recommendedPsu(watts)),
      );
      expect(buildTotal(b), lessThanOrEqualTo(70000));
    });
  });

  test('medical, baby and audio "monitors" are not screens', () {
    for (final x in [
      'Granzia Digital Blood Pressure Monitor',
      'جهاز قياس ضغط الدم Monitor',
      'Motorola Video Baby Monitor 5 inch',
      'PreSonus Eris E3.5 Studio Monitor Speakers',
      'KZ ZSN Pro In-Ear Monitor',
      'Heart Rate Monitor Chest Strap',
    ]) {
      expect(Classifier.trusted(x, 'Monitors', 3500), isFalse, reason: x);
    }
    for (final x in [
      'Samsung Odyssey G3 24 inch Gaming Monitor 180Hz',
      'LG 27 inch IPS Monitor with Speakers',
      'Dell 24 Monitor for Home Studio, 75Hz',
    ]) {
      expect(Classifier.trusted(x, 'Monitors', 3500), isTrue, reason: x);
    }
  });

  group('sign-up', () {
    AuthResponse answer(List<Object?> identities) => AuthResponse(
      user: User.fromJson({
        'id': 'u1',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'aud': 'authenticated',
        'created_at': '2026-12-22T00:00:00Z',
        'identities': identities,
      }),
    );

    test('a taken email says so instead of "check your email"', () {
      expect(alreadyRegistered(answer([])), isTrue);
      expect(
        alreadyRegistered(
          answer([
            {
              'id': 'u1',
              'user_id': 'u1',
              'identity_id': 'i1',
              'identity_data': <String, dynamic>{},
              'provider': 'email',
              'created_at': '2026-12-22T00:00:00Z',
              'last_sign_in_at': '2026-12-22T00:00:00Z',
            },
          ]),
        ),
        isFalse,
      );
    });
  });

  group('typed by Egyptian users', () {
    test('phone numbers with Arabic digits or a bare 20', () {
      expect(normalizePhone('٠١٠١٢٣٤٥٦٧٨'), '+201012345678');
      expect(normalizePhone('201012345678'), '+201012345678');
    });

    testWidgets('the phone box accepts Arabic digits', (t) async {
      String? sent;
      await pumpApp(
        t,
        PhoneLoginScreen(send: (p) async => sent = p, verify: (_, _) async {}),
      );
      await t.enterText(find.byType(TextField), '٠١٠١٢٣٤٥٦٧٨');
      await t.tap(find.text('Send code'));
      await t.pump();
      expect(sent, '+201012345678');
      await t.pump(const Duration(seconds: 31));
    });

    testWidgets('the budget box accepts Arabic digits', (t) async {
      await pumpApp(t, const BuilderScreen());
      await t.enterText(find.byType(TextField).first, '٤٥٠٠٠');
      await t.tap(find.text('Auto-fill best build'));
      await t.pump(const Duration(seconds: 1));
      expect(buildState.budget, 45000);
    });

    test('governorates under other spellings still map', () {
      expect(governorateFor('Al Qahirah'), Governorate.cairoGiza);
      expect(governorateFor('Al Jizah'), Governorate.cairoGiza);
      expect(governorateFor('As Suways'), Governorate.delta);
      expect(governorateFor('الاسماعيلية'), Governorate.delta);
      expect(governorateFor('Fayoum'), Governorate.upperEgypt);
      expect(governorateFor('أسوان'), Governorate.upperEgypt);
      // Unknown name: the coordinates decide instead of "Upper Egypt".
      expect(governorateFor('Muhafazat X'), isNull);
    });
  });

  group('adding a store', () {
    test('messages follow the app language', () async {
      appLocale.value = const Locale('ar');
      final r = LiveRepository();
      expect(await r.addStore('', 'shop.com'), isNot(contains('Enter')));
      expect(await r.addStore('X', 'not a site'), isNot(contains('Enter')));
    });

    test('the same website is not added twice under two names', () async {
      final r = LiveRepository();
      expect(await r.addStore('Shop', 'https://shop-one.com'), isNull);
      expect(await r.addStore('Shop 2', 'www.shop-one.com/'), isNotNull);
    });
  });

  testWidgets('saving a target price closes cleanly', (t) async {
    final p = appState.products.first;
    await pumpApp(
      t,
      Builder(
        builder: (c) => TextButton(
          onPressed: () => editTarget(c, p),
          child: const Text('go'),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '٥٠٠');
    await t.tap(find.text('Save'));
    await t.pump(); // the dialog is still fading out
    t.view.physicalSize = const Size(400, 1200); // keyboard closing resizes it
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(appState.targetFor(p), 500);
  });

  testWidgets('a picked shopping area can be changed', (t) async {
    await pumpApp(t, const SingleChildScrollView(child: NearStoreCard()));
    await t.tap(find.text('Maadi'));
    await t.pumpAndSettle();
    expect(find.text('Smouha'), findsNothing);
    await t.tap(find.text('Change area'));
    await t.pumpAndSettle();
    expect(find.text('Smouha'), findsOneWidget);
  });

  test('prefs JSON stays readable by the previous version', () async {
    final a = AppState(prices: FakePrices());
    await a.start();
    await a.setStoreFees('Sigma Computer', 40, 0);
    a.dispose();
    final sp = await SharedPreferences.getInstance();
    expect((jsonDecode(sp.getString('prefs_v1')!) as Map)['fees'], isA<Map>());
    StoreProfile.overrides.clear();
  });
}
