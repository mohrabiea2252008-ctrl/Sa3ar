// Part: #jo-only
// Version 1.2.3: links to the shops, "steam" searches, the Phones list, the filter bar on
// small phones, and tabs that open at once.
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/core/share_build.dart';
import 'package:flutter_application_1/core/store_link.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/data/models.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart' as eng;
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/widgets/app_scaffold.dart';
import 'package:flutter_application_1/widgets/cart_split.dart';
import 'package:flutter_application_1/widgets/product_card.dart';
import 'package:flutter_application_1/widgets/search_box.dart';
import 'package:flutter_application_1/widgets/sort_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

eng.Product part(
  String name,
  String cat,
  Map<String, double> at, {
  Map<String, String> urls = const {},
}) => eng.Product(
  id: name,
  name: name,
  category: cat,
  history: [],
  offers: [
    for (final e in at.entries)
      eng.Offer(
        store: e.key,
        base: e.value,
        url: urls[e.key],
        fees: const {eng.PayMethod.card: 0},
      ),
  ],
);

Future<void> show(
  WidgetTester t,
  Widget w, {
  Size size = const Size(400, 860),
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: w));
  await t.pump(const Duration(milliseconds: 700));
}

/// Counts the stores asked, and answers nothing.
class _Asked extends LiveRepository {
  final asked = <String>[];
  @override
  Future<List<eng.Listing>> searchOnline(
    String q, {
    void Function(List<eng.Listing>)? onResults,
    bool fast = false,
  }) async {
    asked.add(q);
    return const [];
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appLocale.value = const Locale('en');
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  group('store links', () {
    final card = part(
      'MSI RTX 4060 Ventus 8GB',
      'GPU',
      {'Sigma Computer': 20000, 'Compumarts': 23000},
      urls: {'Sigma Computer': 'https://www.sigma-computer.com/item?id=77'},
    );
    final chip = part(
      'AMD Ryzen 5 7600',
      'CPU',
      {'Sigma Computer': 9000, 'Compumarts': 6000},
      urls: {
        'Compumarts': 'https://www.compumarts.com/products/ryzen-5-7600',
        'Sigma Computer': 'https://www.sigma-computer.com/item?id=78',
      },
    );

    test('the page the price came from is used as it is', () {
      expect(
        '${productLink(card.offers.first, card.name)}',
        'https://www.sigma-computer.com/item?id=77',
      );
    });

    test(
      'with no page, or a broken one, the part is searched in that shop',
      () {
        eng.Offer at(String store, [String? url]) =>
            eng.Offer(store: store, base: 1, url: url, fees: const {});
        const name = 'RTX 4060 & Co';
        expect(
          '${productLink(at('Amazon EG'), name)}',
          'https://www.amazon.eg/s?k=RTX+4060+%26+Co',
        );
        for (final bad in ['', '  ', '/item/5', 'javascript:alert(1)', '::']) {
          expect(productLink(at('Amazon EG', bad), name).host, 'www.amazon.eg');
        }
        for (final s in kStores) {
          final u = productLink(at(s.name), name);
          expect(u.isScheme('https'), isTrue, reason: s.name);
          expect(Uri.decodeFull('$u'), contains('4060'), reason: s.name);
          // Its own search, or a web search of that shop only.
          final home = storeHome(s.name)!.host;
          expect('$u', contains(home), reason: s.name);
        }
        expect(productLink(at('A new shop'), name).host, 'www.google.com');
      },
    );

    test('a list page is not a product page (Sigma, seen on the emulator)', () {
      const list =
          'https://sigma-computer.com/en/search?q=desktop&page=2#Core%20i9%2012900KF';
      expect(
        '${linkFor('Sigma Computer', list, 'CORE I9 12900KF')}',
        'https://sigma-computer.com/en/search?q=CORE+I9+12900KF',
      );
      // Some shops really use "#/..." for the chosen version of a product.
      const chosen = 'https://ram-technology.com/cpu/7800x3d.html#/153-box';
      expect('${linkFor('Ram Technology', chosen, 'x')}', chosen);
      // New Sigma prices come with their own page: its data gives a "slug".
      final sigma = kStores.firstWhere((s) => s.name == 'Sigma Computer');
      final got = extractJson(
        html.parse(
          '<script type="application/json">{"products":[{"id":"9f4a",'
          '"slug":"intel-core-i9-12900kf-nczaosybch0v",'
          '"name":"Intel Core i9-12900KF Processor",'
          '"price":{"base":23000,"current":21650},"is_stock":true}]}</script>',
        ),
        pageUrl: 'https://sigma-computer.com/en/search?q=desktop&page=2',
        feed: 'x',
        store: sigma.name,
        itemUrl: sigma.item,
      );
      expect(
        got.single.url,
        'https://sigma-computer.com/en/item?id=intel-core-i9-12900kf-nczaosybch0v',
      );
    });

    test('a shop name opens its front page, or the only part bought there', () {
      final a = (card.offers.first, card.name), b = (chip.offers.first, 'x');
      expect('${storeLink('Sigma Computer', [a])}', endsWith('id=77'));
      final both = storeLink('Sigma Computer', [a, b]);
      expect(both, storeHome('Sigma Computer'));
      expect(both.query, isEmpty);
    });

    test('shared and copied builds carry a link for every part', () {
      final plan = CartPlan(
        {card: card.offers.first, chip: chip.offers.last},
        26000,
        const {'Sigma Computer': 20000, 'Compumarts': 6000},
      );
      for (final ar in [false, true]) {
        final s = buildShareText(
          {Slot.gpu: card, Slot.cpu: chip},
          plan,
          ar: ar,
        );
        final lines = s.split('\n');
        // Alone on their lines, with nothing in front: chats turn that into a link.
        expect(lines, contains('https://www.sigma-computer.com/item?id=77'));
        expect(
          lines,
          contains('https://www.compumarts.com/products/ryzen-5-7600'),
        );
      }
    });

    testWidgets(
      'a way to pay that cannot buy everything still shows the links',
      (t) async {
        const none = CartResult(null, null);
        await show(t, Scaffold(body: CartSplit(none, items: [card, chip])));
        expect(find.text('Cheapest store for each part'), findsOneWidget);
        expect(find.text('Buy'), findsNWidgets(2));
        expect(find.textContaining('Sigma Computer · MSI RTX'), findsOneWidget);
        expect(find.textContaining('Compumarts · AMD Ryzen'), findsOneWidget);
        // The message names the shop whose price and link it gives.
        final s = buildShareText({Slot.cpu: chip}, null);
        expect(s, contains('Compumarts · ${eng.egp(6000)}'));
        expect(s, contains('https://www.compumarts.com/products/ryzen-5-7600'));
      },
    );

    testWidgets('every part and every shop in the split card opens its page', (
      t,
    ) async {
      final opened = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_launcher, (
        c,
      ) async {
        if (c.method == 'launch')
          opened.add((c.arguments as Map)['url'] as String);
        return true;
      });
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _launcher,
          null,
        ),
      );
      final r = optimizeCart(
        [card, chip],
        eng.PayMethod.card,
        Governorate.cairoGiza,
      );
      for (final w in const [320.0, 400.0]) {
        await show(
          t,
          Scaffold(body: SingleChildScrollView(child: CartSplit(r))),
          size: Size(w, 860),
        );
        expect(t.takeException(), isNull, reason: '$w wide');
      }
      expect(find.text('Buy'), findsNWidgets(2));
      expect(find.text('Open store'), findsNWidgets(2));
      expect(find.byIcon(Icons.open_in_new), findsNWidgets(4));
      // The whole row is the button, not only the pill.
      await t.tap(find.text('MSI RTX 4060 Ventus 8GB'));
      await t.tap(find.text('AMD Ryzen 5 7600'));
      await t.tap(find.text('Compumarts'));
      await t.pump();
      expect(opened, [
        'https://www.sigma-computer.com/item?id=77',
        'https://www.compumarts.com/products/ryzen-5-7600',
        'https://www.compumarts.com/products/ryzen-5-7600',
      ]);
    });
  });

  group('steam', () {
    const appliances = [
      'Karcher SC 2 Deluxe EasyFix Steam Cleaner 1500W',
      'Philips Garment Steamer 1600W STH3020',
      'LG Washer Dryer 10.5/7 KG Steam Inverter WDV1160WHT',
      'Braun Steam Iron 2400W TexStyle 5',
      'Black+Decker Steam Mop 1300W',
      'مكواة بخار فيليبس 2400 وات',
    ];
    const cards = [
      r'Steam Gift Card $10 USA',
      'Steam Wallet Gift Card Hong Kong 300 HKD',
      'Steam Wallet 10 USD Gift Card USA Region',
      r'Steam Gift Card 20$ USA',
    ];

    test('a steam iron is not a gift card, and a Steam wallet card is', () {
      for (final x in appliances) {
        expect(eng.Classifier.category(x), isNull, reason: x);
        expect(eng.Classifier.isAppliance(x), isTrue, reason: x);
        expect(eng.Classifier.trusted(x, 'Gift cards', 5000), isFalse);
      }
      for (final x in cards) {
        expect(eng.Classifier.category(x), 'Gift cards', reason: x);
        // "wallet" is on the clothes list; these used to be thrown away with it.
        expect(eng.Classifier.trusted(x, 'Gift cards', 500), isTrue, reason: x);
      }
      const deck = 'Valve Steam Deck OLED 512GB Handheld Console 45W';
      expect(eng.Classifier.category(deck), 'Prebuilt PCs');
      expect(eng.Classifier.isAppliance(deck), isFalse);
      // Seen first in a live "steam" search on the emulator.
      for (final x in const [
        'Dobe Storage Carrying box for Nintendo Switch and steam deck',
        'Dobe TNS-5119 Nintendo Switch 2 Crystal Case',
        'DOBE PlayStation 5 Silicone Skin Protector',
        'RAZER Universal Quick Charging Stand for PlayStation 5 - White',
        'Protective case for Nintendo Switch',
      ]) {
        expect(eng.Classifier.category(x), isNull, reason: x);
        expect(eng.Classifier.trusted(x, 'Gift cards', 900), isFalse);
      }
      for (final x in const [
        'Playstation Store Card PSN KSA 50 SAR',
        'EA SPORTS FC 27 Standard Edition Steam PC Global',
        'PSN 10\$ USA',
      ]) {
        expect(eng.Classifier.trusted(x, 'Gift cards', 500), isTrue, reason: x);
      }
      const purse = 'Leather Wallet for Men Brown';
      expect(eng.Classifier.trusted(purse, 'Gift cards', 500), isFalse);
    });

    Future<List<String>> find(String q) async {
      final s = AppState(
        live: false,
        seed: [
          part('Karcher Steam Cleaner 1500W', 'Prebuilt PCs', {'Jumia EG': 5}),
          part('Elgato Stream Deck MK.2', 'Prebuilt PCs', {'Jumia EG': 9}),
          part('Steam Deck OLED 512GB', 'Prebuilt PCs', {'Jumia EG': 40000}),
          part('EA FC 27 Steam PC Global', 'Gift cards', {'Shamy': 3700}),
          part(r'Steam Gift Card $10', 'Gift cards', {'Shamy Stores': 625}),
          part(r'PlayStation Gift Card $10', 'Gift cards', {'Shamy': 600}),
        ],
      );
      await s.start();
      s.setQuery(q);
      return [for (final p in s.filteredProducts) p.name];
    }

    test('"steam" gives cards and the Deck, never the cleaner first', () async {
      final r = await find('steam');
      expect(r.first, r'Steam Gift Card $10');
      expect(r[1], 'EA FC 27 Steam PC Global');
      expect(r[2], 'Steam Deck OLED 512GB');
      expect(r, isNot(contains('Elgato Stream Deck MK.2'))); // not a typo
      if (r.contains('Karcher Steam Cleaner 1500W')) {
        expect(r.last, 'Karcher Steam Cleaner 1500W');
      }
      expect((await find('steam gift card')).first, r'Steam Gift Card $10');
      expect((await find('steam deck')).first, 'Steam Deck OLED 512GB');
    });

    test('asking for the appliance still finds it', () async {
      expect(
        (await find('steam cleaner')).first,
        'Karcher Steam Cleaner 1500W',
      );
    });
  });

  group('phones', () {
    test('titles as the shops write them land in Phones, with one name', () {
      const names = {
        'Samsung Galaxy A18 Dual SIM 4G 6GB - 128GB - Black':
            'Galaxy A18 128GB 6GB RAM',
        'سامسونج جالكسي A18 - 6GB / 128GB / Black': 'Galaxy A18 128GB 6GB RAM',
        'Apple iPhone 17 Pro (256 GB) - Deep Blue with Face ID | Tax Paid':
            'iPhone 17 Pro 256GB',
        'آبل آيفون إير - 12 جيجابايت / 256 جيجابايت / أسود': 'iPhone Air 256GB',
        'OPPO Reno 16F , 256 GB , 12 GB , 5G , Dual-SIM - Twilight Violet':
            'OPPO Reno16F 5G 256GB 12GB RAM',
        'Infinix SMART 20 Mobile Phone with Charger 64GB/4GB-Polaris Titanium':
            'Infinix Smart 20 64GB 4GB RAM',
        // The option after the dash is what the price buys, not the name of the page.
        'تكنو سبارك جو 3 , 4 جيجا رام , 64 جيجا بايت - اسود - أسود / 128 جيجابايت / 4 جيجا بايت':
            'Tecno Spark Go 3 128GB 4GB RAM',
        'Xiaomi Redmi Note 17 Dual SIM 4G 6GB - 256GB - Black + Free Redmi Buds 8 Active':
            'Redmi Note 17 256GB 6GB RAM',
        'موبايل سامسونج جلاكسي A08 مع هديه مجانيه (شاحن سامسونج 25 وات) - 4GB / 64GB / Green':
            'Galaxy A08 64GB 4GB RAM',
      };
      names.forEach((title, key) {
        expect(eng.Classifier.category(title), 'Phones', reason: title);
        expect(eng.Classifier.modelKey('Phones', title), key, reason: title);
      });
    });

    test('things for a phone are not phones', () {
      for (final x in const [
        'TechWoven Case For iPhone 17 Compatible With MagSafe - Orange',
        'Screen Protector for Samsung Galaxy S25 Ultra 256GB',
        'Apple Pro Stylus Pen, White - A2538',
        'Marshall Major V Wireless On-Ear Headphone with Mic - Black',
        'Citizen Promaster Navihawk Watch for Men 40 mm',
        'Lenovo Tab Tablet Single SIM, 128GB, 4GB RAM, 4G LTE - Luna Grey',
      ]) {
        expect(eng.Classifier.category(x), isNot('Phones'), reason: x);
      }
    });

    test('the shops are asked for phones, not only for PC parts', () {
      expect(kSecs.map((s) => s.cat), contains('Phones'));
      for (final n in const ['2B', 'B.TECH', 'Raya Shop', 'Cairo Sales']) {
        final c = kStores.firstWhere((s) => s.name == n);
        expect(c.cats!.values, contains('Phones'), reason: n);
      }
    });

    test('the chip count is the number of phones the list shows', () async {
      final s = AppState(live: false);
      await s.start();
      await s.setDemo(true);
      final n = s.countFor(ProductCategory.phone);
      expect(n, greaterThan(150));
      s.setCategory(ProductCategory.phone);
      expect(s.filteredProducts.length, n);
      expect(
        s.filteredProducts.every((p) => p.category == ProductCategory.phone),
        isTrue,
      );
      s.setCategory(ProductCategory.all);
      s.setQuery('steam');
      expect(s.filteredProducts.first.name.toLowerCase(), contains('steam'));
      await s.setDemo(false);
    });

    test(
      'tapping the chip with no phones yet asks the shops for them',
      () async {
        final net = _Asked();
        final s = AppState(prices: net);
        s.setCategory(ProductCategory.laptop);
        expect(net.asked, isEmpty);
        s.setCategory(ProductCategory.phone);
        expect(net.asked, ['smartphone']);
        await pumpEventQueue(); // the search ends
        s.dispose();
      },
    );
  });

  testWidgets('filter bar: Clear is whole on narrow phones, both languages', (
    t,
  ) async {
    appState.setCategory(ProductCategory.laptop);
    for (final lang in const ['en', 'ar']) {
      appLocale.value = Locale(lang);
      for (final w in const [320.0, 360.0, 412.0]) {
        await show(
          t,
          Directionality(
            textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: const Scaffold(
              body: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: SortChips(),
              ),
            ),
          ),
          size: Size(w, 700),
        );
        final r = t.getRect(find.byType(ClearAllFilters));
        expect(r.left, greaterThanOrEqualTo(0), reason: '$lang $w');
        expect(r.right, lessThanOrEqualTo(w), reason: '$lang $w');
        expect(t.takeException(), isNull);
      }
    }
    // The last chip can be scrolled fully into view, with room after it.
    final row = t.state<ScrollableState>(find.byType(Scrollable).first);
    row.position.jumpTo(row.position.maxScrollExtent);
    await t.pump();
    final last = t.getRect(find.byType(Text).last);
    expect(last.left, greaterThanOrEqualTo(20));
    await t.tap(find.byType(ClearAllFilters), warnIfMissed: false);
  });

  group('speed', () {
    testWidgets('a tab is there on the next frame and keeps its place', (
      t,
    ) async {
      final haptics = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (c) async {
          if (c.method == 'HapticFeedback.vibrate') haptics.add(c);
          return null;
        },
      );
      final asked = _Asked();
      appState = AppState(prices: asked);
      await show(t, const AppScaffold());
      expect(find.byType(PageView), findsNothing);
      // Not built until it is opened.
      expect(find.byType(BuilderScreen, skipOffstage: false), findsNothing);
      haptics.clear();
      await t.tap(find.text('Build'));
      await t.pump(); // one frame, no time passes
      expect(find.byType(BuilderScreen).hitTestable(), findsOneWidget);
      expect(haptics.length, 1);
      final was = t.state(find.byType(BuilderScreen));
      await t.tap(find.text('Sources'));
      await t.pump();
      expect(find.byType(BuilderScreen), findsNothing);
      await t.tap(find.text('Build'));
      await t.pump();
      expect(t.state(find.byType(BuilderScreen)), same(was));
      expect(asked.asked, isEmpty); // no tab asks a shop for anything
      expect(appState.refreshing, isFalse);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    });

    testWidgets('a hidden tab waits with redrawing, then shows the news', (
      t,
    ) async {
      var built = 0;
      Widget page({required bool on}) => MaterialApp(
        home: TickerMode(
          enabled: on,
          child: Reactive((_) {
            built++;
            return Text(appState.query, textDirection: TextDirection.ltr);
          }),
        ),
      );
      await t.pumpWidget(page(on: true));
      await t.pumpWidget(page(on: false));
      built = 0;
      for (final q in ['a', 'ab', 'abc']) {
        appState.setQuery(q);
        await t.pump();
      }
      expect(built, 0);
      await t.pumpWidget(page(on: true));
      expect(find.text('abc'), findsOneWidget);
    });

    test(
      'the cheapest build is worked out once per catalogue and use',
      () async {
        final b = BuildState();
        addTearDown(b.dispose);
        for (final u in BuildUse.values) {
          b.setUse(u);
          expect(b.minimum, minimumBuild(appState.catalog, u), reason: '$u');
        }
        // New prices give a new answer, not the remembered one.
        final was = b.minimum;
        appState = AppState(live: false, seed: const []);
        await appState.start();
        expect(was, greaterThan(0));
        expect(b.minimum, 0);
      },
    );

    testWidgets('typing searches once, 250 ms after the last letter', (
      t,
    ) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await show(
        t,
        Scaffold(
          body: SearchBox(controller: c, onScan: () {}),
        ),
      );
      var told = 0;
      appState.addListener(() => told++);
      for (final q in ['r', 'rt', 'rtx']) {
        await t.enterText(find.byType(TextField), q);
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(appState.query, isEmpty);
      await t.pump(const Duration(milliseconds: 250));
      expect(appState.query, 'rtx');
      expect(told, 1);
      // The cross does not wait.
      await t.tap(find.byIcon(Icons.close_rounded));
      expect(appState.query, isEmpty);
    });

    testWidgets('photos are decoded small', (t) async {
      await show(
        t,
        const Scaffold(body: ProductImage(url: 'https://shop.example/a.jpg')),
      );
      final img = t.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(img.memCacheWidth, 250);
    });

    test('no blur filter and no wide shadow is left in the app', () {
      final wide = RegExp(r'blurRadius:\s*(\d+)');
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final s = f.readAsStringSync();
        expect(s, isNot(contains('BackdropFilter')), reason: f.path);
        expect(s, isNot(contains('ImageFiltered')), reason: f.path);
        for (final m in wide.allMatches(s)) {
          expect(int.parse(m[1]!), lessThanOrEqualTo(8), reason: f.path);
        }
      }
    });
  });
}
