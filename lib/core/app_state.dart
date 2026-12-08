// One state object for every screen. The screens only know the UI models in data/models.dart;
// this file talks to the live engine (lib/engine) and converts engine products into UI products.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../data/sa3ar_repository.dart';
import '../engine/builder.dart' as bld;
import '../engine/core.dart' as eng;
import '../engine/live.dart' as lv;
import 'locale_notifier.dart';
import 'strings.dart';

eng.PayMethod _toEng(PayMethod m) => switch (m) {
  PayMethod.vodafoneCash => eng.PayMethod.wallet,
  PayMethod.instaPay => eng.PayMethod.instapay,
  PayMethod.fawry => eng.PayMethod.fawry,
  PayMethod.card => eng.PayMethod.card,
  PayMethod.installments => eng.PayMethod.installments,
};

PayMethod _fromEng(eng.PayMethod m) => switch (m) {
  eng.PayMethod.wallet => PayMethod.vodafoneCash,
  eng.PayMethod.instapay => PayMethod.instaPay,
  eng.PayMethod.fawry => PayMethod.fawry,
  eng.PayMethod.card => PayMethod.card,
  eng.PayMethod.installments => PayMethod.installments,
};

ProductCategory _cat(String c) => switch (c) {
  'Laptops' => ProductCategory.laptop,
  'Prebuilt PCs' => ProductCategory.prebuilt,
  'GPU' => ProductCategory.gpu,
  'CPU' => ProductCategory.cpu,
  'RAM' => ProductCategory.ram,
  'Monitors' => ProductCategory.monitor,
  'TVs' => ProductCategory.tv,
  'Motherboard' => ProductCategory.motherboard,
  'PSU' => ProductCategory.psu,
  'Case' => ProductCategory.pcCase,
  'Cooler' => ProductCategory.cooler,
  'Storage' => ProductCategory.storage,
  _ => ProductCategory.digital, // gift cards, top-ups, recharge, gaming
};

DealVerdict? _verdict(List<double> h) => switch (bld.dealScore(h)) {
  bld.DealScore.allTimeLow => DealVerdict.allTimeLow,
  bld.DealScore.greatDeal => DealVerdict.greatDeal,
  bld.DealScore.fairPrice => DealVerdict.fairPrice,
  bld.DealScore.inflated => DealVerdict.inflated,
  null => null,
};

/// Store feeds give protocol-relative (Shopify "//cdn...") or http links; Image.network needs absolute https.
String cleanImageUrl(String? u) {
  final s = (u ?? '').trim();
  if (s.startsWith('//')) return 'https:$s';
  if (s.startsWith('http://')) return 'https://${s.substring(7)}';
  return s.startsWith('https://') ? s : '';
}

String formatEgp(double v) =>
    eng.egp(v.roundToDouble()); // whole pounds on screen

class AppState extends ChangeNotifier {
  final Sa3arRepository _repo;
  final lv.LiveRepository _live = lv.LiveRepository();

  /// [live] = false keeps everything offline (tests only); [seed] is then the whole catalog.
  /// The app itself never shows sample data: it starts from the saved cache or a live fetch.
  AppState({
    Sa3arRepository? repository,
    this.live = true,
    List<eng.Product> seed = const [],
  }) : _repo = repository ?? Sa3arRepository(),
       _seed = seed;

  final List<eng.Product> _seed;

  final bool live;
  bool _signedIn = false;
  Future<void>? _starting;
  bool isLoading = true;
  bool refreshing = false;
  bool searchingOnline = false;
  String? errorMessage;
  DateTime? lastUpdated;

  ProductCategory category = ProductCategory.all;
  PayMethod? payMethod = PayMethod.card;
  String query = '';

  final List<Product> alerts = [];
  final Set<String> _restoreAlerts = {};
  final Map<String, lv.SourceStatus> status = {};

  // ---- engine data ----
  List<eng.Product> _eng = const [];
  eng.SearchEngine _engine = eng.SearchEngine(const []);
  final List<eng.Listing> _listings = [];
  final List<eng.Listing> _extra = []; // on-demand search results
  List<eng.Listing>? _pending;
  Map<String, List<double>> _histories = {};
  Map<String, List<int>> _histTimes =
      {}; // epoch ms per history point, 0 = unknown
  final Map<String, DateTime> _searchedAt =
      {}; // repeat searches within 10 min are instant
  Timer? _timer, _rebuildTimer, _softTimer;
  bool _again = false;
  int _rev = 0;

  bool get signedIn => _signedIn;

  // ------------------------------------------------------------------ start
  /// Loads saved prices at once, then fetches fresh ones. Safe to call many times.
  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    if (!live) {
      _eng = _seed;
      _engine = eng.SearchEngine(_eng);
      _rev++;
      isLoading = false;
      _syncAlerts();
      notifyListeners();
      return;
    }
    try {
      await _live.loadCustom();
      final fCache = _live.loadCache(),
          fHist = _live.loadHistories(),
          fPrefs = _live.loadPrefs(),
          fUpd = _live.loadUpdated(),
          fImg = _live.loadImages();
      final cached = await fCache;
      _histories = await fHist;
      await fImg;
      final prefs = await fPrefs;
      final fe = prefs['fees'];
      if (fe is Map) {
        eng.StoreProfile.overrides.clear();
        fe.forEach((k, v) {
          if (v is List && v.length == 2 && v[0] is num && v[1] is num) {
            eng.StoreProfile.overrides['$k'] = eng.StoreFees(
              (v[0] as num).toDouble(),
              (v[1] as num).toDouble(),
            );
          }
        });
      }
      lastUpdated = await fUpd;
      final sp = await SharedPreferences.getInstance();
      _restoreAlerts.addAll(sp.getStringList('alerts_v1') ?? const []);
      try {
        final raw = jsonDecode(sp.getString('history_times_v1') ?? '{}') as Map;
        _histTimes = {
          for (final e in raw.entries)
            '${e.key}': [for (final v in e.value as List) (v as num).toInt()],
        };
      } catch (_) {}
      // Saved prices show at once; with no cache, skeletons stay until the first store answers.
      if (cached.isNotEmpty) {
        _rebuild(cached);
        isLoading = false;
      }
    } catch (e) {
      errorMessage = e.toString();
    }
    notifyListeners();
    // Saved prices are already showing; let the portal intro finish before the network work.
    Future.delayed(const Duration(milliseconds: 2200), () => unawaited(refresh()));
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => refresh());
  }

  void _rebuild(List<eng.Listing> ls) {
    _listings
      ..clear()
      ..addAll(ls);
    final seen = <String>{};
    // Out-of-stock listings are dropped here, whatever their source.
    final all = [
      for (final l in [..._listings, ..._extra])
        if (l.sellable &&
            eng.Classifier.trusted(l.title, l.category, l.price) &&
            seen.add('${l.store}|${l.url}'))
          l,
    ];
    _eng = eng.ProductMatcher.group(all, _histories);
    _engine = eng.SearchEngine(_eng);
    _rev++;
    _syncAlerts();
  }

  void _scheduleRebuild() {
    _rebuildTimer ??= Timer(const Duration(milliseconds: 350), () {
      _rebuildTimer = null;
      _rebuild(_pending ?? List.of(_listings));
      isLoading = false;
      notifyListeners();
    });
  }

  void _softNotify() {
    _softTimer ??= Timer(const Duration(milliseconds: 250), () {
      _softTimer = null;
      notifyListeners();
    });
  }

  // ------------------------------------------------------------------ refresh / search online
  /// Syncs every store. A call while a sync runs joins it, so a pull-to-refresh
  /// spinner stays up until the real sync ends.
  Future<void> refresh({bool force = false}) {
    if (!live) return Future.value();
    return _sync ??= _refresh(force).whenComplete(() {
      _sync = null;
      if (_again) {
        _again = false;
        unawaited(refresh());
      }
    });
  }

  Future<void>? _sync;

  /// Stores being refreshed on their own from the Sources screen.
  final Set<String> syncing = {};

  /// Refreshes one store and merges its new prices into the catalog.
  Future<void> refreshStore(String name) async {
    if (!live || !syncing.add(name)) return; // works during a full sync too
    notifyListeners();
    try {
      final got = await _live.refreshStore(name, (s) {
        status[s.name] = s;
        _softNotify();
      });
      if (got != null) {
        _rebuild([..._listings.where((l) => l.store != name), ...got]);
        await _recordHistory();
        await _live.saveHistories(_histories);
      }
    } catch (e) {
      errorMessage = e.toString();
    }
    syncing.remove(name);
    notifyListeners();
  }

  /// Stores that answered with prices in the current or last sync.
  int get storesUpdated => status.values.where((s) => s.state == 'ok').length;
  int get storeTotal => _live.sources.length;

  Future<void> _refresh(bool force) async {
    refreshing = true;
    notifyListeners();
    try {
      final res = await _live.refresh(
        (s) {
          status[s.name] = s;
          _softNotify();
        },
        onPartial: (ls) {
          _pending = ls;
          _scheduleRebuild();
        },
        force: force,
      );
      if (res.isNotEmpty) {
        _rebuildTimer?.cancel();
        _rebuildTimer = null;
        _pending = null;
        _rebuild(res);
        await _recordHistory();
        isLoading = false;
        lastUpdated = DateTime.now();
        await _live.saveHistories(_histories);
        await _live.saveUpdated(lastUpdated!);
      }
    } catch (e) {
      errorMessage = e.toString();
    }
    refreshing = false;
    isLoading = false; // even if every store failed: show the empty state, not endless skeletons
    notifyListeners();
  }

  /// Searches every store for [q] and adds the results as each store answers.
  Future<int> searchOnline(String q) async {
    if (!live || searchingOnline || q.trim().length < 2) return 0;
    final key = q.trim().toLowerCase();
    final at = _searchedAt[key];
    // Results of a recent search are already merged in; no need to hit every store again.
    if (at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 10))
      return 0;
    searchingOnline = true;
    notifyListeners();
    var n = 0;
    try {
      final r = await _live.searchOnline(
        q,
        onResults: (res) {
          _extra.addAll(res);
          _pending = null;
          _scheduleRebuild();
        },
      );
      n = r.length;
      _searchedAt[key] = DateTime.now();
    } catch (_) {}
    searchingOnline = false;
    notifyListeners();
    return n;
  }

  /// Saves a timestamped snapshot of each product's best shelf price, locally and
  /// (when signed in) to Supabase: whenever it changes, and once a day when it does not.
  /// Not every 15-minute fetch: flat duplicates would crowd real changes out of the
  /// chart and multiply cloud writes for nothing.
  Future<void> _recordHistory() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    const day = 24 * 60 * 60 * 1000;
    const cap = 120;
    final changed = <String, double>{};
    for (final p in _eng) {
      final prices = p.offers.where((o) => o.inStock).map((o) => o.base);
      if (prices.isEmpty) continue;
      final best = prices.reduce(math.min);
      final h = _histories.putIfAbsent(p.id, () => []);
      final ts = _histTimes.putIfAbsent(p.id, () => []);
      while (ts.length < h.length) {
        ts.insert(0, 0); // points recorded before timestamps existed
      }
      if (ts.length > h.length) ts.removeRange(0, ts.length - h.length);
      final stale = ts.isEmpty || ts.last == 0 || now - ts.last >= day;
      if (h.isNotEmpty && h.last == best && !stale) continue;
      h.add(best);
      ts.add(now);
      if (h.length > cap) {
        h.removeRange(0, h.length - cap);
        ts.removeRange(0, ts.length - cap);
      }
      // The engine product holds a copy; update it so drop % is right before the next rebuild.
      p.history
        ..clear()
        ..addAll(h);
      changed[p.id] = best;
    }
    if (changed.isEmpty) return;
    _rev++;
    _syncAlerts();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('history_times_v1', jsonEncode(_histTimes));
    } catch (_) {}
    try {
      await _repo.saveHistory(changed);
    } catch (_) {} // offline or not signed in: local history is enough
  }

  List<DateTime?> _times(String id, int n) {
    final ts = _histTimes[id];
    if (ts == null || ts.length != n) return const [];
    return [
      for (final v in ts)
        v == 0 ? null : DateTime.fromMillisecondsSinceEpoch(v),
    ];
  }

  // ------------------------------------------------------------------ session
  void signIn() {
    _signedIn = true;
    unawaited(_mergeWatchlist());
  }

  /// Guest -> account: uploads what the guest tracked, then restores everything the account tracks.
  Future<void> _mergeWatchlist() async {
    await start(); // saved local watchlist must be loaded first
    try {
      final ids = await _repo.mergeWatchlist({
        for (final id in _restoreAlerts) id: (name: '', price: 0.0),
        for (final a in alerts) a.id: (name: a.name, price: a.total ?? 0),
      });
      final have = {for (final a in alerts) a.id};
      _restoreAlerts.addAll(ids.where((id) => !have.contains(id)));
      _syncAlerts();
      await _saveAlerts();
      notifyListeners();
    } catch (_) {} // offline: the next sign-in merges again
  }

  /// Clears the session and resets all user-specific state.
  void signOut() {
    _signedIn = false;
    category = ProductCategory.all;
    payMethod = PayMethod.card;
    query = '';
    alerts.clear();
    _restoreAlerts.clear();
    _saveAlerts();
    notifyListeners();
  }

  // ------------------------------------------------------------------ filters
  void setCategory(ProductCategory c) {
    category = c;
    notifyListeners();
  }

  /// Tapping the active payment method clears the filter.
  void togglePay(PayMethod m) {
    payMethod = payMethod == m ? null : m;
    notifyListeners();
  }

  /// Delivery region: scales every store's delivery estimate, so it can change the ranking.
  bld.Governorate governorate = bld.Governorate.cairoGiza;

  void setGovernorate(bld.Governorate g) {
    if (g == governorate) return;
    governorate = g;
    notifyListeners();
  }

  double _ship(eng.Offer o) => governorate.ship(o.shipping);

  /// Engine data for the PC builder (it needs every offer, not just the best one).
  List<eng.Product> get catalog => _eng;
  eng.PayMethod get enginePay => _toEng(payMethod ?? PayMethod.card);

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  // ------------------------------------------------------------------ products (UI models)
  String? _uiKey;
  List<Product> _ui = const [];
  Map<String, Product> _byId = const {};

  /// Every in-stock product, priced for the selected payment method (final total, never out of stock).
  List<Product> get products {
    final key = '$_rev|${payMethod?.index}|${governorate.index}';
    if (key != _uiKey) {
      _uiKey = key;
      _ui = [
        for (final p in _eng)
          if (_toUi(p) case final u?) u,
      ];
      _byId = {for (final p in _ui) p.id: p};
      _engById = {for (final p in _eng) p.id: p};
    }
    return _ui;
  }

  Map<String, eng.Product> _engById = const {};

  /// Cheapest payment method for [o] (or the selected one), with its final total.
  (eng.PayMethod, double)? _pay(eng.Offer o) {
    (eng.PayMethod, double)? r;
    for (final m in o.fees.keys) {
      if (payMethod != null && m != _toEng(payMethod!)) continue;
      final t = o.total(m) - o.shipping + _ship(o);
      if (r == null || t < r.$2) r = (m, t);
    }
    return r;
  }

  /// In-stock offers, cheapest final total first; ties go to verified stores, then faster delivery.
  List<(eng.Offer, eng.PayMethod, double)> _ranked(eng.Product p) {
    final r = [
      for (final o in p.offers)
        if (o.inStock)
          if (_pay(o) case (final m, final t)) (o, m, t),
    ];
    r.sort((a, b) {
      final c = a.$3.compareTo(b.$3);
      if (c != 0) return c;
      if (a.$1.verified != b.$1.verified) return a.$1.verified ? -1 : 1;
      return a.$1.deliveryRank.compareTo(b.$1.deliveryRank);
    });
    return r;
  }

  Product? _toUi(eng.Product p) {
    final r = _ranked(p);
    return r.isEmpty ? null : _offerUi(p, r.first, r.length);
  }

  Product _offerUi(
    eng.Product p,
    (eng.Offer, eng.PayMethod, double) x,
    int count,
  ) {
    final (o, m, total) = x;
    // Real Egyptian deals are rarely deeper than 60%; bigger "discounts" or drops are bad
    // store data or a mismatched history point, so they are not advertised.
    final off = o.off <= 60 ? o.off : 0;
    final drop = (p.dropPct ?? 0) <= 60 ? p.dropPct : null;
    final old = o.oldPrice;
    final fee = o.fees[m] ?? 0, promo = o.promos[m] ?? 0, ship = _ship(o);
    return Product(
      id: p.id,
      name: p.name,
      price: eng.egp(total),
      oldPrice: off > 0 && old != null ? eng.egp(old + (total - o.base)) : null,
      discount: off > 0 ? off : null,
      store: o.store,
      imageUrl: cleanImageUrl(p.imageUrl ?? o.imageUrl),
      category: _cat(p.category),
      pays: [for (final k in o.fees.keys) _fromEng(k)],
      url: o.url ?? '',
      base: eng.egp(o.base),
      fee: eng.egp(fee),
      delivery: eng.egp(ship),
      promo: eng.egp(promo),
      offers: count,
      amounts: (base: o.base, fee: fee, delivery: ship, promo: promo),
      paidWith: _fromEng(m),
      verified: o.verified,
      deliveryNote: o.delivery,
      drop: drop,
      verdict: _verdict(p.history),
      history: p.history,
      historyTimes: _times(p.id, p.history.length),
    );
  }

  /// Every store's offer for [p], ranked by final price for the selected payment method.
  List<Product> offersFor(Product p) {
    products; // refreshes _engById
    final e = _engById[p.id];
    if (e == null) return const [];
    final r = _ranked(e);
    return [for (final x in r) _offerUi(e, x, r.length)];
  }

  String? _fKey;
  List<Product> _filtered = const [];

  List<Product> get filteredProducts {
    final all = products; // refreshes _byId
    final key = '$_uiKey|${query.trim()}|${category.index}';
    if (key != _fKey) {
      _fKey = key;
      final q = query.trim();
      Iterable<Product> list = all;
      if (q.isNotEmpty) {
        final ranked = [
          for (final e in _engine.search(q))
            if (_byId[e.id] case final u?) u,
        ];
        list = ranked.isNotEmpty
            ? ranked
            : all.where((p) => p.name.toLowerCase().contains(q.toLowerCase()));
      }
      _filtered = [
        for (final p in list)
          if (category == ProductCategory.all || p.category == category) p,
      ];
    }
    return _filtered;
  }

  /// Best matches for [q] across the whole catalog (scanner + AI tools).
  List<Product> searchProducts(String q, {int limit = 8}) {
    final all = products; // refreshes _byId
    final ranked = [
      for (final e in _engine.search(q))
        if (_byId[e.id] case final u?) u,
    ];
    final words = q.toLowerCase().split(' ').where((w) => w.length > 1);
    final list = ranked.isNotEmpty
        ? ranked
        : all.where((p) {
            final n = p.name.toLowerCase();
            return words.isNotEmpty && words.every(n.contains);
          }).toList();
    return list.take(limit).toList();
  }

  Product? productById(String id) {
    products; // refreshes _byId
    return _byId[id];
  }

  /// Record a scanner result to the signed-in user's history.
  Future<void> saveScan(String detected, Product? match) async {
    try {
      await _repo.saveScan(
        detected: detected,
        productId: match?.id,
        price: match?.total,
      );
    } catch (_) {} // offline or guest: the scan still works
  }

  int countFor(ProductCategory c) => c == ProductCategory.all
      ? products.length
      : products.where((p) => p.category == c).length;

  /// Offers that can be bought right now (out-of-stock offers are never counted).
  int get offerCount => _eng.fold<int>(0, (a, p) => a + p.available.length);

  /// Out-of-stock items dropped during the last refresh.
  int get hiddenOutOfStock =>
      status.values.fold<int>(0, (a, s) => a + s.hidden);

  bool get busy => refreshing || searchingOnline;

  /// Every store answered and none gave prices: we are showing saved prices.
  bool get allFailed =>
      status.isNotEmpty &&
      status.values.every((s) => s.state == 'error' || s.state == 'no data');

  String get statusLine {
    if (live && !refreshing && allFailed) return t('status_offline');
    if (_eng.isEmpty)
      return t(refreshing || isLoading ? 'status_fetching' : 'no_products_yet');
    final u = lastUpdated;
    if (u == null) return t('live_prices');
    final m = DateTime.now().difference(u).inMinutes;
    return m < 1 ? t('status_just_now') : t('status_min_ago', {'n': '$m'});
  }

  // ------------------------------------------------------------------ stores
  List<StoreSource> get stores {
    final custom = _live.customNames.toSet();
    return [
      for (final s in _live.sources)
        StoreSource(
          name: s.name,
          custom: custom.contains(s.name),
          details: _details(status[s.name]),
          delivery: _delivery(s.name),
        ),
    ];
  }

  /// Stores that have in-stock offers in the catalog right now (stable during a refresh).
  int get storesWorking => {
    for (final p in _eng)
      for (final o in p.offers)
        if (o.inStock) o.store,
  }.length;

  String _details(lv.SourceStatus? s) {
    if (s == null || s.state == 'idle') return t('store_pending');
    if (s.state == 'running') return t('store_syncing');
    if (s.state == 'ok') {
      // Answered, but everything was sold out: say so instead of "0 offers".
      return s.count == 0 && s.hidden > 0
          ? t('store_sold_out', {'n': '${s.hidden}'})
          : t('store_ok', {'n': '${s.count}'});
    }
    if (s.state == 'no data') {
      if (s.count > 0) return t('store_cached', {'n': '${s.count}'});
      if (const {401, 403, 429, 503}.contains(s.http)) {
        return t('store_blocked', {'code': '${s.http}'});
      }
      return t('store_empty');
    }
    return s.count > 0
        ? t('store_error_cached', {'n': '${s.count}'})
        : t('store_error');
  }

  String _delivery(String store) {
    final f = eng.StoreProfile.shippingFor(store);
    final ship = eng.egp(f.ship);
    return f.freeOver > 0
        ? t('delivery_free_over', {'fee': ship, 'min': eng.egp(f.freeOver)})
        : t('delivery_never_free', {'fee': ship});
  }

  /// Fee currently used for [store] (user's own number or the estimate).
  (double, double) feesFor(String store) {
    final f = eng.StoreProfile.shippingFor(store);
    return (f.ship, f.freeOver);
  }

  /// Adds a store by website, then fetches it. Returns an error message or null.
  Future<String?> addStore(String name, String url) async {
    final e = await _live.addStore(name, url);
    if (e != null) return e;
    notifyListeners();
    if (refreshing) {
      _again = true;
    } else {
      unawaited(refresh());
    }
    return null;
  }

  Future<void> removeStore(StoreSource s) async {
    if (!s.custom) return;
    await _live.removeStore(s.name);
    status.remove(s.name);
    _extra.removeWhere((l) => l.store == s.name);
    _rebuild(_listings.where((l) => l.store != s.name).toList());
    notifyListeners();
  }

  /// Saves the user's own delivery fee and free-delivery threshold for a store and reprices everything.
  Future<void> setStoreFees(String store, double ship, double freeOver) async {
    eng.StoreProfile.overrides[store] = eng.StoreFees(ship, freeOver);
    await _savePrefs();
    if (_listings.isNotEmpty) _rebuild(List.of(_listings));
    notifyListeners();
  }

  Future<void> _savePrefs() async {
    if (!live) return;
    await _live.savePrefs({
      'fees': {
        for (final e in eng.StoreProfile.overrides.entries)
          e.key: [e.value.ship, e.value.freeOver],
      },
    });
  }

  // ------------------------------------------------------------------ alerts
  /// Keeps tracked products up to date after every price refresh, and restores saved ones.
  void _syncAlerts() {
    _uiKey = null;
    _fKey = null;
    products;
    for (var i = 0; i < alerts.length; i++) {
      alerts[i] = _byId[alerts[i].id] ?? alerts[i];
    }
    if (_restoreAlerts.isNotEmpty) {
      for (final id in _restoreAlerts.toList()) {
        final p = _byId[id];
        if (p != null) {
          alerts.add(p);
          _restoreAlerts.remove(id);
        }
      }
    }
  }

  Future<void> _saveAlerts() async {
    if (!live) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('alerts_v1', [
        for (final a in alerts) a.id,
        ..._restoreAlerts,
      ]);
    } catch (_) {}
  }

  Future<void> toggleAlert(Product p) async {
    final adding = !alerts.contains(p);
    adding ? alerts.add(p) : alerts.remove(p);
    notifyListeners();
    await _saveAlerts();
    try {
      adding
          ? await _repo.watch(p.id, p.name, p.total ?? 0)
          : await _repo.unwatch(p.id);
    } catch (_) {} // offline: the local list is kept and merged on next sign-in
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rebuildTimer?.cancel();
    _softTimer?.cancel();
    super.dispose();
  }
}

// Not final so tests can swap in an offline AppState(live: false).
AppState appState = AppState();

/// Rebuilds its child whenever locale, theme mode, or app state changes.
class Reactive extends StatelessWidget {
  final WidgetBuilder builder;
  const Reactive(this.builder, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([appLocale, appThemeMode, appState]),
    builder: (ctx, _) => builder(ctx),
  );
}
