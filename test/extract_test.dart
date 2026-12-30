// Part: #jo-only
// Store page parsing on fixed HTML (no network).
import 'dart:convert';

import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as hp;

// A Magento card as 2B serves it (2026-12): a "Save" banner and the old price come
// before the price the laptop actually sells at.
const _magentoCards = '''
<ol class="products">
  <li class="product-item"><div class="product-item-info">
    <a href="#" class="action towishlist">Add to Wish List</a>
    <a href="https://2b.com.eg/en/macbook-neo.html"><img src="/m.jpg" alt="Apple MacBook Neo A18 Pro 8GB 512GB SSD 13 inch Laptop"></a>
    <strong class="product-item-name"><a class="product-item-link" href="https://2b.com.eg/en/macbook-neo.html">Apple MacBook Neo A18 Pro 8GB 512GB SSD 13 inch Laptop</a></strong>
    <div class="discount-info message"><span>Save EGP 21,900</span></div>
    <div class="price-box">
      <span class="old-price"><span class="price-label">was</span><span data-price-type="oldPrice" class="price-wrapper"><span class="price">EGP 80,899</span></span></span>
      <span class="special-price"><span class="price-label">Special Price</span><span data-price-type="finalPrice" class="price-wrapper"><span class="price">EGP 58,999</span></span></span>
    </div>
  </div></li>
  <li class="product-item"><div class="product-item-info">
    <a href="#" class="action towishlist">Add to Wish List</a>
    <a href="https://2b.com.eg/en/vivobook-15.html"><img src="/v.jpg" alt="ASUS Vivobook 15 X1504VA Core i5 8GB 512GB Laptop"></a>
    <strong class="product-item-name"><a class="product-item-link" href="https://2b.com.eg/en/vivobook-15.html">ASUS Vivobook 15 X1504VA Core i5 8GB 512GB Laptop</a></strong>
    <div class="price-box"><span data-price-type="finalPrice" class="price-wrapper"><span class="price">EGP 27,499</span></span></div>
  </div></li>
</ol>''';

/// A Next.js page whose products only exist in the streamed React data, shaped like
/// B.TECH's category pages (2026-12): `self.__next_f.push([1, "<id>:<json>\n"])`.
String _nextPage(List<Map<String, dynamic>> items) {
  final line =
      '9b:${jsonEncode([
        r'$',
        r'$L70',
        null,
        {
          'state': {
            'queries': [
              {
                'state': {
                  'data': {
                    'pages': [
                      {'items': items},
                    ],
                  },
                },
              },
            ],
          },
        },
      ])}\n';
  return '<html><body><script>self.__next_f.push(${jsonEncode([1, line])})</script></body></html>';
}

void main() {
  test('products inside a Next.js data stream are read, each with its own link (B.TECH)', () {
    final html = _nextPage([
      {
        'slug': 'msi-cyborg-15',
        'offer_id': 'o-1',
        'name':
            'MSI Cyborg 15 A13VF i7-13620H RTX 4060 16GB 512GB Gaming Laptop',
        'price': {'final_price': 45999, 'base_price': 52999},
        'is_in_stock': true,
      },
      {
        'slug': 'lenovo-loq-15',
        'offer_id': 'o-2',
        'name': 'Lenovo LOQ 15IRX9 i5-13450HX RTX 3050 8GB 512GB Gaming Laptop',
        'price': {'final_price': 38999, 'base_price': 38999},
        'is_in_stock': false,
      },
    ]);
    final r = smartExtract(
      hp.parse(html),
      pageUrl: 'https://btech.com/en/c/laptop-pc',
      feed: 'B.TECH',
      store: 'B.TECH',
      fallback: 'Laptops',
      itemUrl: '/en/p/{slug}?offering_id={offer_id}',
    );
    expect(r, hasLength(2));
    final msi = r.firstWhere((l) => l.title.startsWith('MSI'));
    expect(msi.price, 45999);
    expect(msi.oldPrice, 52999);
    expect(msi.url, 'https://btech.com/en/p/msi-cyborg-15?offering_id=o-1');
    expect(r.firstWhere((l) => l.title.startsWith('Lenovo')).inStock, isFalse);
  });

  test(
    'JSON products without a link stay apart instead of sharing the page URL',
    () {
      final html = _nextPage([
        {
          'sku': 'A1',
          'name': 'Kingston Fury Beast 16GB DDR5 5600 RAM',
          'price': {'current': 2899},
        },
        {
          'sku': 'B2',
          'name': 'Corsair Vengeance 32GB DDR5 6000 RAM Kit',
          'price': {'current': 6499},
        },
      ]);
      final r = smartExtract(
        hp.parse(html),
        pageUrl: 'https://example.com/ram',
        feed: 'X',
        store: 'X',
        fallback: 'RAM',
      );
      expect(r.map((l) => l.url).toSet(), hasLength(2));
    },
  );

  test('a Tailwind line-through price is the old price, not a second product (Raya)', () {
    String card(String slug, String name, String now, String was) =>
        '''
<div class="ProductCard"><a href="/en/$slug">
  <p class="ProductCard__Title">$name</p>
  <div class="ProductCard__Pricing">
    <span class="currency text-lg font-bold"> $now <span>EGP</span></span>
    <span class="currency text-xs text-secondary-500 line-through"> $was <span>EGP</span></span>
    <span class="bg-red-50 text-red-700"> -<span class="currency text-xs"> 4,500 <span>EGP</span></span></span>
  </div>
</a></div>''';
    final r = smartExtract(
      hp.parse(
        '<div class="grid">'
        '${card('msi-thin-15', 'MSI Thin 15 B13UC i5-13420H RTX 3050 Laptop', '31,999', '36,499')}'
        // Raya titles run past 200 characters; those cards used to be dropped.
        '${card('hp-victus-15', 'HP Victus 15 Gaming Laptop, AMD Ryzen 5 7535HS Processor, 15.6 Inch FHD 144Hz Display, 512 GB SSD, 16 GB RAM DDR5, NVIDIA GeForce RTX 4050 6 GB Graphics, Windows 11 Home, Mica Silver, With Backlit Keyboard - 8C5L0EA', '42,999', '47,999')}'
        '</div>',
      ),
      pageUrl: 'https://www.rayashop.com/en/laptops-pcs',
      feed: 'Raya',
      store: 'Raya',
      fallback: 'Laptops',
    );
    expect(r, hasLength(2));
    final msi = r.firstWhere((l) => l.title.startsWith('MSI'));
    expect(msi.price, 31999);
    expect(msi.oldPrice, 36499);
    expect(msi.url, 'https://www.rayashop.com/en/msi-thin-15');
  });

  for (final link in [null, RegExp(r'\.html$')]) {
    test(
      'the sale price wins over "Save EGP" and the old price (2B, link=$link)',
      () {
        final r = smartExtract(
          hp.parse(_magentoCards),
          pageUrl: 'https://2b.com.eg/en/computers/laptops.html',
          feed: '2B',
          store: '2B',
          productLink: link,
          fallback: 'Laptops',
        );
        final mac = r.firstWhere((l) => l.title.contains('MacBook'));
        expect(mac.price, 58999);
        expect(mac.oldPrice, 80899);
        expect(r.firstWhere((l) => l.title.contains('Vivobook')).price, 27499);
        // Each card links to its own product (the wishlist '#' link comes first).
        expect(mac.url, 'https://2b.com.eg/en/macbook-neo.html');
        expect(r.map((l) => l.url).toSet().length, r.length);
      },
    );
  }

  test(
    'a product title never comes from CSS inside the card (El Araby, 2026-12)',
    () {
      // Magento puts a <style> block inside the product link, before the image.
      const html = '''
<ol>
  <li class="product-item">
    <a class="product-item-photo" href="/en/remote-control-tornado">
      <style>.product-image-container-8235 { width: 500px; }</style>
      <span class="product-image-container-8235"><img src="/r.jpg" alt=""></span>
    </a>
    <a class="product-item-link" href="/en/remote-control-tornado"></a>
    <span class="price">EGP 200</span>
  </li>
  <li class="product-item">
    <a class="product-item-photo" href="/en/sharp-4k-tv-65">
      <style>.product-image-container-8236 { width: 500px; }</style>
      <span class="product-image-container-8236"><img src="/s.jpg" alt="SHARP 4K Smart TV 65 Inch"></span>
    </a>
    <span class="price">EGP 29,269</span>
  </li>
</ol>''';
      final r = smartExtract(
        hp.parse(html),
        pageUrl: 'https://www.elarabygroup.com/en/search/smart%20tv',
        feed: 'El Araby',
        store: 'El Araby',
        fallback: 'TVs',
      );
      expect(r, isNotEmpty);
      expect(r.where((l) => l.title.contains('{')), isEmpty);
      expect(r.map((l) => l.title), contains('SHARP 4K Smart TV 65 Inch'));
    },
  );
}
