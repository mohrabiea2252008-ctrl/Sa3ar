// PC builder: reads specs from store titles, checks compatibility, auto-builds to a
// budget, and works out whether buying from one store or splitting the cart is cheaper.
// Pure Dart (no Flutter), so every rule here is unit-tested.
import 'dart:math' as math;

import 'core.dart';

enum Slot { cpu, motherboard, gpu, ram, storage, psu, pcCase, cooler }

const Map<Slot, String> slotCategory = {
  Slot.cpu: 'CPU',
  Slot.motherboard: 'Motherboard',
  Slot.gpu: 'GPU',
  Slot.ram: 'RAM',
  Slot.storage: 'Storage',
  Slot.psu: 'PSU',
  Slot.pcCase: 'Case',
  Slot.cooler: 'Cooler',
};

enum BuildUse { gaming, work, security }

/// Delivery region. A store's delivery estimate is its Cairo/Giza fee plus a regional
/// surcharge (≈ Cairo 50–75, Alexandria 85–110, Delta 100–130, Upper Egypt 130–170 EGP).
/// Free delivery over a store's threshold stays free everywhere.
// shortcut: flat surcharges, not per-store rate cards; replace when stores publish zone prices.
enum Governorate {
  cairoGiza(0),
  alexandria(35),
  delta(55),
  upperEgypt(90);

  final double surcharge;
  const Governorate(this.surcharge);

  /// Delivery to this region for a store whose Cairo fee is [cairo] (0 = free).
  double ship(double cairo) => cairo <= 0 ? 0 : cairo + surcharge;
}

/// What the builder needs to know about one part, read from its title.
class Spec {
  final String? socket; // AM4, AM5, LGA1200, LGA1700, LGA1851
  final int? ddr; // 3, 4 or 5 (anything else is not a desktop board/RAM match)
  final bool laptopRam; // SO-DIMM / LPDDR: never fits a desktop board
  final int watts; // estimated peak draw (CPU, GPU)
  final int? psuWatts; // PSU rated output
  final int? gpuLengthMm; // card length (estimated when the title has none)
  final int?
  caseMaxGpuMm; // longest card a case takes (estimated from size class)
  final int? gb; // RAM or storage capacity
  final bool
  registered; // RDIMM: needs a workstation board, and that board needs it

  const Spec({
    this.socket,
    this.ddr,
    this.laptopRam = false,
    this.watts = 0,
    this.psuWatts,
    this.gpuLengthMm,
    this.caseMaxGpuMm,
    this.gb,
    this.registered = false,
  });

  static final _ryzen = RegExp(r'ryzen\s?[3579]\s?-?(\d)(\d{3})');
  static final _intel = RegExp(r'\bi([3579])[- ]?(\d{4,5})([a-z]*)');
  static final _ultra = RegExp(r'ultra\s?[3579]\s?-?(2\d{2})');
  // The suffix is the board size or a variant: B650M, B650EM, B760ITX.
  static final _chipset = RegExp(r'\b([abhxzq])(\d{3})[a-z]{0,5}\b');
  static final _threadripper = RegExp(
    r'threadripper\s*(?:pro)?\s*-?(\d)\d{3}(w?x)',
  );
  // Threadripper boards: their names do not follow the one-letter pattern above.
  static final _bigBoard = RegExp(r'\b(x399|trx40|wrx80|trx50|wrx90)\b');
  static const _bigSockets = {
    'x399': 'TR4',
    'trx40': 'sTRX4',
    'wrx80': 'sWRX8',
    'trx50': 'sTR5',
    'wrx90': 'sTR5',
  };
  static final _socketWord = RegExp(r'\b(am[45])\b|lga\s?(1200|1700|1851)');
  static final _ddr = RegExp(
    r'ddr\s?([2-5])(?!\d)|\bd([45])\b',
  ); // "DDR5", "DDR3L" or "B760M D4"
  static final _watt = RegExp(r'\b(\d{3,4})\s?w\b');
  static final _mm = RegExp(r'\b(\d{3})\s?mm\b');
  static final _gbCap = RegExp(r'\b(\d{1,4})\s?gb\b');
  static final _tbCap = RegExp(r'\b(\d(?:\.\d)?)\s?tb\b');
  static final _kit = RegExp(r'(\d)\s?x\s?(\d{1,3})\s?gb');

  static const _chipsets = {
    'AM4': ['a320', 'b350', 'x370', 'b450', 'x470', 'a520', 'b550', 'x570'],
    'AM5': ['a620', 'b650', 'x670', 'b840', 'b850', 'x870'],
    'LGA1200': ['h410', 'b460', 'h470', 'z490', 'h510', 'b560', 'h570', 'z590'],
    'LGA1700': ['h610', 'b660', 'h670', 'z690', 'b760', 'h770', 'z790'],
    'LGA1851': ['h810', 'b860', 'z890'],
  };

  // Board-power figures from the vendors' spec sheets.
  static const _gpuWatts = {
    '1650': 75,
    '3050': 130,
    '3060': 170,
    '3060 TI': 200,
    '3070': 220,
    '3070 TI': 290,
    '3080': 320,
    '3090': 350,
    '4060': 115,
    '4060 TI': 160,
    '4070': 200,
    '4070 SUPER': 220,
    '4070 TI': 285,
    '4070 TI SUPER': 285,
    '4080': 320,
    '4080 SUPER': 320,
    '4090': 450,
    '5060': 145,
    '5060 TI': 180,
    '5070': 250,
    '5070 TI': 300,
    '5080': 360,
    '5090': 575,
    '6600': 132,
    '6650 XT': 180,
    '6700 XT': 230,
    '6750 XT': 250,
    '6800': 250,
    '7600': 165,
    '7600 XT': 190,
    '7700 XT': 245,
    '7800 XT': 263,
    '7900 GRE': 260,
    '7900 XT': 315,
    '7900 XTX': 355,
    '9060 XT': 160,
    '9070': 220,
    '9070 XT': 304,
    'A750': 225,
    'A770': 225,
    'B580': 190,
  };

  /// Read once per title: the automatic builder asks for the same part thousands of times.
  static final _read = <(String, String), Spec>{};

  static Spec of(String category, String title) {
    if (_read.length > 5000) _read.clear();
    return _read[(category, title)] ??= _of(category, title);
  }

  static Spec _of(String category, String title) {
    final t = Classifier.norm(title);
    switch (category) {
      case 'CPU':
        return Spec(socket: cpuSocket(t), watts: _cpuWatts(t));
      case 'Motherboard':
        final socket = boardSocket(t);
        return Spec(socket: socket, ddr: _ddrOf(t) ?? _defaultDdr(socket));
      case 'RAM':
        final k = _kit.firstMatch(t);
        final g = _gbCap.firstMatch(t);
        return Spec(
          ddr: _ddrOf(t),
          laptopRam: Classifier.isLaptopRam(t) || t.contains('lpddr'),
          registered: Classifier.registeredRam(t),
          gb: k != null
              ? int.parse(k[1]!) * int.parse(k[2]!)
              : (g == null ? null : int.parse(g[1]!)),
        );
      case 'GPU':
        final w = _gpuWattsOf(title);
        final mm = _mm.firstMatch(t);
        return Spec(
          watts: w,
          gpuLengthMm: mm != null
              ? int.parse(mm[1]!)
              : (w <= 130
                    ? 240
                    : w <= 220
                    ? 285
                    : w <= 300
                    ? 310
                    : 340),
        );
      case 'PSU':
        final w = _watt.firstMatch(t);
        return Spec(psuWatts: w == null ? null : int.parse(w[1]!));
      case 'Case':
        return Spec(caseMaxGpuMm: _caseClearance(t));
      case 'Storage':
        final tb = _tbCap.firstMatch(t);
        final g = _gbCap.firstMatch(t);
        return Spec(
          gb: tb != null
              ? (double.parse(tb[1]!) * 1000).round()
              : (g == null ? null : int.parse(g[1]!)),
        );
      case 'Cooler':
        return const Spec(watts: 5);
    }
    return const Spec();
  }

  /// Threadripper 1000/2000 = TR4, 3000 = sTRX4, PRO 3000/5000 = sWRX8, 7000 and up = sTR5.
  static String? _bigCpuSocket(String t) {
    final m = _threadripper.firstMatch(t);
    if (m == null) return null;
    final gen = int.parse(m[1]!);
    if (gen >= 7) return 'sTR5';
    if (gen <= 2) return 'TR4';
    return m[2] == 'wx' ? 'sWRX8' : 'sTRX4';
  }

  static String? cpuSocket(String t) {
    final big = _bigCpuSocket(t);
    if (big != null) return big;
    final w = _socketWord.firstMatch(t);
    if (w != null) return (w[1] ?? 'LGA${w[2]}').toUpperCase();
    final r = _ryzen.firstMatch(t);
    if (r != null) return int.parse(r[1]!) >= 7 ? 'AM5' : 'AM4';
    if (_ultra.hasMatch(t)) return 'LGA1851';
    final i = _intel.firstMatch(t);
    if (i != null && i[2]!.length == 5) {
      final gen = int.parse(i[2]!.substring(0, 2));
      if (gen >= 12 && gen <= 14) return 'LGA1700';
      if (gen == 10 || gen == 11) return 'LGA1200';
    }
    return null;
  }

  static String? boardSocket(String t) {
    final big = _bigBoard.firstMatch(t);
    if (big != null) return _bigSockets[big[1]];
    // The chipset first: stores mistype the socket ("B860M ... LGA1700").
    for (final m in _chipset.allMatches(t)) {
      final c = '${m[1]}${m[2]}';
      for (final e in _chipsets.entries) {
        if (e.value.contains(c)) return e.key;
      }
    }
    final w = _socketWord.firstMatch(t);
    if (w != null) return (w[1] ?? 'LGA${w[2]}').toUpperCase();
    return null;
  }

  static int? _ddrOf(String t) {
    final m = _ddr.firstMatch(t);
    return m == null ? null : int.parse(m[1] ?? m[2]!);
  }

  /// LGA1700 boards come in both DDR4 and DDR5, so only the title can tell.
  static int? _defaultDdr(String? socket) => switch (socket) {
    'AM4' || 'LGA1200' || 'TR4' || 'sTRX4' || 'sWRX8' => 4,
    'AM5' || 'LGA1851' || 'sTR5' => 5,
    _ => null,
  };

  /// Peak package power, which is what the PSU has to cover.
  static int _cpuWatts(String t) {
    final big = _bigCpuSocket(t);
    if (big != null) return big == 'sTR5' ? 350 : 280;
    final unlocked = RegExp(r'\d{4,5}x3d|\d{4,5}x\b|\d{4,5}k[fs]?\b')
        .hasMatch(t);
    if (RegExp(r'ryzen\s?9|\bi9\b|ultra\s?9').hasMatch(t)) {
      return unlocked ? 250 : 180;
    }
    if (RegExp(r'ryzen\s?7|\bi7\b|ultra\s?7').hasMatch(t)) {
      return unlocked ? 200 : 140;
    }
    if (RegExp(r'ryzen\s?5|\bi5\b|ultra\s?5').hasMatch(t)) {
      return unlocked ? 150 : 90;
    }
    return 75;
  }

  static int _gpuWattsOf(String title) {
    // e.g. "RTX 4060 TI"; the memory size does not change the power figure
    final key = Classifier.modelKey(
      'GPU',
      title,
    )?.replaceFirst(RegExp(r' \d+GB$'), '');
    if (key == null) return 200;
    final parts = key.split(' ');
    final model = parts.skip(1).join(' ');
    return _gpuWatts[model] ??
        _gpuWatts[parts.length > 1 ? parts[1] : ''] ??
        200;
  }

  static int _caseClearance(String t) {
    // "435mm GPU, 172mm CPU cooler" or "GPU up to 330mm".
    final mm =
        RegExp(r'(\d{3})\s?mm (?:gpu|vga|graphics)').firstMatch(t) ??
        RegExp(r'(?:gpu|vga|graphics)[^0-9]{0,20}(\d{3})\s?mm').firstMatch(t);
    if (mm != null) return int.parse(mm[1]!);
    if (RegExp(r'full.?tower|e-?atx').hasMatch(t)) return 420;
    if (RegExp(r'mini.?itx|\bitx\b|sff').hasMatch(t)) return 300;
    if (RegExp(r'micro.?atx|m-?atx|\bmatx\b|mini.?tower').hasMatch(t))
      return 330;
    return 360; // mid tower / ATX
  }
}

enum CheckLevel { ok, warn, error }

/// One compatibility result. [key] is a translation key; [args] fill its {placeholders}.
class Check {
  final String key;
  final CheckLevel level;
  final Map<String, String> args;
  const Check(this.key, this.level, [this.args = const {}]);
}

/// Cheapest in-stock shelf price of a product (null when nothing is in stock).
double? cheapest(Product p) => cheapestOffer(p)?.base;

/// The offer behind [cheapest].
Offer? cheapestOffer(Product p) {
  Offer? best;
  for (final o in p.offers) {
    if (o.inStock && (best == null || o.base < best.base)) best = o;
  }
  return best;
}

Spec specOf(Slot s, Product p) => Spec.of(slotCategory[s]!, p.name);

int systemWatts(Map<Slot, Product> parts) {
  var w = 75; // board, RAM, drives, fans
  for (final e in parts.entries) {
    w += specOf(e.key, e.value).watts;
  }
  return w;
}

/// 40% headroom keeps the PSU near its efficiency sweet spot and covers GPU spikes.
int recommendedPsu(int watts) => ((watts * 1.4) / 50).ceil() * 50;

/// Sockets whose boards run registered (server) memory.
bool _takesRdimm(String socket) => socket == 'sTR5' || socket == 'sWRX8';

/// A workstation processor: right for a render farm, never for an automatic build.
final RegExp _workstationCpu = RegExp('threadripper', caseSensitive: false);

List<Check> checkBuild(Map<Slot, Product> parts) {
  final out = <Check>[];
  final cpu = parts[Slot.cpu], board = parts[Slot.motherboard];
  final ram = parts[Slot.ram], gpu = parts[Slot.gpu];
  final psu = parts[Slot.psu], pcCase = parts[Slot.pcCase];

  final cs = cpu == null ? null : specOf(Slot.cpu, cpu);
  final bs = board == null ? null : specOf(Slot.motherboard, board);
  if (cs?.socket != null && bs?.socket != null) {
    out.add(
      cs!.socket == bs!.socket
          ? Check('chk_socket_ok', CheckLevel.ok, {'s': cs.socket!})
          : Check('chk_socket_bad', CheckLevel.error, {
              'cpu': cs.socket!,
              'board': bs.socket!,
            }),
    );
  } else if (cpu != null && board != null) {
    out.add(const Check('chk_socket_unknown', CheckLevel.warn));
  }

  if (ram != null) {
    final rs = specOf(Slot.ram, ram);
    final rd = rs.ddr;
    final need =
        bs?.ddr ??
        switch (cs?.socket) {
          'AM4' || 'TR4' || 'sTRX4' || 'sWRX8' => 4,
          'AM5' || 'LGA1851' || 'sTR5' => 5,
          _ => null,
        };
    final socket = bs?.socket ?? cs?.socket;
    if (rs.laptopRam) {
      // Laptop sticks are shorter (SO-DIMM) and physically do not fit.
      out.add(const Check('chk_ram_laptop', CheckLevel.error));
    } else if (rs.registered && socket != null && !_takesRdimm(socket)) {
      out.add(const Check('chk_ram_server', CheckLevel.error));
    } else if (!rs.registered && socket == 'sTR5') {
      out.add(const Check('chk_ram_rdimm', CheckLevel.error));
    } else if (rd != null && need != null) {
      out.add(
        rd == need
            ? Check('chk_ddr_ok', CheckLevel.ok, {'d': '$rd'})
            : Check('chk_ddr_bad', CheckLevel.error, {
                'ram': '$rd',
                'need': '$need',
              }),
      );
    } else if (rd == null && need != null) {
      out.add(const Check('chk_ddr_unknown', CheckLevel.warn));
    } else if (rd != null && need == null && bs != null) {
      // LGA1700 boards come in both types and this title does not say which.
      out.add(const Check('chk_ddr_board', CheckLevel.warn));
    }
  }

  final watts = systemWatts(parts);
  final rec = recommendedPsu(watts);
  if (psu != null) {
    final pw = specOf(Slot.psu, psu).psuWatts;
    if (pw == null) {
      out.add(const Check('chk_psu_unknown', CheckLevel.warn));
    } else if (pw < watts) {
      out.add(
        Check('chk_psu_low', CheckLevel.error, {'w': '$watts', 'p': '$pw'}),
      );
    } else if (pw < rec) {
      out.add(
        Check('chk_psu_tight', CheckLevel.warn, {'p': '$pw', 'r': '$rec'}),
      );
    } else {
      out.add(Check('chk_psu_ok', CheckLevel.ok, {'p': '$pw', 'w': '$watts'}));
    }
  }

  if (gpu != null && pcCase != null) {
    final len = specOf(Slot.gpu, gpu).gpuLengthMm!;
    final max = specOf(Slot.pcCase, pcCase).caseMaxGpuMm!;
    out.add(
      len <= max
          ? Check('chk_fit_ok', CheckLevel.ok, {'g': '$len', 'c': '$max'})
          : Check('chk_fit_bad', CheckLevel.error, {'g': '$len', 'c': '$max'}),
    );
  }

  if (gpu != null) {
    final w = specOf(Slot.gpu, gpu).watts;
    out.add(
      Check(
        w <= 170
            ? 'tip_1080'
            : w <= 260
            ? 'tip_1440'
            : 'tip_4k',
        CheckLevel.ok,
      ),
    );
  }
  return out;
}

/// Share of the budget each slot starts with, per use.
const Map<BuildUse, Map<Slot, double>> _weights = {
  BuildUse.gaming: {
    Slot.gpu: .38,
    Slot.cpu: .20,
    Slot.motherboard: .12,
    Slot.ram: .09,
    Slot.storage: .07,
    Slot.psu: .06,
    Slot.pcCase: .05,
    Slot.cooler: .03,
  },
  BuildUse.work: {
    Slot.cpu: .28,
    Slot.gpu: .25,
    Slot.ram: .14,
    Slot.motherboard: .11,
    Slot.storage: .10,
    Slot.psu: .06,
    Slot.pcCase: .04,
    Slot.cooler: .02,
  },
  // VMs and labs: cores, lots of RAM and disk matter more than the GPU.
  BuildUse.security: {
    Slot.cpu: .28,
    Slot.gpu: .25,
    Slot.ram: .14,
    Slot.storage: .12,
    Slot.motherboard: .11,
    Slot.psu: .05,
    Slot.pcCase: .03,
    Slot.cooler: .02,
  },
};

/// Where leftover money goes first, per use.
const Map<BuildUse, List<Slot>> _upgradeOrder = {
  BuildUse.gaming: [
    Slot.gpu,
    Slot.cpu,
    Slot.ram,
    Slot.storage,
    Slot.motherboard,
  ],
  BuildUse.work: [Slot.cpu, Slot.ram, Slot.gpu, Slot.storage, Slot.motherboard],
  BuildUse.security: [
    Slot.ram,
    Slot.cpu,
    Slot.storage,
    Slot.gpu,
    Slot.motherboard,
  ],
};

/// Workstation / data-centre / very old cards: wrong for a gaming build.
final RegExp _notGamingGpu = RegExp(
  r'quadro|firepro|\btesla\b|radeon pro|\bwx\s?\d{4}\b|\brtx\s?a\d{4}\b|\bgt\s?(?:710|730|1030)\b|\bgtx\s?(?:6|7|9)\d0\b',
  caseSensitive: false,
);

/// A PSU we would put in someone's PC: an 80 PLUS rating or a known brand.
final RegExp _goodPsu = RegExp(
  r'80\s?\+|80\s?plus|bronze|gold|platinum|titanium|corsair|seasonic|cooler\s?master|be quiet|thermaltake|\bmsi\b|gigabyte|aorus|antec|evga|\bxpg\b|deepcool|\bfsp\b|super\s?flower|nzxt|lian\s?li|\basus\b|\brog\b|montech|silverstone|chieftec|\barctic\b',
  caseSensitive: false,
);

/// Gaming PSUs stay in a sensible 550-750 W band (more only if the parts need it);
/// other builds may go a little higher but never absurdly oversized.
int maxPsuWatts(BuildUse use, int recommended) =>
    math.max(use == BuildUse.gaming ? 750 : 850, recommended + 100);

/// Fills every slot with compatible in-stock parts and keeps the total at or under [budget].
/// Steps: (1) only CPUs that have a matching board and RAM in stock, so no slot dead-ends;
/// (2) each slot gets its budget share; (3) while over budget, the part furthest over its share
/// is swapped for the next cheaper compatible one; (4) leftover money upgrades parts by use.
/// If even the cheapest complete build costs more than [budget], that cheapest build is returned.
Map<Slot, Product> autoBuild(
  List<Product> catalog,
  double budget,
  BuildUse use,
) {
  final w = _weights[use]!;
  bool suitable(Slot s, Product p) => switch (s) {
    Slot.gpu => use != BuildUse.gaming || !_notGamingGpu.hasMatch(p.name),
    Slot.psu => _goodPsu.hasMatch(p.name),
    Slot.cpu => !_workstationCpu.hasMatch(p.name),
    Slot.ram => !specOf(s, p).registered,
    _ => true,
  };
  final pools = {
    for (final s in Slot.values)
      s: () {
        final all = [
          for (final p in catalog)
            if (p.category == slotCategory[s] && cheapest(p) != null) p,
        ]..sort((a, b) => cheapest(a)!.compareTo(cheapest(b)!));
        final good = all.where((p) => suitable(s, p)).toList();
        // Only fall back to the rest if the catalog has nothing suitable at all.
        return good.isEmpty ? all : good;
      }(),
  };
  double price(Product p) => cheapest(p)!;
  final wantRam = use == BuildUse.security ? 32 : 16;

  /// The PSU in [b] (if any) carries everything else in it.
  bool psuCovers(Map<Slot, Product> b) {
    final psu = b[Slot.psu];
    return psu == null ||
        (specOf(Slot.psu, psu).psuWatts ?? 0) >=
            recommendedPsu(systemWatts({...b}..remove(Slot.psu)));
  }

  bool fits(Slot s, Product p, Map<Slot, Product> b, {bool capPsu = true}) {
    final sp = specOf(s, p);
    final cpu = b[Slot.cpu], board = b[Slot.motherboard];
    switch (s) {
      case Slot.cpu:
        if (sp.socket == null ||
            (board != null &&
                specOf(Slot.motherboard, board).socket != sp.socket)) {
          return false;
        }
        return psuCovers({...b, Slot.cpu: p});
      case Slot.motherboard:
        return sp.socket != null &&
            (sp.ddr == 4 || sp.ddr == 5) &&
            (cpu == null || specOf(Slot.cpu, cpu).socket == sp.socket) &&
            (b[Slot.ram] == null ||
                specOf(Slot.ram, b[Slot.ram]!).ddr == sp.ddr);
      case Slot.ram:
        return !sp.laptopRam &&
            !sp.registered &&
            (sp.ddr == 4 || sp.ddr == 5) &&
            (sp.gb ?? 0) >= 8 &&
            (board == null || specOf(Slot.motherboard, board).ddr == sp.ddr);
      case Slot.storage:
        return (sp.gb ?? 0) >= 240;
      case Slot.psu:
        final rec = recommendedPsu(systemWatts({...b}..remove(Slot.psu)));
        final pw = sp.psuWatts ?? 0;
        // Preferred band: 550 W floor for gaming and no oversizing. The
        // fallback (capPsu: false) only needs to cover what the parts draw.
        if (!capPsu) return pw >= rec;
        return pw >= math.max(rec, use == BuildUse.gaming ? 550 : 0) &&
            pw <= maxPsuWatts(use, rec);
      case Slot.pcCase:
        final g = b[Slot.gpu];
        return g == null ||
            specOf(Slot.gpu, g).gpuLengthMm! <= sp.caseMaxGpuMm!;
      case Slot.gpu:
        final c = b[Slot.pcCase];
        if (c != null &&
            sp.gpuLengthMm! > specOf(Slot.pcCase, c).caseMaxGpuMm!) {
          return false;
        }
        return psuCovers({...b, Slot.gpu: p});
      case Slot.cooler:
        return true;
    }
  }

  List<Product> options(Slot s, Map<Slot, Product> b) {
    final ok = [
      for (final p in pools[s]!)
        if (fits(s, p, b)) p,
    ];
    if (ok.isNotEmpty || s != Slot.psu) return ok;
    // No sensibly sized PSU in stock: a bigger one beats an empty slot.
    return [
      for (final p in pools[s]!)
        if (fits(s, p, b, capPsu: false)) p,
    ];
  }

  // (1) Platform: CPU + board + RAM that work together, cheapest complete set per CPU.
  final platforms = <(Product, Product, Product)>[];
  for (final cpu in pools[Slot.cpu]!) {
    if (specOf(Slot.cpu, cpu).socket == null) continue;
    for (final board in options(Slot.motherboard, {Slot.cpu: cpu})) {
      final rams = options(Slot.ram, {Slot.cpu: cpu, Slot.motherboard: board});
      if (rams.isEmpty) continue;
      platforms.add((cpu, board, rams.first));
      break; // boards are sorted cheapest first
    }
  }

  // (2) Start with the dearest part within each share; otherwise the cheapest that fits.
  final b = <Slot, Product>{};
  Product? pickWithin(Slot s, double allowance) {
    final ok = options(s, b);
    if (ok.isEmpty) return null;
    final within = ok.where((p) => price(p) <= allowance).toList();
    return within.isEmpty ? ok.first : within.last;
  }

  if (platforms.isNotEmpty) {
    final cpuShare = budget * w[Slot.cpu]!;
    final cpus = platforms.where((x) => price(x.$1) <= cpuShare).toList();
    final plat = cpus.isEmpty
        ? platforms.reduce((a, c) => price(a.$1) <= price(c.$1) ? a : c)
        : cpus.reduce((a, c) => price(a.$1) >= price(c.$1) ? a : c);
    b[Slot.cpu] = plat.$1;
    b[Slot.motherboard] =
        pickWithin(Slot.motherboard, budget * w[Slot.motherboard]!) ?? plat.$2;
    // Prefer a kit with enough memory for the use when one fits the share.
    final rams = options(Slot.ram, b);
    final roomy = rams
        .where((r) => (specOf(Slot.ram, r).gb ?? 0) >= wantRam)
        .toList();
    final ramPool = roomy.isNotEmpty ? roomy : rams;
    final ramWithin = ramPool
        .where((r) => price(r) <= budget * w[Slot.ram]!)
        .toList();
    if (ramPool.isNotEmpty)
      b[Slot.ram] = ramWithin.isEmpty ? ramPool.first : ramWithin.last;
  }
  for (final s in const [
    Slot.gpu,
    Slot.storage,
    Slot.cooler,
    Slot.psu,
    Slot.pcCase,
  ]) {
    final p = pickWithin(s, budget * w[s]!);
    if (p != null) b[s] = p;
  }

  // (3) Over budget: swap the part furthest over its share for the next cheaper one that still fits.
  for (var guard = 0; guard < 400 && buildTotal(b) > budget; guard++) {
    final slots = b.keys.toList()
      ..sort(
        (x, y) => (price(b[y]!) - budget * w[y]!).compareTo(
          price(b[x]!) - budget * w[x]!,
        ),
      );
    // Memory below what the use needs is the last thing to give up.
    bool stepDown({required bool keepRam}) {
      for (final s in slots) {
        final others = {...b}..remove(s);
        final cheaper = [
          for (final p in options(s, others))
            if (price(p) < price(b[s]!) &&
                !(keepRam && s == Slot.ram && (specOf(s, p).gb ?? 0) < wantRam))
              p,
        ];
        if (cheaper.isEmpty) continue;
        b[s] = cheaper.last; // next step down, not straight to the bottom
        return true;
      }
      return false;
    }

    final moved = stepDown(keepRam: true) || stepDown(keepRam: false);
    if (!moved) break;
  }
  // A cheaper GPU can need a smaller PSU and vice versa; re-check the PSU at the end.
  final psu = b[Slot.psu];
  if (psu != null && !fits(Slot.psu, psu, {...b}..remove(Slot.psu))) {
    final ok = options(Slot.psu, {...b}..remove(Slot.psu));
    // An oversized PSU works; replacing it is not worth going over budget.
    if (ok.isNotEmpty &&
        (!psuCovers(b) || buildTotal({...b, Slot.psu: ok.first}) <= budget)) {
      b[Slot.psu] = ok.first;
    }
  }

  // (4) Leftover money: upgrade in the order that matters most for this use.
  for (final s in _upgradeOrder[use]!) {
    final cur = b[s];
    if (cur == null) continue;
    final room = budget - buildTotal(b) + price(cur);
    final others = {...b}..remove(s);
    final gb = specOf(s, cur).gb ?? 0;
    final better = [
      for (final p in options(s, others))
        // Dearer is not better when it holds less (8 GB with lights over 16 GB).
        if (price(p) > price(cur) &&
            price(p) <= room &&
            (specOf(s, p).gb ?? 0) >= gb)
          p,
    ];
    if (better.isNotEmpty) b[s] = better.last;
  }
  return b;
}

/// Cheapest complete compatible build (what the budget would need to be at least).
double minimumBuild(List<Product> catalog, BuildUse use) =>
    buildTotal(autoBuild(catalog, 0, use));

double buildTotal(Map<Slot, Product> parts) =>
    parts.values.fold<double>(0, (a, p) => a + (cheapest(p) ?? 0));

/// Where each part is bought, and what the whole order costs.
class CartPlan {
  final Map<Product, Offer> pick;
  final double total;
  final Map<String, double>
  perStore; // store -> subtotal + delivery + payment fee
  const CartPlan(this.pick, this.total, this.perStore);
  Set<String> get stores => perStore.keys.toSet();
}

class CartResult {
  final CartPlan? single; // null when no one store sells every part
  final CartPlan? split;
  const CartResult(this.single, this.split);
  double get saved => single == null || split == null
      ? 0
      : math.max(0, single!.total - split!.total);
}

/// One order per store: delivery once per store, payment fee on the store's subtotal.
CartPlan _cost(Map<Product, Offer> pick, PayMethod m, Governorate g) {
  final byStore = <String, List<MapEntry<Product, Offer>>>{};
  for (final e in pick.entries) {
    byStore.putIfAbsent(e.value.store, () => []).add(e);
  }
  final per = <String, double>{};
  for (final e in byStore.entries) {
    final sub = e.value.fold<double>(0, (a, x) => a + x.value.base);
    final physical = e.value.any(
      (x) => !StoreProfile.isInstant(x.key.category),
    );
    final ship = physical
        ? g.ship(StoreProfile.delivery(e.key, e.value.first.key.category, sub))
        : 0.0;
    per[e.key] = sub + ship + StoreProfile.payFee(m, sub);
  }
  return CartPlan(pick, per.values.fold<double>(0, (a, b) => a + b), per);
}

List<Offer> _buyable(Product p, PayMethod m) =>
    p.offers.where((o) => o.inStock && o.accepts(m)).toList();

/// The cheapest way to buy everything from at most [most] stores, or null when no such
/// group of stores sells every part. Tries every group of stores.
CartPlan? _within(
  Map<Product, List<Offer>> offers,
  PayMethod m,
  Governorate g,
  int most,
) {
  // The cheapest offer per part and store; dearer ones at the same store never win.
  final at = <Product, Map<String, Offer>>{};
  for (final e in offers.entries) {
    final by = at[e.key] = <String, Offer>{};
    for (final o in e.value) {
      final had = by[o.store];
      if (had == null || o.base < had.base) by[o.store] = o;
    }
  }
  final stores = {for (final v in at.values) ...v.keys}.toList();
  CartPlan? best;
  void attempt(List<String> group) {
    final pick = <Product, Offer>{};
    for (final e in at.entries) {
      Offer? low;
      for (final s in group) {
        final o = e.value[s];
        if (o != null && (low == null || o.base < low.base)) low = o;
      }
      if (low == null) return;
      pick[e.key] = low;
    }
    final plan = _cost(pick, m, g);
    if (best == null || plan.total < best!.total - 0.01) best = plan;
  }

  void grow(List<String> group, int from) {
    if (group.isNotEmpty) attempt(group);
    if (group.length == most) return;
    for (var i = from; i < stores.length; i++) {
      grow([...group, stores[i]], i + 1);
    }
  }

  grow(const [], 0);
  return best;
}

/// Compares the cheapest single store with the cheapest split across stores. The split
/// uses at most [maxStores], because nobody wants eight deliveries; more only when no
/// smaller group sells every part.
CartResult optimizeCart(
  List<Product> items,
  PayMethod m,
  Governorate g, {
  int maxStores = 3,
}) {
  if (items.isEmpty) return const CartResult(null, null);
  final offers = {for (final p in items) p: _buyable(p, m)};
  if (offers.values.any((o) => o.isEmpty)) return const CartResult(null, null);

  CartPlan? single;
  final stores = offers.values.first.map((o) => o.store).toSet();
  for (final s in stores) {
    final pick = <Product, Offer>{};
    for (final e in offers.entries) {
      final at = e.value.where((o) => o.store == s);
      if (at.isEmpty) break;
      pick[e.key] = at.reduce((a, b) => a.base <= b.base ? a : b);
    }
    if (pick.length != items.length) continue;
    final plan = _cost(pick, m, g);
    if (single == null || plan.total < single.total) single = plan;
  }

  final few = _within(offers, m, g, maxStores);
  if (few != null) {
    return CartResult(
      single,
      single != null && few.total >= single.total ? single : few,
    );
  }

  // Start from each part's cheapest shelf price, then move parts between stores while that
  // lowers the total (fewer deliveries can beat a slightly lower price).
  // shortcut: local search, not exhaustive; fine for an 8-part build, revisit for big carts.
  final pick = {
    for (final e in offers.entries)
      e.key: e.value.reduce((a, b) => a.base <= b.base ? a : b),
  };
  var best = _cost(pick, m, g);
  for (var round = 0; round < 20; round++) {
    var improved = false;
    for (final p in items) {
      for (final o in offers[p]!) {
        if (identical(o, pick[p])) continue;
        final was = pick[p]!;
        pick[p] = o;
        final c = _cost(pick, m, g);
        if (c.total < best.total - 0.01) {
          best = c;
          improved = true;
        } else {
          pick[p] = was;
        }
      }
    }
    if (!improved) break;
  }
  final split = CartPlan(Map.of(pick), best.total, best.perStore);
  // A split that uses one store is just the single-store plan.
  return CartResult(
    single,
    single != null && split.total >= single.total ? single : split,
  );
}

/// Sa3ar Deal Score from the recorded history of best shelf prices.
enum DealScore { allTimeLow, greatDeal, fairPrice, inflated }

enum DiscountCheck {
  /// Lower than every price recorded in the last 30 days.
  real,

  /// The same price or lower was recorded in the last 30 days: the "sale" is the usual price.
  seenBefore,

  /// The store's "was" price is above every price recorded in 30 days.
  inflatedWas,
}

/// Checks a store's "was X, now Y" against the prices the app recorded itself, like the
/// EU rule that a discount is measured from the lowest price of the previous 30 days.
/// [history] is the product's best price per reading and [times] when each was read.
/// Needs readings from at least a week ago; otherwise there is nothing fair to compare
/// with and it returns null, as it does when there is no claimed discount.
({DiscountCheck kind, double low, double high})? checkDiscount(
  double now,
  double? was,
  List<double> history,
  List<DateTime?> times, {
  DateTime? today,
}) {
  if (was == null || was <= now || history.length != times.length) return null;
  final t = today ?? DateTime.now();
  final past = <double>[];
  var oldest = t;
  for (var i = 0; i < history.length; i++) {
    final at = times[i];
    if (at == null) continue;
    final age = t.difference(at);
    if (age.inDays > 30 || age.inHours < 24)
      continue; // today's reading is "now"
    past.add(history[i]);
    if (at.isBefore(oldest)) oldest = at;
  }
  if (past.length < 3 || t.difference(oldest).inDays < 7) return null;
  final low = past.reduce(math.min), high = past.reduce(math.max);
  final kind = was > high * 1.05
      ? DiscountCheck.inflatedWas
      : now < low * 0.99
      ? DiscountCheck.real
      : DiscountCheck.seenBefore;
  return (kind: kind, low: low, high: high);
}

DealScore? dealScore(List<double> history) {
  if (history.length < 3) return null; // too little data to judge
  final now = history.last;
  final low = history.reduce(math.min);
  final avg = history.reduce((a, b) => a + b) / history.length;
  final high = history.reduce(math.max);
  // A price that never moved is the normal price, not a record low.
  if (high - low <= high * 0.005) return DealScore.fairPrice;
  if (now <= low + 0.01) return DealScore.allTimeLow;
  if (now <= avg * 0.95) return DealScore.greatDeal;
  if (now <= avg * 1.05) return DealScore.fairPrice;
  return DealScore.inflated;
}
