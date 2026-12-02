// The user's PC build: which product sits in each slot, plus budget and use for the
// auto-builder. Parts come from the live catalog in AppState; the rules live in engine/builder.dart.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import 'app_state.dart';

class BuildState extends ChangeNotifier {
  BuildState() {
    load();
  }

  final Map<Slot, String> _ids = {};
  BuildUse use = BuildUse.gaming;
  double budget = 60000;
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

  void clear() {
    _ids.clear();
    _changed();
  }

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
  void generate() {
    var cap = budget;
    for (var i = 0; i < 6; i++) {
      final b = autoBuild(appState.catalog, cap, use);
      _ids
        ..clear()
        ..addAll({for (final e in b.entries) e.key: e.value.id});
      _rev = -1;
      final over = delivered - budget;
      if (over <= 0 || cap <= 0) break;
      cap -= over + 1; // leave room for the fees and delivery, then re-plan
    }
    _changed();
  }

  List<Check> get checks => checkBuild(parts);
  int get watts => systemWatts(parts);
  int get recommendedWatts => recommendedPsu(watts);

  /// Shelf prices only.
  double get total => buildTotal(parts);

  /// What the build really costs: cheapest way to buy it, with fees and delivery.
  double get delivered => cart.split?.total ?? total;

  /// Cheapest complete build that exists right now (shown when the budget is too low).
  double get minimum => minimumBuild(appState.catalog, use);
  CartResult get cart => optimizeCart(
    parts.values.toList(),
    appState.enginePay,
    appState.governorate,
  );

  void _changed() {
    _rev = -1;
    notifyListeners();
    _save();
  }

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString('build_v1');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final slots = j['slots'] as Map<String, dynamic>? ?? const {};
      for (final s in Slot.values) {
        if (slots[s.name] case final String id) _ids[s] = id;
      }
      use = BuildUse.values.asNameMap()[j['use']] ?? use;
      budget = (j['budget'] as num?)?.toDouble() ?? budget;
      _rev = -1;
      notifyListeners();
    } catch (_) {} // corrupt or missing: start empty
  }

  Future<void> _save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        'build_v1',
        jsonEncode({
          'slots': {for (final e in _ids.entries) e.key.name: e.value},
          'use': use.name,
          'budget': budget,
        }),
      );
    } catch (_) {}
  }
}

final buildState = BuildState();
