// The user's PC build: which product sits in each slot, plus budget and use for the
// auto-builder. Parts come from the live catalog in AppState; the rules live in engine/builder.dart.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import 'app_state.dart';
import 'strings.dart';

/// GPU's share of the CPU + GPU price, and what it means for a gaming build.
/// Balanced when the GPU costs about 1.2x to 3.5x the CPU (share 0.55 to 0.78).
/// shortcut: price stands in for speed, swap in benchmark scores if a source is added.
({double share, String key}) gpuBalance(double cpu, double gpu) {
  final share = gpu / math.max(1, cpu + gpu);
  return (
    share: share,
    key: share < 0.55
        ? 'balance_gpu_low'
        : share > 0.78
        ? 'balance_cpu_low'
        : 'balance_ok',
  );
}

/// One saved PC: its parts by product id, and what it is for.
class SavedBuild {
  String name; // '' = "Build 1", "Build 2"... in the app's language
  final Map<Slot, String> ids;
  BuildUse use;
  double budget;
  SavedBuild({
    this.name = '',
    Map<Slot, String>? ids,
    this.use = BuildUse.gaming,
    this.budget = 60000,
  }) : ids = ids ?? {};

  SavedBuild copy([String? name]) => SavedBuild(
    name: name ?? this.name,
    ids: Map.of(ids),
    use: use,
    budget: budget,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'slots': {for (final e in ids.entries) e.key.name: e.value},
    'use': use.name,
    'budget': budget,
  };

  factory SavedBuild.fromJson(Map<String, dynamic> j) {
    final slots = j['slots'] as Map<String, dynamic>? ?? const {};
    return SavedBuild(
      name: j['name'] as String? ?? '',
      ids: {
        for (final s in Slot.values)
          if (slots[s.name] case final String id) s: id,
      },
      use: BuildUse.values.asNameMap()[j['use']] ?? BuildUse.gaming,
      budget: (j['budget'] as num?)?.toDouble() ?? 60000,
    );
  }
}

class BuildState extends ChangeNotifier {
  BuildState() {
    load();
  }

  /// Every saved build; there is always at least one, and [active] is on screen.
  final List<SavedBuild> builds = [SavedBuild()];
  int active = 0;
  SavedBuild get _now => builds[active];
  Map<Slot, String> get _ids => _now.ids;
  static const maxBuilds = 12;

  void openBuild(int i) {
    if (i < 0 || i >= builds.length || i == active) return;
    active = i;
    _changed();
  }

  /// Starts an empty build and opens it.
  void newBuild() => _add(SavedBuild(use: use, budget: budget));

  void duplicateBuild(int i, String name) => _add(builds[i].copy(name));

  void _add(SavedBuild b) {
    if (builds.length >= maxBuilds) return;
    builds.add(b);
    active = builds.length - 1;
    _changed();
  }

  void renameBuild(int i, String name) {
    builds[i].name = name.trim();
    _changed();
  }

  /// Deletes build [i] and returns how to bring it back.
  VoidCallback deleteBuild(int i) {
    final gone = builds.removeAt(i), was = active;
    final last = builds.isEmpty;
    if (last) builds.add(SavedBuild()); // there is always one to show
    if (active > i || active >= builds.length) {
      active = math.max(0, active - 1);
    }
    _changed();
    return () {
      if (last && builds.length == 1 && builds.first.ids.isEmpty)
        builds.clear();
      builds.insert(math.min(i, builds.length), gone);
      active = math.min(was, builds.length - 1);
      _changed();
    };
  }

  BuildUse get use => _now.use;
  set use(BuildUse u) => _now.use = u;
  double get budget => _now.budget;
  set budget(double b) => _now.budget = b;
  int _rev = -1;
  Map<Slot, eng.Product> _parts = const {};

  /// Parts that are in the build and still in the catalog.
  Map<Slot, eng.Product> get parts {
    if (_rev != appState.catalog.hashCode) {
      _rev = appState.catalog.hashCode;
      final byId = {for (final p in appState.catalog) p.id: p};
      _parts = {
        for (final e in _ids.entries)
          if (byId[e.value] case final p?) e.key: p,
      };
    }
    return _parts;
  }

  /// True when the saved part for [s] is no longer sold anywhere. False while the
  /// catalog is still loading.
  bool soldOut(Slot s) =>
      _ids.containsKey(s) &&
      parts[s] == null &&
      !appState.isLoading &&
      appState.catalog.isNotEmpty;

  /// In-stock products for [s], cheapest first.
  List<eng.Product> options(Slot s) => [
    for (final p in appState.catalog)
      if (p.category == slotCategory[s] && cheapest(p) != null) p,
  ]..sort((a, b) => cheapest(a)!.compareTo(cheapest(b)!));

  /// False when putting [p] in [s] adds a compatibility error.
  bool fits(Slot s, eng.Product p) {
    int errors(Map<Slot, eng.Product> b) =>
        checkBuild(b).where((c) => c.level == CheckLevel.error).length;
    final without = Map.of(parts)..remove(s);
    return errors({...without, s: p}) <= errors(without);
  }

  void pick(Slot s, eng.Product p) {
    _ids[s] = p.id;
    _changed();
  }

  void remove(Slot s) {
    _ids.remove(s);
    _changed();
  }

  /// Empties the open build and returns how to undo it.
  VoidCallback clear() {
    final undo = keep();
    _ids.clear();
    _changed();
    return undo;
  }

  /// Remembers the open build's parts as they are now; call the result to put them back.
  VoidCallback keep() {
    final b = _now, was = Map.of(b.ids);
    return () {
      b.ids
        ..clear()
        ..addAll(was);
      _changed();
    };
  }

  /// The slot a catalog category fills, or null for things that are not PC parts.
  static Slot? slotFor(String category) =>
      slotCategory.entries.where((e) => e.value == category).firstOrNull?.key;

  void setUse(BuildUse u) {
    use = u;
    _changed();
  }

  void setBudget(double b) {
    budget = b;
    _changed();
  }

  /// Replaces the build with the best compatible parts for [budget] and [use], keeping the
  /// delivered total (parts + payment fee + delivery to the chosen region) at or under budget.
  /// Returns false, and keeps the current build, when there is nothing to build from.
  bool generate() {
    var cap = budget;
    for (var i = 0; i < 6; i++) {
      final b = autoBuild(appState.catalog, cap, use);
      if (b.isEmpty) return false;
      _ids
        ..clear()
        ..addAll({for (final e in b.entries) e.key: e.value.id});
      _rev = -1;
      final over = delivered - budget;
      if (over <= 0 || cap <= 0) break;
      cap -= over + 1; // leave room for the fees and delivery, then re-plan
    }
    _changed();
    return true;
  }

  List<Check> get checks => checkBuild(parts);
  int get watts => systemWatts(parts);
  int get recommendedWatts => recommendedPsu(watts);

  /// Shelf prices only.
  double get total => buildTotal(parts);

  /// What the build really costs: cheapest way to buy it, with fees and delivery.
  double get delivered => cart.split?.total ?? total;

  /// Cheapest complete build that exists right now (shown when the budget is too low).
  /// The budget slider asks on every redraw; worked out once per catalogue and use.
  double get minimum {
    final now = appState.catalog;
    if (!identical(_leastFor, now)) {
      _leastFor = now;
      _least.clear();
    }
    return _least[use] ??= minimumBuild(now, use);
  }

  List<eng.Product>? _leastFor;
  final _least = <BuildUse, double>{};

  /// Asked for many times per frame, worked out once per change.
  CartResult get cart {
    final now = parts, pay = appState.enginePay, region = appState.governorate;
    if (!identical(_cartFor, now) || _cartPay != pay || _cartRegion != region) {
      _cartFor = now;
      _cartPay = pay;
      _cartRegion = region;
      _cart = optimizeCart(now.values.toList(), pay, region);
    }
    return _cart;
  }

  Map<Slot, eng.Product>? _cartFor;
  eng.PayMethod? _cartPay;
  Governorate? _cartRegion;
  CartResult _cart = const CartResult(null, null);

  /// A build's name, or "Build 2" when it has none.
  String nameOf(int i) =>
      builds[i].name.isEmpty ? t('build_n', {'n': '${i + 1}'}) : builds[i].name;

  void _changed() {
    _rev = -1;
    notifyListeners();
    _save();
  }

  Future<void>? _loading;

  /// Reads the saved builds, once: a second read landing late would undo a fresh change.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final many = sp.getString('builds_v2');
      final one = sp.getString(
        'build_v1',
      ); // versions before 1.2.1 kept a single build
      if (many == null && one == null) return;
      final List<SavedBuild> got;
      var at = 0;
      if (many != null) {
        final j = jsonDecode(many) as Map<String, dynamic>;
        got = [
          for (final b in j['builds'] as List)
            SavedBuild.fromJson(b as Map<String, dynamic>),
        ];
        at = (j['active'] as num?)?.toInt() ?? 0;
      } else {
        got = [SavedBuild.fromJson(jsonDecode(one!) as Map<String, dynamic>)];
      }
      if (got.isEmpty) return;
      builds
        ..clear()
        ..addAll(got);
      active = at.clamp(0, got.length - 1);
      _rev = -1;
      notifyListeners();
    } catch (_) {} // corrupt or missing: start empty
  }

  Future<void> _save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        'builds_v2',
        jsonEncode({
          'active': active,
          'builds': [for (final b in builds) b.toJson()],
        }),
      );
      // The old key stays in step, so going back to 1.2.0 still finds the build.
      await sp.setString('build_v1', jsonEncode(_now.toJson()));
    } catch (_) {}
  }
}

final buildState = BuildState();
