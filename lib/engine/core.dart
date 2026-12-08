// Models, search engine, price engine, product matching and filters.
// Pure Dart (no Flutter), so everything here is unit-testable.
// RULE: an out-of-stock offer never reaches the user. It is dropped when listings are matched
// (ProductMatcher), when offers are ranked (PriceEngine) and when filters are applied (Filters).
import 'dart:math' as math;

enum PayMethod { wallet, instapay, fawry, card, installments }

extension PayMethodLabel on PayMethod {
  String get label {
    switch (this) {
      case PayMethod.wallet:
        return 'Vodafone Cash';
      case PayMethod.instapay:
        return 'InstaPay';
      case PayMethod.fawry:
        return 'Fawry';
      case PayMethod.card:
        return 'Card';
      case PayMethod.installments:
        return 'Installments';
    }
  }
}

class Offer {
  final String store;
  final bool verified;
  double base;
  final double shipping;
  final String delivery;
  final int deliveryRank; // 0 = instant, higher = slower
  final Map<PayMethod, double> fees; // accepted methods -> gateway fee
  final Map<PayMethod, double> promos; // method -> bank/wallet cashback
  final String? title; // listing title from the store (live data)
  final String? url; // direct product page
  final bool inStock;
  final String? imageUrl;
  final double? oldPrice; // price before the discount, when the store shows one

  Offer({
    required this.store,
    required this.base,
    required this.fees,
    this.verified = true,
    this.shipping = 0,
    this.delivery = 'Instant',
    this.deliveryRank = 0,
    this.promos = const {},
    this.title,
    this.url,
    this.inStock = true,
    this.imageUrl,
    this.oldPrice,
  });

  /// Discount in percent (0 when there is no old price).
  int get off {
    final o = oldPrice;
    return o == null || o <= base ? 0 : ((o - base) / o * 100).round();
  }

  bool accepts(PayMethod m) => fees.containsKey(m);

  /// Final Total = Base + Gateway Fee + Shipping - Promo/Cashback
  double total(PayMethod m) =>
      base + (fees[m] ?? 0) + shipping - (promos[m] ?? 0);
}

class Product {
  final String id, name, category;
  final List<String> aliases;
  final List<Offer> offers;
  final List<double> history;
  String? imageUrl; // product photo (from a store listing or an image lookup)
  int added =
      0; // when the app first saw it (milliseconds), used by the Newest sort

  /// Offers a shopper can actually buy right now.
  List<Offer> get available => offers.where((o) => o.inStock).toList();
  bool get hasStock => offers.any((o) => o.inStock);

  /// Percent the best price fell since the previous reading (null when it did not fall).
  int? get dropPct {
    if (history.length < 2) return null;
    final a = history[history.length - 2], b = history.last;
    if (a <= 0 || b >= a) return null;
    final pct = ((a - b) / a * 100).round();
    return pct >= 1 ? pct : null;
  }

  /// All distinct photos for this product (one per store listing), for the swipe gallery.
  List<String> get images {
    final s = <String>[];
    if (imageUrl != null) s.add(imageUrl!);
    for (final o in offers) {
      final u = o.imageUrl;
      if (u != null && !s.contains(u)) s.add(u);
    }
    return s;
  }

  Product({
    required this.id,
    required this.name,
    required this.category,
    required this.offers,
    required this.history,
    this.aliases = const [],
    this.imageUrl,
  });
}

/// Typo-tolerant, multilingual (English + Arabic aliases) product search.
class SearchEngine {
  final List<Product> catalog;
  final List<List<String>>
  _tok; // words of every product, computed once (fast typing)
  SearchEngine(this.catalog)
    : _tok = [
        for (final p in catalog)
          tokens('${p.name} ${p.category} ${p.aliases.join(' ')}')
              .toSet()
              .toList(),
      ];

  static final RegExp _junk = RegExp(r'[^a-z0-9\u0600-\u06FF\s]');

  static List<String> tokens(String s) => s
      .toLowerCase()
      .replaceAll(_junk, ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  static int _lev(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = math.min(
          math.min(cur[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      prev = cur;
    }
    return prev[b.length];
  }

  static double _match(String q, String t) {
    if (q == t) return 1;
    if (t.startsWith(q)) return 0.85;
    if (q.length >= 3 && t.contains(q)) return 0.6;
    if (q.length >= 4 &&
        (q.length - t.length).abs() <= 2 &&
        _lev(q, t) <= (q.length >= 8 ? 2 : 1))
      return 0.7;
    return 0;
  }

  List<Product> search(String query) {
    final qs = tokens(query);
    if (qs.isEmpty) return List.of(catalog);
    final scored = <MapEntry<Product, double>>[];
    for (var i = 0; i < catalog.length; i++) {
      final pts = _tok[i];
      var total = 0.0;
      var ok = true;
      for (final q in qs) {
        var best = 0.0;
        for (final t in pts) {
          final m = _match(q, t);
          if (m > best) {
            best = m;
            if (m == 1) break;
          }
        }
        if (best == 0) {
          ok = false;
          break;
        }
        total += best;
      }
      if (ok) scored.add(MapEntry(catalog[i], total / qs.length));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.map((e) => e.key).toList();
  }
}

/// Ranks stores by FINAL price; ties go to verified sellers, then faster delivery.
/// Out-of-stock offers are never returned.
class PriceEngine {
  /// Negative when [a] is the better deal for payment method [m].
  static int compare(Offer a, Offer b, PayMethod m) {
    final c = a.total(m).compareTo(b.total(m));
    if (c != 0) return c;
    if (a.verified != b.verified) return a.verified ? -1 : 1;
    return a.deliveryRank.compareTo(b.deliveryRank);
  }

  static List<Offer> rank(Product p, PayMethod m) {
    final list = p.offers.where((o) => o.inStock && o.accepts(m)).toList();
    list.sort((a, b) => compare(a, b, m));
    return list;
  }

  static Offer? best(Product p, PayMethod m) {
    final r = rank(p, m);
    return r.isEmpty ? null : r.first;
  }
}

/// "EGP 15,600" (thousands separators, no useless ".0").
String egp(double v) {
  final whole = v == v.roundToDouble();
  final parts = v.abs().toStringAsFixed(whole ? 0 : 1).split('.');
  final digits = parts[0];
  final b = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
    b.write(digits[i]);
  }
  return 'EGP ${v < 0 ? '-' : ''}$b${parts.length > 1 ? '.${parts[1]}' : ''}';
}

// ===========================================================================
// LIVE LISTINGS, CLASSIFICATION AND PRODUCT MATCHING
// ===========================================================================
class Listing {
  final String feed, store, title, url, category;
  final double price;
  final bool inStock;
  final String? imageUrl;
  final double? oldPrice;
  const Listing({
    required this.feed,
    required this.store,
    required this.title,
    required this.url,
    required this.category,
    required this.price,
    this.inStock = true,
    this.imageUrl,
    this.oldPrice,
  });

  /// Only in-stock listings with a real price may ever be shown.
  bool get sellable => inStock && price >= 5;

  Map<String, dynamic> toJson() => {
    'feed': feed,
    'store': store,
    'title': title,
    'url': url,
    'category': category,
    'price': price,
    'inStock': inStock,
    'imageUrl': imageUrl,
    'oldPrice': oldPrice,
  };

  factory Listing.fromJson(Map<String, dynamic> j) => Listing(
    feed: j['feed'] as String,
    store: j['store'] as String,
    title: j['title'] as String,
    url: j['url'] as String,
    category: j['category'] as String,
    price: (j['price'] as num).toDouble(),
    inStock: j['inStock'] as bool? ?? true,
    imageUrl: j['imageUrl'] as String?,
    oldPrice: (j['oldPrice'] as num?)?.toDouble(),
  );
}

/// Decides what a listing is (GPU, CPU, RAM, Gift cards, Top-ups, Recharge)
/// and builds a model key so the same product from different stores is merged.
class Classifier {
  static final _gpu = RegExp(
    r'\b(rtx|gtx|rx|arc)\s?-?(\d{3,4})\s?(ti\s?super|ti|super|xtx|xt|gre)?\b',
    caseSensitive: false,
  );
  static final _ryzen = RegExp(
    r'ryzen\s?([3579])\s?-?(\d{4,5}[a-z0-9]*)',
    caseSensitive: false,
  );
  static final _core = RegExp(
    r'core\s?(i[3579])\s?-?\s?(\d{4,5}[a-z]*)',
    caseSensitive: false,
  );
  static final _ultra = RegExp(
    r'ultra\s?([3579])\s?-?(\d{3}[a-z]*)',
    caseSensitive: false,
  );
  static final _ddr = RegExp(r'ddr\s?([345])', caseSensitive: false);
  static final _kit = RegExp(
    r'(\d)\s?x\s?(\d{1,3})\s?gb',
    caseSensitive: false,
  );
  static final _gb = RegExp(r'(\d{1,3})\s?gb', caseSensitive: false);
  static final _notPart = RegExp(
    r'monitor|\bcase\b|ssd|nvme|keyboard|mouse|headset|controller',
  );
  static final _acc = RegExp(
    r'\b(bag|bags|sleeve|backpack|stand|cooling pad|cooler pad|charger|adapter|skin|sticker|battery|screen protector|riser|dock|dongle|cable|mouse ?pad|keyboard cover|cover|holder|lock|case|mount|bracket|remote|tv box)\b',
  );
  static final _laptop = RegExp(
    r'laptop|notebook|لابتوب|لاب توب|macbook|thinkpad|ideapad|zenbook|vivobook|inspiron|latitude|pavilion|aspire|helios|legion|omen|victus|\bloq\b|rog (zephyrus|strix g)|tuf gaming [af]\d',
  );
  static final _strongPrebuilt = RegExp(
    r'gaming.?pc|gaming computer|prebuilt|pre-built|all.in.one|mini pc|pc bundle|ready.?pc|custom build|workstation',
  );
  static final _prebuilt = RegExp(r'desktop');
  static final _cpuLoose = RegExp(
    r'\b(r[3579]\s?\d{4}|i[3579][- ]?\d{4,5}|core i[3579]|ryzen)',
  );
  static final _psu = RegExp(r'\b\d{3,4}\s?w\b|psu|power supply');
  static final _mobo = RegExp(r'\b[abhxz][3-9]\d0[a-z]?\b');
  static final _storage = RegExp(r'ssd|nvme|m\.2|hdd|\b\d\s?tb\b');
  static final _ramWord = RegExp(r'\bram\b|ddr\s?[345]');
  static final _recharge = RegExp(
    r'recharge|mobile credit|vodafone|orange|etisalat|\bwe\b|telecom|كارت شحن|شحن رصيد|فودافون|اورانج|أورانج|اتصالات',
  );
  static final _topup = RegExp(
    r'pubg|\buc\b|free fire|diamonds?|mobile legends|call of duty|codm|cod points|valorant|genshin|top.?up|royale pass|robux|coins',
  );
  static final _gift = RegExp(
    r'gift ?card|steam|playstation|psn|xbox|google play|itunes|apple|netflix|spotify|discord|nitro|razer|roblox|fortnite|amazon|nintendo|eshop|بطاقة|هدايا|voucher',
  );

  static final _monitor = RegExp(
    r'monitor|gaming display|شاشة (كمبيوتر|جيمنج|ألعاب|منحنية)',
  );
  static final _tv = RegExp(
    r'\btvs?\b|television|تلفزيون|تلفاز|\bqled\b|mini.?led|\bwebos\b|شاشة (سمارت|ذكية)',
  );
  static final _lap = RegExp(r'laptop|notebook|لابتوب|لاب توب');
  static final _screenAcc = RegExp(
    r'\b(monitor arm|tv stand|monitor stand|wall mount|bracket|remote|protector|cover|cleaner|cable|riser|tv box|stick|dongle|desk|shelf|bag)\b|\barm\b',
  );

  static bool isAccessory(String title) => _acc.hasMatch(title.toLowerCase());

  // PC-builder parts. Checked before the accessory filter, which treats "case"/"cooler pad" as accessories.
  static final _moboWord = RegExp(r'motherboard|mainboard|مازر ?بورد|ماذربورد');
  static final _psuWord = RegExp(
    r'power supply|\bpsu\b|80\s?\+|80 plus|باور سبلاي|باور سبلى',
  );
  static final _coolerWord = RegExp(
    r'cpu cooler|air cooler|liquid cool|\baio\b|water cool|tower cooler|\d{3}\s?mm (aio|liquid|radiator)|مبرد (معالج|بروسيسور)|تبريد مائي',
  );
  static final _caseWord = RegExp(
    r'\b(pc|atx|tower|gaming|mid|full|mini|micro)[ -]?(case|chassis)\b|\bchassis\b|\bcase\b.*\b(atx|tower|itx)\b|كيسة|كيس (جيمنج|كمبيوتر)',
  );
  static final _ssdWord = RegExp(
    r'\bssd\b|\bnvme\b|m\.2|\bhdd\b|hard (disk|drive)|هارد',
  );
  static final _capacity = RegExp(r'\b\d{3,4}\s?gb\b|\b\d(\.\d)?\s?tb\b');
  static final _bundle = RegExp(r'bundle|combo|\s\+\s|باندل');
  static final _boardBrand = RegExp(
    r'\b(asus|msi|gigabyte|asrock|biostar|mb)\b',
  );
  // Things sold next to parts that are not parts ("Graphics Card Holder", "PSU cable kit").
  static final _watts = RegExp(r'\b\d{3,4}\s?w\b');
  static final _partAccessory = RegExp(
    r'holder|bracket|anti.?sag|support stand|\bstand\b|\bmount\b|riser|cable|extension|sleeved|\bscrews?\b|dust filter|thermal (paste|pad)|fan hub|rgb strip|led strip|tempered glass panel',
  );
  static final _notPsu = RegExp(r'adapter|\bups\b|charger');
  static final _notCooler = RegExp(r'\bpad\b|laptop');
  static final _notCase = RegExp(r'phone|carry|\bbag\b|case fan|airpods');
  static final _notDrive = RegExp(
    r'external|portable|\busb\b|flash|enclosure|card reader|caddy',
  );

  static final _appliance = RegExp(
    r'food processor|blender|\bmixer\b|kettle|vacuum|\biron\b|microwave|air ?fryer|shaver|trimmer|toaster|juicer|coffee (maker|machine)|espresso|refrigerator|fridge|freezer|washing machine|dishwasher|water heater|space heater|fan heater|hair (dryer|straightener)|\bgrill\b|\boven\b|cooker|chopper|\bgrinder\b|sandwich maker|خلاط|كبة|غلاية|مكنسة|مكواة|ميكروويف|قلاية|ماكينة حلاقة|محضر طعام|ثلاجة|غسالة|سخان|مفرمة',
  );

  static final _junkTitle = RegExp(
    r'^(product image|image|no image|placeholder|default title|untitled|product|loading\.*|null)$',
  );

  // Parts are only trusted when their own title says what they are: the page or search a
  // listing came from is not enough (an Amazon search for "processor" returns food processors).
  static const _titleOnly = {
    'CPU',
    'GPU',
    'RAM',
    'Motherboard',
    'PSU',
    'Case',
    'Cooler',
    'Storage',
    // Digital goods too: a "PUBG kids T-shirt" sits on the same store pages as UC top-ups.
    'Gift cards',
    'Top-ups',
    'Recharge',
  };

  // Clothing, merch and toys sold by game / gift-card shops: never tech.
  static final _merch = RegExp(
    r't-?shirt|\bshirt\b|hoodie|sweatshirt|jacket|\bcap\b|\bhat\b|\bmug\b|poster|keychain|key chain|plush|figure|figurine|\btoy\b|costume|pajama|socks|\bbag\b|backpack|wallet|sticker|تيشيرت|هودي|ملابس|لعبة اطفال|furniture|sofa|wardrobe|shoe cabinet|coffee table|side table|tv unit|ترابيزة|ترابيزات|جزامة|كنبة|انتريه|سرير|دولاب|غرفة معيشة|غرفة نوم|سفرة',
  );

  // Lowest believable EGP price per category; anything cheaper is a store data error
  // (e.g. an RTX 4060 Ti listed at EGP 581).
  static const _floor = {
    'GPU': 3000.0,
    'CPU': 1200.0,
    'Motherboard': 1500.0,
    'RAM': 400.0,
    'PSU': 500.0,
    'Case': 500.0,
    'Cooler': 200.0,
    'Storage': 400.0,
    'Laptops': 6000.0,
    'Prebuilt PCs': 8000.0,
    'Monitors': 1500.0,
    'TVs': 2500.0,
  };

  /// Whether a store listing may be shown at all: real tech, plausible category and price.
  static bool trusted(String title, String category, double price) {
    if (category == 'Electronics')
      return false; // unclassified marketplace item
    // Scraper picked up an image alt or placeholder instead of the product name.
    if (_junkTitle.hasMatch(title.trim().toLowerCase())) return false;
    if (_appliance.hasMatch(title.toLowerCase())) return false;
    if (_merch.hasMatch(title.toLowerCase())) return false;
    if (price < (_floor[category] ?? 0)) return false;
    if (_titleOnly.contains(category))
      return Classifier.category(title) == category;
    return true;
  }

  /// Motherboard / PSU / Case / Cooler / Storage, or null when the title is not a standalone part.
  static String? pcPart(String title) {
    final t = title.toLowerCase();
    if (_lap.hasMatch(t) || _laptop.hasMatch(t)) return null;
    if (_bundle.hasMatch(t) || _partsCount(t) >= 3)
      return null; // bundles and prebuilt PCs
    // A stated wattage means a real PSU ("850W ... with sleeved cables" is still a PSU).
    if (_partAccessory.hasMatch(t) && !_watts.hasMatch(t)) return null;
    if (_moboWord.hasMatch(t)) return 'Motherboard';
    if (_gpu.hasMatch(t) || _ryzen.hasMatch(t) || _core.hasMatch(t))
      return null;
    // Boards are often listed without the word: "MB GIGABYTE B850 GAMING X", "MSI PRO B760M-A".
    if (_mobo.hasMatch(t) &&
        _boardBrand.hasMatch(t) &&
        !_cpuLoose.hasMatch(t) &&
        !_storage.hasMatch(t)) {
      return 'Motherboard';
    }
    if (_psuWord.hasMatch(t) && !_notPsu.hasMatch(t)) return 'PSU';
    if (_coolerWord.hasMatch(t) && !_notCooler.hasMatch(t)) return 'Cooler';
    if (_caseWord.hasMatch(t) && !_notCase.hasMatch(t)) return 'Case';
    if (_ssdWord.hasMatch(t) &&
        _capacity.hasMatch(t) &&
        !_notDrive.hasMatch(t)) {
      return 'Storage';
    }
    return null;
  }

  static int _partsCount(String t) {
    var n = 0;
    if (_cpuLoose.hasMatch(t) ||
        _ryzen.hasMatch(t) ||
        _core.hasMatch(t) ||
        _ultra.hasMatch(t))
      n++;
    if (_gpu.hasMatch(t)) n++;
    if (_ramWord.hasMatch(t)) n++;
    if (_storage.hasMatch(t)) n++;
    if (_psu.hasMatch(t)) n++;
    if (_mobo.hasMatch(t)) n++;
    return n;
  }

  /// Laptops, Prebuilt PCs, Monitors, TVs, GPU, CPU, RAM, Gift cards, Top-ups, Recharge (or null).
  static String? category(String title) {
    final t = title.toLowerCase();
    final part = pcPart(title);
    if (part != null) return part;
    if (!_lap.hasMatch(t) && !_screenAcc.hasMatch(t)) {
      if (_monitor.hasMatch(t)) return 'Monitors';
      if (_tv.hasMatch(t)) return 'TVs';
    }
    if (!_acc.hasMatch(t)) {
      if (_laptop.hasMatch(t)) return 'Laptops';
      final pc = _partsCount(t);
      if (_strongPrebuilt.hasMatch(t) ||
          pc >= 4 ||
          (pc >= 3 && _prebuilt.hasMatch(t)))
        return 'Prebuilt PCs';
      if (!_notPart.hasMatch(t)) {
        if (_gpu.hasMatch(t) ||
            t.contains('graphics card') ||
            t.contains('كارت شاشة'))
          return 'GPU';
        if (_ryzen.hasMatch(t) || _core.hasMatch(t) || _ultra.hasMatch(t))
          return 'CPU';
        if (_ddr.hasMatch(t) && _gb.hasMatch(t)) return 'RAM';
      }
    }
    if (_recharge.hasMatch(t)) return 'Recharge';
    if (_topup.hasMatch(t)) return 'Top-ups';
    if (_gift.hasMatch(t)) return 'Gift cards';
    return null;
  }

  /// Same model from different brands/stores -> same key (e.g. "RTX 4060 TI").
  static String? modelKey(String cat, String title) {
    final t = title.toLowerCase();
    if (cat == 'GPU') {
      final m = _gpu.firstMatch(t);
      if (m == null) return null;
      final suffix = m[3] == null
          ? ''
          : ' ${m[3]!.replaceAll(RegExp(r'\s+'), ' ')}';
      return '${m[1]} ${m[2]}$suffix'.toUpperCase();
    }
    if (cat == 'CPU') {
      var m = _ryzen.firstMatch(t);
      if (m != null) return 'RYZEN ${m[1]} ${m[2]}'.toUpperCase();
      m = _core.firstMatch(t);
      if (m != null) return 'CORE ${m[1]} ${m[2]}'.toUpperCase();
      m = _ultra.firstMatch(t);
      if (m != null) return 'CORE ULTRA ${m[1]} ${m[2]}'.toUpperCase();
      return null;
    }
    if (cat == 'RAM') {
      final d = _ddr.firstMatch(t);
      if (d == null) return null;
      var gb = 0;
      final k = _kit.firstMatch(t);
      if (k != null) {
        gb = int.parse(k[1]!) * int.parse(k[2]!);
      } else {
        final g = _gb.firstMatch(t);
        if (g == null) return null;
        gb = int.parse(g[1]!);
      }
      return 'DDR${d[1]} ${gb}GB';
    }
    return null;
  }

  static List<String> normTokens(String s) {
    const stop = {
      'gift',
      'card',
      'cards',
      'digital',
      'code',
      'voucher',
      'the',
      'of',
      'for',
    };
    final t = s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !stop.contains(w))
        .toSet()
        .toList();
    t.sort();
    return t;
  }
}

/// Average delivery fee of a store (EGP) and the order value above which delivery is free (0 = never).
class StoreFees {
  final double ship, freeOver;
  const StoreFees(this.ship, [this.freeOver = 0]);
}

class StoreProfile {
  static const verifiedStores = {
    'Games2Egypt',
    'Egypt Game Store',
    'Carry1st',
    'Amazon EG',
    'Noon EG',
    'sigma-computer.com',
    'amazon.eg',
    'noon.com',
    'btech.com',
  };
  static bool isVerified(String store) => verifiedStores.contains(store);

  /// What the buyer can pay with at each store. Only stores listed here are filtered; any other store is
  /// assumed to accept every method for now (add it here once you check its checkout).
  /// Amazon EG and Noon EG: cards (plus cash on delivery, which the app does not track), per their help pages.
  static const Map<String, Set<PayMethod>> accepts = {
    'Amazon EG': {PayMethod.card},
    'Noon EG': {PayMethod.card},
  };

  // ---- Fees and delivery -------------------------------------------------------------------------
  // Egypt's VAT is 14% and Egyptian stores already include it in the price they show, so it is shown
  // as "included" and NOT added a second time.
  static const double vatPct = 14;

  /// Gift cards, top-ups and recharge arrive as a code: no delivery.
  static bool isInstant(String category) =>
      const {'Gift cards', 'Top-ups', 'Recharge'}.contains(category);

  /// ESTIMATED average delivery fee per store and the order value above which it is free.
  /// Stores only reveal the real fee at checkout, so an app cannot read it reliably: these are editable
  /// estimates (Sources tab -> tune icon changes them and they are saved on the phone).
  static const Map<String, StoreFees> shipping = {
    'Amazon EG': StoreFees(30, 500),
    'Noon EG': StoreFees(30, 500),
    'Jumia EG': StoreFees(45, 1000),
    'B.TECH': StoreFees(40, 2000),
    '2B': StoreFees(50, 2000),
    'Raya Shop': StoreFees(60, 3000),
    'Carrefour Egypt': StoreFees(40, 600),
    'Raneen': StoreFees(50, 2000),
    'El Araby': StoreFees(50, 2000),
  };
  static const StoreFees defaultShipping = StoreFees(
    60,
  ); // typical hardware store
  static final Map<String, StoreFees> overrides =
      {}; // numbers the user typed in
  static StoreFees shippingFor(String store) =>
      overrides[store] ?? shipping[store] ?? defaultShipping;

  static double delivery(String store, String category, double price) {
    if (isInstant(category)) return 0;
    final s = shippingFor(store);
    return s.freeOver > 0 && price >= s.freeOver ? 0 : s.ship;
  }

  /// ESTIMATED fee the buyer pays to pay with [m] on an order of [price] (rounded to 0.5 EGP).
  static double payFee(PayMethod m, double price) {
    if (price <= 0) return 0;
    double fee;
    switch (m) {
      case PayMethod.card:
        fee = 0; // most stores add nothing for cards
      case PayMethod.wallet:
        fee = math.min(
          15,
          math.max(1, price * 0.01),
        ); // Vodafone Cash: about 1%
      case PayMethod.instapay:
        fee = math.min(
          20,
          math.max(0.5, price * 0.001),
        ); // InstaPay: 0.1%, min 0.5, max 20
      case PayMethod.fawry:
        fee = 5; // Fawry outlet: small flat fee
      case PayMethod.installments:
        // shortcut: flat ~5% admin fee (typical ValU / bank plan); real plans vary by months and bank.
        fee = price * 0.05;
    }
    return (fee * 2).roundToDouble() / 2;
  }

  /// Accepted methods -> fee the buyer pays on an order of [price].
  static Map<PayMethod, double> fees(String store, [double price = 0]) => {
    for (final m in accepts[store] ?? PayMethod.values) m: payFee(m, price),
  };
}

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final inter = a.intersection(b).length;
  return inter / (a.length + b.length - inter);
}

/// Product matching: merges listings of the same item across stores.
class ProductMatcher {
  static Offer _toOffer(Listing l) {
    final instant = StoreProfile.isInstant(l.category);
    return Offer(
      store: l.store,
      base: l.price,
      title: l.title,
      url: l.url,
      inStock: l.inStock,
      imageUrl: l.imageUrl,
      oldPrice: l.oldPrice,
      verified: StoreProfile.isVerified(l.store),
      delivery: instant ? 'Instant code' : 'Standard delivery',
      deliveryRank: instant ? 0 : 3,
      shipping: StoreProfile.delivery(l.store, l.category, l.price),
      fees: StoreProfile.fees(l.store, l.price),
    );
  }

  static List<Product> group(
    List<Listing> ls,
    Map<String, List<double>> histories,
  ) {
    final groups = <String, List<Listing>>{};
    final names = <String, String>{};
    final tokenSets = <String, Set<String>>{};
    final byToken = <String, List<String>>{};
    for (final l in ls) {
      if (!l.sellable) continue; // out of stock: never shown
      final mk = Classifier.modelKey(l.category, l.title);
      String id;
      if (mk != null) {
        id = '${l.category}|$mk';
        names[id] = mk;
      } else {
        final toks = Classifier.normTokens(l.title).toSet();
        id = '${l.category}|${(toks.toList()..sort()).join(' ')}';
        if (!tokenSets.containsKey(id)) {
          // only compare with products that share one of this title's 3 longest words
          final longest = toks.toList()
            ..sort((a, b) => b.length.compareTo(a.length));
          final cand = <String>{};
          for (final w in longest.take(3)) {
            cand.addAll(byToken['${l.category}|$w'] ?? const <String>[]);
          }
          for (final cid in cand) {
            if (_jaccard(tokenSets[cid]!, toks) >= 0.8) {
              id = cid;
              break;
            }
          }
        }
        if (!tokenSets.containsKey(id)) {
          tokenSets[id] = toks;
          for (final w in toks) {
            byToken.putIfAbsent('${l.category}|$w', () => []).add(id);
          }
        }
      }
      groups.putIfAbsent(id, () => []).add(l);
    }
    final out = <Product>[];
    groups.forEach((id, items) {
      final titles = items.map((e) => e.title).toList()
        ..sort((a, b) => a.length.compareTo(b.length));
      out.add(
        Product(
          id: id,
          name: names[id] ?? titles.first,
          category: items.first.category,
          offers: items.map(_toOffer).toList(),
          aliases: titles.toSet().take(12).toList(),
          history: List<double>.from(histories[id] ?? const <double>[]),
          imageUrl: items
              .map((e) => e.imageUrl)
              .firstWhere((u) => u != null, orElse: () => null),
        ),
      );
    });
    out.sort((a, b) {
      final c = a.category.compareTo(b.category);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return out;
  }
}

// ===========================================================================
// FILTERS AND SORTING (one place, so the list, the counts and Deals always agree)
// ===========================================================================
enum SortBy { match, low, high, newest, discount }

/// Immutable filter state. An offer passes only if it is in stock AND accepts the payment method
/// AND matches the store / trust / discount / price-range choices.
class Filters {
  final Set<String> cats; // categories (empty = all)
  final PayMethod method;
  final double? minPrice, maxPrice; // on the FINAL total for [method]
  final Set<String> stores; // empty = any store
  final bool verifiedOnly, discountedOnly;

  const Filters({
    this.cats = const {},
    this.method = PayMethod.card,
    this.minPrice,
    this.maxPrice,
    this.stores = const {},
    this.verifiedOnly = false,
    this.discountedOnly = false,
  });

  Filters copyWith({
    Set<String>? cats,
    PayMethod? method,
    Set<String>? stores,
    bool? verifiedOnly,
    bool? discountedOnly,
  }) => Filters(
    cats: cats ?? this.cats,
    method: method ?? this.method,
    minPrice: minPrice,
    maxPrice: maxPrice,
    stores: stores ?? this.stores,
    verifiedOnly: verifiedOnly ?? this.verifiedOnly,
    discountedOnly: discountedOnly ?? this.discountedOnly,
  );

  Filters withPrice(double? lo, double? hi) => Filters(
    cats: cats,
    method: method,
    minPrice: lo,
    maxPrice: hi,
    stores: stores,
    verifiedOnly: verifiedOnly,
    discountedOnly: discountedOnly,
  );

  /// Everything except category and payment method back to default.
  Filters cleared() => Filters(cats: cats, method: method);

  bool get hasPrice => minPrice != null || maxPrice != null;

  /// Number of advanced filters in use (the badge on the Filters button).
  int get activeCount =>
      (hasPrice ? 1 : 0) +
      (stores.isEmpty ? 0 : 1) +
      (verifiedOnly ? 1 : 0) +
      (discountedOnly ? 1 : 0);

  bool allows(Offer o) {
    if (!o.inStock || !o.accepts(method)) return false;
    if (stores.isNotEmpty && !stores.contains(o.store)) return false;
    if (verifiedOnly && !o.verified) return false;
    if (discountedOnly && o.off <= 0) return false;
    final t = o.total(method);
    if (minPrice != null && t < minPrice!) return false;
    if (maxPrice != null && t > maxPrice!) return false;
    return true;
  }

  String get key =>
      '${cats.toList()..sort()}|${method.index}|$minPrice|$maxPrice|${stores.toList()..sort()}|$verifiedOnly|$discountedOnly';
}

/// A product seen through the current filters: only the offers that pass, with the cheapest one.
class ProductView {
  final Product product;
  final Offer best; // cheapest passing offer by final total
  final double total; // best.total(method)
  final int offerCount; // passing offers
  final int maxOff; // biggest discount among passing offers, percent
  final double
  spread; // how much cheaper the best offer is than the dearest passing one
  const ProductView(
    this.product,
    this.best,
    this.total,
    this.offerCount,
    this.maxOff,
    this.spread,
  );
}

class ProductFilter {
  static ProductView? view(Product p, Filters f) {
    Offer? best;
    double? worst;
    var n = 0, off = 0;
    for (final o in p.offers) {
      if (!f.allows(o)) continue;
      n++;
      final tot = o.total(f.method);
      if (worst == null || tot > worst) worst = tot;
      if (o.off > off) off = o.off;
      if (best == null || PriceEngine.compare(o, best, f.method) < 0) best = o;
    }
    return best == null
        ? null
        : ProductView(
            p,
            best,
            best.total(f.method),
            n,
            off,
            (worst ?? 0) - best.total(f.method),
          );
  }

  /// Products that have at least one passing offer. Category is applied by [inCats] so the section
  /// counts can be computed from the same list.
  static List<ProductView> apply(Iterable<Product> src, Filters f) {
    final out = <ProductView>[];
    for (final p in src) {
      final v = view(p, f);
      if (v != null) out.add(v);
    }
    return out;
  }

  static List<ProductView> inCats(List<ProductView> v, Set<String> cats) =>
      cats.isEmpty
      ? v
      : v.where((e) => cats.contains(e.product.category)).toList();

  static void sort(List<ProductView> v, SortBy s) {
    int byName(ProductView a, ProductView b) =>
        a.product.name.compareTo(b.product.name);
    switch (s) {
      case SortBy.match:
        break; // keep the search order
      case SortBy.low:
        v.sort(
          (a, b) =>
              a.total != b.total ? a.total.compareTo(b.total) : byName(a, b),
        );
      case SortBy.high:
        v.sort(
          (a, b) =>
              a.total != b.total ? b.total.compareTo(a.total) : byName(a, b),
        );
      case SortBy.newest:
        v.sort(
          (a, b) => a.product.added != b.product.added
              ? b.product.added.compareTo(a.product.added)
              : byName(a, b),
        );
      case SortBy.discount:
        v.sort(
          (a, b) => a.maxOff != b.maxOff
              ? b.maxOff.compareTo(a.maxOff)
              : byName(a, b),
        );
    }
  }
}

/// Egyptian mobile numbers: 010 / 011 / 012 / 015 + 8 digits, with or without +20 / 0020.
bool isValidEgPhone(String input) {
  var d = input.replaceAll(RegExp(r'[\s\-()]'), '');
  if (d.startsWith('+20')) {
    d = '0${d.substring(3)}';
  } else if (d.startsWith('0020')) {
    d = '0${d.substring(4)}';
  }
  return RegExp(r'^01[0125]\d{8}$').hasMatch(d);
}

/// "sigma-computer.com" or " https://Shop.Example/ " -> "https://shop.example"
/// (null when the text is not a website address). Used by "Add a store".
String? normalizeStoreUrl(String input) {
  var s = input.trim();
  if (s.isEmpty || s.contains(RegExp(r'\s'))) return null;
  if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'https://$s';
  final u = Uri.tryParse(s);
  if (u == null ||
      !u.hasAuthority ||
      !u.host.contains('.') ||
      u.host.endsWith('.'))
    return null;
  final path = u.path.endsWith('/')
      ? u.path.substring(0, u.path.length - 1)
      : u.path;
  return '${u.scheme}://${u.host.toLowerCase()}$path';
}
