// App state, live refresh, filters, history and alerts.
// One AppState feeds every screen, so the list, the section counts, Deals and Alerts always agree.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'core.dart';
import 'i18n.dart';
import 'live.dart';

class AppState extends ChangeNotifier {
  final bool live;
  AppState({this.live = true});

  List<Product> products = [];
  SearchEngine engine = SearchEngine(const []);
  bool loading = true, refreshing = false, demo = true;
  bool _again = false; // a store was added while a refresh was running
  bool booted = false; // saved settings are loaded
  bool welcomed = false; // passed the login screen in this session

  // ---- search / filters / sort (shared by Home, Deals and the filter sheet) ----
  String query = '';
  Filters filters = const Filters();
  SortBy sort = SortBy.match;
  List<String> recents = [];

  final Map<String, double> targets = {};
  final Map<String, SourceStatus> status = {};
  DateTime? lastUpdated;
  void Function(String)? onAlert;
  final LiveRepository repo = LiveRepository();
  final ValueNotifier<bool> arabic = ValueNotifier(false);
  Map<String, int> firstSeen =
      {}; // when each store listing was first seen (for the Newest sort)
  Map<String, List<double>> histories = {};
  final Set<String> _alerted = {};
  Timer? _timer;
  final List<Listing> _listings = [];
  final List<Listing> _extra = []; // results from on-demand searches
  bool searchingOnline = false;
  Timer? _rebuildTimer;
  List<Listing>?
  _pending; // latest merged listings while a refresh is still running

  int _rev = 0; // bumps whenever the products change
  String? _viewKey;
  List<ProductView> _views = const [];

  PayMethod get method => filters.method;

  // ------------------------------------------------------------------ loading
  void initDemo() {
    products = buildCatalog();
    engine = SearchEngine(products);
    _rev++;
    loading = false;
    booted = true;
    demo = true;
    notifyListeners();
  }

  /// Runs every time the app opens: show cached prices at once, then fetch fresh ones.
  Future<void> init() async {
    await repo.loadCustom();
    // Everything saved on the phone is read at the same time (faster start).
    final fCache = repo.loadCache(),
        fHist = repo.loadHistories(),
        fImg = repo.loadImages(),
        fSeen = repo.loadSeen(),
        fLang = repo.loadLang(),
        fPrefs = repo.loadPrefs(),
        fTargets = repo.loadTargets(),
        fUpd = repo.loadUpdated();
    final cached = await fCache;
    histories = await fHist;
    await fImg;
    firstSeen = await fSeen;
    isAr = await fLang;
    arabic.value = isAr;
    final prefs = await fPrefs;
    final mi = prefs['method'];
    if (mi is int && mi >= 0 && mi < PayMethod.values.length)
      filters = filters.copyWith(method: PayMethod.values[mi]);
    final si = prefs['sort'];
    if (si is int && si >= 0 && si < SortBy.values.length)
      sort = SortBy.values[si];
    final fe = prefs['fees'];
    if (fe is Map) {
      StoreProfile.overrides.clear();
      fe.forEach((k, v) {
        if (v is List && v.length == 2 && v[0] is num && v[1] is num) {
          StoreProfile.overrides['$k'] = StoreFees(
            (v[0] as num).toDouble(),
            (v[1] as num).toDouble(),
          );
        }
      });
    }
    final rc = prefs['recents'];
    if (rc is List) recents = [for (final x in rc) '$x'];
    targets
      ..clear()
      ..addAll(await fTargets);
    lastUpdated = await fUpd;
    if (cached.isNotEmpty) {
      _rebuild(cached);
      demo = false;
    } else {
      initDemo();
    }
    loading = false;
    booted = true;
    notifyListeners();
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => refresh());
  }

  void _rebuild(List<Listing> ls) {
    _listings
      ..clear()
      ..addAll(ls);
    final seen = <String>{};
    // Out-of-stock listings are dropped here, whatever their source (store, cache, on-demand search).
    final all = [
      for (final l in [..._listings, ..._extra])
        if (l.sellable && seen.add('${l.store}|${l.url}')) l,
    ];
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final l in all) {
      firstSeen.putIfAbsent('${l.store}|${l.url}', () => now);
    }
    products = ProductMatcher.group(all, histories);
    for (final p in products) {
      p.added = p.offers
          .map((o) => firstSeen['${o.store}|${o.url}'] ?? now)
          .reduce(math.min);
    }
    engine = SearchEngine(products);
    _rev++;
  }

  void _scheduleRebuild() {
    _rebuildTimer ??= Timer(const Duration(milliseconds: 350), () {
      _rebuildTimer = null;
      _rebuild(_pending ?? List.of(_listings));
      demo = false;
      notifyListeners();
    });
  }

  // ------------------------------------------------------------------ online search / photos
  /// Searches every store at once and adds the results as each store answers.
  Future<int> searchOnline(String q) async {
    if (!live || searchingOnline) return 0;
    searchingOnline = true;
    notifyListeners();
    var n = 0;
    try {
      final r = await repo.searchOnline(
        q,
        onResults: (res) {
          _extra.addAll(res);
          _pending = null;
          _scheduleRebuild();
        },
      );
      n = r.length;
    } catch (e) {
      debugPrint('online search failed: $e');
    }
    searchingOnline = false;
    notifyListeners();
    return n;
  }

  /// Photo for a product: from its store listings, or looked up on Amazon EG / Noon EG.
  Future<String?> imageFor(Product p) async {
    for (final o in p.offers) {
      if (o.imageUrl != null) {
        p.imageUrl = o.imageUrl;
        return o.imageUrl;
      }
    }
    if (!live) return null;
    final u = await repo.imageFor(p.name);
    if (u != null) p.imageUrl = u;
    return u;
  }

  // ------------------------------------------------------------------ refresh
  Timer? _softTimer;

  /// Status updates arrive in bursts while stores answer; screens are told at most 4 times a second.
  void _softNotify() {
    _softTimer ??= Timer(const Duration(milliseconds: 250), () {
      _softTimer = null;
      notifyListeners();
    });
  }

  Future<void> refresh({bool force = false}) async {
    if (refreshing || !live) return;
    refreshing = true;
    notifyListeners();
    try {
      final res = await repo.refresh(
        (s) {
          status[s.name] = s;
          _softNotify();
        },
        onPartial: (ls) {
          _pending = ls; // show each store as soon as it answers
          _scheduleRebuild();
        },
        force: force,
      );
      if (res.isNotEmpty) {
        _rebuildTimer?.cancel();
        _rebuildTimer = null;
        _pending = null;
        _rebuild(res);
        _recordHistory();
        demo = false;
        lastUpdated = DateTime.now();
        await repo.saveHistories(histories);
        await repo.saveUpdated(lastUpdated!);
        await repo.saveSeen(firstSeen);
        _fireAlerts();
      }
    } catch (e) {
      debugPrint('refresh failed: $e');
    }
    refreshing = false;
    notifyListeners();
    if (_again) {
      _again = false;
      unawaited(refresh());
    }
  }

  List<String> get customStores => repo.customNames;

  /// Adds a store by website, then fetches it. Returns an error message or null.
  Future<String?> addStore(String name, String url) async {
    final e = await repo.addStore(name, url);
    if (e != null) return e;
    notifyListeners();
    if (refreshing) {
      _again = true;
    } else {
      unawaited(refresh());
    }
    return null;
  }

  Future<void> removeStore(String name) async {
    await repo.removeStore(name);
    status.remove(name);
    _extra.removeWhere((l) => l.store == name);
    _rebuild(_listings.where((l) => l.store != name).toList());
    notifyListeners();
  }

  Future<void> refreshIfStale() async {
    final t = lastUpdated;
    if (t == null || DateTime.now().difference(t).inMinutes >= 10)
      await refresh();
  }

  void _recordHistory() {
    for (final p in products) {
      final prices = p.offers.where((o) => o.inStock).map((o) => o.base);
      if (prices.isEmpty) continue;
      final best = prices.reduce(math.min);
      final h = histories.putIfAbsent(p.id, () => []);
      if (h.isEmpty || h.last != best) h.add(best);
      if (h.length > 60) h.removeRange(0, h.length - 60);
      p.history
        ..clear()
        ..addAll(h);
    }
  }

  void _fireAlerts() {
    for (final p in products) {
      final m = alertMessage(p);
      if (m != null && _alerted.add('${p.id}|${bestTotal(p)}'))
        onAlert?.call(m);
    }
  }

  String get statusLine {
    if (!live) return t('Demo data');
    if (demo) return t('Demo data - fetching live prices...');
    final u = lastUpdated;
    if (u == null) return t('Live prices');
    final m = DateTime.now().difference(u).inMinutes;
    return '${t('Live prices')} - ${m < 1 ? t('updated just now') : '${t('updated')} $m ${t('min ago')}'}';
  }

  /// Out-of-stock offers dropped during the last refresh (they are never shown anywhere).
  int get hiddenOutOfStock =>
      status.values.fold<int>(0, (a, s) => a + s.hidden);

  // ------------------------------------------------------------------ filters, sorting, views
  void _savePrefs() {
    if (!live) return;
    repo.savePrefs({
      'fees': {
        for (final e in StoreProfile.overrides.entries)
          e.key: [e.value.ship, e.value.freeOver],
      },
      'method': filters.method.index,
      'sort': sort.index,
      'recents': recents,
    });
  }

  void markWelcomed() {
    welcomed = true;
    notifyListeners();
  }

  /// Back to the login screen.
  void signOut() {
    welcomed = false;
    notifyListeners();
  }

  /// Saves the user's own delivery fee / free-delivery threshold for a store and reprices every offer.
  void setStoreFees(String store, double ship, double freeOver) {
    StoreProfile.overrides[store] = StoreFees(ship, freeOver);
    _savePrefs();
    if (_listings.isNotEmpty) _rebuild(List.of(_listings));
    notifyListeners();
  }

  void resetStoreFees(String store) {
    StoreProfile.overrides.remove(store);
    _savePrefs();
    if (_listings.isNotEmpty) _rebuild(List.of(_listings));
    notifyListeners();
  }

  /// Every store failed in the last refresh (offline?): the app shows saved prices and says so.
  bool get allFailed =>
      live &&
      !refreshing &&
      status.isNotEmpty &&
      status.values.every((s) => s.state != 'ok');

  void setQuery(String q) {
    if (q == query) return;
    query = q;
    notifyListeners();
  }

  void remember(String q) {
    final s = q.trim();
    if (s.length < 2) return;
    recents
      ..remove(s)
      ..insert(0, s);
    if (recents.length > 8) recents.removeRange(8, recents.length);
    _savePrefs();
    notifyListeners();
  }

  void clearRecents() {
    recents.clear();
    _savePrefs();
    notifyListeners();
  }

  void setMethod(PayMethod m) {
    if (m == filters.method) return;
    filters = filters.copyWith(method: m);
    _savePrefs();
    notifyListeners();
  }

  void setSort(SortBy s) {
    if (s == sort) return;
    sort = s;
    _savePrefs();
    notifyListeners();
  }

  void setCats(Set<String> cats) {
    filters = filters.copyWith(cats: cats);
    notifyListeners();
  }

  void setFilters(Filters f) {
    filters = f;
    notifyListeners();
  }

  void resetFilters() {
    filters = filters.cleared();
    notifyListeners();
  }

  List<Product> _searchBase(String q) =>
      q.trim().isEmpty ? products : engine.search(q);

  /// Products that pass every filter except the category (the section counts come from this list).
  List<ProductView> get views {
    final f = filters.copyWith(cats: const <String>{});
    final key = '$_rev|${query.trim()}|${f.key}';
    if (key != _viewKey) {
      _viewKey = key;
      _views = ProductFilter.apply(_searchBase(query), f);
    }
    return _views;
  }

  /// What the Search screen shows: filtered, in the chosen category, sorted.
  String? _resKey;
  List<ProductView> _res = const [];
  List<ProductView> get results {
    final key = '$_rev|${query.trim()}|${filters.key}|${sort.index}';
    if (key != _resKey) {
      _resKey = key;
      final v = List<ProductView>.of(ProductFilter.inCats(views, filters.cats));
      ProductFilter.sort(v, sort);
      _res = v;
    }
    return _res;
  }

  /// How many products [f] would show (used by the filter sheet's live counter).
  int previewCount(Filters f) => ProductFilter.inCats(
    ProductFilter.apply(_searchBase(query), f),
    f.cats,
  ).length;

  Map<String, int> get categoryCounts {
    final out = <String, int>{};
    for (final v in views) {
      out[v.product.category] = (out[v.product.category] ?? 0) + 1;
    }
    return out;
  }

  /// Cheapest and dearest final total (for the price slider), within the chosen category.
  (double, double)? priceBounds() {
    double? lo, hi;
    for (final p in products) {
      if (filters.cats.isNotEmpty && !filters.cats.contains(p.category))
        continue;
      for (final o in p.offers) {
        if (!o.inStock || !o.accepts(method)) continue;
        final t = o.total(method);
        lo = lo == null ? t : math.min(lo, t);
        hi = hi == null ? t : math.max(hi, t);
      }
    }
    if (lo == null || hi == null) return null;
    return (lo.floorToDouble(), hi.ceilToDouble());
  }

  /// Every store that has something in stock, with how many offers it has.
  int _scRev = -1;
  List<MapEntry<String, int>> _sc = const [];
  List<MapEntry<String, int>> get storeCounts {
    if (_scRev != _rev) {
      _scRev = _rev;
      final m = <String, int>{};
      for (final p in products) {
        for (final o in p.offers) {
          if (o.inStock) m[o.store] = (m[o.store] ?? 0) + 1;
        }
      }
      _sc = m.entries.toList()
        ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    }
    return _sc;
  }

  int _ocRev = -1, _oc = 0;
  int get offerCount {
    if (_ocRev != _rev) {
      _ocRev = _rev;
      _oc = products.fold<int>(0, (a, p) => a + p.available.length);
    }
    return _oc;
  }

  int get storeCount => storeCounts.length;

  /// Discounted offers (10% or more off), biggest discount first. Same stock and filter rules as the list.
  String? _dealsKey;
  List<(Product, Offer)> _deals = const [];
  List<(Product, Offer)> get deals {
    final key = '$_rev|${filters.key}';
    if (key != _dealsKey) {
      _dealsKey = key;
      final out = <(Product, Offer)>[];
      for (final p in products) {
        for (final o in p.offers) {
          if (o.off >= 10 && filters.allows(o)) out.add((p, o));
        }
      }
      out.sort((a, b) => b.$2.off.compareTo(a.$2.off));
      _deals = out;
    }
    return _deals;
  }

  // ------------------------------------------------------------------ language
  void setLang(bool ar) {
    isAr = ar;
    arabic.value = ar;
    if (live) repo.saveLang(ar);
    notifyListeners();
  }

  // ------------------------------------------------------------------ alerts
  void setTarget(Product p, double t) {
    targets[p.id] = t;
    if (live) repo.saveTargets(targets);
    notifyListeners();
  }

  void removeTarget(Product p) {
    targets.remove(p.id);
    if (live) repo.saveTargets(targets);
    notifyListeners();
  }

  double? bestTotal(Product p) => PriceEngine.best(p, method)?.total(method);

  bool hit(Product p) {
    final t = targets[p.id];
    final b = bestTotal(p);
    return t != null && b != null && b <= t;
  }

  int get triggeredCount =>
      products.where((p) => targets.containsKey(p.id) && hit(p)).length;

  String? alertMessage(Product p) {
    if (!hit(p)) return null;
    return '${t('Price alert')}: ${p.name} ${t('is now')} ${egp(bestTotal(p)!)}, '
        '${t('below your')} ${egp(targets[p.id]!)} ${t('target')}';
  }

  /// Demo helper: drops the cheapest verified seller's price to trigger alerts live.
  void simulateDrop(Product p) {
    final avail = p.available;
    if (avail.isEmpty) return;
    final o = avail.firstWhere((o) => o.verified, orElse: () => avail.first);
    o.base -= math.max(10, (o.base * 0.05).roundToDouble());
    final b = bestTotal(p);
    if (b != null) p.history.add(b);
    _rev++;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rebuildTimer?.cancel();
    _softTimer?.cancel();
    arabic.dispose();
    super.dispose();
  }
}
