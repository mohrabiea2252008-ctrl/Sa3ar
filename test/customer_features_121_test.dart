// Part: #jo-only
// The new helpers of 1.2.1, without any screen: password help, copied-link search, "is
// this deal real", FPS guess, specs, saved builds, recent searches, sharing, cart split.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/compare_state.dart';
import 'package:flutter_application_1/core/password.dart';
import 'package:flutter_application_1/core/share_build.dart';
import 'package:flutter_application_1/core/smart_paste.dart';
import 'package:flutter_application_1/data/models.dart' show ProductCategory;
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart' hide SortBy;
import 'package:flutter_application_1/engine/insight.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Offer o(String store, double base) => Offer(
  store: store,
  title: 't',
  url: 'https://$store.example/x',
  base: base,
  fees: const {PayMethod.card: 0},
  inStock: true,
);

Product part(String id, String cat, Map<String, double> prices) => Product(
  id: id,
  name: id,
  category: cat,
  history: [],
  offers: [for (final e in prices.entries) o(e.key, e.value)],
);

/// A repository with no stores: the app starts from what the phone remembers.
class _Quiet extends LiveRepository {
  @override
  List<LiveSource> get sources => [];
  @override
  Future<List<Listing>> loadCache() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('password help', () {
    test('says exactly what is missing', () {
      expect(passwordMisses(''), PwRule.values.toSet());
      expect(passwordMisses('abcd'), {
        PwRule.length,
        PwRule.letters,
        PwRule.number,
        PwRule.symbol,
      });
      expect(passwordMisses('Abcdefg1'), {PwRule.symbol});
      expect(passwordMisses('Abcdef1@'), isEmpty);
      expect(passwordMisses('Abcdef٣@'), isEmpty); // Arabic digits count
    });

    test('a common password is never strong, however long', () {
      expect(passwordScore(''), 0);
      expect(passwordScore('Password123!'), 1);
      expect(passwordScore('aaaaaaaaaaaaaaaa'), 1);
      expect(passwordScore('Ab1@'), 1); // every kind, but far too short
      expect(passwordScore('Kz7!mQp2'), 4);
    });

    test('the suggested one is always strong and never repeats', () {
      final seen = <String>{};
      for (var i = 0; i < 300; i++) {
        final p = strongPassword();
        expect(p.length, 16);
        expect(passwordMisses(p), isEmpty, reason: p);
        expect(passwordScore(p), 4);
        expect(p, isNot(matches('[0O1lIio]')));
        seen.add(p);
      }
      expect(seen.length, 300);
    });
  });

  group('search what was copied', () {
    test('a product name stays as it is', () {
      expect(searchFromCopied('  MSI RTX 4060\n Ventus '), 'MSI RTX 4060');
    });
    test('a link becomes the product name inside it', () {
      expect(
        searchFromCopied(
          'شوف ده https://www.noon.com/egypt-en/msi-rtx-4060-ventus-2x/N53400123A/p/?o=1',
        ),
        'msi rtx 4060 ventus 2x',
      );
      expect(
        searchFromCopied('https://shop.example/products/amd-ryzen-5-7600.html'),
        'amd ryzen 5 7600',
      );
    });
    test('nothing useful means no search', () {
      for (final s in [null, '', '   ', '12345678', 'https://a.example/']) {
        expect(searchFromCopied(s), isNull, reason: '$s');
      }
    });
  });

  group('is this deal real', () {
    final today = DateTime(2026, 12, 22);
    List<DateTime?> days(List<int> ago) => [
      for (final d in ago) today.subtract(Duration(days: d)),
    ];
    PriceTruth? judge(double now, double? was, List<double> h, List<int> ago) =>
        priceTruth(now, was, h, days(ago), today: today);

    test('silent until there is a week of prices', () {
      expect(judge(900, 1000, [1000, 1000], [9, 5]), isNull);
      expect(judge(900, 1000, [1000, 1000, 1000], [5, 4, 3]), isNull);
      expect(judge(900, 1000, [], []), isNull);
    });
    test('lowest, normal and marked up', () {
      expect(
        judge(900, 1000, [1000, 1000, 1000], [20, 12, 5]),
        PriceTruth.lowest,
      );
      expect(
        judge(1000, null, [1000, 1000, 1000], [20, 12, 5]),
        PriceTruth.normal,
      );
      // Says "was 1500", yet it never cost more than 1000 here.
      expect(
        judge(1000, 1500, [1000, 990, 1000], [20, 12, 5]),
        PriceTruth.markedUp,
      );
      // Raised last week, then "discounted" back to the old price.
      expect(
        judge(1000, 1200, [1000, 1000, 1000, 1200], [25, 18, 12, 4]),
        PriceTruth.markedUp,
      );
    });
    test('prices older than 30 days do not count', () {
      expect(
        judge(900, null, [500, 1000, 1000, 1000], [60, 20, 12, 5]),
        PriceTruth.lowest,
      );
      expect(last30Days([1, 2, 3], days([40, 10, 1]), today: today).prices, [
        2,
        3,
      ]);
    });
  });

  group('how will it run', () {
    test('a balanced, a CPU-bound and a GPU-bound PC', () {
      expect(
        pcCheck('AMD Ryzen 5 7600', 'MSI RTX 4070 Ventus')!.holds,
        Holds.nothing,
      );
      expect(
        pcCheck('AMD Ryzen 5 3600', 'Gigabyte RTX 4090 Gaming OC')!.holds,
        Holds.cpu,
      );
      expect(
        pcCheck('Intel Core i7-14700K', 'ASUS GTX 1650 4GB')!.holds,
        Holds.gpu,
      );
    });
    test(
      'higher resolution is never faster, and unknown parts get no guess',
      () {
        final c = pcCheck('Intel Core i5-12400F', 'Zotac RTX 4060 8GB')!;
        expect(c.fhd, greaterThanOrEqualTo(c.qhd));
        expect(c.qhd, greaterThan(c.uhd));
        expect(pcCheck('Mystery CPU', 'RTX 4060'), isNull);
        expect(pcCheck('AMD Ryzen 5 7600', 'Some old card'), isNull);
      },
    );
  });

  test('specs for the compare table come from the title', () {
    final s = specsOf(
      'Laptops',
      'Lenovo Legion 5 15.6" 165Hz i7-13650HX 16GB DDR5 512GB SSD RTX 4060 8GB',
    );
    expect(s['ram'], contains('16'));
    expect(s['storage'], contains('512'));
    expect(s['hz'], contains('165'));
    expect(s['gpu'], contains('4060'));
    expect(specsOf('Laptops', 'Laptop'), isEmpty);
  });

  group('cart split', () {
    test('never more than three stores when three can do it', () {
      final items = [
        part('a', 'CPU', {'S1': 1000, 'S5': 1010}),
        part('b', 'GPU', {'S2': 1000, 'S5': 1010}),
        part('c', 'RAM', {'S3': 1000, 'S5': 1010}),
        part('d', 'PSU', {'S4': 1000, 'S5': 1010}),
      ];
      final r = optimizeCart(items, PayMethod.card, Governorate.cairoGiza);
      expect(r.split!.stores.length, lessThanOrEqualTo(3));
      expect(r.single!.stores, ['S5']);
      expect(r.split!.pick.length, 4);
      expect(r.saved, greaterThanOrEqualTo(0));
    });

    test('as good as trying every way to buy (200 random carts)', () {
      // The shop rules once more, written plainly, to check the clever version against.
      double pay(List<(Product, Offer)> pick) {
        final by = <String, List<(Product, Offer)>>{};
        for (final x in pick) {
          (by[x.$2.store] ??= []).add(x);
        }
        var sum = 0.0;
        for (final e in by.entries) {
          final sub = e.value.fold<double>(0, (a, x) => a + x.$2.base);
          sum +=
              sub +
              Governorate.delta.ship(
                StoreProfile.delivery(e.key, e.value.first.$1.category, sub),
              ) +
              StoreProfile.payFee(PayMethod.card, sub);
        }
        return sum;
      }

      final rnd = Random(7);
      var worst = 0.0, off = 0;
      for (var n = 0; n < 200; n++) {
        final stores = ['Sigma Computer', 'Raya', 'El Badr', 'Compumarts'];
        final items = [
          for (var i = 0; i < 4; i++)
            part('p$i', ['CPU', 'GPU', 'RAM', 'PSU'][i], {
              for (final s in stores)
                if (rnd.nextInt(3) > 0) s: 300.0 + rnd.nextInt(1500),
            }),
        ];
        final r = optimizeCart(items, PayMethod.card, Governorate.delta);
        if (items.any((p) => p.offers.isEmpty)) {
          expect(r.split, isNull);
          continue;
        }
        double? best;
        void walk(int i, List<(Product, Offer)> pick) {
          if (i == items.length) {
            if ({for (final x in pick) x.$2.store}.length > 3) return;
            final c = pay(pick);
            if (best == null || c < best!) best = c;
            return;
          }
          for (final o in items[i].offers) {
            walk(i + 1, [...pick, (items[i], o)]);
          }
        }

        walk(0, []);
        if (best == null) continue; // needs four stores
        expect(r.split!.total, greaterThanOrEqualTo(best! - 0.01));
        if (r.split!.total > best! + 0.01) off++;
        worst = max(worst, r.split!.total - best!);
      }
      expect((off, worst), (0, 0.0));
    });

    test('38 stores and 20 items stay quick', () {
      final rnd = Random(3);
      final items = [
        for (var i = 0; i < 20; i++)
          part('p$i', 'RAM', {
            for (var s = 0; s < 38; s++)
              if (rnd.nextInt(4) > 0) 'Store$s': 500.0 + rnd.nextInt(5000),
          }),
      ];
      final w = Stopwatch()..start();
      optimizeCart(items, PayMethod.card, Governorate.cairoGiza);
      expect(w.elapsedMilliseconds, lessThan(1500));
    });
  });

  group('saved builds', () {
    setUp(() async {
      appState = AppState(live: false);
      await appState.start();
    });

    test('new, duplicate, rename, delete and undo', () {
      final b = BuildState();
      b.pick(Slot.cpu, part('cpu', 'CPU', {'S': 1}));
      b.renameBuild(0, '  My 50K Build ');
      expect(b.nameOf(0), 'My 50K Build');
      b.duplicateBuild(0, 'Budget option');
      expect(b.active, 1);
      expect(b.builds[1].ids, {Slot.cpu: 'cpu'});
      b.pick(Slot.gpu, part('gpu', 'GPU', {'S': 1}));
      expect(b.builds[0].ids.containsKey(Slot.gpu), isFalse); // a real copy
      final undo = b.deleteBuild(1);
      expect(b.builds.length, 1);
      expect(b.active, 0);
      undo();
      expect(b.builds.length, 2);
      expect(b.active, 1);
      expect(b.nameOf(1), 'Budget option');
    });

    test(
      'deleting the only one leaves an empty one, and undo brings it back',
      () {
        final b = BuildState()..pick(Slot.cpu, part('cpu', 'CPU', {'S': 1}));
        final undo = b.deleteBuild(0);
        expect(b.builds.single.ids, isEmpty);
        undo();
        expect(b.builds.single.ids, {Slot.cpu: 'cpu'});
        expect(b.active, 0);
      },
    );

    test('clearing can be undone, and stops at 12 builds', () {
      final b = BuildState()..pick(Slot.cpu, part('cpu', 'CPU', {'S': 1}));
      final undo = b.clear();
      expect(b.builds.first.ids, isEmpty);
      undo();
      expect(b.builds.first.ids, {Slot.cpu: 'cpu'});
      for (var i = 0; i < 30; i++) {
        b.newBuild();
      }
      expect(b.builds.length, BuildState.maxBuilds);
    });

    test(
      'they survive a restart, and the single build of 1.2.0 is kept',
      () async {
        SharedPreferences.setMockInitialValues({
          'build_v1': jsonEncode({
            'slots': {'cpu': 'old-cpu'},
            'use': 'work',
            'budget': 41000,
          }),
        });
        final a = BuildState();
        await a.load();
        expect(a.builds.single.ids, {Slot.cpu: 'old-cpu'});
        expect(a.budget, 41000);
        a.duplicateBuild(0, 'Two');
        await pumpEventQueue();
        final b = BuildState();
        await b.load();
        expect(b.builds.length, 2);
        expect(b.active, 1);
        expect(b.nameOf(1), 'Two');
      },
    );
  });

  group('small things the app remembers', () {
    test('recent searches: newest first, no doubles, with undo', () async {
      appState = AppState(prices: _Quiet());
      addTearDown(appState.dispose);
      await appState.start();
      for (final q in ['rtx 4060', 'ryzen 5', 'RTX 4060']) {
        appState.rememberSearch(q);
      }
      expect(appState.recent.length, 2);
      expect(appState.recent.first.toLowerCase(), 'rtx 4060');
      final undo = appState.clearRecent();
      expect(appState.recent, isEmpty);
      undo();
      expect(appState.recent.length, 2);
      await pumpEventQueue();
      final next = AppState(prices: _Quiet());
      addTearDown(next.dispose);
      await next.start();
      expect(next.recent.length, 2);
    });

    test('tab, sort and filters come back after a restart', () async {
      appState = AppState(prices: _Quiet());
      addTearDown(appState.dispose);
      await appState.start();
      appState
        ..setTab(3)
        ..setSort(SortBy.priceLow)
        ..setCategory(ProductCategory.gpu);
      await pumpEventQueue();
      final next = AppState(prices: _Quiet());
      addTearDown(next.dispose);
      await next.start();
      expect(next.sortBy, SortBy.priceLow);
      expect(next.category, ProductCategory.gpu);
      expect(next.narrowed, isTrue);
      next.clearAll();
      expect(next.narrowed, isFalse);
      expect(next.category, ProductCategory.all);
      expect((await SharedPreferences.getInstance()).getInt('tab_v1'), 3);
    });
  });

  test('compare keeps two; a third replaces the older one', () async {
    appState = AppState(
      live: false,
      seed: [
        for (final n in ['One', 'Two', 'Three']) part(n, 'CPU', {'Sigma': 100}),
      ],
    );
    await appState.start();
    final p = appState.products.take(3).toList();
    compareState.clear();
    for (final x in p) {
      compareState.toggle(x);
    }
    expect(compareState.items.map((e) => e.id), [p[1].id, p[2].id]);
    compareState.toggle(p[1]);
    expect(compareState.items.single.id, p[2].id);
    compareState.clear();
  });

  test('a build shared in Arabic reads right to left', () {
    final cpu = part('AMD Ryzen 5 7600', 'CPU', {'Sigma': 9000});
    final s = buildShareText(
      {Slot.cpu: cpu},
      null,
      ar: true,
      name: 'تجميعة 50',
    );
    expect(s, contains('المعالج: AMD Ryzen 5 7600'));
    expect(s, contains('جنيه'));
    expect(s, contains('الإجمالي'));
    expect(s, isNot(contains('Total')));
    // A link stands alone with nothing in front of it, or chats do not open it.
    for (final line
        in s
            .split('\n')
            .where((l) => l.isNotEmpty && !l.startsWith('https://'))) {
      expect(line.startsWith('\u200f'), isTrue, reason: line);
    }
    final en = buildShareText({Slot.cpu: cpu}, null);
    expect(en, contains('CPU: AMD Ryzen 5 7600'));
    expect(en, contains('Total'));
  });
}
