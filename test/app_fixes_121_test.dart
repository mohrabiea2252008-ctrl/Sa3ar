// Part: #jo-only
// Bugs 104 to 109 in the search, the builder, the lists and the price record.
import 'dart:async';

import 'package:flutter/material.dart' show Locale;
import 'package:flutter_application_1/core/ai_tools.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/data/models.dart' show Stock;
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart' hide SortBy;
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Listing l(
  String title,
  double price, {
  String store = 'Sigma',
  bool soon = false,
  int? at,
  String? cat,
}) => Listing(
  feed: store,
  store: store,
  title: title,
  url: 'https://$store.example/${title.hashCode}',
  category: cat ?? Classifier.category(title) ?? '?',
  price: soon ? 0 : price,
  inStock: !soon,
  comingSoon: soon,
  at: at,
);

List<Product> group(List<Listing> ls, [Map<String, List<double>>? h]) =>
    ProductMatcher.group(ls, h ?? {});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group104();
  group105();
  group106();
  group107();
  group108();
  group109();
}

void group104() {
  final shop = group([
    l('Lenovo Legion 5 Laptop i7-13650HX 16GB DDR5 256GB SSD RTX 4060', 60000),
    l('Gaming PC Ryzen 5 7600 RTX 4060 32GB DDR5 256GB SSD', 45000),
    l('Kingston Fury 256GB (4x64GB) DDR5 6000MHz Desktop Memory Kit', 40000),
    l('Corsair Vengeance 32GB (2x16GB) DDR5 6000MHz', 9000),
    l('Kingston NV2 256GB NVMe SSD', 1500),
    l('MSI GeForce RTX 4060 Ventus 2X 8GB', 16000),
    l('MSI PRO B650M-A WiFi AM5 DDR5 Motherboard', 8000),
  ]);
  String? first(String q) => SearchEngine(shop).search(q).firstOrNull?.category;

  test(
    '104: "ddr5 256gb" shows memory first, not a laptop with both words',
    () {
      expect(first('ddr5 256gb'), 'RAM');
      expect(first('ddr5 256 gb'), 'RAM');
      expect(first('256gb ddr 5'), 'RAM');
    },
  );
  test('104: the part comes before a PC that only contains it', () {
    expect(first('256gb ssd'), 'Storage');
    expect(first('rtx 4060'), 'GPU');
    expect(first('b650'), 'Motherboard');
  });
  test('104: asking for a laptop still gives a laptop', () {
    expect(first('laptop rtx 4060'), 'Laptops');
    expect(first('laptop ddr5 256gb'), 'Laptops');
  });
  test('104: laptops are still in the results, only lower', () {
    final r = SearchEngine(shop).search('rtx 4060').map((p) => p.category);
    expect(r, containsAll(['GPU', 'Laptops', 'Prebuilt PCs']));
  });
}

void group105() {
  test('105: Threadripper and Threadripper PRO are processors', () {
    for (final t in [
      'AMD Ryzen Threadripper 7960X 24-Core 48-Thread sTR5 350W Processor',
      'AMD Threadripper PRO 7995WX 96 Cores 5.1GHz',
      'AMD Ryzen Threadripper PRO 5975WX 32-Core Workstation Processor',
      'Threadripper 3970X Tray',
      'معالج AMD Ryzen Threadripper 9980X',
    ]) {
      expect(Classifier.category(t), 'CPU', reason: t);
      expect(Classifier.modelKey('CPU', t), startsWith('THREADRIPPER'));
    }
    expect(
      Classifier.modelKey('CPU', 'AMD Threadripper PRO 7995WX 96 Cores'),
      Classifier.modelKey('CPU', 'AMD Ryzen Threadripper 7995WX Processor'),
    );
  });
  test('105: a board, a cooler and a whole PC for it are not processors', () {
    expect(
      Classifier.category(
        'ASUS Pro WS TRX50-SAGE WiFi Motherboard for AMD Threadripper 7000 sTR5',
      ),
      'Motherboard',
    );
    expect(
      Classifier.category('Noctua NH-U14S TR5-SP6 CPU Cooler for Threadripper'),
      'Cooler',
    );
    expect(
      Classifier.category(
        'Workstation PC Threadripper 7960X RTX 4090 128GB DDR5 2TB SSD',
      ),
      'Prebuilt PCs',
    );
  });
  test('105: the builder knows its socket and power', () {
    final c = Spec.of('CPU', 'THREADRIPPER 7960X');
    expect(c.socket, 'sTR5');
    expect(c.watts, 350);
    expect(Spec.of('CPU', 'THREADRIPPER PRO 5975WX').socket, 'sWRX8');
    expect(Spec.of('Motherboard', 'ASUS TRX50-SAGE WiFi').socket, 'sTR5');
    expect(Spec.of('Motherboard', 'ASUS TRX50-SAGE WiFi').ddr, 5);
  });
}

void group106() {
  test('106: opening a product moves it up in Most viewed at once', () {
    final s = AppState(
      live: false,
      seed: group([
        l('MSI GeForce RTX 4060 Ventus 2X 8GB', 16000),
        l('AMD Ryzen 5 7600 Processor', 9000),
      ]),
    )..start();
    addTearDown(s.dispose);
    s.setSort(SortBy.viewed);
    final last = s.filteredProducts.last;
    var told = 0;
    s.addListener(() => told++);
    s.noteView(last.id);
    expect(told, 1, reason: 'the list on screen must be told');
    expect(s.filteredProducts.first.id, last.id);
  });
}

/// A store that answers when the test says so.
class _Slow extends LiveSource {
  final waits = <Completer<List<Listing>>>[];
  @override
  String get name => 'Slow';
  @override
  Future<List<Listing>> fetch(Ctx c) {
    waits.add(Completer());
    return waits.last.future;
  }
}

class _Repo extends LiveRepository {
  final slow = _Slow();
  @override
  List<LiveSource> get sources => [slow];
}

/// Hands the app whatever the test puts in it.
class _Fed extends LiveRepository {
  List<Listing> synced = [], one = [];
  void Function(SourceStatus)? tell;
  String why = '', state = 'ok';
  Completer<void>? hold;
  void Function(List<Listing>)? partial;
  @override
  Future<List<Listing>> loadCache() async => [];
  @override
  Future<List<Listing>> refresh(
    void Function(SourceStatus) onStatus, {
    void Function(List<Listing>)? onPartial,
    bool force = false,
  }) async {
    partial = onPartial;
    onStatus(
      SourceStatus('Sigma')
        ..state = state
        ..why = why,
    );
    await hold?.future;
    return synced;
  }

  @override
  Future<List<Listing>?> refreshStore(
    String name,
    void Function(SourceStatus) onStatus,
  ) async => one;
}

Future<void> _wait([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void group107() {
  for (final (why, en) in const [
    ('timeout', 'Timed out'),
    ('blocked', 'Store blocked the request'),
    ('nomatch', 'No matching products'),
    ('address', 'Website not found'),
    ('certificate', "Store's security certificate expired"),
  ]) {
    test('107: a store that failed by $why says so', () async {
      final f = _Fed()
        ..state = 'no data'
        ..why = why;
      final s = AppState(prices: f);
      await s.start();
      final name = s.stores.first.name;
      s.status[name] = SourceStatus(name)
        ..state = 'no data'
        ..why = why;
      expect(s.stores.first.issue, en);
      appLocale.value = const Locale('ar');
      expect(s.stores.first.issue, isNot(contains(RegExp('[A-Za-z]'))));
      appLocale.value = const Locale('en');
      s.status[name] = SourceStatus(name)
        ..state = 'ok'
        ..count = 3;
      expect(s.stores.first.issue, '');
      s.dispose();
    });
  }
}

void group108() {
  const gpu = 'MSI GeForce RTX 4060 Ventus 2X 8GB';
  Listing at(double price) => l(gpu, price, store: 'Slow');

  test('108: a slow old fetch does not overwrite a newer one', () async {
    final r = _Repo();
    final sync = r.refresh((_) {}, force: true);
    await _wait();
    final single = r.refreshStore('Slow', (_) {});
    await _wait();
    expect(r.slow.waits, hasLength(2));
    r.slow.waits[1].complete([at(15000)]); // started second, landed first
    expect((await single)!.single.price, 15000);
    r.slow.waits[0].complete([at(17000)]); // the older read arrives late
    expect((await sync).single.price, 15000);
    expect((await r.loadCache()).single.price, 15000);
  });

  test('108: the list and the record keep the newer price', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final f = _Fed()
      ..hold = Completer()
      ..synced = [l(gpu, 17000, at: now - 60000)]
      ..one = [l(gpu, 15000, at: now)];
    final s = AppState(prices: f);
    await s.start();
    final sync = s.refresh();
    await _wait();
    await s.refreshStore('Sigma');
    expect(s.products.single.amounts!.base, 15000);
    f.partial!([l(gpu, 17000, at: now - 60000)]); // the sync's older copy
    await _wait(500);
    expect(s.products.single.amounts!.base, 15000);
    f.hold!.complete();
    await sync;
    expect(s.products.single.amounts!.base, 15000);
    expect(s.products.single.history, [15000]);
    s.dispose();
  });

  test(
    '108: a point older than the last recorded one is not written',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      const id = 'GPU|RTX 4060';
      SharedPreferences.setMockInitialValues({
        'history_v1': '{"$id":[15000]}',
        'history_times_v1': '{"$id":[$now]}',
      });
      final f = _Fed()..synced = [l(gpu, 17000, at: now - 3600000)];
      final s = AppState(prices: f);
      await s.start();
      await s.refresh();
      expect(s.products.single.history, [15000]);
      s.dispose();
    },
  );
}

void group109() {
  const card = 'MSI GeForce RTX 5060 Ventus 2X 8GB';
  Future<AppState> shop(List<Listing> ls) async {
    final s = AppState(prices: _Fed()..synced = ls);
    await s.start();
    await s.refresh();
    return s;
  }

  test(
    '109: a coming-soon item is listed, with no price and not counted',
    () async {
      final s = await shop([
        l(card, 0, soon: true),
        l('AMD Ryzen 5 7600 Processor', 9000),
      ]);
      final soon = s.products.firstWhere((p) => p.name.contains('5060'));
      expect(soon.stock, Stock.soon);
      expect(soon.forSale, isFalse);
      expect(soon.total, isNull);
      expect(priceText(soon), 'Coming soon');
      expect(soon.offers, 0);
      expect(s.offerCount, 1);
      expect(s.offersFor(soon), isEmpty);
      expect(soon.history, isEmpty, reason: 'no fake price may be recorded');
      // Cheapest first must not put it on top as "EGP 0".
      s.setSort(SortBy.priceLow);
      expect(s.filteredProducts.last.id, soon.id);
      s.setPriceRange(1, 100000);
      expect(s.filteredProducts, isNot(contains(soon)));
      s.dispose();
    },
  );

  test('109: one store that sells it now makes it a normal product', () async {
    final s = await shop([
      l(card, 0, soon: true),
      l(card, 19000, store: 'Badr'),
    ]);
    expect(s.products.single.stock, Stock.forSale);
    expect(s.products.single.amounts!.base, 19000);
    expect(s.products.single.offers, 1);
    s.dispose();
  });

  test('109: the auto-build never picks one', () {
    final parts = group([l(card, 0, soon: true)]);
    expect(parts.single.comingSoon, isTrue);
    expect(cheapest(parts.single), isNull);
    expect(autoBuild(parts, 100000, BuildUse.gaming), isEmpty);
  });

  test('109: the AI is told there is no price', () async {
    final old = appState;
    appState = await shop([l(card, 0, soon: true)]);
    expect(aiSearch('rtx 5060'), isEmpty);
    expect(buildState.parts, isEmpty);
    appState.dispose();
    appState = old;
  });

  test('a tracked item that comes back is announced once', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final f = _Fed()..synced = [l(card, 0, soon: true, at: now + 1)];
    final s = AppState(prices: f);
    await s.start();
    await s.refresh();
    await s.toggleAlert(s.products.single);
    f.synced = [l(card, 19000, at: now + 2)];
    await s.refresh();
    expect(s.news.values, ['arrived']);
    expect(s.fresh!.$1.amounts!.base, 19000);
    s.noteView(s.alerts.single.id);
    expect(s.news, isEmpty);
    // sold out again, another item still there
    f.synced = [l('MSI GeForce RTX 4060 Ventus 2X 8GB', 16000, at: now + 3)];
    await s.refresh();
    expect(s.alerts.single.stock, Stock.gone);
    expect(priceText(s.alerts.single), 'Out of stock');
    // and it is still listed after a restart
    s.dispose();
    final s2 = AppState(prices: f);
    await s2.start();
    await s2.refresh();
    expect(s2.alerts.single.stock, Stock.gone);
    s2.dispose();
  });

  test('not loaded yet is not the same as sold out', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final f = _Fed()..synced = [l(card, 19000, at: now + 1000)];
    final s = AppState(prices: f);
    await s.start();
    await s.refresh();
    await s.toggleAlert(s.products.single);
    s.dispose();
    // Next start: only another store has answered so far.
    final g = _Fed()
      ..synced = [
        l('AMD Ryzen 5 7600 Processor', 9000, store: 'Badr', at: now + 5000),
      ];
    final s2 = AppState(prices: g);
    await s2.start();
    await s2.refresh();
    expect(s2.alerts, isEmpty);
    expect(s2.news, isEmpty);
    s2.dispose();
  });
}
