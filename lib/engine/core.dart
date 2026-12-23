// Models, search engine, price engine, product matching and filters.
// Pure Dart (no Flutter), so everything here is unit-testable.
// RULE: an out-of-stock offer never reaches the user (a "coming soon" one is shown as that,
// without a price, and can never be bought, counted or put in a build). It is dropped when listings are matched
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
  final bool
  stockKnown; // the store said so; false = it only did not say "sold out"
  final String? imageUrl;
  final double? oldPrice; // price before the discount, when the store shows one
  final int? at; // when this price was read (epoch ms)

  /// Announced but not on sale yet. Never in stock and without a price ([base] is 0).
  final bool comingSoon;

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
    this.stockKnown = true,
    this.imageUrl,
    this.oldPrice,
    this.at,
    this.comingSoon = false,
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

  /// No store sells it yet, but at least one says it is coming.
  bool get comingSoon => !hasStock && offers.any((o) => o.comingSoon);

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
          tokens(
            '${p.name} ${p.category} ${p.aliases.join(' ')} '
            '${_also[p.category] ?? ''}',
          ).toSet().toList(),
      ] {
    for (final words in _tok) {
      _words.addAll(words);
    }
  }

  // Other words people use for a whole category.
  static const _also = {
    'Phones': 'smartphone mobile cellphone موبايل موبيل هاتف تليفون',
    'Gift cards': 'voucher code كارت هدية',
  };

  /// Every word in the catalog. A word that is in it was not mistyped.
  final Set<String> _words = {};

  static final RegExp _junk = RegExp(r'[^a-z0-9\u0600-\u06FF\s]');

  // "256 GB" and "DDR 5" are one word each, however the store or the user spaces them.
  static final RegExp _unit = RegExp(r'\b(\d+) +(gb|tb|mhz|hz|w)\b');
  static final RegExp _ddrGap = RegExp(r'\bddr +([2-5])\b');

  static List<String> tokens(String s) =>
      Classifier.latin(s)
          .toLowerCase()
          .replaceAll(_junk, ' ')
          .replaceAllMapped(_unit, (m) => '${m[1]}${m[2]}')
          .replaceAllMapped(_ddrGap, (m) => 'ddr${m[1]}')
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();

  // What kind of thing the words ask for. First match wins, so a laptop with an RTX card
  // is a laptop, and "cpu cooler" is a cooler.
  static final List<(RegExp, String)> _wants = [
    (RegExp(r'so-?dimm|laptop (ram|memory)|رام (لاب|لابتوب)'), 'RAM'),
    (
      RegExp(
        r'laptop|notebook|macbook|لابتوب|لاب توب|thinkpad|ideapad|legion|\bloq\b|vivobook|zenbook|victus|\bomen\b',
      ),
      'Laptops',
    ),
    (
      RegExp(
        r'gaming pc|prebuilt|pre-built|mini pc|desktop pc|workstation|تجميعة',
      ),
      'Prebuilt PCs',
    ),
    (RegExp(r'monitor|شاشة (كمبيوتر|جيمنج)'), 'Monitors'),
    (RegExp(r'\btvs?\b|television|تلفزيون|شاشة سمارت'), 'TVs'),
    (
      RegExp(
        r'motherboard|mainboard|\bmobo\b|مازر ?بورد|ماذربورد|\b[abhxz][3-9]\d0[a-z]{0,2}\b|\b(trx[45]0|wrx[89]0|x399)\b',
      ),
      'Motherboard',
    ),
    (RegExp(r'power supply|\bpsu\b|باور|\b\d{3,4} ?w\b'), 'PSU'),
    (RegExp(r'cooler|\baio\b|مبرد|تبريد'), 'Cooler'),
    (RegExp(r'\bcase\b|chassis|كيس'), 'Case'),
    (RegExp(r'steam deck|ستيم ديك'), 'Prebuilt PCs'),
    // "steam" alone means the game shop: its cards first, then the Steam Deck.
    (
      RegExp(
        r'\bsteam\b|ستيم|gift ?cards?|voucher|\bpsn\b|itunes|google play|roblox|\bcodes?\b|بطاق[ةه]|كارت (هدايا|شحن)',
      ),
      'Gift cards',
    ),
    (
      RegExp(
        r'smart ?phone|\bmobiles?\b|\biphone\b|galaxy [asz]\d|\bredmi\b|\boppo\b|\brealme\b|موبايل|هاتف|[اآأ]يفون',
      ),
      'Phones',
    ),
  ];
  static final List<(RegExp, String)> _parts = [
    (
      RegExp(
        r'\b(rtx|gtx|rx) ?\d{3,4}|\barc [ab]\d{3}|\bgpu\b|graphics card|كارت شاشة',
      ),
      'GPU',
    ),
    (
      RegExp(
        r'\bcpu\b|processor|ryzen|threadripper|\b(core )?i[3579]\b|core ultra|بروسيسور|معالج',
      ),
      'CPU',
    ),
    (RegExp(r'\bssd\b|\bnvme\b|\bhdd\b|\bm\.2\b|هارد'), 'Storage'),
    (RegExp(r'\bram\b|\bddr ?[2-5]\b|\brams\b|رام'), 'RAM'),
  ];

  /// The category a query asks for, or null when it names none, or two different
  /// parts ("ryzen 7 rtx 4060" is a whole PC as much as a card).
  static String? wantedCategory(String query) {
    final q = query.toLowerCase();
    for (final (re, cat) in _wants) {
      if (re.hasMatch(q)) return cat;
    }
    final hit = {
      for (final (re, cat) in _parts)
        if (re.hasMatch(q)) cat,
    };
    return hit.length == 1 ? hit.first : null;
  }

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

  static double _match(String q, String t, bool typo) {
    if (q == t) return 1;
    if (t.startsWith(q)) return 0.85;
    if (q.length >= 3 && t.contains(q)) return 0.6;
    if (typo &&
        q.length >= 4 &&
        (q.length - t.length).abs() <= 2 &&
        _lev(q, t) <= (q.length >= 8 ? 2 : 1))
      return 0.7;
    return 0;
  }

  List<Product> search(String query) {
    final qs = tokens(query);
    if (qs.isEmpty) return List.of(catalog);
    final want = wantedCategory(query);
    // "steam" is one letter from "stream", but it is a word of its own: only a word the
    // catalog has never seen may be a slip of the finger.
    final typo = [for (final q in qs) !_words.contains(q) && q != 'steam'];
    final appliance = Classifier.isAppliance(query);
    final deck = want == 'Gift cards' && qs.contains('steam');
    final scored = <(int, double)>[];
    for (var i = 0; i < catalog.length; i++) {
      final pts = _tok[i];
      var total = 0.0;
      var ok = true;
      for (final (n, q) in qs.indexed) {
        var best = 0.0;
        for (final t in pts) {
          final m = _match(q, t, typo[n]);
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
      if (!ok) continue;
      // A laptop that lists "256GB DDR5" matches every word too, so words alone cannot
      // tell it from the memory kit. The kind of product asked for decides.
      var kind = want != null && catalog[i].category == want ? 1.0 : 0.0;
      if (deck && pts.contains('deck') && pts.contains('steam')) kind = 0.5;
      // Steam's own cards before a game that is only sold for Steam.
      if (deck && catalog[i].name.toLowerCase().startsWith('steam ')) {
        kind += 0.1;
      }
      // The app sells no appliances, but one that slipped in never leads a tech search.
      if (!appliance && Classifier.isAppliance(catalog[i].name)) kind -= 2;
      scored.add((i, total / qs.length + kind));
    }
    // Equal scores keep the catalog's order, so the list does not shuffle while typing.
    scored.sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final s in scored) catalog[s.$1]];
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

  /// True when the store stated its stock. False when it said nothing either way:
  /// the item is still listed, but the app must not call it confirmed.
  final bool stockKnown;
  final String? imageUrl;
  final double? oldPrice;

  /// "Coming soon", "Pre-order", "سيصل قريباً": the store shows it but cannot hand it
  /// over yet. Its price is a placeholder, so [price] is always 0 for these.
  final bool comingSoon;

  /// When this price was read (epoch ms, null = the store's cache time). An offer carried
  /// over from an older sync keeps its own age, so it still expires.
  final int? at;
  const Listing({
    required this.feed,
    required this.store,
    required this.title,
    required this.url,
    required this.category,
    required this.price,
    this.inStock = true,
    this.stockKnown = true,
    this.imageUrl,
    this.oldPrice,
    this.comingSoon = false,
    this.at,
  });

  Listing copyWith({
    String? url,
    String? title,
    String? category,
    bool? stockKnown,
    String? imageUrl,
    int? at,
  }) => Listing(
    feed: feed,
    store: store,
    title: title ?? this.title,
    url: url ?? this.url,
    category: category ?? this.category,
    price: price,
    inStock: inStock,
    stockKnown: stockKnown ?? this.stockKnown,
    imageUrl: imageUrl ?? this.imageUrl,
    oldPrice: oldPrice,
    comingSoon: comingSoon,
    at: at ?? this.at,
  );

  /// The same listing with this photo (null = none).
  Listing withPhoto(String? image) => Listing(
    feed: feed,
    store: store,
    title: title,
    url: url,
    category: category,
    price: price,
    inStock: inStock,
    stockKnown: stockKnown,
    imageUrl: image,
    oldPrice: oldPrice,
    comingSoon: comingSoon,
    at: at,
  );

  /// Only in-stock listings with a real price may ever be sold to the user.
  bool get sellable => inStock && !comingSoon && price >= 5;

  /// Worth keeping: for sale now, or announced as coming soon.
  bool get shown => sellable || comingSoon;

  Map<String, dynamic> toJson() => {
    'feed': feed,
    'store': store,
    'title': title,
    'url': url,
    'category': category,
    'price': price,
    'inStock': inStock,
    'stockKnown': stockKnown,
    'imageUrl': imageUrl,
    'oldPrice': oldPrice,
    if (comingSoon) 'soon': true,
    if (at != null) 'at': at,
  };

  factory Listing.fromJson(Map<String, dynamic> j) => Listing(
    feed: j['feed'] as String,
    store: j['store'] as String,
    title: j['title'] as String,
    url: j['url'] as String,
    category: j['category'] as String,
    price: (j['price'] as num).toDouble(),
    inStock: j['inStock'] as bool? ?? true,
    stockKnown: j['stockKnown'] as bool? ?? false,
    imageUrl: j['imageUrl'] as String?,
    oldPrice: (j['oldPrice'] as num?)?.toDouble(),
    comingSoon: j['soon'] == true,
    at: (j['at'] as num?)?.toInt(),
  );
}

/// Decides what a listing is (GPU, CPU, RAM, Gift cards, Top-ups, Recharge)
/// and builds a model key so the same product from different stores is merged.
class Classifier {
  static final _gpu = RegExp(
    r'\b(rtx|gtx|rx|arc(?=\s?-?[ab]))\s?-?([ab]?\d{3,4})\s?(ti\s?super|ti|super|xtx|xt|gre)?\b',
    caseSensitive: false,
  );
  static final _ryzen = RegExp(
    r'ryzen\s?([3579])\s?-?(\d{4,5}[a-z0-9]*)',
    caseSensitive: false,
  );
  static final _core = RegExp(
    r'\b(?:core\s?)?(i[3579])\s?-?\s?(\d{4,5}[a-z]*)',
    caseSensitive: false,
  );
  static final _ultra = RegExp(
    r'ultra\s?([3579])\s?-?(\d{3}[a-z]*)',
    caseSensitive: false,
  );
  // Threadripper has no "3/5/7/9" after the name: "Threadripper 7960X", "Threadripper PRO
  // 7995WX". A round number (7000) is a series, written on boards and coolers.
  static final _threadripper = RegExp(
    r'threadripper\s*(?:pro)?\s*-?((?!\d000)\d{4}w?x)\b',
    caseSensitive: false,
  );
  static final _ddr = RegExp(r'ddr\s?([345])', caseSensitive: false);
  static final _kit = RegExp(
    r'(\d)\s?x\s?(\d{1,3})\s?gb',
    caseSensitive: false,
  );
  static final _kitAfter = RegExp(
    r'(\d{1,3})\s?gb\s?[x×*]\s?(\d)\b',
    caseSensitive: false,
  ); // "16GB x 2"
  // Not the "5Gb" of "2.5Gb LAN".
  static final _gb = RegExp(r'(?<![\d.])(\d{1,3})\s?gb', caseSensitive: false);
  // Chips sold with different memory sizes: the size is part of the product.
  static const _memoryMatters = {
    '3050', '3060', '3080', '4060 TI', '5060 TI', '9060 XT', //
    '1060', '570', '580', 'A770',
  };
  static final _gpuMem = RegExp(r'\b(\d{1,2})\s?gb?\b', caseSensitive: false);
  static final _ramSpeed = RegExp(
    r'\b(2133|2400|2666|2933|3000|3200|3600|3733|3800|4000|4266|4400|4800|5200|5600|6000|6200|6400|6600|6800|7200|7600|8000|8200|8400)\s?(?:mhz|mt/?s|mt)?\b',
    caseSensitive: false,
  );
  static final _laptopRam = RegExp(
    r'so-?dimm|(laptop|notebook|لابتوب|لاب توب)\s+(ram|memory)\b|(\bram|\bmemory|رام)\s+(for\s+)?(laptop|notebook|لابتوب|لاب توب)',
  );

  /// Laptop memory (SODIMM): never fits a desktop board.
  static bool isLaptopRam(String title) =>
      _laptopRam.hasMatch(title.toLowerCase());

  /// Registered (server) memory: only workstation and server boards start with it.
  static bool registeredRam(String title) =>
      RegExp(r'\br-?dimm\b|\bregistered\b').hasMatch(title.toLowerCase());
  static final _notPart = RegExp(
    r'monitor|\bcase\b|ssd|nvme|keyboard|mouse|headset|controller',
  );
  static final _acc = RegExp(
    r'\b(bag|bags|sleeve|backpack|stand|cooling pad|cooler pad|charger|adapter|skin|sticker|battery|screen protector|riser|dock|dongle|cable|mouse ?pad|keyboard cover|cover|holder|lock|case|mount|bracket|remote|tv box)\b',
  );
  static final _laptop = RegExp(
    r'laptop|notebook|لابتوب|لاب توب|macbook|thinkpad|ideapad|zenbook|vivobook|inspiron|latitude|pavilion|aspire|helios|legion|omen|victus|nitro v ?1[4-7]|\bloq\b|rog (zephyrus|strix (g|scar) ?\d)|tuf gaming [af]\d\d\b',
  );
  static final _strongPrebuilt = RegExp(
    r'gaming.?pc|gaming computer|prebuilt|pre-built|all.in.one|mini pc|pc bundle|ready.?pc|custom build|workstation',
  );
  static final _prebuilt = RegExp(r'desktop');
  static final _cpuLoose = RegExp(
    r'\b(r[3579]\s?\d{4}|i[3579][- ]?\d{4,5}|core i[3579]|ryzen|threadripper)',
  );
  static final _psu = RegExp(r'\b\d{3,4}\s?w\b|psu|power supply');
  static final _mobo = RegExp(
    r'\b[abhxz][3-9]\d0[a-z]?\b|\b(trx[45]0|wrx[89]0|x399)\b',
  );
  static final _storage = RegExp(r'ssd|nvme|m\.2|hdd|\b\d\s?tb\b');
  static final _ramWord = RegExp(r'\bram\b|ddr\s?[345]');
  static final _recharge = RegExp(
    r'recharge|mobile credit|vodafone|orange|etisalat|\bwe\b|telecom|كارت شحن|شحن رصيد|فودافون|اورانج|أورانج|اتصالات',
  );
  static final _topup = RegExp(
    r'pubg|\buc\b|free fire|diamonds?|mobile legends|call of duty|codm|cod points|valorant|genshin|top.?up|royale pass|robux|coins',
  );
  static final _gift = RegExp(
    r'gift ?card|playstation|psn|xbox|google play|itunes|netflix|spotify|discord|nitro|razer|roblox|fortnite|nintendo|eshop|بطاقة|هدايا|voucher',
  );
  // Names that are on cleaners, watches and speakers too: a card only when the title
  // also says so, with a word or an amount of money.
  static final _brandCredit = RegExp(r'\bsteam\b|\bapple\b|\bamazon\b|ستيم');
  static final _isCode = RegExp(
    r'\b(gift|cards?|wallet|codes?|vouchers?|keys?|credit|balance|digital|global|region|egypt|usa?|uk|uae|ksa|turkey|usd|egp|eur|gbp|sar|aed|tl|try|le)\b|\d ?(usd|egp|eur|gbp|sar|aed|tl|try|le)\b|[\$€£]|رصيد|كود|بطاقة|كارت|هدايا|جنيه|دولار',
  );

  static final _monitor = RegExp(
    r'monitor|gaming display|شاشة (كمبيوتر|جيمنج|ألعاب|منحنية)',
  );
  static final _tv = RegExp(
    r'\btvs?\b|television|تلفزيون|تليفزيون|تلفاز|\bqled\b|mini.?led|\bwebos\b|شاشة (سمارت|ذكية)',
  );
  static final _lap = RegExp(r'laptop|notebook|لابتوب|لاب توب');

  /// Mobile CPU model numbers: only ever sold inside a laptop (i7-1255U, i5-13420H, Ryzen 7 7840HS, N305).
  static final _mobileCpu = RegExp(
    r'\bi[3579][- ]?\d{4,5}(u|h|hx|hs|hk|p|g[1-7])\b|ryzen\s?[3579]\s?-?\d{4}(u|h|hs|hx)\b|\bcore\s?(i3[- ])?n\d{3}\b|\bn[12]00\b|ultra\s?[3579]\s?-?\d{3}(u|v|hx?)\b|\bcore\s?[3579]\s?-?\d{3}u\b|apple m[1-4]\b',
  );

  /// Laptop lines whose titles often skip the word "laptop". Only counted next to a CPU or a screen size,
  /// because some names (Nitro, Predator) are also monitors or RAM.
  static final _laptopLine = RegExp(
    r'vostro|katana|cyborg|\bsword\b|\bbravo\b|\bstealth\b|\braider\b|\bgf63\b|\bmodern 1[45]\b|prestige|\bswift\b|nitro (v|5|16|17)\b|predator helios|expertbook|probook|elitebook|zbook|\byoga\b|\bxps\b|precision \d|galaxy book|surface (laptop|pro)|chromebook|\bg5 m|\bg6 k|aorus 1[5-7]|\bflow x|\bdragonfly\b|envy x?360|spectre|omnibook',
  );
  static final _screenSize = RegExp(r'\b1[1-8](\.\d)?\s?("|inch|in\b|”)');

  /// Office/branded desktops: full systems, never a single part.
  static final _systemLine = RegExp(
    r'optiplex|thinkcentre|prodesk|elitedesk|\bimac\b|mac mini|mac studio|vostro .*tower|veriton',
  );
  static final _screenAcc = RegExp(
    r'\b(monitor arm|tv stand|monitor stand|wall mount|bracket|remote|protector|cover|cleaner|cable|riser|tv box|stick|dongle|desk|shelf|bag)\b|\barm\b',
  );

  static final _extraScreen = RegExp(r'(screen|monitor) extender');
  // The TV's own remote, not one sold alone.
  static final _ownRemote = RegExp(
    r'\b(magic|smart|voice|with|lighting) remote\b',
  );

  // Things that only share a page with computers and screens.
  static final _otherThing = RegExp(
    r'printer|inkjet|laser ?jet|ecotank|\bink\b|toner|cartridge|scanner|stabilizer|time attendance|\bups\b|(wall|garden|ceiling|bluetooth|party) speaker|sound ?bar|audio management|cooling (stand|pad)|projector|\bgta\b|طابعة|حبر|مثبت جهد|بروجيكتور|جهاز عرض',
  );
  static final _controls = RegExp(
    r'\bmouse\b|keyboard|controller|headset|وحدة تحكم|يد تحكم|ماوس|فأرة|لوحة مفاتيح|سماعة|مزود طاقة',
  );
  static final _computerSign = RegExp(
    r'core|ryzen|intel|\bamd\b|\d\s?gb\b|\bpc\b|desktop|tower|inch|\d\s?hz\b',
  );
  static final _screenArm = RegExp(
    r'monitor (arm|mount|stand|desk mount)|desk mount|mount stand|gas (strut|spring)',
  );
  static final _tvBox = RegExp(
    r'tv (box|stick)|chromecast|كروم كاست|تي في (بوكس|ستيك)|(أبل|ابل|آبل) تي في|fire ?stick',
  );

  static const _pageOnly = {'Laptops', 'Prebuilt PCs', 'Monitors', 'TVs'};

  /// The category a listing is shown under: [given] is what the store's page said. Null
  /// when it is something this app does not sell (a printer on the laptops page).
  static String? settle(String title, String given) {
    final own = category(title);
    if (own == given) return given;
    if (own != null && _titleOnly.contains(own) && !_soldByPage(own))
      return own;
    if (own != null && _pageOnly.contains(own)) {
      // A computer or a screen: the title knows better, except which kind of computer
      // when it does not say desktop.
      if (given == 'Laptops' && own == 'Prebuilt PCs') {
        return _deskPc.hasMatch(norm(title)) ? own : given;
      }
      if (given == 'Prebuilt PCs' && own == 'Laptops') {
        final t = norm(title);
        return _deskPc.hasMatch(t) && !_lap.hasMatch(t) ? given : own;
      }
      return own;
    }
    if (!_pageOnly.contains(given)) return given;
    final t = norm(title);
    if (_otherThing.hasMatch(t) ||
        (_controls.hasMatch(t) && !_computerSign.hasMatch(t)) ||
        (given == 'Monitors' && _screenArm.hasMatch(t)) ||
        (given == 'TVs' && _tvBox.hasMatch(t))) {
      return null;
    }
    return given;
  }

  static bool _soldByPage(String c) =>
      c == 'Gift cards' || c == 'Top-ups' || c == 'Recharge';

  static bool isAccessory(String title) => _acc.hasMatch(title.toLowerCase());

  // PC-builder parts. Checked before the accessory filter, which treats "case"/"cooler pad" as accessories.
  static final _psuWord = RegExp(
    r'power supply|مزود طاقة|\bpsu\b|80\s?\+|80 plus|باور سبلاي|باور سبلى',
  );
  static final _coolerWord = RegExp(
    r'cpu cooler|air cooler|liquid cool|\baio\b|water cool|tower cooler|\d{3}\s?mm (aio|liquid|radiator)|مبرد (معالج|بروسيسور)|تبريد مائي',
  );
  static final _caseWord = RegExp(
    r'\b(pc|atx|tower|gaming|mid|full|mini|micro)[ -]?(case|chassis)\b|\bchassis\b|\bcase\b.*\b(atx|tower|itx)\b|\bmasterbox\b|كيسة|كيس (جيمنج|كمبيوتر)',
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
  static final _notCooler = RegExp(
    r'\bpad\b|laptop|back ?plate|\bmotherboards\b|graphics cards',
  );
  static final _notCase = RegExp(r'phone|carry|\bbag\b|case fan|airpods');
  static final _notDrive = RegExp(
    r'external|portable|\busb\b|flash|enclosure|card reader|caddy',
  );

  static final _appliance = RegExp(
    r'food processor|blender|\bmixer\b|kettle|vacuum|\biron(ing)?\b|microwave|air ?fryer|shaver|trimmer|toaster|juicer|coffee (maker|machine)|espresso|refrigerator|fridge|freezer|washing machine|dish ?washer|water heater|space heater|fan heater|hair (dryer|straightener)|\bgrill\b|\boven\b|cooker|chopper|\bgrinder\b|sandwich maker|\bdryers?\b|washer.?dryer|garment|steamer|\bsteam (cleaner|mop|station|generator|inhaler|wash|washer|engine|oven|press|brush|sterili[sz]er)|(top|front) load|cookware|sauce ?pan|frying pan|\bstove\b|\bhob\b|humidifier|dehumidifier|air conditioner|water dispenser|deep fryer|waffle|popcorn|خلاط|كبة|غلاية|مكنسة|مكانس|مكواة|ميكروويف|قلاية|ماكينة حلاقة|محضر طعام|ثلاجة|غسالة|غسالات|سخان|مفرمة|بالبخار|مجفف|نشافة|بوتاجاز|تكييف|ديب فريزر|دفاية',
  );
  // "Steam 2400W", "Steam 1.5L", "Steam 10KG": it boils water.
  static final _hotSteam = RegExp(
    r'\bsteam\b(?! ?deck).*\b\d[\d.]*\s?(w|watts?|l|liters?|litres?|ml|kgs?|bar)\b|\b\d[\d.]*\s?(w|watts?|kgs?|bar)\b.*\bsteam\b(?! ?deck)',
  );

  /// A cleaner, dryer, iron or kitchen machine: not something this app compares, and never
  /// the answer to a search for a game, a card or a computer.
  static bool isAppliance(String title) {
    final t = title.toLowerCase();
    return _appliance.hasMatch(t) || _hotSteam.hasMatch(t);
  }

  // "Monitor" that is not a screen: medical, baby, audio and home sensors.
  static final _notScreen = RegExp(
    r'blood ?pressure|heart ?rate|glucose|oxygen|pulse oximeter|\bbaby\b|studio monitor|in.?ear monitor|air quality|energy monitor|power monitor|ضغط الدم|قياس الضغط|قياس السكر|نبض|مراقبة الطفل',
  );

  static final _junkTitle = RegExp(
    r'^(add to .*|quick view|product image|image|no image|placeholder|default title|untitled|product|loading\.*|null)$',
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
    'Phones',
  };

  // Clothing, merch and toys sold by game / gift-card shops: never tech.
  static final _merch = RegExp(
    r't-?shirt|\bshirt\b|hoodie|sweatshirt|jacket|\bcap\b|\bhat\b|\bmug\b|poster|keychain|key chain|plush|figure|figurine|\btoy\b|costume|pajama|socks|\bbag\b|backpack|(?<!\b(steam|store|playstation|psn|xbox|nintendo|razer|google) )wallet|sticker|تيشيرت|هودي|ملابس|لعبة اطفال|furniture|sofa|wardrobe|shoe cabinet|coffee table|side table|tv unit|ترابيزة|ترابيزات|جزامة|كنبة|انتريه|سرير|دولاب|غرفة معيشة|غرفة نوم|سفرة',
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
    'Phones': 3000.0,
  };

  static const _digital = {'Gift cards', 'Top-ups', 'Recharge'};

  /// Whether a store listing may be shown at all: real tech, plausible category and price.
  static bool trusted(String title, String category, double price) {
    if (category == 'Electronics')
      return false; // unclassified marketplace item
    // Scraper picked up an image alt or placeholder instead of the product name.
    if (_junkTitle.hasMatch(title.trim().toLowerCase())) return false;
    if (isAppliance(title)) return false;
    if (_merch.hasMatch(title.toLowerCase())) return false;
    if (category == 'Monitors' && _notScreen.hasMatch(title.toLowerCase())) {
      return false;
    }
    if (_digital.contains(category) && _consoleExtra.hasMatch(norm(title))) {
      return false;
    }
    if (price < (_floor[category] ?? 0)) return false;
    if (_titleOnly.contains(category))
      return Classifier.category(title) == category;
    return true;
  }

  // Store titles list everything a board supports (Ryzen 9000, 256GB DDR5, M.2, 2.5Gb LAN),
  // so counting part words is not enough to tell a board from a bundle.
  static final _boardWord = RegExp(
    r'\b(motherboard|mainboard|mobo)\b(?! (sync|rgb|control|header|tray|support))|مازر ?بورد|ماذربورد',
  );
  static final _boardSign = RegExp(
    r'\bam[45]\b|\bstr(5|x4)\b|\blga ?-?\d{4}|\be?-?(m|micro|mini)?-?(atx|itx)\b|\bchipset\b|\bvrm\b|\bdimms?\b|\bd[45]\b|m\.2|\bwi-?fi',
  );
  static final _boardMaker = RegExp(
    r'\b(asus|msi|gigabyte|asrock|biostar|mb|aorus|arktek|colorful|maxsun)\b',
  );
  static final _exactCpu = RegExp(
    r'\b(r[3579][- ]?\d{4}|(core )?i[3579][- ]?\d{4,5}|ryzen [3579]\b|core i[3579]\b)|ultra ?[3579] ?-?\d{3}|threadripper ?(pro)? ?(?!\d000)\d{4}w?x\b',
  );
  static final _wholePc = RegExp(
    r'\bpc build\b|(?<!for )\bgaming pc\b|prebuilt|pre-built|all.in.one|mini pc|pc bundle|تجميعة',
  );
  static final _bundleWord = RegExp(
    r'bundle|combo|باندل|\s\+\s(?!bt\b|bluetooth|\d)|\s\+\s\d{1,3}\s?gb',
  );

  static bool _isBoard(String t) {
    if (_exactCpu.hasMatch(t) || _gpu.hasMatch(t) || _bundleWord.hasMatch(t)) {
      return false;
    }
    if (_lap.hasMatch(t) || _laptop.hasMatch(t) || _wholePc.hasMatch(t)) {
      return false;
    }
    if (_coolerWord.hasMatch(t) || _caseWord.hasMatch(t)) return false;
    if (_boardWord.hasMatch(t)) return true;
    return _mobo.hasMatch(t) &&
        _boardMaker.hasMatch(t) &&
        _boardSign.hasMatch(t);
  }

  /// The product itself, before the list of features: "HYTE Y70 ATX Case — PCIe riser, ..."
  static String _head(String t) => t.split(RegExp(r' [–—|-] |,|\(')).first;

  static final _pcCase = RegExp(r'\b(e-?|m-?|micro-?)?(atx|itx)\b|tower');

  static bool _isCase(String t) =>
      _caseWord.hasMatch(t) &&
      _pcCase.hasMatch(t) &&
      !_notCase.hasMatch(t) &&
      !_partAccessory.hasMatch(_head(t)) &&
      !_exactCpu.hasMatch(t) &&
      !_gpu.hasMatch(t) &&
      !_watts.hasMatch(t) &&
      !RegExp(r'bundle|combo|باندل|\+.*\b(psu|power supply)\b').hasMatch(t);

  static final _psuSize = RegExp(r'power supply|\bpsu\b|\b\d{3,4}\s?w\b');

  /// "Gaming Case with 3 fans and 600W power supply": the case is what you buy, and the
  /// builder must never use it as the power supply.
  static bool _isCaseWithPsu(String title) {
    // The plus of "80+" is a badge, not a second product.
    final t = title.replaceAll(RegExp(r'\b80\s?\+|\+\s?80\b'), '80 ');
    final box = RegExp(r'\b((show)?case|chassis)\b').firstMatch(t);
    final psu = _psuSize.firstMatch(t);
    return box != null &&
        psu != null &&
        box.start < psu.start &&
        (box.start == 0 ||
            box[2] != null ||
            _caseWord.hasMatch(t) ||
            t.contains(' case with ')) &&
        !_notCase.hasMatch(t) &&
        !_partAccessory.hasMatch(t.substring(0, box.end)) &&
        !_exactCpu.hasMatch(t) &&
        !_gpu.hasMatch(t) &&
        !RegExp(r'bundle|combo|باندل|\+.*\b(psu|power supply)\b').hasMatch(t);
  }

  // A whole computer: one memory size next to one drive size.
  static final _ramSize = RegExp(r'\b(4|6|8|12|16|24|32|48|64|96|128)\s?gb\b');
  static final _driveSize = RegExp(
    r'\b(120|128|240|250|256|480|500|512|1000)\s?gb\b|\b[1248]\s?tb\b',
  );
  static final _deskPc = RegExp(
    r'all.in.one|\baio\b|ideacentre|tower pc|desktop tower|pro tower|desktop pc|desktop computer|business desktop|\bsff\b|mac mini|mini pc|gaming pc|gaming desktop|thinkcentre|optiplex|\bomen \d\dl\b',
  );
  static bool _wholeSystem(String t) =>
      _driveSize.hasMatch(t) &&
      _ramSize.hasMatch(t.replaceAll(_driveSize, ' '));

  /// A drive that says which computers it fits: "1TB NVMe, Laptop & Desktop".
  static final _fitsLaptop = RegExp(
    r'(for|&|and|/|with|up to) ?(laptop|notebook)s?|(laptop|notebook)s? ?(&|and|/|or|compatible)',
  );

  static final _oldGpu = RegExp(
    r'graphics? card|كارت شاشة|\bgeforce\b(?! now)|\bquadro\b|\bgt ?(610|710|730|1030)\b',
  );
  static bool _isCard(String t) =>
      _oldGpu.hasMatch(t) &&
      !_acc.hasMatch(t) &&
      !_partAccessory.hasMatch(t) &&
      !_lap.hasMatch(t) &&
      !_laptop.hasMatch(t) &&
      !_exactCpu.hasMatch(t) &&
      !_mobileCpu.hasMatch(t) &&
      !_wholePc.hasMatch(t) &&
      !_deskPc.hasMatch(t) &&
      !_boardWord.hasMatch(t) &&
      !_caseWord.hasMatch(t) &&
      !_coolerWord.hasMatch(t) &&
      !_psuWord.hasMatch(t) &&
      !_ssdWord.hasMatch(t) &&
      !_bundleWord.hasMatch(t) &&
      !_wholeSystem(t);

  static bool _isCooler(String t) =>
      _coolerWord.hasMatch(t) &&
      !_notCooler.hasMatch(t) &&
      !_partAccessory.hasMatch(_head(t)) &&
      !_exactCpu.hasMatch(t) &&
      !_gpu.hasMatch(t) &&
      !_caseWord.hasMatch(t) &&
      !_psuWord.hasMatch(t) &&
      !_wholePc.hasMatch(t) &&
      !_ssdWord.hasMatch(t) &&
      !_bundleWord.hasMatch(t);

  /// A boxed or tray processor, even when the title lists cache, memory support and graphics.
  static bool _isCpu(String t) =>
      _exactCpu.hasMatch(t) &&
      RegExp(r'\bdesktop processor\b|\bprocessor\b|\btray\b').hasMatch(t) &&
      !RegExp(
        r'\d\s?gb\s*(of )?(ram|ddr|memory|ssd|nvme)|\d\s?tb\b|\bssd\b|windows',
      ).hasMatch(t) &&
      !_gpu.hasMatch(t) &&
      !_wholePc.hasMatch(t) &&
      !_systemLine.hasMatch(t) &&
      !_coolerWord.hasMatch(t) &&
      !_bundleWord.hasMatch(t);

  static final _memoryStick = RegExp(
    r'\b(u-?dimm|r-?dimm|registered dimm|memory (kit|module)|desktop (ram|memory))\b',
  );
  static bool _isMemory(String t) =>
      _memoryStick.hasMatch(t) &&
      _ddr.hasMatch(t) &&
      _gb.hasMatch(t) &&
      !_exactCpu.hasMatch(t) &&
      !_gpu.hasMatch(t) &&
      !_storage.hasMatch(t) &&
      !_bundleWord.hasMatch(t);

  // Laptops named without the word: a screen refresh rate next to a drive and a processor.
  static final _refresh = RegExp(r'\b\d{2,3}\s?hz\b');

  // Things that work with a console but are not its gift card.
  static final _hardware = RegExp(
    r'headset|headphone|earbud|سماعة|controller|\bmouse\b|keyboard|microphone|speaker|\bconsole\b|steam deck|dualsense|\bwatch\b|airpods|airtag|\bipad\b|\bpencil\b|homepod|\becho\b|kindle|fire ?tv|يد تحكم|دراع',
  );

  /// Boxes, chargers and covers for a console: the title names PlayStation or Steam, but
  /// there is no credit in it.
  static final _consoleExtra = RegExp(
    r'\bcase\b|\bcover\b|carry(ing)? |storage box|protector|silicone|tempered|charging|\bcharger\b|\bdock(ing)?\b|\bstand\b|\bgrips?\b|\bcable\b|\bshifter\b|racing wheels?|جراب|شاحن',
  );

  /// Lower case, without the marks that split "RTX™ 5090", and with plain hyphens.
  static String norm(String title) => title
      .toLowerCase()
      .replaceAll(RegExp('[™®©]'), '')
      .replaceAll(RegExp('[\u2010\u2011]'), '-')
      .replaceAllMapped(
        RegExp(r'\b(i[3579]) processor (?=\d)'),
        (m) => '${m[1]} ',
      );

  /// Motherboard / PSU / Case / Cooler / Storage, or null when the title is not a standalone part.
  static String? pcPart(String title) {
    final t = norm(title);
    if (_isBoard(t)) return 'Motherboard';
    if (_lap.hasMatch(t) || _laptop.hasMatch(t)) return null;
    if (_isCaseWithPsu(t) || _isCase(t)) return 'Case';
    if (_isCooler(t)) return 'Cooler';
    if (_bundle.hasMatch(t) || _partsCount(t) >= 3)
      return null; // bundles and prebuilt PCs
    // A stated wattage means a real PSU ("850W ... with sleeved cables" is still a PSU).
    if (_partAccessory.hasMatch(t) && !_watts.hasMatch(t)) return null;
    if (_boardWord.hasMatch(t) && !_coolerWord.hasMatch(t))
      return 'Motherboard';
    if (_gpu.hasMatch(t) ||
        _ryzen.hasMatch(t) ||
        _core.hasMatch(t) ||
        _threadripper.hasMatch(t)) {
      return null;
    }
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

  /// A whole computer that a store named after its main part: "Gaming Build 01 (i5 & RTX
  /// 3050)", "Ryzen 7 7800X3D (Christmas #20)", "Creator Ultra 7 270K Build".
  static bool _isBuild(String t) =>
      RegExp(r'\bpc build\b|\bgaming build #?\d|\(christmas #\d+\)')
          .hasMatch(t) ||
      (RegExp(r'\bbuild$').hasMatch(t.trim()) &&
          (_exactCpu.hasMatch(t) || _ultra.hasMatch(t)));

  /// Phone and gift-card words Egyptian stores (and people searching) write in Arabic.
  static const _latin = {
    'ايفون': 'iphone', 'أيفون': 'iphone', 'آيفون': 'iphone', //
    'سامسونج': 'samsung', 'سامسونغ': 'samsung',
    'جالاكسي': 'galaxy', 'جالكسي': 'galaxy', 'جلاكسي': 'galaxy',
    'جلاكسى': 'galaxy', 'جالاكسى': 'galaxy', 'ايتيل': 'itel',
    'شاومي': 'xiaomi', 'شاومى': 'xiaomi', 'ريدمي': 'redmi', 'ريدمى': 'redmi',
    'بوكو': 'poco', 'اوبو': 'oppo', 'أوبو': 'oppo', 'رينو': 'reno',
    'ريلمي': 'realme', 'ريلمى': 'realme', 'انفينكس': 'infinix',
    'إنفينكس': 'infinix', 'تكنو': 'tecno', 'تيكنو': 'tecno',
    'هونر': 'honor', 'هونور': 'honor', 'اونر': 'honor', 'أونر': 'honor',
    'فيفو': 'vivo', 'هواوي': 'huawei', 'هواوى': 'huawei', 'نوفا': 'nova',
    'سبارك': 'spark', 'كامون': 'camon', 'هوت': 'hot', 'سمارت': 'smart',
    'نوت': 'note', 'برو': 'pro', 'ماكس': 'max', 'بلس': 'plus',
    'الترا': 'ultra', 'ألترا': 'ultra', 'جيجابايت': 'gb', 'جيجا': 'gb',
    'تيرابايت': 'tb', 'تيرا': 'tb', 'ستيم': 'steam',
    'انفنكس': 'infinix', 'إنفنكس': 'infinix', 'إنفينيكس': 'infinix',
    'انفينيكس': 'infinix', 'ناثينج': 'nothing', 'ناثنج': 'nothing',
    'موتورولا': 'motorola', 'موتو': 'moto', 'رازر': 'razr', 'جو': 'go',
    'انفنيكس': 'infinix', 'إير': 'air', 'اير': 'air', 'ديو': 'duo',
    'بلاى': 'play', 'بلاي': 'play', 'تشويز': 'choice',
    'لايت': 'lite', 'ماجيك': 'magic', 'فولد': 'fold', 'فليب': 'flip',
  };
  static final _arabic = RegExp('[\u0600-\u06FF]');
  // Invisible marks that hold "5G" the right way round inside an Arabic title.
  static final _direction = RegExp('[\u200E\u200F\u202A-\u202E\u2066-\u2069]');
  static final _arabicWord = RegExp('[\u0621-\u064A]+');

  /// [s] with the Arabic names of phone brands and models in Latin letters, so
  /// "ايفون 16" is the same words as "iPhone 16".
  static String latin(String s) => !_arabic.hasMatch(s)
      ? s
      : s
            .replaceAll(_direction, '')
            .replaceAll(RegExp(r'\s*[،,]\s*'), ' ')
            .replaceAllMapped(
              RegExp('[\u0660-\u0669]'),
              (m) => '${m[0]!.codeUnitAt(0) - 0x660}',
            )
            .replaceAllMapped(_arabicWord, (m) => _latin[m[0]] ?? m[0]!);

  // Every phone line sold here (checked on 2B, B.TECH, Raya and Cairo Sales, 2026-12).
  // Each needs its model number, so "Realme TV" and "Honor Pad" are not phones.
  static final _phoneName = RegExp(
    r'\b(iphone (?:\d{1,2}e?|air|se|duo)'
    r'|(?:galaxy|samsung) [samf]\d{2}s?'
    r'|galaxy (?:note ?\d{2}|z ?(?:fold|flip) ?\d)'
    r'|redmi (?:note )?[a-k]?\d{1,3}[a-z]?'
    r'|poco [a-z]\d{1,3}[a-z]?'
    r'|xiaomi (?:note )?\d{2}[a-z]?'
    r'|oppo (?:reno ?\d{1,2}(?: ?[a-z](?![a-z0-9]))?|a\d{1,3}[a-z]?|find [a-z]\d{1,2})'
    r'|realme (?:note |gt ?)?[a-z]?\d{1,3}[a-z]?'
    r'|infinix note edge'
    r'|infinix (?:hot|note|smart|zero|gt) ?\d{1,3}[a-z]?'
    r'|tecno (?:spark(?: go)?|camon|pova|pop) ?\d{1,3}[a-z]?'
    r'|honor (?:magic ?v?|play|choice [a-z]|x)? ?\d{1,3}[a-z]?'
    r'|vivo [vytx]\d{1,3}[a-z]?'
    r'|moto(?:rola)? (?:moto )?(?:[ge]|edge|razr) ?\d{1,3}'
    r'|nokia [gcx]\d{1,3}'
    r'|huawei (?:nova(?: y)?|pura|mate(?: ?x)?|[py]) ?\d{1,3}[a-z]?'
    r'|pixel \d{1,2}a?'
    r'|oneplus (?:nord )?(?:ce ?)?\d{1,2}[a-z]?'
    r'|nothing (?:phone )?\(?\d[a-z]?\)?'
    r'|hmd (?:skyline|fusion|crest|pulse|aura|arrow|vibe|key)'
    r'|itel (?:vision |city |[asp])?\d{2,3}[a-z]?)'
    r'( ?(?:pro max|pro plus|pro\+|pro|max|plus|\+|mini|ultra|edge|fe|lite|neo|fold|fusion))?(?![a-z0-9])',
  );
  static final _phoneSize = RegExp(
    r'(?<!\d)(32|64|128|256|512)\s?gb?\b|\b([12])\s?tb\b|[/+]\s?(64|128|256|512)\b',
  );
  static final _phoneRam = RegExp(
    r'\b(2|3|4|6|8|12|16|18|24)(?:\s?gb\b|\s?(?:gb?)?\s?[/+]\s?(?:32|64|128|256|512)(?!\d))',
  );
  static final _phoneExtra = RegExp(
    r'\b(cover|case|protector|glass for|compatible|charger|cable|adapter|holder|controller|skin|lens|tablet|tab|pad|watch|buds|earbuds|headphones?|airpods|power ?bank|flash drive|memory card|gimbal|tripod|bumper|strap)\b|جراب|واقي|شاحن|كفر|سماعة|ساعة|تابلت',
  );
  // What comes in the box, or does not: "charger not included", "with case".
  static final _inTheBox = RegExp(
    r'\b(with|without|free|no|\+) (a )?((fast|free|\d+w) )?(charger|adapter|cable|case|cover|protector|buds|earbuds|headphones?)\b|\b(charger|adapter|cable) (is )?not included\b|بدون شاحن|مع شاحن'
    // "+ Free Redmi Buds 8", "with a free gift (25W charger)", "(X-Watch 3)"
    r'|(\+|\bfree\b)[^+|]{0,24}(buds|watch|band|charger|case|cover)\b[^+|]*|with band .*$'
    r'|مع هدي[ةه].*?(?= - |$)|\([^)]*(gift|watch|buds|charger|هدي|ساع[ةه]|سماع|شاحن|باند)[^)]*\)',
  );
  static final _forPhone = RegExp(
    r'\b(for|fits) (the )?(new )?(apple |samsung |xiaomi |motorola |google )?$',
  );
  static final _usedPhone = RegExp(
    r'renewed|refurbished|\bused\b|open box|مستعمل|مجدد',
  );

  // Room for a card, not the phone's own storage: "expandable up to 1TB".
  static final _cardRoom = RegExp(
    r'\b(up to|expandable|micro ?sd)\b[^,|/-]{0,24}\d\s?[tg]b\b',
  );
  static final _saysPhone = RegExp(
    r'\b[45]g\b|smart ?phone|mobile phone|dual[ -]sim|هاتف|موبايل|شريحت',
  );

  /// The title without its extras and the match of the phone's name, or null when it is
  /// not a phone sold on its own.
  static (String, RegExpMatch)? _phoneIn(String title) {
    final t = latin(title);
    final m = _phoneName.firstMatch(t);
    if (m == null || _forPhone.hasMatch(t.substring(0, m.start))) return null;
    final rest = t.replaceAll(_inTheBox, ' ').replaceAll(_cardRoom, ' ');
    // Marketplace titles go on to list the box ("45W charging, USB cable"), so an
    // accessory word counts only near the name and the size.
    final size = _phoneSize.firstMatch(rest);
    final near = math.max(70, (size?.end ?? 0) + 25);
    return _phoneExtra.hasMatch(
          near < rest.length ? rest.substring(0, near) : rest,
        )
        ? null
        : (rest, m);
  }

  /// A phone, even when the store does not say its size ("Moto G85 5G").
  static bool _isPhone(String title) =>
      _phone(title) != null ||
      (_saysPhone.hasMatch(title) && _phoneIn(title) != null);

  /// "iPhone 16 Plus 256GB" for a phone sold on its own, or null. Without a storage size
  /// it may be a cover or a charger, and it cannot be compared with another store's.
  static String? _phone(String title) {
    final found = _phoneIn(title);
    if (found == null) return null;
    final (t, m) = found;
    // "Spark Go 3, 64GB - Black / 128GB / 4GB": the option after the last dash is what
    // this price buys, whatever the name of the page says.
    final option = t.substring(math.max(0, t.lastIndexOf(' - ')));
    final size = _phoneSize.firstMatch(option) ?? _phoneSize.firstMatch(t);
    if (size == null) return null;
    final name = _phoneLabel(m[1]!, m[2] ?? '');
    final gb = size[1] ?? size[3];
    // Galaxy S and Z, iPhone and Pixel come with one memory size per storage size. The
    // rest are sold as 4GB, 6GB and 8GB phones at different prices, and as 4G or 5G.
    final fixed = RegExp(r'^(iphone|pixel|(galaxy|samsung) [sz])')
        .hasMatch(m[1]!);
    final ram = fixed
        ? null
        : (_phoneRam.firstMatch(option) ?? _phoneRam.firstMatch(t))?[1];
    return '$name${!fixed && RegExp(r'\b5g\b').hasMatch(t) ? ' 5G' : ''}'
        ' ${gb == null ? '${size[2]}TB' : '${gb}GB'}'
        '${ram == null || ram == gb ? '' : ' ${ram}GB RAM'}'
        // A renewed phone is a different product at a different price.
        '${_usedPhone.hasMatch(t) ? ' (renewed)' : ''}';
  }

  /// One spelling per model: "OPPO Reno15 F" and "oppo reno 15f" are "OPPO Reno15F".
  static String _phoneLabel(String line, String suffix) {
    // Makers print the letter after the number small or large; one way per brand.
    final small = RegExp(r'^(galaxy|samsung|honor|infinix|vivo)')
        .hasMatch(line);
    final words =
        '${line.replaceAll(RegExp(r'[()]'), '')} '
                '${suffix.trim().replaceAll('+', ' plus')}'
            .replaceFirst('xiaomi note', 'redmi note')
            .replaceFirst('samsung', 'galaxy')
            .replaceFirst('motorola moto', 'moto')
            .replaceFirst('motorola', 'moto')
            .replaceAllMapped(
              RegExp(r'\b(reno|fold|flip) ?(\d+)(?: ([a-z])\b)?'),
              (m) => '${m[1]}${m[2]}${m[3] ?? ''}',
            )
            .replaceAllMapped(
              RegExp(
                r'\b(magic|play|hot|note|smart|zero|gt|go|spark|camon|pova|pop|nova|pura|mate|edge|razr) ?(\d)',
              ),
              (m) => '${m[1]} ${m[2]}',
            )
            .replaceAllMapped(
              RegExp(r'\bmagic ?v ?(\d)'),
              (m) => 'magic v${m[1]}',
            )
            .replaceAllMapped(
              RegExp(r'\b(honor x|moto [ge]|huawei [py]) (\d)'),
              (m) => '${m[1]}${m[2]}',
            )
            .replaceFirst(RegExp(r'\bz(?=fold|flip)'), 'z ')
            .split(RegExp(r'\s+'))
          ..removeWhere((w) => w.isEmpty);
    String word(String w) => switch (w) {
      'iphone' => 'iPhone',
      'se' ||
      'fe' ||
      'gt' ||
      'ce' ||
      'oppo' ||
      'poco' ||
      'hmd' => w.toUpperCase(),
      _ when RegExp(r'^\d+e$').hasMatch(w) => w, // 16e
      _ => switch (RegExp(r'^([a-z]*)(\d+)([a-z]*)$').firstMatch(w)) {
        final m? =>
          (m[1]!.length > 1
                  ? '${m[1]![0].toUpperCase()}${m[1]!.substring(1)}'
                  : m[1]!.toUpperCase()) +
              m[2]! +
              (small ? m[3]! : m[3]!.toUpperCase()),
        null => '${w[0].toUpperCase()}${w.substring(1)}',
      },
    };
    return words.map(word).join(' ');
  }

  /// A handheld gaming PC sold on its own, not its case, dock or memory card.
  static final _steamDeck = RegExp(
    r'\bsteam deck\b(?=.*(\b(64|256|512) ?gb\b|\b[12] ?tb\b|\boled\b|\blcd\b|console|handheld))',
  );
  static final _deckExtra = RegExp(
    r'\b(for|case|cover|dock|docking|charger|protector|skin|bag|grip|stand|ssd|sd card|hub|cable|compatible)\b',
  );

  /// Laptops, Prebuilt PCs, Monitors, TVs, GPU, CPU, RAM, Phones, Gift cards, Top-ups, Recharge (or null).
  static String? category(String title) {
    final t = norm(title);
    if (_isBuild(t)) return 'Prebuilt PCs';
    if (_isPhone(t)) return 'Phones';
    if (_steamDeck.hasMatch(t) && !_deckExtra.hasMatch(t)) {
      return 'Prebuilt PCs';
    }
    if (_laptopRam.hasMatch(t) &&
        _gb.hasMatch(t) &&
        !_cpuLoose.hasMatch(t) &&
        !_gpu.hasMatch(t) &&
        !_storage.hasMatch(t)) {
      return 'RAM';
    }
    if (_isBoard(t)) return 'Motherboard';
    if (_isCard(t)) return 'GPU';
    if (_isMemory(t)) return 'RAM';
    if (_extraScreen.hasMatch(t)) return 'Monitors';
    if (_deskPc.hasMatch(t) && _wholeSystem(t) && !_lap.hasMatch(t)) {
      return 'Prebuilt PCs';
    }
    if (_ssdWord.hasMatch(t) &&
        _capacity.hasMatch(t) &&
        _fitsLaptop.hasMatch(t) &&
        !_notDrive.hasMatch(t) &&
        !_ramWord.hasMatch(t) &&
        !_wholeSystem(t) &&
        !_cpuLoose.hasMatch(t)) {
      return 'Storage';
    }
    // A processor sold together with a board: neither one's price.
    if (_exactCpu.hasMatch(t) &&
        _bundleWord.hasMatch(t) &&
        _partsCount(t) < 3 &&
        (_boardWord.hasMatch(t) || _mobo.hasMatch(t))) {
      return null;
    }
    // Whole laptops and office PCs mention a CPU, a GPU and RAM, so they must be
    // caught before the part checks or they land in the CPU or GPU slot.
    if (!_acc.hasMatch(t) && !_monitor.hasMatch(t)) {
      final hasCpu =
          _cpuLoose.hasMatch(t) ||
          _core.hasMatch(t) ||
          _ryzen.hasMatch(t) ||
          _ultra.hasMatch(t);
      if (_mobileCpu.hasMatch(t) ||
          (_laptopLine.hasMatch(t) && (hasCpu || _screenSize.hasMatch(t)))) {
        return 'Laptops';
      }
      if (_systemLine.hasMatch(t) && (hasCpu || _gb.hasMatch(t))) {
        return 'Prebuilt PCs';
      }
    }
    if (_isCpu(t)) return 'CPU';
    if (_threadripper.hasMatch(t) &&
        _partsCount(t) <= 1 &&
        !_strongPrebuilt.hasMatch(t) &&
        !_coolerWord.hasMatch(t) &&
        !_bundleWord.hasMatch(t)) {
      return 'CPU';
    }
    final part = pcPart(title);
    if (part != null) return part;
    if (!_lap.hasMatch(t) &&
        !_screenAcc.hasMatch(t.replaceAll(_ownRemote, ' '))) {
      if (_monitor.hasMatch(t)) return 'Monitors';
      if (_tv.hasMatch(t)) return 'TVs';
    }
    if (!_acc.hasMatch(t)) {
      if (_laptop.hasMatch(t)) return 'Laptops';
      if (_refresh.hasMatch(t) &&
          _ssdWord.hasMatch(t) &&
          _exactCpu.hasMatch(t) &&
          !_wholePc.hasMatch(t)) {
        return 'Laptops';
      }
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
        if (_ryzen.hasMatch(t) || _core.hasMatch(t) || _ultra.hasMatch(t)) {
          // "15-fd0123, Core i5-1335, 8GB, 512GB" is a computer, not its processor.
          return _wholeSystem(t) ? null : 'CPU';
        }
        if (_ddr.hasMatch(t) && _gb.hasMatch(t)) return 'RAM';
      }
    }
    // A steam cleaner is not Steam credit, and a phone in Orange is not Orange credit.
    if (isAppliance(t) || _phoneName.hasMatch(latin(t))) return null;
    if (_consoleExtra.hasMatch(t)) return null;
    if (_recharge.hasMatch(t)) return 'Recharge';
    if (_topup.hasMatch(t)) return 'Top-ups';
    if (_hardware.hasMatch(t)) return null;
    if (_gift.hasMatch(t) ||
        (_brandCredit.hasMatch(t) && _isCode.hasMatch(t))) {
      return 'Gift cards';
    }
    return null;
  }

  /// Same model from different brands/stores -> same key (e.g. "RTX 4060 TI").
  static String? modelKey(String cat, String title) {
    final t = norm(title);
    if (cat == 'Phones') return _phone(t);
    if (cat == 'GPU') {
      final m = _gpu.firstMatch(t);
      if (m == null) return null;
      final suffix = m[3] == null
          ? ''
          : ' ${m[3]!.replaceAll(RegExp(r'\s+'), ' ')}';
      final model = '${m[2]}$suffix'.toUpperCase();
      String? mem;
      if (_memoryMatters.contains(model)) {
        final g =
            _gpuMem.firstMatch(t.substring(m.end)) ??
            _gpuMem.firstMatch(t.substring(0, m.start));
        mem = g?.group(1);
      }
      return '${m[1]!.toUpperCase()} $model${mem == null ? '' : ' ${mem}GB'}';
    }
    if (cat == 'CPU') {
      var m = _threadripper.firstMatch(t);
      if (m != null) {
        // Stores forget "PRO"; from the 3000 series on, WX always means PRO.
        final model = m[1]!.toUpperCase();
        final pro = model.endsWith('WX') && !model.startsWith('29');
        return 'THREADRIPPER ${pro ? 'PRO ' : ''}$model';
      }
      m = _ryzen.firstMatch(t);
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
      final k = _kit.firstMatch(t) ?? _kitAfter.firstMatch(t);
      if (k != null) {
        gb = int.parse(k[1]!) * int.parse(k[2]!);
      } else {
        final g = _gb.firstMatch(t);
        if (g == null) return null;
        gb = int.parse(g[1]!);
      }
      // Speed and form factor are different products at different prices.
      final speed = _ramSpeed.firstMatch(t)?[1];
      return 'DDR${d[1]} ${gb}GB'
          '${speed == null ? '' : ' ${speed}MHz'}'
          '${isLaptopRam(t) ? ' SODIMM' : ''}'
          '${RegExp(r'\b(rdimm|ecc|server)\b').hasMatch(t) ? ' ECC' : ''}'
          '${registeredRam(t) ? ' RDIMM' : ''}';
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
  // Consoles, discs and accessories share the gift-card section but come in a box.
  static final _boxed = RegExp(
    r'playstation[ _]?5|\bps5\b|switch 2|xbox series',
  );
  static final _code = RegExp(r'\bcard\b|\bpsn\b|\bcode\b|tokens|\$|voucher');
  static bool _instant(Listing l) {
    final t = l.title.toLowerCase();
    return StoreProfile.isInstant(l.category) &&
        !(_boxed.hasMatch(t) && !_code.hasMatch(t));
  }

  static Offer _toOffer(Listing l) {
    final instant = _instant(l);
    return Offer(
      store: l.store,
      base: l.price,
      title: l.title,
      url: l.url,
      inStock: l.inStock,
      stockKnown: l.stockKnown,
      imageUrl: l.imageUrl,
      oldPrice: l.oldPrice,
      at: l.at,
      comingSoon: l.comingSoon,
      verified: StoreProfile.isVerified(l.store),
      delivery: instant ? 'Instant code' : 'Standard delivery',
      deliveryRank: instant ? 0 : 3,
      shipping: instant ? 0 : StoreProfile.delivery(l.store, '', l.price),
      fees: StoreProfile.fees(l.store, l.price),
    );
  }

  static final _unit = RegExp(
    r'(\d)\s+(gb|tb|mb|hz|mhz|w|mm|inch)\b',
    caseSensitive: false,
  );
  // A token that states the configuration: capacity, size, refresh rate, CPU or GPU model.
  static final _specToken = RegExp(
    r'^(\d+(gb|tb|mb|hz|mhz|w|mm|inch|k)|i[3579]|\d{4,5}[a-z]{0,3}\d?d?)$',
  );
  static const _lineWords = {
    'pro', 'max', 'plus', 'ultra', 'mini', 'lite', 'slim', 'air', 'se', 'fe', //
    'ti', 'super', 'xt', 'xtx', 'wifi', 'ryzen', 'intel', 'amd', 'i3', 'i5',
    'i7', 'i9',
  };
  static const _colours = {
    'black': 'black', 'white': 'white', 'grey': 'grey', 'gray': 'grey', //
    'silver': 'silver', 'red': 'red', 'blue': 'blue', 'pink': 'pink',
    'green': 'green', 'gold': 'gold', 'أسود': 'black', 'اسود': 'black',
    'أبيض': 'white', 'ابيض': 'white', 'فضي': 'silver', 'رمادي': 'grey',
  };

  static Set<String> _tokens(String title) => Classifier.normTokens(
    title.replaceAllMapped(_unit, (m) => '${m[1]}${m[2]}'),
  ).toSet();

  static Set<String> _specs(Set<String> t) => {
    for (final w in t)
      if (_specToken.hasMatch(w) || _lineWords.contains(w)) w,
  };

  static Set<String> _coloursOf(Set<String> t) => {
    for (final w in t) ?_colours[w],
  };

  static bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  /// Two titles that look alike but name a different configuration (8GB / 16GB, i5 / i7,
  /// Pro / Max) or model number are different products.
  static bool _conflict(Set<String> a, Set<String> b) {
    if (!_same(_specs(a), _specs(b))) return true;
    final digit = RegExp(r'\d');
    return a.difference(b).any(digit.hasMatch) &&
        b.difference(a).any(digit.hasMatch);
  }

  static List<Product> group(
    List<Listing> ls,
    Map<String, List<double>> histories,
  ) {
    final groups = <String, List<Listing>>{};
    final names = <String, String>{};
    final tokenSets = <String, Set<String>>{};
    final colours = <String, Set<String>>{};
    final byToken = <String, List<String>>{};
    final loose = <(Listing, Set<String>, String)>[];
    for (final l in ls) {
      // Sold out: never shown. Coming soon stays, as an offer nobody can buy yet.
      if (!l.shown) continue;
      final mk = Classifier.modelKey(l.category, l.title);
      if (mk != null) {
        final id = '${l.category}|$mk';
        names[id] = mk;
        groups.putIfAbsent(id, () => []).add(l);
      } else {
        final toks = _tokens(l.title);
        loose.add((l, toks, (toks.toList()..sort()).join(' ')));
      }
    }
    // Stores finish in a different order every sync. A fixed order gives the same groups,
    // so price history and alerts stay attached to their product.
    loose.sort((a, b) {
      final n = a.$2.length.compareTo(b.$2.length);
      return n != 0 ? n : a.$3.compareTo(b.$3);
    });
    final members = <String, List<Listing>>{};
    for (final (l, toks, key) in loose) {
      var id = '${l.category}|$key';
      final col = _coloursOf(toks);
      if (!tokenSets.containsKey(id)) {
        // only compare with products that share one of this title's 3 longest words
        final longest = toks.toList()
          ..sort((a, b) {
            final n = b.length.compareTo(a.length);
            return n != 0 ? n : a.compareTo(b);
          });
        final cand = <String>{
          for (final w in longest.take(3)) ...?byToken['${l.category}|$w'],
        };
        var best = 0.0;
        for (final cid in cand) {
          final j = _jaccard(tokenSets[cid]!, toks);
          if (j < 0.8 || j <= best || _conflict(tokenSets[cid]!, toks))
            continue;
          final c = colours[cid]!;
          if (c.isNotEmpty && col.isNotEmpty && !_same(c, col)) continue;
          best = j;
          id = cid;
        }
      }
      if (!tokenSets.containsKey(id)) {
        tokenSets[id] = toks;
        colours[id] = {};
        for (final w in toks) {
          byToken.putIfAbsent('${l.category}|$w', () => []).add(id);
        }
      }
      if (colours[id]!.isEmpty) colours[id] = col;
      members.putIfAbsent(id, () => []).add(l);
    }
    // Keep the id a product already has saved history under, when one of its titles made it.
    final taken = members.keys.toSet();
    members.forEach((id, items) {
      var use = id;
      if (!histories.containsKey(id)) {
        var longest = 0;
        for (final l in items) {
          for (final toks in [
            _tokens(l.title),
            Classifier.normTokens(l.title),
          ]) {
            final old = '${l.category}|${(toks.toList()..sort()).join(' ')}';
            final n = histories[old]?.length ?? 0;
            if (n > longest && !taken.contains(old)) {
              longest = n;
              use = old;
            }
          }
        }
        taken.add(use);
      }
      groups[use] = items;
    });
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
  if (!s.contains('://')) s = 'https://$s';
  final u = Uri.tryParse(s);
  if (u == null ||
      !(u.scheme == 'http' || u.scheme == 'https') ||
      u.userInfo.isNotEmpty ||
      !u.host.contains('.') ||
      u.host.endsWith('.') ||
      // IP addresses and local names: the app must not probe the user's own network.
      u.host.contains(':') ||
      RegExp(r'^[\d.]+$').hasMatch(u.host) ||
      RegExp(r'\.(local|lan|internal|home|localhost)$')
          .hasMatch(u.host.toLowerCase())) {
    return null;
  }
  final path = u.path.endsWith('/')
      ? u.path.substring(0, u.path.length - 1)
      : u.path;
  final port = u.hasPort && u.port != 80 && u.port != 443 ? ':${u.port}' : '';
  return 'https://${u.host.toLowerCase()}$port$path';
}
