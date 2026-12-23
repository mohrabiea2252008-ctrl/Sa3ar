// The two products picked for a side-by-side look. Kept in memory only.
import 'package:flutter/foundation.dart';

import '../data/models.dart';
import 'app_state.dart';

class CompareState extends ChangeNotifier {
  final List<Product> _picked = [];

  /// The picks with today's prices.
  List<Product> get items => [
    for (final p in _picked) appState.productById(p.id) ?? p,
  ];

  bool has(Product p) => _picked.any((x) => x.id == p.id);

  /// Adds or removes [p]. A third pick replaces the older of the two.
  void toggle(Product p) {
    if (has(p)) {
      _picked.removeWhere((x) => x.id == p.id);
    } else {
      if (_picked.length == 2) _picked.removeAt(0);
      _picked.add(p);
    }
    notifyListeners();
  }

  void clear() {
    if (_picked.isEmpty) return;
    _picked.clear();
    notifyListeners();
  }
}

final compareState = CompareState();
