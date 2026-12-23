// Plain-word answers built from what the app knows: is this discount real, how will this
// PC run, and how do two products differ. No network and no widgets, so it is easy to test.
import 'dart:math' as math;

import 'builder.dart';
import 'core.dart';

// ---------------------------------------------------------------- best price

/// A price further above the cheapest one than this is nearly always another product (a
/// whole PC named after its processor, a bundle), so it never counts as "money saved".
const _comparable = 1.6;

/// What the cheapest store saves against the dearest one, in whole pounds. [totals] are
/// (store, final price). Null when fewer than two stores have a comparable price, or when
/// the difference is too small to mention.
double? storeSaving(Iterable<(String, double)> totals) {
  final best = <String, double>{};
  for (final (store, v) in totals) {
    if (v > 0 && v < (best[store] ?? double.infinity)) best[store] = v;
  }
  if (best.length < 2) return null;
  final lo = best.values.reduce(math.min);
  final hi = best.values.where((v) => v <= lo * _comparable).reduce(math.max);
  final saved = (hi.round() - lo.round()).toDouble();
  return saved >= 10 ? saved : null;
}

// ---------------------------------------------------------------- real deal?

enum PriceTruth { lowest, normal, markedUp }

/// The readings of the last 30 days, oldest first. Undated ones (old app versions) are kept.
({List<double> prices, List<DateTime?> times}) last30Days(
  List<double> history,
  List<DateTime?> times, {
  DateTime? today,
}) {
  final now = today ?? DateTime.now();
  final p = <double>[];
  final t = <DateTime?>[];
  for (var i = 0; i < history.length; i++) {
    final at = i < times.length ? times[i] : null;
    if (at != null && now.difference(at).inDays > 30) continue;
    final last = t.isEmpty ? null : t.last;
    // One point a day, that day's lowest: a cheaper shop that answers one sync and misses
    // the next is not a price going up and down.
    if (at != null &&
        last != null &&
        at.year == last.year &&
        at.month == last.month &&
        at.day == last.day) {
      if (history[i] < p.last) p.last = history[i];
      continue;
    }
    p.add(history[i]);
    t.add(at);
  }
  // The line always ends at the price of today.
  if (p.isNotEmpty && p.last != history.last) {
    p.add(history.last);
    t.add(times.length >= history.length ? times[history.length - 1] : null);
  }
  return (prices: p, times: t);
}

/// Judges a price only against prices the app read itself. Null until there are at least
/// three readings over a week or more: before that nobody can honestly say.
PriceTruth? priceTruth(
  double now,
  double? was,
  List<double> history,
  List<DateTime?> times, {
  DateTime? today,
}) {
  final t = today ?? DateTime.now();
  final past = <double>[];
  var oldest = t;
  for (var i = 0; i < history.length && i < times.length; i++) {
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
  // "Was 20,000" when it never cost more than 17,000 in our records.
  if (was != null && was > now && was > high * 1.05) return PriceTruth.markedUp;
  // Raised and then "discounted" back to where it was.
  if (was != null && was > now) {
    final usual = ([...past]..sort())[past.length ~/ 2];
    if (high > usual * 1.05 && now >= usual * 0.99) return PriceTruth.markedUp;
  }
  // Under everything we saw, or back at the bottom of a price that does move.
  if (now < low * 0.99 || (now <= low * 1.001 && high > low * 1.01)) {
    return PriceTruth.lowest;
  }
  return PriceTruth.normal;
}

// ---------------------------------------------------------------- how will it run?

/// Graphics cards by speed, RTX 4060 = 100. Rounded from public reviews of games at
/// 1080p and 1440p: a guide for choosing, not a benchmark of ours.
const _gpuSpeed = {
  'RTX 5090': 360, 'RTX 5080': 245, 'RTX 5070 TI': 215, 'RTX 5070': 175, //
  'RTX 5060 TI': 140, 'RTX 5060': 120, 'RTX 5050': 82,
  'RTX 4090': 290, 'RTX 4080 SUPER': 232, 'RTX 4080': 228,
  'RTX 4070 TI SUPER': 200, 'RTX 4070 TI': 185, 'RTX 4070 SUPER': 170,
  'RTX 4070': 150, 'RTX 4060 TI': 120, 'RTX 4060': 100,
  'RTX 3090 TI': 185, 'RTX 3090': 172, 'RTX 3080 TI': 170, 'RTX 3080': 157,
  'RTX 3070 TI': 130, 'RTX 3070': 123, 'RTX 3060 TI': 108, 'RTX 3060': 82,
  'RTX 3050': 58, 'RTX 2060': 65, 'GTX 1660 SUPER': 57, 'GTX 1660 TI': 57,
  'GTX 1660': 50, 'GTX 1650': 36,
  'RX 9070 XT': 205, 'RX 9070': 182, 'RX 9060 XT': 128,
  'RX 7900 XTX': 240, 'RX 7900 XT': 205, 'RX 7900 GRE': 165,
  'RX 7800 XT': 155, 'RX 7700 XT': 133, 'RX 7600 XT': 102, 'RX 7600': 95,
  'RX 6950 XT': 172, 'RX 6900 XT': 162, 'RX 6800 XT': 152, 'RX 6800': 133,
  'RX 6750 XT': 114, 'RX 6700 XT': 107, 'RX 6650 XT': 88, 'RX 6600 XT': 83,
  'RX 6600': 73, 'RX 6500 XT': 37,
  'ARC B580': 105, 'ARC B570': 90, 'ARC A770': 88, 'ARC A750': 82,
};

/// Frames a processor can keep up with in a heavy game, whatever the card.
int? _cpuFrames(String name) {
  final t = name.toLowerCase();
  if (t.contains('x3d')) return 210;
  final m =
      RegExp(r'ryzen\s*([3579])\s*(?:pro\s*)?(\d)\d{3}').firstMatch(t) ??
      RegExp(r'\br([3579])[\s-]*(\d)\d{3}').firstMatch(t);
  if (m != null) {
    final gen = int.parse(m[2]!), low = m[1] == '3';
    final base = switch (gen) {
      >= 9 => 185,
      7 || 8 => 165,
      5 || 6 => 130,
      3 || 4 => 100,
      _ => 75,
    };
    return low ? (base * 0.85).round() : base;
  }
  if (RegExp(r'ultra\s*[3579]').hasMatch(t)) return 170;
  final i = RegExp(r'\bi([3579])[\s-]*(\d{4,5})').firstMatch(t);
  if (i == null) return null;
  final gen = i[2]!.length == 5
      ? int.parse(i[2]!.substring(0, 2))
      : int.parse(i[2]![0]);
  final base = switch (gen) {
    >= 14 => 175,
    13 => 170,
    12 => 145,
    10 || 11 => 110,
    _ => 80,
  };
  return i[1] == '3' ? (base * 0.8).round() : base;
}

/// The part that holds the PC back in games.
enum Holds { cpu, gpu, nothing }

class PcCheck {
  /// Average frames in a heavy game at high settings: 1080p, 1440p, 4K.
  final int fhd, qhd, uhd;
  final Holds holds;
  const PcCheck(this.fhd, this.qhd, this.uhd, this.holds);
}

/// Null when the card or processor is not one we have numbers for: no guess is shown.
PcCheck? pcCheck(String cpuName, String gpuName) {
  final key = Classifier.modelKey('GPU', gpuName) ?? '';
  int? speed;
  var best = 0;
  _gpuSpeed.forEach((k, v) {
    if ((key == k || key.startsWith('$k ')) && k.length > best) {
      best = k.length;
      speed = v;
    }
  });
  final cpu = _cpuFrames(cpuName);
  if (speed == null || cpu == null) return null;
  int at(double share) => math.min(speed! * share, cpu.toDouble()).round();
  final raw = speed! * 0.8; // 1080p high
  return PcCheck(
    at(0.8),
    at(0.55),
    at(0.28),
    raw > cpu * 1.15
        ? Holds.cpu
        : raw < cpu * 0.45
        ? Holds.gpu
        : Holds.nothing,
  );
}

// ---------------------------------------------------------------- side by side

/// Facts read from a product's title, in a fixed order. Only what the title says.
Map<String, String> specsOf(String category, String name) {
  final t = name.toLowerCase();
  final out = <String, String>{};
  void put(String k, String? v) {
    if (v != null && v.isNotEmpty) out[k] = v;
  }

  String? hit(String re, [int g = 0]) => RegExp(re).firstMatch(t)?.group(g);
  final slot = slotCategory.entries
      .where((e) => e.value == category)
      .firstOrNull;
  final s = slot == null ? null : Spec.of(category, name);
  if (category == 'Laptops' || category == 'Prebuilt PCs') {
    put(
      'cpu',
      hit(
        r'(core )?ultra ?[3579] ?-?\d{3}[a-z]{0,2}|(core )?i[3579][ -]?\d{4,5}[a-z]{0,2}|ryzen (ai )?[3579] ?(hx )?\d{3,4}[a-z0-9]{0,3}|\bm[1-5]( pro| max)?\b',
      )?.toUpperCase(),
    );
    put(
      'gpu',
      hit(r'(rtx|gtx|rx|arc) ?[ab]?\d{3,4}( ?ti| ?xt| ?super)?')?.toUpperCase(),
    );
    put(
      'ram',
      hit(r'\b(\d{1,3}) ?gb (ram|ddr|lpddr|memory)', 1) ??
          hit(r'\b(8|16|24|32|64) ?gb\b', 1),
    );
    if (out['ram'] case final r?) out['ram'] = '$r GB';
    put('storage', hit(r'\b\d ?tb\b|\b(256|500|512) ?gb\b')?.toUpperCase());
    put('screen', hit(r'\b(1[0-9](\.\d)?) ?("|”|inch|-inch)', 1));
    if (out['screen'] case final r?) out['screen'] = '$r"';
    put('hz', hit(r'\b(\d{2,3}) ?hz', 1));
    if (out['hz'] case final r?) out['hz'] = '$r Hz';
  } else {
    put('model', Classifier.modelKey(category, name));
    put('socket', s?.socket);
    if (s?.ddr != null) put('ddr', 'DDR${s!.ddr}');
    if (s?.gb != null) {
      put(
        category == 'RAM' ? 'ram' : 'storage',
        s!.gb! >= 1000 ? '${(s.gb! / 1000).round()} TB' : '${s.gb} GB',
      );
    }
    if (category == 'GPU')
      put(
        'vram',
        hit(r'\b(\d{1,2}) ?gb?\b', 1) == null
            ? null
            : '${hit(r'\b(\d{1,2}) ?gb?\b', 1)} GB',
      );
    if ((s?.watts ?? 0) > 0 && (category == 'CPU' || category == 'GPU')) {
      put('watts', '${s!.watts} W');
    }
    if (s?.psuWatts != null) put('watts', '${s!.psuWatts} W');
    put(
      'screen',
      category == 'Monitors' || category == 'TVs'
          ? hit(r'\b(\d{2,3}(\.\d)?) ?("|”|inch|-inch)', 1)
          : null,
    );
    if (out['screen'] case final r?) out['screen'] = '$r"';
    if (category == 'Monitors' || category == 'TVs') {
      put('hz', hit(r'\b(\d{2,3}) ?hz', 1));
      if (out['hz'] case final r?) out['hz'] = '$r Hz';
    }
  }
  return out;
}
