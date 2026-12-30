// Part: #jo-only
import 'dart:convert';

// Titles copied from the live sync of 22 December 2026. Each one was in the wrong
// category, or carried page text in its name, before 1.2.1.
import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_application_1/engine/insight.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:html/parser.dart' as hp;

void main() {
  void files(String why, Map<(String, String), String?> cases) {
    test(why, () {
      cases.forEach((c, want) {
        expect(Classifier.settle(c.$1, c.$2), want, reason: c.$1);
      });
    });
  }

  files('114: a case sold with a power supply is a case, never a PSU', {
    ('CASE Xigmatek Sky II FIXEDRGB+ X-Power 600W 80+ White', 'PSU'): 'Case',
    (
      'Technozone C-500 Gaming Case with 3 RGB Fans and 600W Power Supply',
      'PSU',
    ): 'Case',
    (
      'Tortox Zion ATX/M-ATX/ITX Gaming PC Case – Includes 350W Power Supply, 1x 120mm Fan',
      'PSU',
    ): 'Case',
    (
      'XIGMATEK HERO II AIR 4F Mid Tower Gaming Case – 4× 120mm ARGB Fans – ATX – White - ASGARD 750W 80+',
      'PSU',
    ): 'Case',
    (
      'DarkFlash K430 BTF ATX PC Case (Black) – Includes 4x DM20 ARGB Fans & GS750 750W 80+ Bronze ATX 3.1 PSU',
      'PSU',
    ): 'Case',
    (
      'Antec AX1000 Lite Mid-Tower Gaming Case with 4x ARGB PWM Fans & Antec Atom G750 750W 80+ Gold Semi-Modular PSU',
      'PSU',
    ): 'Case',
    (
      'TECHNOZONE C700 PC Case (Includes 650W +80 White PSU & 7x RGB Fans)',
      'PSU',
    ): 'Case',
    (
      'darkFlash C365 Mesh Case with GP650 PSU and 4 CL6 ARGB Fans – Black',
      'PSU',
    ): 'Case',
    ('مزود طاقة ASUS TUF Gaming 850W Gold EVO – ATX 3.1، PCIe 5.1', 'Laptops'):
        'PSU',
    // Real power supplies stay where they are.
    (
      'XPG Pylon II 750W 80 PLUS Bronze ATX 3.1 Power Supply – Native 12V-2×6 PCIe Connector, 135mm FDB Fan',
      'PSU',
    ): 'PSU',
    (
      'DarkFlash Aigo AT650 650W 80 PLUS Bronze Non-Modular Power Supply – 120mm HDB Fan, ATX PSU for Intel & AMD Systems',
      'PSU',
    ): 'PSU',
  });

  files('115: whole computers are not parts', {
    (
      'HP OmniBook 5 Flip 14-km0009ne 2-in-1, Core Ultra 7 355, 16GB, 512GB',
      'CPU',
    ): 'Laptops',
    (
      'Dell QCT1250 Tower PC, Intel Core i7-14700, 8GB RAM, 512GB Storage BLACK',
      'CPU',
    ): 'Prebuilt PCs',
    (
      'Lenovo IdeaCentre AIO-24IRH9 F0HN00N4AX All in One PC ,Intel Core 5 210H ,512 GB SSD ,8 GB ,Intel UHD Graphics - Luna Grey',
      'Cooler',
    ): 'Prebuilt PCs',
    (
      'HP AIO 24-cr0300nh All-in-One PC, i3-1315U, 8GB RAM, 512GB SSD, Non-Touch, FreeDOS',
      'Laptops',
    ): 'Prebuilt PCs',
    (
      'HP OmniBook 3 14 inch Next Gen AI PC, 2K Display, Snapdragon X X1-26-100, 16 GB RAM, 256 GB SSD, Windows 11 Home',
      'Storage',
    ): 'Laptops',
    (
      'Dell Pro 2027 Desktop Tower 16GB DDR5 RAM 512GB SSD, Windows 11 Pro 14th Gen Intel Core',
      'Storage',
    ): 'Prebuilt PCs',
    ('Mini Desktop PC AMD A6 Processor 8GB RAM 500GB Hard Drive', 'Storage'):
        'Prebuilt PCs',
    (
      'INFINIARC RTX 5060 GAMING DESKTOP PC (CUBE Case, B760 Motherboard, RTX 5060 8GB GPU, Core i5 CPU, 16GB DDR4 RAM, 1TB SSD)',
      'Monitors',
    ): 'Prebuilt PCs',
    (
      'ASUS (Upgraded Version) TUF Gaming F16 FX608JHI-TU657WGaming Laptop Intel Core I7 14650HX 512GB SSD 16GB RAM',
      'Prebuilt PCs',
    ): 'Laptops',
    (
      'DELL Vostro 3910 Tower PC, Core i5 Processor/8GB RAM/512GB SSD/Windows 11 Pro',
      'Prebuilt PCs',
    ): 'Prebuilt PCs',
    ('Acer Nitro V 15 ANV15-52-9340', 'Laptops'): 'Laptops',
    ('Entry Level PC', 'Prebuilt PCs'): 'Prebuilt PCs',
    (
      'Apple Mac Mini PC ,Apple M4 chip with 10-core CPU ,256 GB SSD ,16 GB ,Apple 10-Core GPU - Silver',
      'Prebuilt PCs',
    ): 'Prebuilt PCs',
    (
      'HP OMEN 35L Gaming Desktop GT17-0009ne - Intel Core i5 14400F - NVIDIA GeForce RTX 5060 8GB - 32GB DDR5 5600Hz (2 x 16) - 1TB',
      'Prebuilt PCs',
    ): 'Prebuilt PCs',
    (
      'Lenovo PC AI O ThinkCentre neo 50a 24 Gen 6 Intel Core Ultra 7 256V 16GB 512GB SSD 23.8" FHD TOUCH',
      'Prebuilt PCs',
    ): 'Prebuilt PCs',
  });

  files('116: graphics cards are not memory, a case is not a board', {
    ('GRAPHIC CARD MSI NVIDIA GT 710 2GB DDR3', 'RAM'): 'GPU',
    ('MSI GeForce GT 730 Fermi DDR3 4GB DirectX 12 (N730-4GD3V2)', 'RAM'):
        'GPU',
    (
      'PNY Quadro P620 Graphic Card - 2 GB GDDR5 - Low Profile - Single Slot Space Required',
      'RAM',
    ): 'GPU',
    (
      '2GB GDDR3 64-bit graphics card with DVI, VGA, and HDMI ports and a cooling fan to support multiple monitors.',
      'Monitors',
    ): 'GPU',
    (
      'Cooler Master MasterBox 600 White — Back-connected motherboard support, FineMesh Performance Front Panel, Removable HDD cage',
      'Motherboard',
    ): 'Case',
    (
      'KLEVV CRAS C715 1TB M.2 2280 SLC Cache NVMe PCIe Gen3x4 Laptop & Desktop, up to 3200MB/s',
      'Laptops',
    ): 'Storage',
    (
      'Crucial E100 1TB M.2 NVMe PCIe Gen4 Internal SSD, Up to 5,000MB/s, Laptop & Desktop Compatible',
      'Laptops',
    ): 'Storage',
    // Unchanged.
    (
      'ASUS PRIME A620M-K micro-ATX motherboard, DDR5, PCIe 4.0 Graphics card and PCIe 4.0 M.2 support, HDMI',
      'Motherboard',
    ): 'Motherboard',
    ('Crucial RAM 16GB DDR4 3200 MHz CL22 Laptop Memory', 'RAM'): 'RAM',
    (
      'Dell Inspiron 3530 15.6" FHD 120Hz Laptop – Core i5-1334U, 8GB DDR4, 512GB SSD',
      'Laptops',
    ): 'Laptops',
  });

  files('117: things that only share a shop page are left out', {
    ('Epson EcoTank Multifunction Printer, Black - L3210', 'Laptops'): null,
    ('HP Ink Cartridge Set 953XL Black, Cyan, Magenta & Yellow', 'Laptops'):
        null,
    ('View Sound Dog Fireproof Garden Speaker, 5 Inch, White Black', 'Laptops'):
        null,
    ('Jespc Automatic Voltage Stabilizer, 2000 VA, White', 'Laptops'): null,
    (
      'ZKTeco Fingerprint Device With Time Attendance, Silver - ZK-F-18',
      'Laptops',
    ): null,
    (
      'Marvo Scorpion FN-38 Laptop Cooling Stand - Fans 140mm x 4 - Support Laptop Up to 17 Inch',
      'Laptops',
    ): null,
    (
      'وحدة تحكم ASUS ROG Raikiri II Pro للكمبيوتر الشخصي، معدل استقصاء 8K، أبيض',
      'Laptops',
    ): null,
    ('فأرة ألعاب لاسلكية SteelSeries Aerox 5 - أسود', 'Laptops'): null,
    (
      'North Bayou NB-F80 Gas Strut Monitor Arm – Flexi Desk Mount for 17-27″ Screens',
      'Monitors',
    ): null,
    (
      'Redragon GMK914 Single Monitor Mount Stand – Gas Spring Arm for 13-32″ Screens',
      'Monitors',
    ): null,
    ('APLUS A Plus 1200VA720W Line Interactive UPS', 'Monitors'): null,
    ('جهاز Xiaomi Mi TV Box 4K، أحدث إصدار', 'TVs'): null,
    ('كروم كاست مع جوجل تي في - 4K', 'TVs'): null,
    ('Logitech G915 X Lightspeed TKL Wireless Keyboard', 'Prebuilt PCs'): null,
    (
      'LG 55" NANO 4K UHD AI Smart TV 2026 – NanoCell | HDR10 Pro | webOS | VRR | GeForce NOW | LG Shield 55NU830B6LA',
      'TVs',
    ): 'TVs',
    // Screens that mention speakers, stands or a remote stay.
    (
      'MSI PRO MP275PG E14 - 27" - IPS - 1080P - 144HZ - 1MS - 2x2w speakers',
      'Monitors',
    ): 'Monitors',
    (
      'SANSUI 32 Inch Curved 240Hz Gaming Monitor High Refresh Rate, Metal Stand,VESA',
      'Monitors',
    ): 'Monitors',
    ('LG 50 Inch Nano AI NU83 4K Smart TV Magic Remote 50NU830B6LA', 'TVs'):
        'TVs',
    ('تليفزيون سمارت جاك، 50 بوصة، UHD، LED، بدون إطار', 'TVs'): 'TVs',
    ('HP 15-FD2052NE', 'Laptops'): 'Laptops',
  });

  test('118: a TV with a magic remote is a TV on any page', () {
    expect(
      Classifier.category(
        'LG 55 Inch Nano AI NU83 4K Smart TV Magic Remote 55NU830B6LA',
      ),
      'TVs',
    );
    expect(Classifier.category('Remote for LG Smart TV'), isNot('TVs'));
    expect(Classifier.category('TV wall mount 55 inch'), isNot('TVs'));
  });

  test('119: a Noon name stops where the page text starts', () {
    expect(
      noonName(
        'Best Seller Lenovo LOQ 15IAX9E Laptop, 512GB SSD Luna Grey 3.9 20 60,800 9% Off Core i5 | RTX 3050 #3 in Notebook Laptops',
      ),
      'Lenovo LOQ 15IAX9E Laptop, 512GB SSD Luna Grey',
    );
    expect(
      noonName(
        'Hyundai 65 Inch 4K UHD Smart LED TV, Black - L65HYNDA650 26,999 22% Off LED Get it by 24 Dec',
      ),
      'Hyundai 65 Inch 4K UHD Smart LED TV, Black - L65HYNDA650',
    );
    expect(
      noonName('Apple MacBook Air M5 | 16GB RAM | Midnight 4.7 1.2K M5 | 16GB'),
      'Apple MacBook Air M5 | 16GB RAM | Midnight',
    );
    for (final keep in [
      'Xiaomi TV 32 Inch HD - L32M8P2EG Black',
      'Hub USB 3.2 2 ports with HDMI 2.1',
      'Mercusys Router 2.4 GHz',
    ]) {
      expect(noonName(keep), keep);
    }
  });

  test('120: a button is never the name of a product', () {
    final doc = hp.parse('''
<div class="grid"><div class="item">
<a href="#" title="Add to Wish List">Add to Wish List</a>
<a href="https://shop.test/en/hp-monitor-24.html"><img src="/a.jpg" alt=""><strong>HP M24f 24 inch IPS Monitor</strong></a>
<span class="price">EGP 7,999</span></div>
<div class="item">
<a href="#" title="Add to Wish List">Add to Wish List</a>
<a href="https://shop.test/en/cinema-projector.html"><img src="/b.jpg" alt=""><strong>Mobile Cinema MC400</strong></a>
<span class="price">EGP 6,999</span></div></div>''');
    final got = extractByPriceNodes(
      doc,
      pageUrl: 'https://shop.test/en/monitors',
      feed: 'T',
      store: 'T',
      fallback: 'Monitors',
    );
    expect(got.map((l) => l.title), [
      'HP M24f 24 inch IPS Monitor',
      'Mobile Cinema MC400',
    ]);
  });

  test('121: a price that flickers between two syncs is one point a day', () {
    final d = DateTime(2026, 12, 20, 23);
    final prices = <double>[45999, 44999, 45999, 44999, 45999, 44999, 45999];
    final times = [
      d,
      for (var i = 1; i < 7; i++) DateTime(2026, 12, 21, 8, i * 5),
    ];
    final v = last30Days(prices, times, today: DateTime(2026, 12, 22));
    // 20 Dec, the lowest of 21 Dec, and the price now.
    expect(v.prices, [45999, 44999, 45999]);
    expect(v.prices.length, v.times.length);
    // Two days of the same price say nothing new, and real drops stay.
    expect(
      last30Days(
        [100, 90, 80],
        [for (var i = 18; i < 21; i++) DateTime(2026, 12, i)],
        today: DateTime(2026, 12, 22),
      ).prices,
      [100, 90, 80],
    );
  });

  test('122: prices saved by an older version get the same clean-up', () async {
    Map<String, dynamic> item(
      String store,
      String title,
      String cat,
      String url,
    ) => {
      'feed': store,
      'store': store,
      'title': title,
      'url': url,
      'category': cat,
      'price': 8499,
      'inStock': true,
    };
    final at = DateTime.now().toIso8601String();
    SharedPreferences.setMockInitialValues({
      'cache_stores_v3': ['Raya Shop', 'Noon EG'],
      'cache_v3_Raya Shop': jsonEncode({
        'at': at,
        'items': [
          item(
            'Raya Shop',
            'Epson EcoTank Multifunction Printer, Black - L3210',
            'Laptops',
            'https://r.test/1',
          ),
          item(
            'Raya Shop',
            'HP 15-fd0123, Core i5-1335U, 8GB, 512GB SSD',
            'Laptops',
            'https://r.test/2',
          ),
        ],
      }),
      'cache_v3_Noon EG': jsonEncode({
        'at': at,
        'items': [
          // One offer, saved on two visits.
          for (final q in ['nav_ctx=abc&o=f8c5', 'o=f8c5'])
            item(
              'Noon EG',
              'Best Seller Deal Arion 32-Inch Frameless HD LED TV 4.4 187',
              'TVs',
              'https://www.noon.com/egypt-en/x/N7V/p/?$q',
            ),
        ],
      }),
    });
    final got = await LiveRepository().loadCache();
    expect(got.map((l) => l.title), [
      'HP 15-fd0123, Core i5-1335U, 8GB, 512GB SSD',
      'Arion 32-Inch Frameless HD LED TV',
    ]);
    expect(got.last.url, 'https://www.noon.com/egypt-en/x/N7V/p/?o=f8c5');
  });
}
