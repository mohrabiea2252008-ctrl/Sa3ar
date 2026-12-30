// Part: #jo-only
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

Offer _o(String store, double base, {bool inStock = true}) => Offer(
  store: store,
  base: base,
  inStock: inStock,
  fees: StoreProfile.fees(store, base),
);

Product _p(String name, String cat, List<Offer> offers) => Product(
  id: name,
  name: name,
  category: cat,
  offers: offers,
  history: const [],
);

void main() {
  group('classifier finds PC-builder parts', () {
    test('standalone parts get their category', () {
      expect(
        Classifier.category('MSI MAG B650 TOMAHAWK WIFI Motherboard DDR5'),
        'Motherboard',
      );
      expect(
        Classifier.category('Corsair RM750e 750W 80+ Gold Power Supply'),
        'PSU',
      );
      expect(
        Classifier.category('Lian Li Lancool 216 Mid Tower ATX Case'),
        'Case',
      );
      expect(Classifier.category('DeepCool AK400 CPU Cooler'), 'Cooler');
      expect(
        Classifier.category('Samsung 990 Pro 1TB NVMe M.2 SSD'),
        'Storage',
      );
      expect(
        Classifier.category('ASUS ROG STRIX B760-A GAMING WIFI مازربورد'),
        'Motherboard',
      );
      // Real store titles without the word "motherboard".
      expect(
        Classifier.category('MB GIGABYTE AMD B850 GAMING X WIFI6E'),
        'Motherboard',
      );
      expect(Classifier.category('MSI PRO B760M-A WIFI DDR4'), 'Motherboard');
      expect(
        Classifier.category('GIGABYTE B850M GAMING X WIFI6E'),
        'Motherboard',
      );
    });

    test('accessories, external drives, bundles and prebuilt PCs are not parts', () {
      expect(
        Classifier.pcPart('Samsung T7 1TB Portable External SSD USB 3.2'),
        isNull,
      );
      expect(Classifier.pcPart('iPhone 15 silicone case'), isNull);
      expect(Classifier.pcPart('Laptop cooler pad with 5 fans'), isNull);
      // Seen live: a GPU support bracket was filed as a PC case.
      expect(
        Classifier.pcPart(
          'ASUS ROG Herculx Graphics Card Holder - Adjustable Height 72-128mm ATX case',
        ),
        isNull,
      );
      expect(Classifier.pcPart('Corsair PSU Cable Kit Type 5 Sleeved'), isNull);
      expect(
        Classifier.pcPart(
          'Corsair RM850x 850W 80 Plus Gold Fully Modular with sleeved cables',
        ),
        'PSU',
      );
      expect(Classifier.pcPart('B650 + Ryzen 5 7600 bundle'), isNull);
      expect(
        Classifier.pcPart(
          'Gaming PC Ryzen 5 7600 RTX 4060 16GB DDR5 1TB SSD 650W',
        ),
        isNull,
      );
      // GPUs and CPUs keep their own categories.
      expect(Classifier.category('Gigabyte RTX 4060 Eagle OC 8GB'), 'GPU');
      expect(Classifier.category('AMD Ryzen 7 7800X3D Processor'), 'CPU');
    });

    test('trust filter: no kitchen appliances, no category from the search page alone', () {
      // An Amazon search for "processor" returns food processors.
      expect(
        Classifier.trusted('Kenwood Food Processor 1000W', 'CPU', 3500),
        isFalse,
      );
      expect(
        Classifier.trusted('Moulinex Blender LM2421', 'Gift cards', 1200),
        isFalse,
      );
      expect(
        Classifier.trusted('Philips Air Fryer XL', 'Prebuilt PCs', 9000),
        isFalse,
      );
      expect(
        Classifier.trusted('Wireless Mouse A4tech G3', 'RAM', 450),
        isFalse,
      );
      expect(
        Classifier.trusted('Some unknown gadget', 'Electronics', 900),
        isFalse,
      );
      // Seen live in Hot deals: game merch filed under top-ups / gift cards.
      expect(
        Classifier.trusted('PUBG Kids T-Shirt Cotton', 'Top-ups', 250),
        isFalse,
      );
      expect(
        Classifier.trusted('Boys Basic V-Neck T-shirt', 'Gift cards', 199),
        isFalse,
      );
      // Seen live in Hot deals: Arabic furniture listing ("living-room table set with shoe cabinet").
      expect(
        Classifier.trusted('مجموعة ترابيزات غرفة معيشة مع جزامة', 'TVs', 5499),
        isFalse,
      );
      expect(
        Classifier.trusted('LG 43 Inch NANO 4K Smart TV', 'TVs', 17599),
        isTrue,
      );
      expect(
        Classifier.trusted('Free Fire 100 Diamonds', 'Top-ups', 45),
        isTrue,
      );
      expect(
        Classifier.trusted('Steam Gift Card 20 USD', 'Gift cards', 1100),
        isTrue,
      );
      // Implausible prices are store data errors.
      expect(
        Classifier.trusted('Gigabyte AORUS RTX 4060 Ti Elite 8G', 'GPU', 581),
        isFalse,
      );
      // Real parts pass.
      expect(
        Classifier.trusted('Gigabyte AORUS RTX 4060 Ti Elite 8G', 'GPU', 22000),
        isTrue,
      );
      expect(Classifier.trusted('AMD Ryzen 5 7600', 'CPU', 9000), isTrue);
      expect(
        Classifier.trusted('HP Victus 15 Laptop i5 RTX 3050', 'Laptops', 38000),
        isTrue,
      );
    });
  });

  group('specs from titles', () {
    test('CPU sockets by family and generation', () {
      expect(Spec.cpuSocket('amd ryzen 5 5600x'), 'AM4');
      expect(Spec.cpuSocket('amd ryzen 7 7800x3d'), 'AM5');
      expect(Spec.cpuSocket('ryzen 5 8600g'), 'AM5');
      expect(Spec.cpuSocket('intel core i5-14400f'), 'LGA1700');
      expect(Spec.cpuSocket('intel core i5 10400'), 'LGA1200');
      expect(Spec.cpuSocket('intel core ultra 7 265k'), 'LGA1851');
    });

    test('board socket from chipset, DDR from title or socket', () {
      expect(Spec.boardSocket('msi pro b760m-a ddr4'), 'LGA1700');
      expect(Spec.boardSocket('asus tuf gaming x870-plus'), 'AM5');
      expect(Spec.boardSocket('gigabyte b550m ds3h'), 'AM4');
      expect(Spec.of('Motherboard', 'MSI PRO B760M-A DDR4').ddr, 4);
      expect(Spec.of('Motherboard', 'ASUS B650M-K').ddr, 5); // AM5 is DDR5 only
      expect(
        Spec.of('Motherboard', 'MSI PRO B760M-A').ddr,
        isNull,
      ); // LGA1700: either
    });

    test('RAM kit size, PSU watts, storage capacity, GPU power', () {
      expect(Spec.of('RAM', 'Corsair Vengeance 2x16GB DDR5 6000').gb, 32);
      expect(Spec.of('RAM', 'Corsair Vengeance 2x16GB DDR5 6000').ddr, 5);
      expect(Spec.of('PSU', 'Corsair RM750e 750W Gold').psuWatts, 750);
      expect(Spec.of('Storage', 'WD Black SN850X 2TB NVMe').gb, 2000);
      expect(Spec.of('GPU', 'MSI RTX 4060 Ti Ventus 8GB').watts, 160);
      expect(Spec.of('GPU', 'Sapphire RX 7800 XT Pulse').watts, 263);
    });
  });

  group('compatibility checks', () {
    final cpu = _p('AMD Ryzen 7 7800X3D', 'CPU', [_o('Sigma Computer', 18000)]);
    final am5 = _p('MSI B650 Tomahawk WiFi', 'Motherboard', [
      _o('Sigma Computer', 11000),
    ]);
    final am4 = _p('Gigabyte B550M DS3H', 'Motherboard', [
      _o('Sigma Computer', 5000),
    ]);
    final ddr4 = _p('Kingston Fury 2x8GB DDR4 3200', 'RAM', [
      _o('Sigma Computer', 2500),
    ]);
    final gpu = _p('ASUS RTX 4090 TUF', 'GPU', [_o('Sigma Computer', 110000)]);
    final psu550 = _p('Cooler Master 550W Bronze PSU', 'PSU', [
      _o('Sigma Computer', 2500),
    ]);
    final itx = _p('Cooler Master NR200 Mini-ITX Case', 'Case', [
      _o('Sigma Computer', 4000),
    ]);

    Set<String> keys(Map<Slot, Product> b) => {
      for (final c in checkBuild(b)) c.key,
    };

    test('socket mismatch is an error, match is ok', () {
      expect(
        keys({Slot.cpu: cpu, Slot.motherboard: am4}),
        contains('chk_socket_bad'),
      );
      expect(
        keys({Slot.cpu: cpu, Slot.motherboard: am5}),
        contains('chk_socket_ok'),
      );
    });

    test('DDR4 RAM on a DDR5 board is an error', () {
      expect(
        keys({Slot.cpu: cpu, Slot.motherboard: am5, Slot.ram: ddr4}),
        contains('chk_ddr_bad'),
      );
    });

    test('PSU too small for a 4090 and a long card in an ITX case', () {
      final k = keys({
        Slot.cpu: cpu,
        Slot.gpu: gpu,
        Slot.psu: psu550,
        Slot.pcCase: itx,
      });
      expect(k, contains('chk_psu_low'));
      expect(k, contains('chk_fit_bad'));
      expect(k, contains('tip_4k'));
    });

    test('recommended PSU adds 40% headroom rounded up to 50 W', () {
      expect(recommendedPsu(400), 600);
      expect(recommendedPsu(330), 500);
    });
  });

  group('budget auto-build', () {
    final catalog = [
      _p('AMD Ryzen 5 7600', 'CPU', [_o('Sigma Computer', 9000)]),
      _p('Intel Core i5-12400F', 'CPU', [_o('Compumarts', 6500)]),
      _p('ASUS B650M-K', 'Motherboard', [_o('Sigma Computer', 6000)]),
      _p('MSI PRO B760M-A DDR4', 'Motherboard', [_o('Compumarts', 5500)]),
      _p('Kingston Fury 2x8GB DDR5 5600', 'RAM', [_o('Sigma Computer', 3000)]),
      _p('Kingston Fury 2x8GB DDR4 3200', 'RAM', [_o('Compumarts', 2000)]),
      _p('Corsair 2x16GB DDR5 6000', 'RAM', [_o('Sigma Computer', 5500)]),
      _p('MSI RTX 4060 Ventus 8GB', 'GPU', [_o('Sigma Computer', 16000)]),
      _p('Lexar NM620 1TB NVMe SSD', 'Storage', [_o('Compumarts', 2800)]),
      _p('Cooler Master 650W Bronze PSU', 'PSU', [_o('Sigma Computer', 3000)]),
      _p('Cooler Master 450W PSU', 'PSU', [_o('Sigma Computer', 1500)]),
      _p('Montech Air 903 Mid Tower ATX Case', 'Case', [
        _o('Compumarts', 3500),
      ]),
      _p('DeepCool AK400 CPU Cooler', 'Cooler', [_o('Compumarts', 1500)]),
    ];

    test('every slot is filled with parts that pass every check', () {
      final b = autoBuild(catalog, 50000, BuildUse.gaming);
      expect(b.keys.toSet(), Slot.values.toSet());
      expect(checkBuild(b).where((c) => c.level == CheckLevel.error), isEmpty);
      // 450 W is below the recommendation for this build.
      expect(b[Slot.psu]!.name, contains('650W'));
    });

    test(
      'gaming builds skip workstation GPUs, unbranded and oversized PSUs',
      () {
        // Each trap is the dearest option within its share, so the old picker took it.
        final traps = [
          ...catalog,
          _p('NVIDIA Quadro M4000 8GB', 'GPU', [_o('Compumarts', 18000)]),
          _p('Generic 650W Power Supply', 'PSU', [_o('Compumarts', 2990)]),
          _p('Corsair 1800W 80+ Gold PSU', 'PSU', [_o('Sigma Computer', 2980)]),
        ];
        final b = autoBuild(traps, 50000, BuildUse.gaming);
        expect(b[Slot.gpu]!.name, contains('RTX 4060'));
        expect(b[Slot.psu]!.name, 'Cooler Master 650W Bronze PSU');
      },
    );

    // Mirrors the reported bug: 50,000 EGP gave EGP 94,899 with only 5 of 8 parts.
    final big = [
      ...catalog,
      _p('AMD Ryzen 7 7800X3D', 'CPU', [_o('Sigma Computer', 22500)]),
      _p('MSI MAG X870 Tomahawk WiFi', 'Motherboard', [
        _o('Sigma Computer', 18000),
      ]),
      _p('ASUS RTX 4070 Super Dual 12GB', 'GPU', [_o('Sigma Computer', 42000)]),
      _p('MSI RTX 4090 Suprim X 24GB', 'GPU', [_o('Sigma Computer', 120000)]),
      _p('Corsair RM1000x 1000W Gold PSU', 'PSU', [_o('Sigma Computer', 9000)]),
      _p('Samsung 990 Pro 2TB NVMe SSD', 'Storage', [_o('Compumarts', 9500)]),
      _p('NZXT Kraken 360 AIO Liquid Cooler', 'Cooler', [
        _o('Compumarts', 9000),
      ]),
      _p('Lian Li O11 Dynamic Full Tower Case', 'Case', [
        _o('Compumarts', 8500),
      ]),
      _p('MSI PRO B760M-A DDR5', 'Motherboard', [_o('Compumarts', 7500)]),
      _p('Intel Core i5-14400F', 'CPU', [_o('Compumarts', 9500)]),
    ];

    for (final use in BuildUse.values) {
      for (final budget in [42000.0, 50000.0, 80000.0, 150000.0]) {
        test(
          '${use.name} at EGP $budget: all 8 parts, compatible, within budget',
          () {
            final b = autoBuild(big, budget, use);
            expect(b.keys.toSet(), Slot.values.toSet());
            expect(buildTotal(b), lessThanOrEqualTo(budget));
            expect(
              checkBuild(b)
                  .where((c) => c.level == CheckLevel.error)
                  .map((c) => c.key),
              isEmpty,
            );
          },
        );
      }
    }

    test('a bigger budget never gives a cheaper build', () {
      final a = buildTotal(autoBuild(big, 50000, BuildUse.gaming));
      final c = buildTotal(autoBuild(big, 150000, BuildUse.gaming));
      expect(c, greaterThanOrEqualTo(a));
    });

    test(
      'budget below the cheapest complete build returns that cheapest build',
      () {
        final b = autoBuild(big, 1000, BuildUse.gaming);
        expect(b.keys.toSet(), Slot.values.toSet());
        expect(buildTotal(b), minimumBuild(big, BuildUse.gaming));
      },
    );

    test('security builds get at least 32 GB of RAM', () {
      final b = autoBuild(catalog, 60000, BuildUse.security);
      expect(Spec.of('RAM', b[Slot.ram]!.name).gb, greaterThanOrEqualTo(32));
    });
  });

  group('split-cart optimizer', () {
    test('splitting wins when the savings beat the extra delivery', () {
      final a = _p('Part A', 'GPU', [
        _o('Sigma Computer', 10000),
        _o('Compumarts', 12000),
      ]);
      final b = _p('Part B', 'CPU', [
        _o('Sigma Computer', 9000),
        _o('Compumarts', 6000),
      ]);
      final r = optimizeCart([a, b], PayMethod.card, Governorate.cairoGiza);
      expect(r.single, isNotNull);
      expect(r.split!.stores, {'Sigma Computer', 'Compumarts'});
      expect(r.split!.total, lessThan(r.single!.total));
      expect(r.saved, closeTo(r.single!.total - r.split!.total, 0.01));
    });

    test(
      'one store wins when price gaps are smaller than a second delivery',
      () {
        final a = _p('Part A', 'GPU', [
          _o('Sigma Computer', 1000),
          _o('Compumarts', 1010),
        ]);
        final b = _p('Part B', 'CPU', [
          _o('Sigma Computer', 1010),
          _o('Compumarts', 1000),
        ]);
        final r = optimizeCart([a, b], PayMethod.card, Governorate.cairoGiza);
        expect(r.split!.stores.length, 1);
        expect(r.saved, 0);
      },
    );

    test('delivery costs more outside Cairo', () {
      final a = _p('Part A', 'GPU', [_o('Sigma Computer', 1000)]);
      final cairo = optimizeCart([a], PayMethod.card, Governorate.cairoGiza);
      final upper = optimizeCart([a], PayMethod.card, Governorate.upperEgypt);
      expect(upper.split!.total, greaterThan(cairo.split!.total));
    });
  });

  test('deal score from recorded history', () {
    expect(dealScore([100, 100]), isNull);
    expect(dealScore([120, 110, 100]), DealScore.allTimeLow);
    expect(dealScore([100, 120, 120, 105]), DealScore.greatDeal);
    expect(dealScore([100, 110, 105, 107]), DealScore.fairPrice);
    expect(dealScore([100, 100, 100, 130]), DealScore.inflated);
  });

  group('RAM must match the board', () {
    final am5 = _p('MSI B650 Tomahawk WiFi', 'Motherboard', [
      _o('Sigma Computer', 9000),
    ]);
    final am4 = _p('Gigabyte B550M DS3H', 'Motherboard', [
      _o('Sigma Computer', 4000),
    ]);
    List<String> codes(Map<Slot, Product> b) => [
      for (final c in checkBuild(b))
        if (c.level == CheckLevel.error) c.key,
    ];

    test('DDR3 on a DDR5 or DDR4 board is an error', () {
      final ddr3 = _p('Kingston 8GB DDR3 1600MHz Desktop RAM', 'RAM', [
        _o('Sigma Computer', 600),
      ]);
      expect(specOf(Slot.ram, ddr3).ddr, 3);
      expect(
        codes({Slot.motherboard: am5, Slot.ram: ddr3}),
        contains('chk_ddr_bad'),
      );
      expect(
        codes({Slot.motherboard: am4, Slot.ram: ddr3}),
        contains('chk_ddr_bad'),
      );
      final ddr3l = _p('Crucial 4GB DDR3L 1600', 'RAM', [
        _o('Sigma Computer', 400),
      ]);
      expect(specOf(Slot.ram, ddr3l).ddr, 3);
    });

    test('laptop RAM never fits a desktop board, whatever its DDR', () {
      for (final name in [
        'Kingston 16GB DDR5 4800 SODIMM Laptop Memory',
        'Crucial 8GB DDR4 3200 SO-DIMM',
        'Samsung 16GB DDR5 Laptop RAM',
      ]) {
        final r = _p(name, 'RAM', [_o('Sigma Computer', 2000)]);
        expect(
          codes({Slot.motherboard: am5, Slot.ram: r}),
          contains('chk_ram_laptop'),
          reason: name,
        );
      }
    });

    test('a RAM title with no DDR type warns instead of passing silently', () {
      final r = _p('Corsair Vengeance 16GB 3200MHz', 'RAM', [
        _o('Sigma Computer', 2000),
      ]);
      final keys = [
        for (final c in checkBuild({Slot.motherboard: am4, Slot.ram: r})) c.key,
      ];
      expect(keys, contains('chk_ddr_unknown'));
    });

    test('auto-build never picks DDR3, laptop or unknown RAM', () {
      final catalog = [
        _p('AMD Ryzen 5 7600', 'CPU', [_o('Sigma Computer', 9000)]),
        am5,
        _p('Kingston 16GB DDR3 1600', 'RAM', [_o('Sigma Computer', 300)]),
        _p('Kingston 16GB DDR5 5600 SODIMM', 'RAM', [
          _o('Sigma Computer', 400),
        ]),
        _p('Generic 16GB RAM', 'RAM', [_o('Sigma Computer', 200)]),
        _p('Kingston Fury Beast 16GB DDR5 5600', 'RAM', [
          _o('Sigma Computer', 3000),
        ]),
        _p('Samsung 990 EVO 1TB NVMe SSD', 'Storage', [
          _o('Sigma Computer', 4000),
        ]),
        _p('Cooler Master MWE 650W Bronze PSU', 'PSU', [
          _o('Sigma Computer', 3000),
        ]),
        _p('ASUS Dual RTX 4060 8GB', 'GPU', [_o('Sigma Computer', 16000)]),
        _p('Cooler Master MasterBox Q300L Case', 'Case', [
          _o('Sigma Computer', 2000),
        ]),
      ];
      final b = autoBuild(catalog, 80000, BuildUse.gaming);
      expect(b[Slot.ram]?.name, 'Kingston Fury Beast 16GB DDR5 5600');
    });
  });

  test('laptops and office PCs never land in a PC part slot', () {
    const cases = {
      'Laptops': [
        'Lenovo IdeaPad Slim 3 15IAN8 Intel Core i3-N305 8GB DDR5 256GB SSD',
        'HP 15-fd0011ne Intel Core i5-1335U 8GB RAM 512GB SSD 15.6 inch',
        'Dell Vostro 3520 i7-1255U 16GB 512GB',
        'MSI Thin GF63 12UC i7-12650H RTX 3050 8GB 512GB SSD',
        'Acer Nitro V 15 ANV15-51 Core i5-13420H RTX 4050 16GB DDR5',
        'MSI Katana 15 B13VFK i7-13620H RTX 4060',
        'HP Victus 16 Ryzen 7 7840HS RTX 4060',
        'ASUS ROG Strix G16 G614JV i7 RTX 4060',
        'ASUS ROG Strix SCAR 18 RTX 4090',
        'Apple MacBook Air M2 8GB 256GB',
      ],
      'Prebuilt PCs': ['Dell OptiPlex 7090 Tower i7-10700 16GB'],
      'Monitors': ['Acer Nitro VG240Y 24 inch 165Hz Gaming Monitor'],
      'RAM': [
        'Acer Predator Vesta II 32GB (2x16GB) DDR5 6000 RGB',
        'Kingston FURY Impact 16GB DDR5 4800MHz SODIMM',
      ],
      'CPU': [
        'AMD Ryzen 5 5600G Processor',
        'Intel Core i7-14700K Desktop Processor',
        'Intel Core i5-11400F',
      ],
      'GPU': [
        'MSI GeForce RTX 4060 VENTUS 2X 8G OC',
        'ASUS ROG Strix GeForce RTX 4070 Super',
      ],
      'Motherboard': ['GIGABYTE B650 AORUS ELITE AX'],
    };
    cases.forEach((want, titles) {
      for (final t in titles) {
        expect(Classifier.category(t), want, reason: t);
      }
    });
  });
}
