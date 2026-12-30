// Part: #jo-only
// Regression tests for the December 2026 audit. Each test reproduced a real bug first.
import 'dart:convert';

import 'package:flutter_application_1/core/location.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as hp;

Listing l(
  String title,
  String cat,
  double price, {
  String store = 'A',
  String? url,
}) => Listing(
  feed: store,
  store: store,
  title: title,
  url: url ?? 'https://$store.test/${Uri.encodeComponent(title)}',
  category: cat,
  price: price,
);

List<Product> group(
  List<Listing> ls, [
  Map<String, List<double>> h = const {},
]) => ProductMatcher.group(ls, h);

List<Listing> json(Object o, {String page = 'https://shop.test/c'}) =>
    extractJson(
      hp.parse('<script type="application/ld+json">${jsonEncode(o)}</script>'),
      pageUrl: page,
      feed: 'S',
      store: 'S',
    );

void main() {
  imageBaseTests();
  decoyTests();
  hiddenCardTests();
  group_('prices', {
    'Arabic thousands separator': () =>
        expect(parsePrice('١٢٬٥٠٠ جنيه'), 12500),
    'Arabic decimal separator': () =>
        expect(parsePrice('١٢٬٥٠٠٫٥٠ ج.م'), 12500.5),
    'Persian-form digits': () => expect(parsePrice('۴۵۹۰ جنيه'), 4590),
    'dot as thousands separator': () => expect(parsePrice('EGP 12.500'), 12500),
    'European format': () => expect(parsePrice('12.500,00 EGP'), 12500),
    'space as thousands separator': () =>
        expect(parsePrice('12\u00A0500 EGP'), 12500),
    'an ordinary space never joins two numbers': () =>
        expect(parsePrice('IdeaPad Slim 3 500 EGP'), 500),
    'Arabic currency before the number': () =>
        expect(parsePrice('ج.م 12,500'), 12500),
    'ordinary formats still work': () {
      expect(parsePrice('EGP 4,590.00'), 4590);
      expect(parsePrice('EGP 4590.5'), 4590.5);
      expect(parsePrice('RTX 4060 EGP 17,450'), 17450);
      expect(parsePrice('RTX 4060 17,450 EGP'), 17450);
      expect(parsePrice('Ryzen 5 5600 4,590 EGP'), 4590);
    },
    'JSON price with a decimal comma': () => expect(
      json({
        '@type': 'Product',
        'name': 'RTX 4060 8GB',
        'offers': {'price': '17450,00'},
      }).single.price,
      17450,
    ),
    'a USD price is not read as EGP': () => expect(
      json({
        '@type': 'Product',
        'name': 'RTX 4060 8GB',
        'offers': {'price': 3990, 'priceCurrency': 'USD'},
      }),
      isEmpty,
    ),
    'JSON sale price beats the list price': () => expect(
      json({'name': 'RTX 4060 8GB', 'price': 20000, 'salePrice': 17000})
          .single
          .price,
      17000,
    ),
  });

  group_('variants stay apart', {
    'laptop RAM size': () => expect(
      group([
        l(
          'Lenovo IdeaPad Slim 3 Intel Core i5 8GB 512GB SSD 15.6 FHD Grey',
          'Laptops',
          25000,
        ),
        l(
          'Lenovo IdeaPad Slim 3 Intel Core i5 16GB 512GB SSD 15.6 FHD Grey',
          'Laptops',
          29000,
          store: 'B',
        ),
      ]).length,
      2,
    ),
    'colour': () => expect(
      group([
        l(
          'NZXT H5 Flow Compact ATX Mid Tower Case RGB Tempered Glass Black',
          'Case',
          4000,
        ),
        l(
          'NZXT H5 Flow Compact ATX Mid Tower Case RGB Tempered Glass White',
          'Case',
          4400,
          store: 'B',
        ),
      ]).length,
      2,
    ),
    'same laptop still merges': () => expect(
      group([
        l('Lenovo IdeaPad Slim 3 Core i5 8GB 512GB SSD Grey', 'Laptops', 25000),
        l(
          'Lenovo IdeaPad Slim 3 Core i5 8 GB 512 GB SSD Grey Laptop',
          'Laptops',
          26000,
          store: 'B',
        ),
      ]).length,
      1,
    ),
    'RTX 4060 Ti 8GB and 16GB': () => expect(
      group([
        l('MSI RTX 4060 Ti Ventus 8GB', 'GPU', 24000),
        l('Gigabyte RTX 4060 Ti 16GB', 'GPU', 30000, store: 'B'),
      ]).length,
      2,
    ),
    'GPU memory does not change its wattage': () =>
        expect(Spec.of('GPU', 'RTX 4060 TI 16GB').watts, 160),
    'DDR5 speeds': () => expect(
      Classifier.modelKey('RAM', 'Corsair 32GB DDR5 6000MHz'),
      isNot(Classifier.modelKey('RAM', 'Corsair 32GB DDR5 4800MHz')),
    ),
    'laptop memory and desktop memory': () => expect(
      Classifier.modelKey('RAM', 'Crucial 16GB DDR4 SODIMM'),
      isNot(Classifier.modelKey('RAM', 'Crucial 16GB DDR4')),
    ),
    'reversed RAM kit notation': () =>
        expect(Classifier.modelKey('RAM', '16GB x 2 DDR5'), contains('32GB')),
    'Shopify configurations': () {
      final r = shopifyJob({
        'base': 'https://s.test',
        'store': 'S',
        'body': jsonEncode({
          'products': [
            {
              'title': 'Lenovo LOQ Laptop',
              'handle': 'loq',
              'product_type': 'Laptop',
              'variants': [
                {
                  'id': 1,
                  'title': '8GB / 512GB',
                  'price': '30000',
                  'available': false,
                },
                {
                  'id': 2,
                  'title': '16GB / 1TB',
                  'price': '38000',
                  'available': true,
                },
              ],
            },
          ],
        }),
      });
      expect(r.length, 2);
      expect(r.map((e) => e['url']).toSet().length, 2);
      expect(
        r.firstWhere((e) => '${e['title']}'.contains('8GB'))['inStock'],
        false,
      );
    },
  });

  group_('classification', {
    'Arc card is not a motherboard': () => expect(
      Classifier.category('ASRock Intel Arc B580 Challenger 12GB OC'),
      'GPU',
    ),
    'Arc cards get a model key': () => expect(
      Classifier.modelKey('GPU', 'Intel Arc A750 8GB'),
      startsWith('ARC A750'),
    ),
    'i5 without the word Core': () =>
        expect(Classifier.category('Intel i5-12400F Processor Tray'), 'CPU'),
    'laptop RAM is RAM': () => expect(
      Classifier.category('Crucial 16GB DDR4 3200 Laptop RAM SODIMM'),
      'RAM',
    ),
    'a laptop with DDR5 is still a laptop': () => expect(
      Classifier.category('ASUS TUF Laptop i7 16GB DDR5 RTX 4060'),
      'Laptops',
    ),
  });

  group_('stock', {
    'JSON quantity 0': () => expect(
      json({'name': 'RTX 4060 8GB', 'price': 17000, 'in_stock': 0})
          .single
          .inStock,
      false,
    ),
    'Arabic sold-out text on OpenCart': () => expect(
      opencartJob({
        'base': 'https://o.test',
        'store': 'O',
        'body':
            '<div class="product-thumb"><div class="name"><a href="/a">MSI RTX 4060 8GB</a></div>'
            '<div class="price">17,000 EGP</div><span>نفذت الكمية</span></div>',
      }).where((e) => e['inStock'] == true),
      isEmpty,
    ),
  });

  group_('titles and images', {
    'HTML entities in WooCommerce titles': () => expect(
      wooJob({
        'store': 'W',
        'fallback': 'Monitors',
        'body': jsonEncode([
          {
            'name': 'Samsung 27&#8243; Monitor &#215; 2',
            'permalink': 'https://w.test/a',
            'prices': {'price': '900000', 'currency_minor_unit': 2},
          },
        ]),
      }).single['title'],
      'Samsung 27″ Monitor × 2',
    ),
    'lazy image beats its placeholder': () => expect(
      extractCards(
        hp.parse(
          '<div><a href="/p/1" title="MSI RTX 4060 8GB"><img src="/loading.gif" data-src="/real.jpg"></a><span>17,000 EGP</span></div>',
        ),
        pageUrl: 'https://c.test/',
        feed: 'C',
        store: 'C',
        productLink: RegExp('/p/'),
      ).single.imageUrl,
      'https://c.test/real.jpg',
    ),
    'protocol-relative JSON image': () => expect(
      json({
        'name': 'RTX 4060 8GB',
        'price': 17000,
        'image': '//cdn.test/a.jpg',
      }).single.imageUrl,
      'https://cdn.test/a.jpg',
    ),
  });

  group_('identity and scoring', {
    'product id does not depend on store order': () {
      final a = l(
        'Lenovo IdeaPad Slim 3 Core i5 8GB 512GB SSD Grey',
        'Laptops',
        25000,
      );
      final b = l(
        'Lenovo IdeaPad Slim 3 Core i5 8GB 512GB SSD Grey Laptop',
        'Laptops',
        26000,
        store: 'B',
      );
      expect(group([a, b]).single.id, group([b, a]).single.id);
    },
    'a price that never moved is not an all-time low': () =>
        expect(dealScore([5000, 5000, 5000]), DealScore.fairPrice),
  });

  group_('input safety', {
    'plain http becomes https': () => expect(
      normalizeStoreUrl('http://shop.example.com'),
      'https://shop.example.com',
    ),
    'private and credential URLs are refused': () {
      for (final u in [
        '192.168.1.1',
        'http://127.0.0.1',
        '10.0.0.5',
        'https://me:pw@shop.com',
        'ftp://shop.com',
      ]) {
        expect(normalizeStoreUrl(u), isNull, reason: u);
      }
    },
    'Menoufia is in the Delta': () =>
        expect(governorateFor('Menoufia Governorate'), Governorate.delta),
  });
}

void group_(String name, Map<String, void Function()> tests) =>
    tests.forEach((k, f) => test('$name: $k', f));

/// B.TECH gives each product a bare image path that only works under its media host.
void imageBaseTests() {
  test('a bare image path is joined to the store image host', () {
    final r = extractJson(
      hp.parse(
        '<script type="application/ld+json">${jsonEncode({
          'items': [
            {
              'name': 'Asus Vivobook 15 X1504VA Laptop i3 8GB 256GB',
              'thumbnail_url': '6/d/8/6/6d86_badge.jpg',
              'price': {'final_price': 28699, 'base_price': 30499},
            },
          ],
        })}</script>',
      ),
      pageUrl: 'https://btech.com/en/c/laptops',
      feed: 'B',
      store: 'B',
      imageBase: 'https://media.btech.com/catalogs/',
    );
    expect(
      r.single.imageUrl,
      'https://media.btech.com/catalogs/6/d/8/6/6d86_badge.jpg',
    );
  });
  test('B.TECH has its image host set', () {
    expect(
      kStores.firstWhere((s) => s.name == 'B.TECH').img,
      'https://media.btech.com/catalogs/',
    );
  });
}

/// Sigma hides a fake product under "decoy" (a scraper trap with a made-up "47% off").
void decoyTests() {
  test('a decoy product is never read as a real one', () {
    final r = json({
      'products': [
        {
          'name': 'Lenovo Legion Pro 7 16IRX10H RTX 5080 32GB 2TB Laptop',
          'price': {'base': 214999, 'current': 199999, 'currency': 'EGP'},
        },
      ],
      'decoy': {
        'name': 'Lenovo Legion Pro 7 16IRX10H RTX 5080 32GB 2TB',
        'price': {'base': 19734, 'current': 10531, 'currency': 'EGP'},
      },
    });
    expect(r.map((l) => l.price), [199999]);
  });
  test('an item flagged as a honeypot is skipped', () {
    final r = json({
      'items': [
        {'name': 'RTX 4060 Ti 8GB Gaming OC', 'price': 21000},
        {'name': 'RTX 4060 Ti 8GB Gaming OC', 'price': 999, 'is_decoy': true},
      ],
    });
    expect(r.map((l) => l.price), [21000]);
  });
}

/// The same Sigma trap as an HTML card, inside a container no visitor can see.
void hiddenCardTests() {
  test('a product card hidden from visitors is skipped', () {
    String card(String id, String name, String price) =>
        '<div class="card"><a href="/en/item?id=$id">$name</a>'
        '<p class="price">$price EGP</p></div>';
    final page = hp.parse(
      '<html><body><div class="grid">'
      '${card('real-1', 'Lenovo Legion Pro 7 16IAX10H RTX 5080 64GB 1TB Laptop', '199999')}'
      '${card('real-2', 'ASUS ROG Strix G16 RTX 4070 16GB 1TB Laptop', '89999')}'
      '${card('real-3', 'MSI Katana 15 RTX 4060 16GB 512GB Laptop', '54999')}'
      '<div class="hidden" aria-hidden="true">'
      '${card('x7k2q', 'Lenovo Legion Pro 7 16IRX10H RTX 5080 32GB 2TB', '10531')}'
      '</div></div></body></html>',
    );
    final r = smartExtract(
      page,
      pageUrl: 'https://sigma-computer.com/en/search?q=legion',
      feed: 'S',
      store: 'S',
      productLink: RegExp(r'/en/item\?id='),
    );
    expect(r.map((l) => l.price), isNot(contains(10531)));
    expect(r.length, 3);
  });
}
