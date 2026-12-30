// Part: #jo-only
// Bugs 100 to 109 in the store reader, on small pieces of the stores' real pages
// saved on 22 December 2026 (test/fixtures). No network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as hp;

String _fx(String name) => File('test/fixtures/$name').readAsStringSync();

List<Listing> _read(String html, String url, {String? link, String? fb}) =>
    smartExtract(
      hp.parse(html),
      pageUrl: url,
      feed: 's',
      store: 's',
      productLink: link == null ? null : RegExp(link),
      fallback: fb,
    );

/// Answers from a map of url part -> body, and remembers what was asked.
class _Pages implements PageFetcher {
  _Pages(this.pages);
  final Map<String, String> pages;
  final asked = <String>[];
  @override
  Future<String?> get(String url, {bool Function()? skip}) async {
    asked.add(url);
    for (final e in pages.entries) {
      if (url.contains(e.key)) return e.value;
    }
    return null;
  }
}

StoreCfg _cfg(String name) => kStores.firstWhere((s) => s.name == name);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('100: every Raya card keeps its photo, also when a saving is shown', () {
    final r = _read(
      _fx('raya.html'),
      'https://www.rayashop.com/en/monitors',
      fb: 'Monitors',
    );
    expect(r, isNotEmpty);
    for (final l in r) {
      expect(l.imageUrl, contains('/media/catalog/product/'), reason: l.title);
    }
  });

  test('100: a lazy photo and a photo only in JSON-LD are both found', () {
    const lazy =
        '<div><a href="/p/1"><img src="data:image/gif;base64,R0" data-srcset="/a.jpg 1x, /b.jpg 2x" alt="x">'
        '<h3>AMD Ryzen 5 9600X Processor</h3></a><span>EGP 11,000</span></div>';
    expect(
      _read(lazy, 'https://s.eg/', link: '/p/').single.imageUrl,
      'https://s.eg/a.jpg',
    );
    const noImg =
        '<div><a href="/p/2"><h3>AMD Ryzen 5 9600X Processor</h3></a><span>EGP 11,000</span></div>'
        '<script type="application/ld+json">{"@type":"Product","name":"AMD Ryzen 5 9600X Processor","image":"https://s.eg/c.jpg"}</script>';
    expect(
      _read(noImg, 'https://s.eg/', link: '/p/').single.imageUrl,
      'https://s.eg/c.jpg',
    );
  });

  test('101: Carrefour laptops are read with their own photos, never its closed search', () {
    final cfg = _cfg('Carrefour Egypt');
    final r = _read(
      _fx('carrefour.html'),
      '${cfg.home}${cfg.cats!.keys.first}',
      link: cfg.product,
      fb: 'Laptops',
    );
    expect(cfg.js, isTrue);
    expect(cfg.cats!.keys.where((k) => k.contains('keyword=')), isEmpty);
    expect(r.length, 3);
    expect(r.first.price, 26649);
    expect(r.first.stockKnown, isTrue);
    // The "+" button icon is the only <img> in the card. It is not the product.
    expect(r.map((l) => l.imageUrl).toSet().length, 3);
    expect(r.first.imageUrl, contains('/689900/'));
  });

  test(
    '101: Ubuy is read by category, never by the search it asks bots to skip',
    () async {
      final cfg = _cfg('Ubuy Egypt');
      final http = _Pages({}), web = _Pages({});
      await StoreSource(cfg).fetch(Ctx(http, web));
      expect(web.asked, isNotEmpty);
      expect(web.asked.first, contains('/en/category/'));
      expect(
        [...http.asked, ...web.asked].where((u) => u.contains('q=')),
        isEmpty,
      );
    },
  );

  test(
    '102: Noon goes to the hidden browser and its new page format is read',
    () async {
      final http = _Pages({}), web = _Pages({'q=laptop': _fx('noon.html')});
      final r = await NoonEgyptSource().fetch(Ctx(http, web));
      expect(http.asked, isEmpty, reason: 'plain requests only burn the 90 s');
      expect(r.length, 3);
      expect(r.first.price, 62870);
      expect(r.first.stockKnown, isTrue);
      expect(r.first.url, contains('/N70373100V/p/'));
      expect(r.first.imageUrl, startsWith('https://f.nooncdn.com/p/'));
    },
  );

  test('102: Egypt Game Store is read from its own product feed', () async {
    final http = _Pages({
      '/products/category': _fx('egs_products.json'),
      '/cards/category': _fx('egs_cards.json'),
    });
    final r = await EgyptGameStoreSource().fetch(Ctx(http, _Pages({})));
    final cpu = r.firstWhere((l) => l.category == 'CPU');
    expect(cpu.price, 17000);
    expect(cpu.imageUrl, startsWith('https://images.egyptgamestore.com/'));
    expect(cpu.inStock && cpu.stockKnown, isTrue);
    expect(r.where((l) => l.category == 'Gift cards'), isNotEmpty);
  });

  test(
    '102: El Araby reads its TV and laptop pages in the hidden browser',
    () async {
      final http = _Pages({}), web = _Pages({});
      await StoreSource(_cfg('El Araby')).fetch(Ctx(http, web));
      expect(http.asked, isEmpty);
      expect(web.asked.first, contains('/en/'));
    },
  );

  test(
    '102: one empty search does not switch the browser off for the store',
    () async {
      final empty = '<html><body>${'nothing here ' * 200}</body></html>';
      final web = _Pages({
        'q=${Uri.encodeQueryComponent(kSecs.first.q)}': empty,
        'q=': _fx('noon.html'),
      });
      await NoonEgyptSource().fetch(Ctx(_Pages({}), web));
      // Every section and every phone brand, though the first answered nothing.
      expect(web.asked.length, kSecs.length + kPhoneSecs.length);
    },
  );

  test(
    '103: a store that answers with a blank page counts as blocked',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        r.response.write(
          '<!DOCTYPE html>\n<html>\n<body>\n<p></p>\n</body>\n</html>',
        );
        await r.response.close();
      });
      await HttpOverrides.runZoned(() async {
        final h = HttpFetcher();
        expect(await h.get('http://127.0.0.1:${server.port}/'), isNull);
        expect(h.why, 'blocked');
      }, createHttpClient: (c) => _RealHttp().createHttpClient(c));
    },
  );

  test('103: Cairo Sales is read on the address that answers', () {
    final cfg = _cfg('Cairo Sales');
    expect(cfg.home, 'https://cairosales.com/en');
    final r = _read(
      _fx('cairo.html'),
      '${cfg.home}/computer-accessories/computer-monitors/',
      fb: 'Monitors',
    );
    expect(r.length, 2);
    expect(r.every((l) => l.price > 1000 && l.oldPrice != null), isTrue);
  });

  test(
    '103 and 107: the fetcher keeps cookies and says why a store failed',
    () async {
      var cookieSeen = '';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        if (r.uri.path == '/set') {
          r.response.headers.add('set-cookie', 'session=abc; Path=/; HttpOnly');
          r.response.write('ok');
        } else if (r.uri.path == '/read') {
          cookieSeen = r.headers.value('cookie') ?? '';
          r.response.write('ok');
        } else if (r.uri.path == '/empty') {
          r.response.statusCode = 202;
        } else {
          r.response.statusCode = 403;
        }
        await r.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      await HttpOverrides.runZoned(() async {
        final h = HttpFetcher();
        await h.get('$base/set');
        await h.get('$base/read');
        expect(cookieSeen, 'session=abc');
        await h.get('$base/no');
        expect(h.why, 'blocked');
        final e = HttpFetcher();
        expect(await e.get('$base/empty'), isNull);
        expect(e.why, 'blocked');
      }, createHttpClient: (c) => _RealHttp().createHttpClient(c));
    },
  );

  test(
    '107: a dead address and an expired certificate have their own reasons',
    () {
      expect(
        failureReason(const SocketException('Failed host lookup: x')),
        'address',
      );
      expect(
        failureReason(
          const HandshakeException(
            'CERTIFICATE_VERIFY_FAILED: certificate has expired',
          ),
        ),
        'certificate',
      );
      expect(failureReason(TimeoutException('x')), 'timeout');
      expect(failureReason(const FormatException()), 'site');
    },
  );

  group('109: coming soon', () {
    test('words in English and Arabic', () {
      for (final s in [
        'Coming Soon', 'Soon to arrive', 'Pre-order now', 'PREORDER', //
        'Notify me', 'قريباً', 'سيصل قريباً', 'حجز مسبق', 'اطلب مسبقا',
      ]) {
        expect(saysComingSoon(s), isTrue, reason: s);
      }
      for (final s in [
        'Add to cart', 'سعر تقريبا', 'In stock', 'Pre-owned laptop', //
        'Pre-order hotline laptop bag'.substring(12), 'Out of stock',
      ]) {
        expect(saysComingSoon(s), isFalse, reason: s);
      }
    });

    const card =
        '<div class="c"><a href="/p/1"><img src="/a.jpg" alt=""><h3>AMD Ryzen 7 9850X3D Processor</h3></a>';
    test('a card with a placeholder price is not for sale', () {
      final l = _read(
        '$card<span>EGP 0</span><span>Coming Soon</span></div>'
            '<div class="c"><a href="/p/2"><h3>AMD Ryzen 5 9600X Processor</h3></a><span>EGP 11,000</span></div>',
        'https://s.eg/',
        link: '/p/',
      );
      expect(l.length, 2);
      final soon = l.first;
      expect(
        (soon.comingSoon, soon.inStock, soon.sellable),
        (true, false, false),
      );
      expect(soon.price, 0);
      expect(l.last.comingSoon, isFalse);
    });

    test(
      'a hidden "Notify me" button does not hide a product that is for sale',
      () {
        final l = _read(
          '$card<span>EGP 25,000</span><button>Add to cart</button>'
              '<button style="display:none">Notify me</button></div>',
          'https://s.eg/',
          link: '/p/',
        ).single;
        expect((l.comingSoon, l.sellable), (false, true));
      },
    );

    test('sold out with "Notify me" is sold out, not coming soon', () {
      final l = _read(
        '$card<span>EGP 25,000</span><b>Out of stock</b><button>Notify me</button></div>',
        'https://s.eg/',
        link: '/p/',
      ).single;
      expect((l.comingSoon, l.inStock), (false, false));
    });

    test('Shopify, WooCommerce, PrestaShop, OpenCart, JSON-LD and Noon', () {
      Listing one(List<Map<String, dynamic>> r) => Listing.fromJson(r.single);
      final a = {'base': 'https://s.eg', 'store': 's', 'fallback': 'CPU'};
      const name = 'AMD Ryzen 7 9850X3D Processor';
      final all = <String, Listing>{
        'shopify tag': one(
          shopifyJob({
            ...a,
            'body': jsonEncode({
              'products': [
                {
                  'title': name,
                  'handle': 'x',
                  'tags': ['coming-soon'],
                  'variants': [
                    {'price': '0.00', 'available': true},
                  ],
                },
              ],
            }),
          }),
        ),
        'shopify title': one(
          shopifyJob({
            ...a,
            'body': jsonEncode({
              'products': [
                {
                  'title': '$name (Pre-order)',
                  'handle': 'x',
                  'variants': [
                    {'price': '30000', 'available': true},
                  ],
                },
              ],
            }),
          }),
        ),
        'woo': one(
          wooJob({
            ...a,
            'body': jsonEncode([
              {
                'name': name,
                'permalink': 'https://s.eg/x',
                'is_in_stock': true,
                'is_on_backorder': true,
                'prices': {'price': '0', 'currency_minor_unit': 2},
              },
            ]),
          }),
        ),
        'presta': one(
          prestaJob({
            ...a,
            'body': jsonEncode({
              'products': [
                {
                  'name': name,
                  'url': 'https://s.eg/x',
                  'price_amount': 0,
                  'availability_message': 'سيصل قريباً',
                },
              ],
            }),
          }),
        ),
        'opencart': one(
          opencartJob({
            ...a,
            'body':
                '<div class="product-thumb"><div class="name"><a href="/x">$name</a></div><div class="price">EGP 0</div><span>Coming soon</span></div>',
          }),
        ),
        'json-ld': _read(
          '<script type="application/ld+json">${jsonEncode({
            '@type': 'Product',
            'name': name,
            'offers': {'price': 0, 'availability': 'https://schema.org/PreOrder'},
          })}</script>',
          'https://s.eg/',
          fb: 'CPU',
        ).single,
      };
      all.forEach((k, l) {
        expect(
          (l.comingSoon, l.inStock, l.sellable),
          (true, false, false),
          reason: k,
        );
        expect(l.price == 0 || l.price == 30000, isTrue, reason: k);
      });
    });

    test('the flag survives the saved cache', () {
      const l = Listing(
        feed: 's',
        store: 's',
        title: 'x',
        url: 'u',
        category: 'CPU', //
        price: 0,
        inStock: false,
        comingSoon: true,
      );
      expect(Listing.fromJson(l.toJson()).comingSoon, isTrue);
      expect(l.copyWith(at: 1).comingSoon, isTrue);
    });
  });
}

class _RealHttp extends HttpOverrides {}
