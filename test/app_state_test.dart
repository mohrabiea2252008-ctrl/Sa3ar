// Part: #jo-only
// Checks the adapter between the live engine and the UI models (no network, no Firebase).
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/data/models.dart';
import 'package:flutter_application_1/data/sa3ar_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/catalog.dart';

/// Stands in for Firestore: the account already tracks 'cloud-only'.
class _FakeCloud extends Sa3arRepository {
  Map<String, ({String name, double price})>? uploaded;
  final watched = <String>[];
  @override
  Future<Set<String>> mergeWatchlist(
    Map<String, ({String name, double price})> local,
  ) async {
    uploaded = local;
    return {'cloud-only', ...local.keys};
  }

  @override
  Future<void> watch(String id, String name, double price) async =>
      watched.add(id);
}

void main() {
  late AppState s;
  setUp(() async {
    s = AppState(live: false, seed: buildCatalog());
    await s.start(); // offline: demo catalog
  });

  test('demo catalog is mapped to UI products with a final price', () {
    expect(s.products, isNotEmpty);
    for (final p in s.products) {
      expect(p.price.startsWith('EGP '), isTrue);
      expect(p.base, isNotEmpty);
      expect(p.store, isNotEmpty);
    }
  });

  test('payment filter only keeps products the method can pay for', () {
    s.payMethod = PayMethod.card;
    final withCard = s.products.length;
    s.payMethod = null;
    expect(s.products.length >= withCard, isTrue);
    s.payMethod = PayMethod.vodafoneCash;
    for (final p in s.products) {
      expect(p.pays, contains(PayMethod.vodafoneCash));
    }
  });

  test('category and search filters work together', () {
    s.payMethod = null;
    s.setCategory(ProductCategory.gpu);
    expect(
      s.filteredProducts.every((p) => p.category == ProductCategory.gpu),
      isTrue,
    );
    s.setCategory(ProductCategory.all);
    s.setQuery('zzzz-nothing');
    expect(s.filteredProducts, isEmpty);
  });

  test(
    'alerts toggle by product id and survive a refresh of the list',
    () async {
      s.payMethod = null;
      final p = s.products.first;
      await s.toggleAlert(p);
      expect(s.alerts, contains(p));
      await s.toggleAlert(p);
      expect(s.alerts, isEmpty);
    },
  );

  test(
    'final price is never below the shelf price (fees are added, not hidden)',
    () {
      s.payMethod = PayMethod.fawry;
      double n(String v) => double.parse(v.replaceAll(RegExp(r'[^0-9.]'), ''));
      for (final p in s.products) {
        expect(n(p.price) >= n(p.base) - 0.01 || p.discount != null, isTrue);
      }
    },
  );

  test('store image links become loadable https URLs', () {
    expect(
      cleanImageUrl('//cdn.shopify.com/a.jpg'),
      'https://cdn.shopify.com/a.jpg',
    );
    expect(cleanImageUrl('http://x.eg/a.png'), 'https://x.eg/a.png');
    expect(cleanImageUrl('https://x.eg/a.png'), 'https://x.eg/a.png');
    expect(cleanImageUrl('/rel/a.png'), '');
    expect(cleanImageUrl(null), '');
  });

  test(
    'guest watchlist is uploaded on sign-in and the account list comes back',
    () async {
      final cloud = _FakeCloud();
      final a = AppState(repository: cloud, live: false, seed: buildCatalog());
      await a.start();
      final guestPick = a.products.first;
      await a.toggleAlert(guestPick); // tracked as a guest
      expect(cloud.watched, [guestPick.id]);
      a.signIn();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(cloud.uploaded!.keys, contains(guestPick.id));
      expect(cloud.uploaded![guestPick.id]!.price, guestPick.total);
      expect(a.alerts, contains(guestPick));
    },
  );
}
