// One state object for every screen. The screens only know the UI models in data/models.dart;
// this file talks to the live engine (lib/engine) and converts engine products into UI products.
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show ByteData, Uint8List, rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../data/sa3ar_repository.dart';
import '../engine/builder.dart' as bld;
import '../engine/core.dart' as eng;
import '../engine/insight.dart' show storeSaving;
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
  'Phones' => ProductCategory.phone,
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

/// The price to print for [p]: its total, or "Coming soon" / "Out of stock" when there is none.
String priceText(Product p) => switch (p.stock) {
  Stock.forSale => p.price,
  Stock.soon => t('coming_soon'),
  Stock.gone => t('out_of_stock'),
};

/// "Updated 5m ago", for one price or for the whole list.
String agoText(DateTime at, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(at);
  if (d.inMinutes < 1) return t('updated_now');
  if (d.inHours < 1) return t('updated_m', {'n': '${d.inMinutes}'});
  if (d.inDays < 1) return t('updated_h', {'n': '${d.inHours}'});
  return t('updated_d', {'n': '${d.inDays}'});
}

class AppState extends ChangeNotifier {
  final Sa3arRepository _repo;
  final lv.LiveRepository _live;

  /// [live] = false keeps everything offline (tests only); [seed] is then the whole catalog.
  /// The app itself never shows sample data: it starts from the saved cache or a live fetch,
  /// and [setDemo] shows real prices with the day they were read.
  AppState({
    Sa3arRepository? repository,
    this.live = true,
    List<eng.Product> seed = const [],
    lv.LiveRepository? prices, // tests pass a fake store engine
  }) : _repo = repository ?? Sa3arRepository(),
       _live = prices ?? lv.LiveRepository(),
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
  SortBy sortBy = SortBy.relevance;

  /// Price range for the product list (final total, EGP). Null = no limit.
  double? minPrice, maxPrice;

  /// How often each product was opened on this phone ("Most viewed").
  final Map<String, int> _views = {};
  int _viewsRev = 0;
  PayMethod? payMethod = PayMethod.card;
  String query = '';

  final List<Product> alerts = [];
  final Set<String> _restoreAlerts = {};

  /// Saved alerts are on this phone but their prices are not read yet.
  bool get alertsLoading =>
      _restoreAlerts.isNotEmpty && (isLoading || refreshing);

  /// Untracked while the cloud could not be reached: removed there at the next sign-in,
  /// otherwise the merge would bring them back.
  final Set<String> _removed = {};

  /// Price the user waits for, per product id (EGP, final delivered price).
  final Map<String, double> targets = {};

  double? targetFor(Product p) => targets[p.id];

  /// True when [p]'s cheapest delivered price is at or under the user's target.
  bool targetReached(Product p) {
    final t = targets[p.id], now = p.total;
    return t != null && now != null && now <= t;
  }

  /// Sets or clears (null) the target price for [p].
  Future<void> setTarget(Product p, double? egp) async {
    _flagged.remove(p.id); // a new target may be reached again
    if (egp == null || !egp.isFinite || egp <= 0) {
      targets.remove(p.id);
    } else {
      targets[p.id] = egp;
    }
    notifyListeners();
    if (live) await _live.saveTargets(targets);
  }

  /// Stores that finished in the running sync (for the Sync button's progress).
  final Set<String> _doneNow = {};
  double? get syncProgress =>
      refreshing && storeTotal > 0 ? _doneNow.length / storeTotal : null;
  final Map<String, lv.SourceStatus> status = {};

  // ---- engine data ----
  List<eng.Product> _eng = const [];

  // ---- Demo Snapshot Mode ----
  /// On: the app answers from real prices saved inside it on [demoAt] and asks no store
  /// anything, so a talk survives bad Wi-Fi. The status line says so. Not remembered: the
  /// app always starts live.
  bool get demo => _parked != null;
  DateTime? demoAt;

  /// The live catalog, kept (and still updated by a running sync) while the demo shows.
  (List<eng.Product>, eng.SearchEngine)? _parked;
  bool _switching = false;

  Future<void> setDemo(bool on) async {
    if (on == demo || _switching) return;
    _switching = true;
    try {
      if (on) {
        final raw = await rootBundle.load('assets/demo/snapshot.json');
        final hist = _histories;
        final fees = Map.of(eng.StoreProfile.overrides);
        // Reading 1,800 offers takes a moment: not on the thread that draws.
        final out = live
            ? await Isolate.run(() => _demoJob(raw, hist, fees))
            : _demoJob(raw, hist, null);
        demoAt = DateTime.fromMillisecondsSinceEpoch(out.$3);
        _parked = (_eng, _engine);
        _eng = out.$1;
        _engine = out.$2;
        isLoading = false;
      } else {
        final was = _parked!;
        _eng = was.$1;
        _engine = was.$2;
        _parked = null;
        isLoading = live && _eng.isEmpty; // the sync below ends it
      }
    } finally {
      _switching = false;
    }
    _rev++;
    if (!on) _syncAlerts();
    notifyListeners();
    if (!on) unawaited(refresh());
  }

  eng.SearchEngine _engine = eng.SearchEngine(const []);
  final List<eng.Listing> _listings = [];
  final List<eng.Listing> _extra = []; // on-demand search results
  List<eng.Listing>? _pending;
  Map<String, List<double>> _histories = {};
  Map<String, List<int>> _histTimes =
      {}; // epoch ms per history point, 0 = unknown
  final Map<String, DateTime> _searchedAt =
      {}; // repeat searches within 10 min are instant
  Timer? _timer, _firstSync, _rebuildTimer, _softTimer;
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
    unawaited(_loadViews()); // "Most viewed" counts saved on the phone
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
      governorate =
          bld.Governorate.values.asNameMap()[prefs['region']] ?? governorate;
      if (prefs.containsKey('pay')) {
        payMethod = PayMethod.values.asNameMap()[prefs['pay']]; // null = any
      }
      // The list opens the way it was left.
      category = ProductCategory.values.asNameMap()[prefs['cat']] ?? category;
      sortBy = SortBy.values.asNameMap()[prefs['sort']] ?? sortBy;
      minPrice = (prefs['min'] as num?)?.toDouble();
      maxPrice = (prefs['max'] as num?)?.toDouble();
      lastUpdated = await fUpd;
      final sp = await SharedPreferences.getInstance();
      targets.addAll(await _live.loadTargets());
      _restoreAlerts.addAll(sp.getStringList('alerts_v1') ?? const []);
      _loadTracked(sp);
      recent
        ..clear()
        ..addAll(sp.getStringList('recent_v1') ?? const []);
      _removed.addAll(sp.getStringList('alerts_removed_v1') ?? const []);
      try {
        final raw = sp.getString('history_times_v1') ?? '{}';
        _histTimes = await lv.offThread(_timesJob, raw, raw.length);
      } catch (_) {}
      // Saved prices show at once; with no cache, skeletons stay until the first store answers.
      if (cached.isNotEmpty) {
        await _rebuild(cached);
        isLoading = false;
      }
    } catch (e) {
      errorMessage = e.toString();
    }
    notifyListeners();
    // Saved prices are already showing; let the portal intro finish before the network work.
    _firstSync = Timer(
      const Duration(milliseconds: 2200),
      () => unawaited(refresh()),
    );
    _startTimer();
  }

  static const _every = Duration(minutes: 15);
  bool _onScreen = true;

  void _startTimer() {
    _timer?.cancel();
    _timer = _onScreen ? Timer.periodic(_every, (_) => refresh()) : null;
  }

  /// The app left the screen or came back. In the background it stops syncing
  /// (battery and data); on return it syncs at once when the prices are old.
  void setOnScreen(bool on) {
    if (!live || on == _onScreen) return;
    _onScreen = on;
    if (_starting == null) return; // not started yet
    _startTimer();
    final at = lastUpdated;
    if (on && (at == null || DateTime.now().difference(at) >= _every)) {
      unawaited(refresh());
    }
  }

  /// Search results are not re-read by a sync, so they expire: an item sold out
  /// since must not stay in the list for as long as the app is open.
  static const _extraTtl = Duration(hours: 6);

  int _gen = 0; // newest regroup wins; an older one finishing late is dropped

  /// Regroups every listing into products. A full catalog (5,000+ listings)
  /// takes ~0.6 s, so it runs on a background isolate instead of freezing the UI.
  Future<void> _rebuild(List<eng.Listing> ls) async {
    final keep = _keepNewest(ls);
    _listings
      ..clear()
      ..addAll(keep);
    final oldest = DateTime.now().subtract(_extraTtl).millisecondsSinceEpoch;
    _extra.removeWhere((l) => (l.at ?? oldest) < oldest);
    final input = [..._listings, ..._extra];
    final gen = ++_gen;
    // Stores really read since the app opened, as they are in this very list.
    final read = {
      for (final l in _listings)
        if ((l.at ?? 0) >= _opened) l.store,
    };
    final (List<eng.Product>, eng.SearchEngine) out;
    if (!live || input.length < 400) {
      out = _groupJob(input, _histories, null);
    } else {
      final hist = _histories;
      final fees = Map.of(
        eng.StoreProfile.overrides,
      ); // statics are per isolate
      try {
        out = await Isolate.run(() => _groupJob(input, hist, fees));
      } catch (_) {
        if (gen != _gen) return;
        final o = _groupJob(
          input,
          _histories,
          null,
        ); // fallback: same work here
        _apply(o, read);
        return;
      }
    }
    if (gen != _gen) return;
    _apply(out, read);
  }

  final int _opened = DateTime.now().millisecondsSinceEpoch;
  Set<String> _readStores = const {};

  /// A tracked product may only be called sold out once its store was read again.
  /// Before that it is just not loaded yet.
  bool _storeRead(String store) => !live || _readStores.contains(store);

  /// Newest reading per store that reached the list (epoch ms).
  final Map<String, int> _stamp = {};

  /// A single-store refresh and a full sync can run together, and the sync may still hold
  /// that store's older prices when it hands over its list. Per store, the newer set stays.
  List<eng.Listing> _keepNewest(List<eng.Listing> ls) {
    final newest = <String, int>{};
    for (final l in ls) {
      newest[l.store] = math.max(newest[l.store] ?? 0, l.at ?? 0);
    }
    final old = {
      for (final e in newest.entries)
        if (e.value > 0 && e.value < (_stamp[e.key] ?? 0)) e.key,
    };
    newest.forEach((store, at) {
      if (!old.contains(store) && at > 0) _stamp[store] = at;
    });
    if (old.isEmpty) return ls;
    return [
      ...ls.where((l) => !old.contains(l.store)),
      ..._listings.where((l) => old.contains(l.store)),
    ];
  }

  void _apply((List<eng.Product>, eng.SearchEngine) out, Set<String> read) {
    _readStores = read;
    if (demo) {
      _parked =
          out; // a sync that was still running: ready for when the demo ends
      return;
    }
    _eng = out.$1;
    _engine = out.$2;
    _rev++;
    _syncAlerts();
  }

  void _scheduleRebuild() {
    _rebuildTimer ??= Timer(const Duration(milliseconds: 350), () async {
      _rebuildTimer = null;
      await _rebuildNow();
      isLoading = false;
      notifyListeners();
    });
  }

  /// Regroups what the running sync has so far (or the current list).
  Future<void> _rebuildNow() {
    final ls = _pending ?? List.of(_listings);
    if (!refreshing) _pending = null; // left over from a sync that failed
    return _rebuild(ls);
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
    if (!live || demo) return Future.value();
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
    if (!live || demo || !syncing.add(name))
      return; // works during a full sync too
    notifyListeners();
    try {
      final got = await _live.refreshStore(name, (s) {
        status[s.name] = s;
        _softNotify();
      });
      if (got != null) {
        // Also when it came back empty (all sold out): an older list must not refill it.
        _stamp[name] = got.fold(
          _stamp[name] ?? 0,
          (a, l) => math.max(a, l.at ?? 0),
        );
        await _rebuild([..._listings.where((l) => l.store != name), ...got]);
        await _recordHistory();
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
    _doneNow.clear();
    notifyListeners();
    var answered = false; // at least one store gave prices in this sync
    try {
      final res = await _live.refresh(
        (s) {
          status[s.name] = s;
          if (s.state != 'running') _doneNow.add(s.name);
          if (s.state == 'ok') answered = true;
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
        await _rebuild(res);
        isLoading = false;
        // Offline, [res] is only the saved list: calling it "updated just now" or
        // recording it as today's price would be false.
        if (answered) {
          await _recordHistory();
          lastUpdated = DateTime.now();
          await _live.saveUpdated(lastUpdated!);
        }
      }
    } catch (e) {
      errorMessage = e.toString();
    }
    refreshing = false;
    isLoading = false; // even if every store failed: show the empty state, not endless skeletons
    notifyListeners();
  }

  Future<int>? _searchRun;
  String? _nextSearch;

  /// Searches every store for [q] and adds the results as each store answers.
  /// One search runs at a time; while it does, only the newest other query waits.
  Future<int> searchOnline(String q) async {
    if (!live || demo || q.trim().length < 2) return 0;
    if (_searchRun != null) {
      _nextSearch = q;
      while (_searchRun != null) {
        await _searchRun;
      }
      if (_nextSearch != q) return 0; // a newer query took its place
    }
    _nextSearch = null;
    final run = _searchRun = _searchNow(q);
    try {
      return await run;
    } finally {
      _searchRun = null;
    }
  }

  Future<int> _searchNow(String q) async {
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
        onResults: (found) {
          final now = DateTime.now().millisecondsSinceEpoch;
          final res = [for (final l in found) l.copyWith(at: now)];
          // The newest reading of an offer replaces the one from an earlier search.
          final fresh = {for (final l in res) '${l.store}|${l.url}'};
          _extra
            ..removeWhere((l) => fresh.contains('${l.store}|${l.url}'))
            ..addAll(res);
          _scheduleRebuild();
        },
      );
      n = r.length;
      if (n > 0) {
        _searchedAt[key] = DateTime.now(); // an empty answer may be retried
        // The caller reads the catalog next: do not leave it to the timer.
        _rebuildTimer?.cancel();
        _rebuildTimer = null;
        await _rebuildNow();
      }
    } catch (_) {}
    searchingOnline = false;
    notifyListeners();
    return n;
  }

  /// Saves a timestamped snapshot of each product's best shelf price, locally and
  /// (when signed in) to Supabase: whenever it changes, and once a day when it does not.
  /// Not every 15-minute fetch: flat duplicates would crowd real changes out of the
  /// chart and multiply cloud writes for nothing.
  ///
  /// One writer at a time: a full sync and a single-store refresh can end together.
  Future<void> _recordHistory() =>
      _histQueue = _histQueue.then((_) => _writeHistory()).catchError((_) {});

  Future<void> _histQueue = Future.value();

  Future<void> _writeHistory() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    const day = 24 * 60 * 60 * 1000;
    const cap = 120;
    final changed = <String, double>{};
    for (final p in _parked?.$1 ?? _eng) {
      final offers = p.offers.where((o) => o.inStock);
      if (offers.isEmpty) continue;
      final best = offers.map((o) => o.base).reduce(math.min);
      // The point gets the time its newest price was read, not the time it is written.
      final read = offers.map((o) => o.at ?? now).reduce(math.max);
      final when = math.min(read, now);
      final h = _histories.putIfAbsent(p.id, () => []);
      final ts = _histTimes.putIfAbsent(p.id, () => []);
      while (ts.length < h.length) {
        ts.insert(0, 0); // points recorded before timestamps existed
      }
      if (ts.length > h.length) ts.removeRange(0, ts.length - h.length);
      // Older than what is already on record: never let it replace a newer price.
      if (ts.isNotEmpty && when < ts.last) continue;
      final stale = ts.isEmpty || ts.last == 0 || when - ts.last >= day;
      if (h.isNotEmpty && h.last == best && !stale) continue;
      h.add(best);
      ts.add(when);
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
      await sp.setString(
        'history_times_v1',
        await lv.offThread(jsonEncode, _histTimes, _histTimes.length * 40),
      );
      await _live.saveHistories(_histories);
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
      for (final id in _removed.toList()) {
        await _repo.unwatch(id);
        _removed.remove(id);
      }
      final ids = await _repo.mergeWatchlist({
        for (final id in _restoreAlerts) id: (name: '', price: 0.0),
        for (final a in alerts) a.id: (name: a.name, price: a.total ?? 0),
      });
      // Signed out while this ran: the account's list must not land in the guest session.
      if (!_signedIn) return;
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
    sortBy = SortBy.relevance;
    minPrice = maxPrice = null;
    recent.clear();
    unawaited(_saveRecent());
    setTab(0);
    _seenInfo.clear();
    _flagged.clear();
    news.clear();
    targets.clear();
    if (live) unawaited(_live.saveTargets(targets));
    unawaited(_savePrefs());
    alerts.clear();
    _restoreAlerts.clear();
    _removed.clear();
    _saveAlerts();
    notifyListeners();
  }

  // ------------------------------------------------------------------ filters
  void setCategory(ProductCategory c) {
    category = c;
    // No phones yet (prices saved by an older version, or the first sync still running):
    // ask the stores for them now instead of showing an empty list.
    if (c == ProductCategory.phone && countFor(c) == 0) {
      unawaited(searchOnline('smartphone'));
    }
    notifyListeners();
    unawaited(_savePrefs());
  }

  /// Tapping the active payment method clears the filter.
  void togglePay(PayMethod m) {
    payMethod = payMethod == m ? null : m;
    _syncAlerts(); // tracked prices include the fee and delivery
    notifyListeners();
    unawaited(_savePrefs());
  }

  /// Delivery region: scales every store's delivery estimate, so it can change the ranking.
  bld.Governorate governorate = bld.Governorate.cairoGiza;

  void setGovernorate(bld.Governorate g) {
    if (g == governorate) return;
    governorate = g;
    _syncAlerts(); // tracked prices include the fee and delivery
    notifyListeners();
    unawaited(_savePrefs());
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
    if (r.isNotEmpty) return _offerUi(p, r.first, r.length, _saving(r));
    return p.comingSoon ? _soonUi(p) : null;
  }

  static double? _saving(List<(eng.Offer, eng.PayMethod, double)> r) =>
      storeSaving([for (final x in r) (x.$1.store, x.$3)]);

  /// Announced, not for sale: no price, no fees, no offers to count.
  Product _soonUi(eng.Product p) {
    final o = p.offers.firstWhere((o) => o.comingSoon);
    return Product(
      id: p.id,
      name: p.name,
      price: 'Coming soon',
      store: o.store,
      imageUrl: cleanImageUrl(p.imageUrl ?? o.imageUrl),
      category: _cat(p.category),
      pays: const [],
      url: o.url ?? '',
      offers: 0,
      verified: o.verified,
      stockKnown: true,
      stock: Stock.soon,
      history: p.history,
      historyTimes: _times(p.id, p.history.length),
      readAt: _readAt(o),
    );
  }

  static DateTime? _readAt(eng.Offer o) =>
      o.at == null ? null : DateTime.fromMillisecondsSinceEpoch(o.at!);

  Product _offerUi(
    eng.Product p,
    (eng.Offer, eng.PayMethod, double) x,
    int count, [
    double? saves,
  ]) {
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
      stockKnown: o.stockKnown,
      wasBase: off > 0 ? old : null,
      deliveryNote: o.delivery,
      drop: drop,
      verdict: _verdict(p.history),
      history: p.history,
      historyTimes: _times(p.id, p.history.length),
      readAt: _readAt(o),
      saves: saves,
    );
  }

  /// Every store's offer for [p], ranked by final price for the selected payment method.
  List<Product> offersFor(Product p) {
    products; // refreshes _engById
    final e = _engById[p.id];
    if (e == null) return const [];
    final r = _ranked(e);
    final saves = _saving(r);
    return [
      for (final (i, x) in r.indexed)
        _offerUi(e, x, r.length, i == 0 ? saves : null),
    ];
  }

  void setSort(SortBy s) {
    sortBy = s;
    notifyListeners();
    unawaited(_savePrefs());
  }

  void setPriceRange(double? min, double? max) {
    minPrice = min;
    maxPrice = max;
    notifyListeners();
    unawaited(_savePrefs());
  }

  void clearFilters() {
    sortBy = SortBy.relevance;
    minPrice = maxPrice = null;
    notifyListeners();
    unawaited(_savePrefs());
  }

  /// The "Clear all filters" pill: category too.
  void clearAll() {
    category = ProductCategory.all;
    clearFilters();
  }

  // ---- recent searches ----
  static const maxRecent = 8;
  final List<String> recent = [];

  /// Remembers a search the user really ran, newest first, once each.
  void rememberSearch(String q) {
    final s = q.trim();
    if (s.length < 2) return;
    recent
      ..removeWhere((x) => x.toLowerCase() == s.toLowerCase())
      ..insert(0, s);
    if (recent.length > maxRecent) recent.removeRange(maxRecent, recent.length);
    notifyListeners();
    unawaited(_saveRecent());
  }

  /// Clears the list and returns how to undo it.
  VoidCallback clearRecent() {
    final was = List.of(recent);
    recent.clear();
    notifyListeners();
    unawaited(_saveRecent());
    return () {
      recent
        ..clear()
        ..addAll(was);
      notifyListeners();
      unawaited(_saveRecent());
    };
  }

  Future<void> _saveRecent() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('recent_v1', recent);
    } catch (_) {}
  }

  // ---- the tab the app was left on ----
  int tab = 0;

  void setTab(int i) {
    tab = i;
    unawaited(() async {
      try {
        await (await SharedPreferences.getInstance()).setInt('tab_v1', i);
      } catch (_) {}
    }());
  }

  /// Anything narrowing or reordering the list, the category included.
  bool get narrowed => filtersOn || category != ProductCategory.all;

  bool get filtersOn =>
      sortBy != SortBy.relevance || minPrice != null || maxPrice != null;

  int viewsOf(String id) => _views[id] ?? 0;

  /// Counts an opened product for "Most viewed" and keeps it on the phone.
  void noteView(String id) {
    _views[id] = viewsOf(id) + 1;
    _viewsRev++;
    news.remove(id); // opened: the "Back in stock" mark has done its job
    notifyListeners(); // the "Most viewed" list on screen re-sorts now
    unawaited(_saveViews());
  }

  Future<void> _saveViews() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('views_v1', jsonEncode(_views));
    } catch (_) {}
  }

  Future<void> _loadViews() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString('views_v1');
      if (raw == null) return;
      (jsonDecode(raw) as Map).forEach((k, v) {
        if (v is int) _views['$k'] = v;
      });
      _viewsRev++;
    } catch (_) {}
  }

  /// Cheapest and dearest final price in the current category and search,
  /// before the price range is applied (sets the slider's ends).
  (double, double)? get priceSpan {
    double? lo, hi;
    for (final p in _matching()) {
      final v = p.total;
      if (v == null) continue;
      if (lo == null || v < lo) lo = v;
      if (hi == null || v > hi) hi = v;
    }
    return lo == null ? null : (lo, hi!);
  }

  String? _mKey;
  List<Product> _matched = const [];

  /// Search + category only, in relevance order.
  List<Product> _matching() {
    final all = products; // refreshes _byId
    final key = '$_uiKey|${query.trim()}|${category.index}';
    if (key == _mKey) return _matched;
    _mKey = key;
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
    final hits = [
      for (final p in list)
        if (category == ProductCategory.all || p.category == category) p,
    ];
    // What can be bought comes first; "coming soon" waits at the end.
    return _matched = [
      ...hits.where((p) => p.forSale),
      ...hits.where((p) => !p.forSale),
    ];
  }

  String? _fKey;
  List<Product> _filtered = const [];

  /// What the product list shows: search, category, price range, then the sort.
  List<Product> get filteredProducts {
    final base = _matching();
    final key =
        '$_mKey|${sortBy.index}|$minPrice|$maxPrice|'
        '${sortBy == SortBy.viewed ? _viewsRev : 0}';
    if (key != _fKey) {
      _fKey = key;
      final lo = minPrice, hi = maxPrice;
      bool inRange(Product p) {
        if (lo == null && hi == null) return true;
        final v = p.total;
        return v != null && (lo == null || v >= lo) && (hi == null || v <= hi);
      }

      final list = base.where(inRange).toList();
      // Stable sorts: equal items keep their relevance order.
      int byPrice(Product a, Product b) =>
          (a.total ?? double.infinity).compareTo(b.total ?? double.infinity);
      switch (sortBy) {
        case SortBy.relevance:
          break;
        case SortBy.priceLow:
          _stableSort(list, byPrice);
        case SortBy.priceHigh:
          _stableSort(list, (a, b) => (b.total ?? -1).compareTo(a.total ?? -1));
        case SortBy.popular:
          // Sold by the most stores first: what the whole market carries.
          _stableSort(list, (a, b) => b.offers.compareTo(a.offers));
        case SortBy.viewed:
          _stableSort(list, (a, b) => viewsOf(b.id).compareTo(viewsOf(a.id)));
        case SortBy.discount:
          _stableSort(list, (a, b) => b.dealPct.compareTo(a.dealPct));
      }
      _filtered = list;
    }
    return _filtered;
  }

  String? _dKey;
  List<Product> _deals = const [];

  /// The biggest deals of the whole shop, whatever is typed or filtered: the cards at the
  /// top of Home. They must not come and go while someone types a search below them.
  List<Product> get topDeals {
    final all = products;
    if (!identical(_topOf, all)) {
      _topOf = all;
      _top = all.where((x) => x.dealPct > 0).toList();
      _stableSort(_top, (a, b) => b.dealPct.compareTo(a.dealPct));
    }
    return _top;
  }

  List<Product>? _topOf;
  List<Product> _top = const [];

  /// The Deals tab: the same list with real discounts and drops on top, biggest
  /// first. A sort the user picked wins.
  List<Product> get dealsFirst {
    final list = filteredProducts;
    if (sortBy != SortBy.relevance) return list;
    if (_dKey != _fKey) {
      _dKey = _fKey;
      _deals = [...list];
      _stableSort(_deals, (a, b) => b.dealPct.compareTo(a.dealPct));
    }
    return _deals;
  }

  /// The discounted products of the current list, biggest first.
  List<Product> get hotDeals {
    final list = filteredProducts;
    if (!identical(_hotOf, list)) {
      _hotOf = list;
      _hot = list.where((x) => x.dealPct > 0).toList();
      _stableSort(_hot, (a, b) => b.dealPct.compareTo(a.dealPct));
    }
    return _hot;
  }

  List<Product>? _hotOf;
  List<Product> _hot = const [];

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

  int countFor(ProductCategory c) {
    final all = products;
    if (c == ProductCategory.all) return all.length;
    if (!identical(_countOf, all)) {
      _countOf = all;
      _counts = {};
      for (final p in all) {
        _counts[p.category] = (_counts[p.category] ?? 0) + 1;
      }
    }
    return _counts[c] ?? 0;
  }

  List<Product>? _countOf;
  Map<ProductCategory, int> _counts = {};

  /// Offers that can be bought right now (out-of-stock offers are never counted).
  int get offerCount => _eng.fold<int>(0, (a, p) => a + p.available.length);

  /// Out-of-stock items dropped during the last refresh.
  int get hiddenOutOfStock =>
      status.values.fold<int>(0, (a, s) => a + s.hidden);

  bool get busy => !demo && (refreshing || searchingOnline);

  /// Every store answered and none gave prices: we are showing saved prices.
  bool get allFailed =>
      !demo &&
      status.isNotEmpty &&
      status.values.every((s) => s.state == 'error' || s.state == 'no data');

  String get statusLine {
    if (demoAt case final at? when demo) {
      return t('status_demo', {'d': '${at.day}/${at.month}'});
    }
    if (live && !refreshing && allFailed) return t('status_offline');
    if (_eng.isEmpty)
      return t(refreshing || isLoading ? 'status_fetching' : 'no_products_yet');
    final u = lastUpdated;
    if (u == null) return t('live_prices');
    final age = DateTime.now().difference(u);
    final m = age.inMinutes, h = age.inHours, d = age.inDays;
    if (m < 1) return t('status_just_now');
    if (h < 1) return t('status_min_ago', {'n': '$m'});
    // Arabic counts 2-10 with a different plural.
    if (d < 1) {
      return t(h > 1 && h < 11 ? 'status_h_few_ago' : 'status_h_ago', {
        'n': '$h',
      });
    }
    return d == 1 ? t('status_day_ago') : t('status_days_ago', {'n': '$d'});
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
          issue: _issue(status[s.name]),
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

  /// The reason a store gave no prices, in plain words, for the badge on its card.
  static String _issue(lv.SourceStatus? s) {
    if (s == null || (s.state != 'no data' && s.state != 'error')) return '';
    return t('why_${s.why.isEmpty ? 'site' : s.why}');
  }

  String _details(lv.SourceStatus? s) {
    if (s == null || s.state == 'idle') return t('store_pending');
    if (s.state == 'running') return t('store_syncing');
    if (s.state == 'ok') {
      // Answered, but everything was sold out: say so instead of "0 offers".
      return s.count == 0 && s.hidden > 0
          ? t('store_sold_out', {'n': '${s.hidden}'})
          : t('store_ok', {'n': '${s.count}'});
    }
    // The badge says what went wrong; this line says what the user still has.
    return s.count > 0
        ? t('store_cached', {'n': '${s.count}'})
        : t('store_empty');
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
    if (e != null) return t(e);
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
    _stamp.remove(s.name);
    _extra.removeWhere((l) => l.store == s.name);
    await _rebuild(_listings.where((l) => l.store != s.name).toList());
    notifyListeners();
  }

  /// Saves the user's own delivery fee and free-delivery threshold for a store and reprices everything.
  Future<void> setStoreFees(String store, double ship, double freeOver) async {
    eng.StoreProfile.overrides[store] = eng.StoreFees(ship, freeOver);
    await _savePrefs();
    if (_listings.isNotEmpty) await _rebuild(List.of(_listings));
    notifyListeners();
  }

  Future<void> _savePrefs() async {
    if (!live) return;
    await _live.savePrefs({
      'fees': {
        for (final e in eng.StoreProfile.overrides.entries)
          e.key: [e.value.ship, e.value.freeOver],
      },
      'region': governorate.name,
      'pay': payMethod?.name,
      'cat': category.name,
      'sort': sortBy.name,
      if (minPrice != null) 'min': minPrice,
      if (maxPrice != null) 'max': maxPrice,
    });
  }

  // ------------------------------------------------------------------ alerts
  /// Keeps tracked products up to date after every price refresh, and restores saved ones.
  void _syncAlerts() {
    _uiKey = null;
    _fKey = null;
    _dKey = null;
    products;
    if (demo) return; // tracked prices follow the live stores only
    if (_eng.isEmpty) return; // nothing loaded yet: that is not "sold out"
    for (var i = 0; i < alerts.length; i++) {
      final was = alerts[i];
      alerts[i] = _byId[was.id] ?? (_storeRead(was.store) ? _goneUi(was) : was);
    }
    if (_restoreAlerts.isNotEmpty) {
      for (final id in _restoreAlerts.toList()) {
        var p = _byId[id];
        if (p == null) {
          final info = _seenInfo[id];
          if (info != null && _storeRead(info.store)) {
            p = _goneUi(info);
          } else if (info != null && !info.forSale) {
            p = info; // was already sold out or coming soon
          }
        }
        if (p != null) {
          alerts.add(p);
          _restoreAlerts.remove(id);
        }
      }
    }
    _checkNews();
  }

  // ---- what changed for tracked products ----
  /// The last thing known about each tracked product, kept on the phone, so one that sold
  /// out is still listed after a restart and its return is noticed.
  final Map<String, Product> _seenInfo = {};

  /// Tracked products with news the user has not opened yet: "back", "arrived" or "target".
  final Map<String, String> news = {};
  final Set<String> _flagged = {}; // target already announced

  /// Newest news, for the bar at the bottom of the screen. Read once, then null.
  (Product, String)? fresh;

  static Product _goneUi(Product p) => p.stock == Stock.gone
      ? p
      : Product(
          id: p.id,
          name: p.name,
          price: 'Out of stock',
          store: p.store,
          imageUrl: p.imageUrl,
          category: p.category,
          pays: const [],
          url: p.url,
          offers: 0,
          stock: Stock.gone,
          history: p.history,
          historyTimes: p.historyTimes,
        );

  void _checkNews() {
    var changed = false;
    void tell(Product p, String kind) {
      news[p.id] = kind;
      fresh = (p, kind);
    }

    for (final p in alerts) {
      final was = _seenInfo[p.id];
      if (p.forSale && was != null && !was.forSale) {
        tell(p, was.stock == Stock.soon ? 'arrived' : 'back');
      }
      if (targetReached(p)) {
        if (_flagged.add(p.id)) tell(p, 'target');
      } else {
        _flagged.remove(p.id);
      }
      if (!p.forSale) news.remove(p.id);
      if (was == null || was.stock != p.stock || was.name != p.name) {
        changed = true;
      }
      _seenInfo[p.id] = p;
    }
    if (changed) unawaited(_saveAlerts());
  }

  void _loadTracked(SharedPreferences sp) {
    try {
      final raw = jsonDecode(sp.getString('alerts_info_v1') ?? '{}') as Map;
      raw.forEach((id, v) {
        final m = v as Map;
        final p = Product(
          id: '$id',
          name: '${m['n']}',
          price: '',
          store: '${m['s'] ?? ''}',
          imageUrl: '${m['i'] ?? ''}',
          category:
              ProductCategory.values.asNameMap()[m['c']] ?? ProductCategory.all,
          url: '${m['u'] ?? ''}',
          stock: Stock.values.asNameMap()[m['k']] ?? Stock.forSale,
        );
        _seenInfo['$id'] = p;
      });
      _flagged.addAll(sp.getStringList('alerts_flagged_v1') ?? const []);
    } catch (_) {} // damaged: the list still works from the ids
  }

  Future<void> _saveAlerts() async {
    if (!live) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('alerts_v1', [
        for (final a in alerts) a.id,
        ..._restoreAlerts,
      ]);
      await sp.setStringList('alerts_removed_v1', _removed.toList());
      final ids = {for (final a in alerts) a.id, ..._restoreAlerts};
      _seenInfo.removeWhere((id, _) => !ids.contains(id));
      await sp.setString(
        'alerts_info_v1',
        jsonEncode({
          for (final p in _seenInfo.values)
            p.id: {
              'n': p.name,
              's': p.store,
              'i': p.imageUrl,
              'c': p.category.name,
              'u': p.url,
              'k': p.stock.name,
            },
        }),
      );
      await sp.setStringList('alerts_flagged_v1', _flagged.toList());
    } catch (_) {}
  }

  Future<void> toggleAlert(Product p) async {
    final adding = !alerts.contains(p);
    adding ? alerts.add(p) : alerts.remove(p);
    if (adding) {
      _removed.remove(p.id);
      _seenInfo[p.id] = p;
    } else {
      _seenInfo.remove(p.id);
      _flagged.remove(p.id);
      news.remove(p.id);
    }
    final hadTarget = !adding && targets.remove(p.id) != null;
    notifyListeners();
    if (hadTarget && live) await _live.saveTargets(targets);
    await _saveAlerts();
    try {
      adding
          ? await _repo.watch(p.id, p.name, p.total ?? 0)
          : await _repo.unwatch(p.id);
    } catch (_) {
      // Offline: the local list is kept and merged on next sign-in.
      if (!adding) {
        _removed.add(p.id);
        await _saveAlerts();
      }
    }
  }

  /// The one-tap alert chips. Tracks [p] and, with [drop] (0.1 = 10%), sets the target
  /// that much under today's price. Returns what to call to undo it.
  Future<Future<void> Function()> quickAlert(Product p, {double? drop}) async {
    final had = alerts.contains(p), before = targetFor(p);
    if (!had) await toggleAlert(p);
    final now = p.total;
    if (drop != null && now != null) {
      await setTarget(p, (now * (1 - drop)).roundToDouble());
    }
    return () async {
      if (!had && alerts.contains(p)) return toggleAlert(p);
      if (drop != null) await setTarget(p, before);
    };
  }

  @override
  void dispose() {
    _timer?.cancel();
    _firstSync?.cancel();
    _rebuildTimer?.cancel();
    _softTimer?.cancel();
    super.dispose();
  }
}

// Not final so tests can swap in an offline AppState(live: false).
AppState appState = AppState();

/// Rebuilds its child whenever locale, theme mode, or app state changes. On a tab or
/// screen that is not showing it waits, and rebuilds once when it shows again: prices
/// arriving from forty stores must not redraw five tabs each time.
class Reactive extends StatefulWidget {
  final WidgetBuilder builder;
  const Reactive(this.builder, {super.key});

  @override
  State<Reactive> createState() => _ReactiveState();
}

class _ReactiveState extends State<Reactive> {
  final _on = Listenable.merge([appLocale, appThemeMode, appState]);
  bool _showing = true;

  @override
  void initState() {
    super.initState();
    _on.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Coming back always builds again, because this value changed.
    _showing = TickerMode.valuesOf(context).enabled;
  }

  void _changed() {
    if (_showing) setState(() {});
  }

  @override
  void dispose() {
    _on.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// Product list order. Relevance = best search match first (the default).
enum SortBy { relevance, priceLow, priceHigh, popular, viewed, discount }

/// Sort that keeps equal items in their current (relevance) order.
void _stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final idx = [for (var i = 0; i < list.length; i++) (i, list[i])];
  idx.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  for (var i = 0; i < idx.length; i++) {
    list[i] = idx[i].$2;
  }
}

Map<String, List<int>> _timesJob(String raw) => {
  for (final e in (jsonDecode(raw) as Map).entries)
    '${e.key}': [for (final v in e.value as List) (v as num).toInt()],
};

/// The saved prices of Demo Snapshot Mode, grouped, and when they were read (epoch ms).
(List<eng.Product>, eng.SearchEngine, int) _demoJob(
  ByteData raw,
  Map<String, List<double>> histories,
  Map<String, eng.StoreFees>? fees,
) {
  final list = [
    for (final j in jsonDecode(utf8.decode(Uint8List.sublistView(raw))) as List)
      eng.Listing.fromJson(Map<String, dynamic>.from(j as Map)),
  ];
  final out = _groupJob(list, histories, fees);
  return (out.$1, out.$2, list.fold(0, (a, l) => math.max(a, l.at ?? 0)));
}

/// The regroup itself; top-level so it can run on another isolate. [fees] are
/// the user's delivery-fee edits, which a new isolate does not have.
(List<eng.Product>, eng.SearchEngine) _groupJob(
  List<eng.Listing> input,
  Map<String, List<double>> histories,
  Map<String, eng.StoreFees>? fees,
) {
  if (fees != null) {
    eng.StoreProfile.overrides
      ..clear()
      ..addAll(fees);
  }
  // Out-of-stock listings are dropped here, whatever their source. The same offer
  // from a sync and from a search keeps the reading that is newer.
  final all = <String, eng.Listing>{};
  for (final l in input) {
    final price = l.comingSoon ? double.infinity : l.price; // it has none yet
    if (!l.shown || !eng.Classifier.trusted(l.title, l.category, price)) {
      continue;
    }
    final key = '${l.store}|${l.url}', had = all[key];
    if (had == null || (l.at ?? 0) > (had.at ?? 0)) all[key] = l;
  }
  final grouped = eng.ProductMatcher.group(all.values.toList(), histories);
  return (grouped, eng.SearchEngine(grouped));
}
