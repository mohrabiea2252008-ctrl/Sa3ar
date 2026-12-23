///made by rabiea and jo

enum ProductCategory {
  all,
  laptop,
  prebuilt,
  gpu,
  cpu,
  ram,
  monitor,
  tv,
  phone,
  digital,
  motherboard,
  psu,
  pcCase,
  cooler,
  storage,
}

/// Sa3ar Deal Score, judged from the app's own recorded price history.
enum DealVerdict { allTimeLow, greatDeal, fairPrice, inflated }

/// Can it be bought? [soon] = a store announced it, [gone] = tracked, but sold out now.
enum Stock { forSale, soon, gone }

enum PayMethod { vodafoneCash, instaPay, fawry, card, installments }

class Product {
  final String id;
  final String name;

  /// Final price the buyer pays (base + payment fee + delivery), already formatted, e.g. "EGP 28,000".
  final String price;
  final String? oldPrice;
  final String store;
  final String imageUrl;
  final int? discount;
  final ProductCategory category;
  final List<PayMethod> pays;

  // Real price breakdown (live data). Empty strings mean "not available".
  final String url;
  final String base;
  final String fee;
  final String delivery;
  final String promo;
  final int offers;

  /// Numbers behind the strings above (null when the breakdown is unknown).
  final ({double base, double fee, double delivery, double promo})? amounts;
  final PayMethod? paidWith; // method the final price was computed for
  final bool verified; // official store, not a marketplace seller
  final bool stockKnown; // the store stated its stock; false = not confirmed
  final double?
  wasBase; // the store's own "was" price, before fees and delivery
  final String deliveryNote; // e.g. "1-3 days"
  final int? drop; // % the best price fell since the previous reading
  final DealVerdict? verdict; // null until there is enough history
  final List<double> history; // recorded best shelf prices, oldest first
  final List<DateTime?> historyTimes; // same length as history when known
  final Stock stock;
  final DateTime? readAt; // when the store was last read for this price

  /// EGP this store saves against the dearest comparable one. Null for a single store.
  final double? saves;

  bool get forSale => stock == Stock.forSale;

  const Product({
    String? id,
    required this.name,
    required this.price,
    this.oldPrice,
    required this.store,
    this.imageUrl = '',
    this.discount,
    this.category = ProductCategory.all,
    this.pays = const [PayMethod.card],
    this.url = '',
    this.base = '',
    this.fee = '',
    this.delivery = '',
    this.promo = '',
    this.offers = 1,
    this.amounts,
    this.paidWith,
    this.verified = true,
    this.stockKnown = true,
    this.wasBase,
    this.deliveryNote = '',
    this.drop,
    this.verdict,
    this.history = const [],
    this.historyTimes = const [],
    this.stock = Stock.forSale,
    this.readAt,
    this.saves,
  }) : id = id ?? '$name|$store';

  /// Store site to send as Referer: some stores block image hotlinking without it.
  String get referer {
    final u = Uri.tryParse(url);
    return u == null || !u.hasScheme ? '' : '${u.origin}/';
  }

  double? get total {
    final a = amounts;
    return a == null ? null : a.base + a.fee + a.delivery - a.promo;
  }

  /// Biggest of the store discount and the recorded price drop, for sorting deals.
  int get dealPct {
    final d = discount ?? 0, r = drop ?? 0;
    return d > r ? d : r;
  }

  // Same product = same id, so alerts survive a price refresh.
  @override
  bool operator ==(Object other) => other is Product && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class StoreSource {
  final String name;
  final String details;
  final String delivery;
  final bool custom;

  /// Short label of what went wrong ("Timed out", "Store blocked the request"), or ''.
  final String issue;

  const StoreSource({
    required this.name,
    required this.details,
    required this.delivery,
    this.custom = false,
    this.issue = '',
  });
}
