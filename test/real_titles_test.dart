// Part: #jo-only
// Titles copied from a real Egyptian store. Each one was filed wrong before 1.2.0.
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart';

void main() {
  const real = {
    'Motherboard': [
      'ASUS PRIME X870-P WIFI – AMD AM5 DDR5 ATX Motherboard, 4 DIMMs (up to 8000+ MT/s), 1× PCIe 5.0 x16, 4× M.2, 2× SATA, 2.5GbE',
      'ASUS ROG STRIX B850-F GAMING WIFI – AMD AM5 DDR5 ATX, 16+2+2 80A Power, WiFi 7, Dual Gen5 M.2, Max 256GB DDR5 (AEMP)',
      'MSI B840M GAMING PLUS WIFI6E M-ATX AM5 AMD B840 Chipset — Supports Ryzen 9000/8000/7000 Series, 4x DDR5 up to 256GB 8000+ MHz, PCIe 4.0 x16, 2x M.2 Gen4',
      'Gigabyte B550M DS3H R2 — Micro ATX AM4 motherboard, AMD B550 chipset, supports Ryzen 5000/4000/3000 series, dual-channel DDR4 up to 128GB (4733MHz OC)',
      'MSI A520M-A PRO Gaming Motherboard — AMD Ryzen 5000, AM4, DDR4, PCIe 3.0, SATA 6Gb/s, M.2, USB 3.2 Gen 1, DVI/HDMI, Micro-ATX',
      'ASUS ROG STRIX B650E-E GAMING WiFi AM5 (LGA 1718) Gaming Motherboard — 16 + 2 power stages, DDR5, 4x M.2 slots, PCIe 5.0, WiFi 6E',
      'GIGABYTE B840M EAGLE WIFI6 — AM5, B840 chipset, Micro-ATX, DDR5, Wi-Fi 6 + BT 5.3, 2.5GbE LAN, PCIe 4.0 x16, 2× M.2',
      'GIGABYTE B860M DS3H WIFI6E - Intel® Core™ Ultra (S2) mobo, Hybrid 5+1+2 VRM, D5 Bionic Corsa',
      'MSI MAG B760 TOMAHAWK WIFI, LGA 1700, 4DDR5, 2PCI-EX16, 1PCI-EX1, 3M.2, 4SATA3',
      'ASUS TUF GAMING A620AM-PLUS WIFI Micro-ATX Motherboard – Socket AM5, DDR5 up to 7600+ MT/s, Wi-Fi 6, 2.5Gb LAN',
      'ASUS TUF GAMING B760M-PLUS WIFI II Motherboard - Intel LGA1700 Socket, DDR5 Memory Support, PCIe 5.0, Durable Military-Grade Design for Gaming PCs',
      'Arktek H610 Plus AK-H610M EG LGA 1700 DDR4',
      'Z890 AORUS ELITE WIFI7 ICE - Intel® Core™ Ultra (S2) mobo, digital twin 16+1+2 VRM, 4 DDR5 DIMMs (XMP), 4x M.2, 2.5GbE LAN',
    ],
    'CPU': [
      'AMD Ryzen 9 9950X Desktop Processor – 16-Core/32-Thread, up to 5.7 GHz Max Boost, 64MB L3 Cache, AM5 Socket, Supports DDR5 & PCIe 5.0, 170W TDP',
      'AMD Ryzen 7 9850X3D 8-Core AM5 Desktop Processor MPK – Zen 5, 96MB 3D V-Cache, 5.7GHz Boost, DDR5-5600, 120W TDP',
      'AMD Ryzen 5 8600G 4.3GHz AM5 Desktop Processor, 6 Cores & 12 Threads, AMD Radeon 760M, Dual CH DDR5-5200 Slots 256 GB Max Memory',
      'AMD Ryzen™ 5 7500X3D Desktop Processor – 6 Cores / 12 Threads, 3D V-Cache, AM5 Socket, Tray Version',
    ],
    'GPU': [
      'ASUS TUF Gaming GeForce RTX™ 5090 32GB GDDR7 – Military-Grade Durability, 3.6-Slot Cooling, GPU Guard, Auto-Extreme Tech',
      'Intel Arc A770 16GB Limited Edition Graphics Card',
    ],
    'RAM': [
      'Kingston 96GB DDR5-5600 ECC Registered DIMM Memory Module — Dual Rank 2Rx4, CL46 Latency, 288-Pin, Server & Workstation Grade',
      'CORSAIR VENGEANCE 32GB (2x16GB) DDR5 6000 MT/s CL36 Low-Profile Non-RGB Memory Kit – Black',
      'Lexar ARES Gen2 RGB DDR5 32GB (2x16GB) Kit – 6000MHz CL28',
    ],
    'Case': [
      'HYTE Y70 Black Dual-Chamber ATX Mid-Tower Case — Panoramic Tempered Glass, 4-Slot Vertical GPU with PCIe 4.0 Riser',
      'DarkFlash DF5000 Black Mid-Tower ATX PC Case – Mesh Front, Tempered Glass, VGA Card Holder, 360mm Radiator Support, Up to 13x 120mm Fan Mounts',
      'ASUS Prime AP303 Mesh Black ATX Mid-Tower Case – 44L Compact Chassis, Supports up to 360 mm GPU and 360 mm Radiator, Structural GPU Bracket',
    ],
    'Cooler': [
      'ASUS Prime LC 360 ARGB LCD AIO Liquid CPU Cooler — 2.3-inch LCD, Asetek pump, 3×120mm daisy-chain ARGB fans, reinforced sleeved tubing',
      'Jungle Leopard Chill ARC 360 AIO Liquid CPU Cooler White — 6.67-inch 2K Curved AMOLED, 320W TDP, 360mm Radiator',
    ],
    'Laptops': [
      'GIGABYTE AORUS ELITE 16 AE6H — Intel Core Ultra 9 275HX, 32GB DDR5, 1TB NVMe SSD, GeForce RTX 5070 8GB, 16 IPS WQXGA 165Hz, Windows 11',
      'GIGABYTE Gaming A16 GA63H – Ryzen 7, RTX 5060 8GB, 16GB DDR5, 512GB SSD, 16" WQXGA 165Hz',
      'MSI Vector 16 HX AI A2XWIG – Intel Core Ultra 9 275HX, RTX 5080 16GB, 32GB DDR5, 1TB SSD',
      'ASUS TUF Gaming A15 FA507NUR Ryzen 7 7435HS 16GB 512GB RTX 4050',
    ],
    // These were right before and must stay right.
    'Prebuilt PCs': [
      'PC Build: AMD Ryzen 5 5500 + MSI A520M-A PRO + Lexar 16GB DDR4-3200 + MSI RTX 3050 VENTUS 2X 8G OC + Apacer AS2280P4 256GB + Antec AX65 Case',
      'ASUS ROG G700TF Gaming Desktop – Core Ultra 7 265KF, RTX 5070 12GB, 32GB DDR5, 1TB SSD',
    ],
  };
  for (final e in real.entries) {
    test('real ${e.key} titles', () {
      final wrong = [
        for (final x in e.value)
          if (Classifier.category(x) != e.key) '${Classifier.category(x)}: $x',
      ];
      expect(wrong, isEmpty);
    });
  }

  test('things that only mention a part are not that part', () {
    const no = {
      'Motherboard': [
        'AMD Ryzen 5 7600 + GIGABYTE B650M Motherboard + 16GB DDR5 Bundle',
        'ASUS A23 PLUS micro-ATX - support for hidden-connector motherboards, 360 mm radiators, and 380 mm graphics cards',
        'Thermalright Frozen Prism 360 AIO Liquid Cooler, ARGB Motherboard Sync, AM5 LGA1700',
        'Redragon H510 Zeus-X RGB Wired Gaming Headset - 7.1 Surround Sound - Memory Foam Ear Pads',
        'NZXT H510 Compact ATX Mid-Tower PC Case',
        'Gaming PC Ryzen 5 5600 B550 Motherboard 16GB RAM 1TB SSD RTX 4060',
      ],
      'Cooler': [
        'ASUS A23 PLUS micro-ATX - support for hidden-connector motherboards, 360 mm radiators, and 380 mm graphics cards',
        'Thermal Grizzly AMD AM5 M4 Backplate — Mounting Plate for AMD AM5 Socket, for CPU Cooler',
      ],
      'CPU': [
        'ASUS PRIME B850M-K Motherboard + AMD Ryzen 5 7500F Desktop Processor Bundle – Tray Version',
      ],
      'RAM': ['GIGABYTE B650 board 2.5Gb LAN DDR5'],
      'Case': [
        'Antec AX65 ARGB Mid Tower ATX Case + Antec Atom B750 PSU - Black',
        'Vertical GPU Bracket with Riser Cable for ATX Mid-Tower Case',
      ],
      'PSU': ['Antec Sleeved PSU Cable Extension Kit'],
      'Gift cards': [
        'Corsair HS35 — Stereo Gaming Headset - Memory Foam Earcups - Works with PC, Mac, Xbox Series X/ S, Xbox One, PS5',
        'Xbox Wireless Controller Carbon Black',
      ],
    };
    final wrong = [
      for (final e in no.entries)
        for (final x in e.value)
          if (Classifier.category(x) == e.key) '${e.key}: $x',
    ];
    expect(wrong, isEmpty);
    expect(Classifier.category('Xbox Gift Card 50 USD'), 'Gift cards');
    expect(
      Classifier.category('PlayStation Store 20\$ PSN Card'),
      'Gift cards',
    );
  });

  group('builder specs from real titles', () {
    test('the chipset decides the socket, not a typo in the title', () {
      expect(
        Spec.of(
          'Motherboard',
          'ASUS PRIME B860M-A-CSM Micro-ATX Motherboard – Intel LGA1700, DDR5 Support',
        ).socket,
        'LGA1851',
      );
      expect(
        Spec.of('Motherboard', 'MSI PRO H610M-E DDR4 LGA 1700').socket,
        'LGA1700',
      );
    });
    test('trademark signs do not hide the socket', () {
      expect(Spec.of('CPU', 'AMD Ryzen™ 7 9700X, tray').socket, 'AM5');
      expect(Spec.of('CPU', 'Intel® Core™ Ultra™ 7 265K').socket, 'LGA1851');
      expect(
        Spec.of('CPU', 'Intel® Core™ i5 processor 14600KF').socket,
        'LGA1700',
      );
      expect(
        Classifier.modelKey('CPU', 'Intel® Core™ i5 processor 14600KF'),
        Classifier.modelKey('CPU', 'Intel Core i5-14600KF Tray'),
      );
    });
    test('case space is the card length, not the CPU cooler height', () {
      int? mm(String x) => Spec.of('Case', x).caseMaxGpuMm;
      expect(
        mm(
          'JONSBO D33 Micro-ATX PC Case, 360mm Top Radiator, 435mm GPU, 172mm CPU Cooler',
        ),
        435,
      );
      expect(
        mm('ASUS A31 ATX Case 360mm radiator, 380mm GPU, 165mm CPU cooler'),
        380,
      );
      expect(mm('Some ATX Case, GPU up to 330mm'), 330);
    });
  });
}
