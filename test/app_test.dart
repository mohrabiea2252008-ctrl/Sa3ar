// Automated checks. Run with:  flutter test
import 'package:sa3ar/core.dart';
import 'package:sa3ar/live.dart';
import 'package:sa3ar/state.dart' show AppState;
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as hp;

Product byId(String id) => buildCatalog().firstWhere((p) => p.id == id);

void main() {
  test('final price formula = base + fee + shipping - promo', () {
    final amazon = byId('ps5').offers.firstWhere((o) => o.store == 'Amazon EG');
    expect(amazon.total(PayMethod.card), 28000);
  });

  test(
      'discount comes from the old price; Amazon EG and Noon EG take cards only',
      () {
    final o = Offer(store: 'X', base: 800, oldPrice: 1000, fees: {});
    expect(o.off, 20);
    expect(StoreProfile.fees('Noon EG').keys, [PayMethod.card]);
    expect(StoreProfile.fees('Other').length, 4);
  });

  test('tie goes to the verified seller (PUBG, card)', () {
    final ranked = PriceEngine.rank(byId('pubg'), PayMethod.card);
    expect(ranked[0].total(PayMethod.card), ranked[1].total(PayMethod.card));
    expect(ranked.first.store, 'Carry1st Shop');
  });

  test('stores that do not accept a payment method are filtered out', () {
    expect(PriceEngine.rank(byId('pubg'), PayMethod.wallet).length, 1);
  });

  test('search tolerates typos and Arabic aliases', () {
    final engine = SearchEngine(buildCatalog());
    expect(engine.search('plastation').first.id, 'ps5');
    expect(engine.search('ببجي').map((p) => p.id), contains('pubg'));
  });

  test('alert triggers only at or below the target', () {
    final s = AppState(live: false)..products = buildCatalog();
    final p = s.products.firstWhere((e) => e.id == 'pubg');
    s.setTarget(p, 345);
    expect(s.hit(p), isTrue);
    s.setTarget(p, 300);
    expect(s.hit(p), isFalse);
  });

  test('prices are parsed from Egyptian formats', () {
    expect(parsePrice('EGP 4,590'), 4590);
    expect(parsePrice('5,899 EGP'), 5899);
    expect(parsePrice('EGP 4590 00'), 4590);
    expect(parsePrice('no price here'), isNull);
  });

  test('classifier sorts GPU / CPU / RAM / gift cards / recharge', () {
    expect(Classifier.category('ASUS Dual GeForce RTX 4060 Ti 8GB'), 'GPU');
    expect(Classifier.category('AMD Ryzen 5 5600X Processor'), 'CPU');
    expect(Classifier.category('Corsair Vengeance 2x16GB DDR5 6000MHz'), 'RAM');
    expect(Classifier.category('Lenovo Legion Laptop RTX 4060'), 'Laptops');
    expect(
        Classifier.category(
            'Gaming PC Ryzen 5 5600 RTX 4060 16GB DDR4 1TB SSD Windows 11'),
        'Prebuilt PCs');
    expect(
        Classifier.category(
            'Fighter R5 7500F Asus B650E 16GB DDR5 Lexar 1TB SSD XFX RX 9060 XT AeroCool 750W PSU'),
        'Prebuilt PCs');
    expect(Classifier.category('24 inch 100Hz Gaming Computer Monitor FHD'),
        'Monitors');
    expect(Classifier.category('Samsung 55 inch Smart TV 4K'), 'TVs');
    expect(Classifier.category('TV Wall Mount Bracket'), isNull);
    expect(Classifier.category('Laptop Sleeve Bag 15.6 inch'), isNull);
    expect(Classifier.category('Discord Nitro 1 Month'), 'Gift cards');
    expect(Classifier.category('Vodafone Recharge Card 50 EGP'), 'Recharge');
  });

  test('same GPU model from two stores becomes one product with two offers',
      () {
    final ls = [
      const Listing(
          feed: 'a',
          store: 'Sigma',
          title: 'MSI RTX 4060 Ti Ventus',
          url: 'u1',
          category: 'GPU',
          price: 20000),
      const Listing(
          feed: 'b',
          store: 'Badr',
          title: 'Gigabyte GeForce RTX 4060 Ti Eagle',
          url: 'u2',
          category: 'GPU',
          price: 19500),
    ];
    final ps = ProductMatcher.group(ls, {});
    expect(ps.length, 1);
    expect(ps.first.offers.length, 2);
  });

  test('product cards are extracted from HTML', () {
    final doc = hp.parse(
        '<div><div class="c"><a href="/Product/1/x">Discord Nitro 1 Month</a>'
        '<span>EGP 299</span></div><div class="c"><a href="/Product/2/y">Steam Gift Card</a><span>EGP 1,050</span></div></div>');
    final r = extractCards(doc,
        pageUrl: 'https://www.games2egypt.com/',
        feed: 'f',
        store: 'Games2Egypt',
        productLink: RegExp(r'/Product/\d+/'));
    expect(r.map((l) => l.price), [299, 1050]);
  });

  test('Amazon EG results give title, price, link and photo', () {
    final doc = hp.parse(
        '<div data-component-type="s-search-result" data-asin="B0TEST1234"><h2><a href="/dp/B0TEST1234"><span>MSI GeForce RTX 4060 Ventus 8GB</span></a></h2>'
        '<img class="s-image" src="https://m.media-amazon.com/images/I/test.jpg"/><span class="a-price"><span class="a-offscreen">EGP 15,999.00</span></span></div>');
    final r = parseAmazon(doc, 'https://www.amazon.eg/s?k=rtx');
    expect(r.length, 1);
    expect(r.first.price, 15999);
    expect(r.first.url, 'https://www.amazon.eg/dp/B0TEST1234');
    expect(r.first.imageUrl, 'https://m.media-amazon.com/images/I/test.jpg');
    expect(r.first.category, 'GPU');
  });

  test('Noon EG results are read from the page data, with photo', () {
    final doc = hp.parse(
        '<script id="__NEXT_DATA__" type="application/json">{"props":{"hits":[{"name":"Corsair Vengeance 32GB DDR5 6000MHz","sku":"N123","price":9000,"sale_price":8500,"image_key":"pnsku/N123/v1","url":"corsair-vengeance"}]}}</script>');
    final r = parseNoon(doc, 'https://www.noon.com/egypt-en/search/?q=ram');
    expect(r.length, 1);
    expect(r.first.price, 8500);
    expect(r.first.imageUrl, 'https://f.nooncdn.com/p/pnsku/N123/v1.jpg');
    expect(r.first.category, 'RAM');
  });

  test('product cards keep their photo', () {
    final doc = hp.parse(
        '<div><div><a href="/Product/1/x">Discord Nitro 1 Month</a><img src="/img/nitro.png"/><span>EGP 299</span></div>'
        '<div><a href="/Product/2/y">Steam Gift Card</a><span>EGP 1,050</span></div></div>');
    final r = extractCards(doc,
        pageUrl: 'https://www.games2egypt.com/',
        feed: 'f',
        store: 'Games2Egypt',
        productLink: RegExp(r'/Product/\d+/'));
    expect(r.first.imageUrl, 'https://www.games2egypt.com/img/nitro.png');
    expect(r.last.imageUrl, isNull);
  });

  test('Shopify store JSON becomes laptop listings with photos', () {
    final r = shopifyJob({
      'body':
          '{"products":[{"title":"ASUS ROG Strix G16 Gaming Laptop","handle":"rog-g16","product_type":"Laptop","variants":[{"price":"45999.00","available":true}],"images":[{"src":"https://cdn.shopify.com/x.jpg"}]}]}',
      'base': 'https://shop.example',
      'store': 'Demo Store',
      'fallback': 'Laptops',
      'force': true,
    });
    expect(r.length, 1);
    final l = Listing.fromJson(Map<String, dynamic>.from(r.first));
    expect(l.price, 45999);
    expect(l.category, 'Laptops');
    expect(l.url, 'https://shop.example/products/rog-g16');
    expect(l.imageUrl, 'https://cdn.shopify.com/x.jpg');
  });

  test('WooCommerce store JSON is read (price in minor units)', () {
    final r = wooJob({
      'body':
          '[{"name":"Corsair Vengeance 32GB DDR5","permalink":"https://s.example/p/1","prices":{"price":"850000","currency_minor_unit":2},"images":[{"src":"https://i.example/x.jpg"}],"is_in_stock":true}]',
      'store': 'Demo Woo',
      'fallback': 'RAM',
      'force': false,
    });
    expect(Listing.fromJson(Map<String, dynamic>.from(r.first)).price, 8500);
  });

  test('a product shows one photo per store in its gallery', () {
    final ls = [
      const Listing(
          feed: 'a',
          store: 'A',
          title: 'MSI RTX 4060 Ti Ventus',
          url: 'u1',
          category: 'GPU',
          price: 20000,
          imageUrl: 'https://i/1.jpg'),
      const Listing(
          feed: 'b',
          store: 'B',
          title: 'Gigabyte RTX 4060 Ti Eagle',
          url: 'u2',
          category: 'GPU',
          price: 19500,
          imageUrl: 'https://i/2.jpg'),
    ];
    final p = ProductMatcher.group(ls, {}).first;
    expect(p.images.length, 2);
  });

  // ---- new: out-of-stock, filters, fetching ----
  registerStockAndFilterTests();
}

Listing L(String store, String title, double price,
        {bool inStock = true, double? old, String cat = 'GPU'}) =>
    Listing(
        feed: store,
        store: store,
        title: title,
        url: 'https://$store/${title.hashCode}',
        category: cat,
        price: price,
        inStock: inStock,
        oldPrice: old);

void registerStockAndFilterTests() {
  test('out-of-stock listings never become offers or products', () {
    final ps = ProductMatcher.group([
      L('A', 'MSI RTX 4060 Ventus', 16000),
      L('B', 'Gigabyte RTX 4060 Eagle', 15000, inStock: false),
      L('C', 'Zotac RTX 4070 Twin', 30000, inStock: false),
    ], {});
    expect(
        ps.length, 1); // the RTX 4070 only exists out of stock, so it is gone
    expect(ps.first.offers.length, 1);
    expect(ps.first.offers.first.store, 'A');
  });

  test('ranking and best price ignore out-of-stock offers', () {
    final p = Product(
        id: 'x',
        name: 'X',
        category: 'GPU',
        history: const [],
        offers: [
          Offer(
              store: 'Cheap',
              base: 100,
              fees: {PayMethod.card: 0},
              inStock: false),
          Offer(store: 'Real', base: 120, fees: {PayMethod.card: 0}),
        ]);
    expect(PriceEngine.rank(p, PayMethod.card).map((o) => o.store), ['Real']);
    expect(PriceEngine.best(p, PayMethod.card)!.store, 'Real');
    final all = Product(
        id: 'y',
        name: 'Y',
        category: 'GPU',
        history: const [],
        offers: [
          Offer(store: 'S', base: 1, fees: {PayMethod.card: 0}, inStock: false)
        ]);
    expect(all.hasStock, isFalse);
    expect(ProductFilter.view(all, const Filters()), isNull);
  });

  test('the product list, counts and filters agree', () {
    final s = AppState(live: false)..products = buildCatalog();
    s.engine = SearchEngine(s.products);
    final v = ProductFilter.apply(
        s.products, const Filters(method: PayMethod.wallet));
    expect(v.every((e) => e.best.accepts(PayMethod.wallet)), isTrue);
    expect(v.any((e) => e.product.id == 'ps5'),
        isFalse); // PS5 stores only take cards / InstaPay
    final cards = ProductFilter.apply(s.products, const Filters());
    expect(cards.length, s.products.length);
  });

  test('category sections match demo categories', () {
    final cats = buildCatalog().map((p) => p.category).toSet();
    expect(
        cats.containsAll({'Top-ups', 'Gift cards', 'GPU', 'Laptops'}), isTrue);
  });

  test('store, verified, discount and price filters', () {
    final p = Product(
        id: 'p',
        name: 'P',
        category: 'GPU',
        history: const [],
        offers: [
          Offer(
              store: 'A',
              base: 1000,
              oldPrice: 1500,
              fees: {PayMethod.card: 0}),
          Offer(
              store: 'B',
              base: 800,
              verified: false,
              fees: {PayMethod.card: 0}),
          Offer(store: 'C', base: 1200, fees: {PayMethod.card: 0}),
        ]);
    expect(ProductFilter.view(p, const Filters())!.best.store, 'B');
    expect(ProductFilter.view(p, const Filters(verifiedOnly: true))!.best.store,
        'A');
    expect(
        ProductFilter.view(p, const Filters(discountedOnly: true))!.offerCount,
        1);
    expect(
        ProductFilter.view(p, const Filters(stores: {'C'}))!.best.store, 'C');
    expect(
        ProductFilter.view(p, const Filters().withPrice(1100, null))!
            .best
            .store,
        'C');
    expect(ProductFilter.view(p, const Filters().withPrice(null, 500)), isNull);
    expect(
        ProductFilter.view(p, const Filters(discountedOnly: true))!.maxOff, 33);
  });

  test('sorting: low, high, discount', () {
    Product mk(String id, double base, double? old) =>
        Product(id: id, name: id, category: 'GPU', history: const [], offers: [
          Offer(
              store: 's', base: base, oldPrice: old, fees: {PayMethod.card: 0})
        ]);
    final v = ProductFilter.apply(
        [mk('a', 300, null), mk('b', 100, 200), mk('c', 200, 210)],
        const Filters());
    ProductFilter.sort(v, SortBy.low);
    expect(v.map((e) => e.product.id), ['b', 'c', 'a']);
    ProductFilter.sort(v, SortBy.high);
    expect(v.map((e) => e.product.id), ['a', 'c', 'b']);
    ProductFilter.sort(v, SortBy.discount);
    expect(v.first.product.id, 'b');
  });

  test('egp shows thousands separators', () {
    expect(egp(15600), 'EGP 15,600');
    expect(egp(340), 'EGP 340');
    expect(egp(1234567.5), 'EGP 1,234,567.5');
  });

  test('Egyptian phone numbers', () {
    expect(isValidEgPhone('01012345678'), isTrue);
    expect(isValidEgPhone('+20 101 234 5678'), isTrue);
    expect(isValidEgPhone('0123456'), isFalse);
    expect(isValidEgPhone('01312345678'), isFalse);
  });

  test(
      'HTML cards: sold-out text, sold-out class and a disabled buy button are all detected',
      () {
    final doc = hp.parse('<div>'
        '<div class="c"><a href="/Product/1/a">Steam Gift Card 100</a><span>EGP 500</span></div>'
        '<div class="c"><a href="/Product/2/b">Steam Gift Card 200</a><span>EGP 900</span><b>Sold out</b></div>'
        '<div class="c product sold-out"><a href="/Product/3/c">Steam Gift Card 300</a><span>EGP 1,300</span></div>'
        '<div class="c"><a href="/Product/4/d">Steam Gift Card 400</a><span>EGP 1,700</span><button disabled>Add to cart</button></div>'
        '</div>');
    final r = extractCards(doc,
        pageUrl: 'https://s.example/',
        feed: 'f',
        store: 'S',
        productLink: RegExp(r'/Product/\d+/'));
    expect(r.map((l) => l.inStock), [true, false, false, false]);
    expect(r.where((l) => l.sellable).length, 1);
  });

  test('Amazon "currently unavailable" cards are flagged', () {
    final doc = hp.parse(
        '<div data-component-type="s-search-result" data-asin="B0AAAAAAAA"><h2><a><span>MSI RTX 4060 Ventus</span></a></h2>'
        '<span class="a-price"><span class="a-offscreen">EGP 15,999.00</span></span><span>Currently unavailable</span></div>');
    expect(
        parseAmazon(doc, 'https://www.amazon.eg/s?k=x').first.inStock, isFalse);
  });

  test('Noon is_buyable false is flagged', () {
    final doc = hp.parse(
        '<script id="__NEXT_DATA__" type="application/json">{"hits":[{"name":"Corsair Vengeance 32GB DDR5","sku":"N1","price":9000,"is_buyable":false,"url":"c"},{"name":"Corsair Vengeance 16GB DDR5","sku":"N2","price":5000,"url":"d"}]}</script>');
    final r = parseNoon(doc, 'https://www.noon.com/egypt-en/search/?q=ram');
    expect(r.map((l) => l.inStock), [false, true]);
  });

  test(
      'Shopify: price comes from the cheapest AVAILABLE variant; all sold out = out of stock',
      () {
    Listing one(String json) =>
        Listing.fromJson(Map<String, dynamic>.from(shopifyJob({
          'body': json,
          'base': 'https://s.example',
          'store': 'S',
          'fallback': 'GPU',
          'force': false,
        }).first));
    final a = one(
        '{"products":[{"title":"MSI RTX 4060 Ventus","handle":"h","variants":[{"price":"10000","available":false},{"price":"12000","available":true}]}]}');
    expect(a.price, 12000);
    expect(a.inStock, isTrue);
    final b = one(
        '{"products":[{"title":"MSI RTX 4060 Ventus","handle":"h","variants":[{"price":"10000","available":false}]}]}');
    expect(b.inStock, isFalse);
  });

  test('WooCommerce: is_in_stock false is flagged', () {
    final r = wooJob({
      'body':
          '[{"name":"Corsair Vengeance 32GB DDR5","permalink":"https://s/p","prices":{"price":"850000","currency_minor_unit":2},"is_in_stock":false}]',
      'store': 'W',
      'fallback': 'RAM',
      'force': false
    });
    expect(
        Listing.fromJson(Map<String, dynamic>.from(r.first)).inStock, isFalse);
  });

  test('JSON-LD availability OutOfStock is flagged', () {
    final doc = hp.parse(
        '<script type="application/ld+json">{"@type":"Product","name":"Discord Nitro 1 Month","offers":{"price":299,"availability":"https://schema.org/OutOfStock"}}</script>');
    final r = extractJson(doc,
        pageUrl: 'https://s/', feed: 'f', store: 'S', fallback: 'Gift cards');
    expect(r.first.inStock, isFalse);
  });

  test('bot-check pages are recognised', () {
    expect(
        looksBlocked('<html><title>Just a moment...</title></html>'), isTrue);
    expect(
        looksBlocked(
            '<html><body>Enter the characters you see below</body></html>'),
        isTrue);
    expect(looksBlocked('<html><body>${'x' * 40000} captcha</body></html>'),
        isFalse);
    expect(looksBlocked('{"products":[]}'), isFalse);
  });

  test('savings spread and price-drop percent', () {
    final p = Product(id: 'p', name: 'P', category: 'GPU', history: const [1000, 900], offers: [
      Offer(store: 'A', base: 900, fees: {PayMethod.card: 0}),
      Offer(store: 'B', base: 1100, fees: {PayMethod.card: 0}),
      Offer(store: 'C', base: 1500, fees: {PayMethod.card: 0}, inStock: false), // sold out: must not count
    ]);
    final v = ProductFilter.view(p, const Filters())!;
    expect(v.spread, 200);
    expect(p.dropPct, 10);
    final flat = Product(id: 'q', name: 'Q', category: 'GPU', history: const [900, 1000], offers: []);
    expect(flat.dropPct, isNull);
  });

  test('offline banner: only when every store failed', () {
    final s = AppState(live: true);
    expect(s.allFailed, isFalse);
    s.status['A'] = SourceStatus('A')..state = 'error';
    s.status['B'] = SourceStatus('B')..state = 'no data';
    expect(s.allFailed, isTrue);
    s.status['B'] = SourceStatus('B')..state = 'ok';
    expect(s.allFailed, isFalse);
  });

  test('login screen: continue, then sign out brings it back', () {
    final s = AppState(live: false);
    expect(s.welcomed, isFalse);
    s.markWelcomed();
    expect(s.welcomed, isTrue);
    s.signOut();
    expect(s.welcomed, isFalse);
  });

  test('add-a-store addresses are cleaned up', () {
    expect(normalizeStoreUrl('sigma-computer.com'), 'https://sigma-computer.com');
    expect(normalizeStoreUrl('  https://Shop.Example/  '), 'https://shop.example');
    expect(normalizeStoreUrl('btech.com/en/'), 'https://btech.com/en');
    expect(normalizeStoreUrl('not a website'), isNull);
    expect(normalizeStoreUrl('localhost'), isNull);
    expect(normalizeStoreUrl(''), isNull);
  });

  test('built-in store list: no duplicates', () {
    final names = kStores.map((s) => s.name.toLowerCase()).toList();
    expect(names.toSet().length, names.length);
    final homes = kStores.map((s) => s.home.toLowerCase()).toList();
    expect(homes.toSet().length, homes.length);
    expect(kStores.length >= 26, isTrue);
  });

  test('fees and delivery are real now: payment method changes the final price', () {
    final p = ProductMatcher.group([L('Sigma Computer', 'MSI RTX 4060 Ventus', 10000)], {}).first;
    final o = p.offers.first;
    expect(o.shipping, 60); // default hardware-store delivery estimate
    expect(o.total(PayMethod.card), 10060);
    expect(o.total(PayMethod.wallet), 10075); // about 1%, capped at 15
    expect(o.total(PayMethod.instapay), 10070); // 0.1% = 10
    expect(o.total(PayMethod.fawry), 10065);
  });

  test('gift cards and top-ups have no delivery; free-delivery threshold works', () {
    final g = ProductMatcher.group([L('Sigma Computer', 'Steam Gift Card 100', 500, cat: 'Gift cards')], {}).first.offers.first;
    expect(g.shipping, 0);
    expect(StoreProfile.delivery('Amazon EG', 'GPU', 400), 30);
    expect(StoreProfile.delivery('Amazon EG', 'GPU', 600), 0);
  });

  test('user-edited store fees override the estimate', () {
    StoreProfile.overrides['Sigma Computer'] = const StoreFees(100, 5000);
    expect(StoreProfile.delivery('Sigma Computer', 'GPU', 1000), 100);
    expect(StoreProfile.delivery('Sigma Computer', 'GPU', 6000), 0);
    StoreProfile.overrides.clear();
    expect(StoreProfile.delivery('Sigma Computer', 'GPU', 1000), 60);
  });

  test('payment fee estimates', () {
    expect(StoreProfile.payFee(PayMethod.card, 5000), 0);
    expect(StoreProfile.payFee(PayMethod.wallet, 100), 1);
    expect(StoreProfile.payFee(PayMethod.wallet, 100000), 15);
    expect(StoreProfile.payFee(PayMethod.instapay, 100000), 20);
    expect(StoreProfile.payFee(PayMethod.fawry, 300), 5);
    expect(StoreProfile.payFee(PayMethod.fawry, 0), 0);
  });

  test('cached result lists refresh when category, payment method or search change', () {
    final s = AppState(live: false)..initDemo();
    final all = s.results.length;
    expect(all > 0, isTrue);
    s.setCats({'Top-ups'});
    expect(s.results.length < all, isTrue);
    expect(s.results.every((v) => v.product.category == 'Top-ups'), isTrue);
    s.setCats(const <String>{});
    expect(s.results.length, all);
    s.setQuery('pubg');
    expect(s.results.any((v) => v.product.id == 'pubg'), isTrue);
    expect(s.results.length < all, isTrue);
    final stores = s.storeCounts.length;
    expect(stores > 0 && s.storeCount == stores, isTrue);
    expect(s.offerCount > 0, isTrue);
  });
}
