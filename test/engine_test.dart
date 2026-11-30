import 'package:sa3ar/core.dart';
import 'package:flutter_test/flutter_test.dart';

Product byId(String id) => buildCatalog().firstWhere((p) => p.id == id);

Listing L(String store, String title, double price, {bool inStock = true, double? old, String cat = 'GPU'}) =>
    Listing(feed: store, store: store, title: title, url: 'https://$store/${title.hashCode}', category: cat, price: price, inStock: inStock, oldPrice: old);

void main() {
  group('price engine', () {
    test('final price = base + fee + shipping - promo', () {
      final amazon = byId('ps5').offers.firstWhere((o) => o.store == 'Amazon EG');
      expect(amazon.total(PayMethod.card), 28000);
    });

    test('tie goes to the verified seller (PUBG, card)', () {
      final ranked = PriceEngine.rank(byId('pubg'), PayMethod.card);
      expect(ranked[0].total(PayMethod.card), ranked[1].total(PayMethod.card));
      expect(ranked.first.store, 'Carry1st Shop');
    });

    test('stores that do not accept a payment method are filtered out', () {
      expect(PriceEngine.rank(byId('pubg'), PayMethod.wallet).length, 1);
    });

    test('discount comes from the old price; Amazon EG and Noon EG take cards only', () {
      final o = Offer(store: 'X', base: 800, oldPrice: 1000, fees: {});
      expect(o.off, 20);
      expect(StoreProfile.fees('Noon EG').keys, [PayMethod.card]);
      expect(StoreProfile.fees('Other').length, 4);
    });

    test('out-of-stock offers are never ranked', () {
      final p = Product(id: 'x', name: 'X', category: 'GPU', history: const [], offers: [
        Offer(store: 'Cheap', base: 100, fees: {PayMethod.card: 0}, inStock: false),
        Offer(store: 'Real', base: 120, fees: {PayMethod.card: 0}),
      ]);
      expect(PriceEngine.rank(p, PayMethod.card).map((o) => o.store), ['Real']);
      expect(ProductFilter.view(Product(id: 'y', name: 'Y', category: 'GPU', history: const [], offers: [Offer(store: 'S', base: 1, fees: {PayMethod.card: 0}, inStock: false)]), const Filters()), isNull);
    });
  });

  group('fees and delivery', () {
    test('payment method changes the final price', () {
      final p = ProductMatcher.group([L('Sigma Computer', 'MSI RTX 4060 Ventus', 10000)], {}).first;
      final o = p.offers.first;
      expect(o.shipping, 60);
      expect(o.total(PayMethod.card), 10060);
      expect(o.total(PayMethod.wallet), 10075);
      expect(o.total(PayMethod.instapay), 10070);
      expect(o.total(PayMethod.fawry), 10065);
    });

    test('gift cards have no delivery; free-delivery threshold works', () {
      final g = ProductMatcher.group([L('Sigma Computer', 'Steam Gift Card 100', 500, cat: 'Gift cards')], {}).first.offers.first;
      expect(g.shipping, 0);
      expect(StoreProfile.delivery('Amazon EG', 'GPU', 400), 30);
      expect(StoreProfile.delivery('Amazon EG', 'GPU', 600), 0);
    });

    test('store fees can be overridden', () {
      StoreProfile.overrides['Sigma Computer'] = const StoreFees(100, 5000);
      expect(StoreProfile.delivery('Sigma Computer', 'GPU', 1000), 100);
      StoreProfile.overrides.clear();
      expect(StoreProfile.delivery('Sigma Computer', 'GPU', 1000), 60);
    });
  });

  group('search and matching', () {
    test('search tolerates typos and Arabic aliases', () {
      final engine = SearchEngine(buildCatalog());
      expect(engine.search('plastation').first.id, 'ps5');
      expect(engine.search('ببجي').map((p) => p.id), contains('pubg'));
    });

    test('classifier sorts GPU / CPU / RAM / gift cards / recharge', () {
      expect(Classifier.category('ASUS Dual GeForce RTX 4060 Ti 8GB'), 'GPU');
      expect(Classifier.category('AMD Ryzen 5 5600X Processor'), 'CPU');
      expect(Classifier.category('Corsair Vengeance 2x16GB DDR5 6000MHz'), 'RAM');
      expect(Classifier.category('TV Wall Mount Bracket'), isNull);
      expect(Classifier.category('Discord Nitro 1 Month'), 'Gift cards');
      expect(Classifier.category('Vodafone Recharge Card 50 EGP'), 'Recharge');
    });

    test('same GPU model from two stores becomes one product with two offers', () {
      final ps = ProductMatcher.group([
        const Listing(feed: 'a', store: 'Sigma', title: 'MSI RTX 4060 Ti Ventus', url: 'u1', category: 'GPU', price: 20000),
        const Listing(feed: 'b', store: 'Badr', title: 'Gigabyte GeForce RTX 4060 Ti Eagle', url: 'u2', category: 'GPU', price: 19500),
      ], {});
      expect(ps.length, 1);
      expect(ps.first.offers.length, 2);
    });

    test('out-of-stock listings never become offers or products', () {
      final ps = ProductMatcher.group([
        L('A', 'MSI RTX 4060 Ventus', 16000),
        L('B', 'Gigabyte RTX 4060 Eagle', 15000, inStock: false),
        L('C', 'Zotac RTX 4070 Twin', 30000, inStock: false),
      ], {});
      expect(ps.length, 1);
      expect(ps.first.offers.length, 1);
    });
  });

  group('filters and helpers', () {
    test('store, verified, discount and price filters', () {
      final p = Product(id: 'p', name: 'P', category: 'GPU', history: const [], offers: [
        Offer(store: 'A', base: 1000, oldPrice: 1500, fees: {PayMethod.card: 0}),
        Offer(store: 'B', base: 800, verified: false, fees: {PayMethod.card: 0}),
        Offer(store: 'C', base: 1200, fees: {PayMethod.card: 0}),
      ]);
      expect(ProductFilter.view(p, const Filters())!.best.store, 'B');
      expect(ProductFilter.view(p, const Filters(verifiedOnly: true))!.best.store, 'A');
      expect(ProductFilter.view(p, const Filters(discountedOnly: true))!.offerCount, 1);
      expect(ProductFilter.view(p, const Filters(stores: {'C'}))!.best.store, 'C');
      expect(ProductFilter.view(p, const Filters().withPrice(null, 500)), isNull);
    });

    test('prices, phone numbers and store addresses', () {
      expect(egp(15600), 'EGP 15,600');
      expect(isValidEgPhone('+20 101 234 5678'), isTrue);
      expect(isValidEgPhone('0123456'), isFalse);
      expect(normalizeStoreUrl('sigma-computer.com'), 'https://sigma-computer.com');
      expect(normalizeStoreUrl('not a website'), isNull);
    });
  });
}
