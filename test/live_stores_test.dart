// Part: #jo-only
// Hits real store websites. Skipped unless LIVE=1:  LIVE=1 flutter test test/live_stores_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoWeb implements PageFetcher {
  @override
  Future<String?> get(String url, {bool Function()? skip}) async => null;
}

// Find: #unit-test #jo-only
void main() {
  final live = Platform.environment['LIVE'] == '1';
  final only = Platform.environment['STORES']?.split(',');

  // Custom sources too (no WebView here, so JS-only stores need the device).
  final sources = [
    for (final s in <LiveSource>[
      Games2EgyptSource(),
      EgyptGameStoreSource(),
      Carry1stSource(),
      AmazonEgyptSource(),
      NoonEgyptSource(),
      for (final cfg in kStores) StoreSource(cfg),
    ])
      if (only == null || only.contains(s.name)) s,
  ];

  Future<int> check(LiveSource s) async {
    final clock = Stopwatch()..start();
    final h = HttpFetcher();
    final c = Ctx(h, _NoWeb());
    // Like the app: after the time limit, keep what was already read.
    List<Listing> raw;
    var cut = '';
    try {
      raw = await s.fetch(c).timeout(const Duration(seconds: 90));
    } on TimeoutException {
      c.stop = true;
      cut = ' TIME LIMIT';
      raw = List.of(c.got);
    }
    // What users would see: in stock and passing the trust filter.
    final seen = <String>{};
    final found = [
      for (final l in raw)
        if (l.sellable &&
            Classifier.trusted(l.title, l.category, l.price) &&
            seen.add(l.url))
          l,
    ];
    final cats = <String, int>{};
    for (final l in found) {
      cats[l.category] = (cats[l.category] ?? 0) + 1;
    }
    int n(bool Function(Listing) f) => found.where(f).length;
    final mid = found.length ~/ 2;
    // ignore: avoid_print
    print(
      'STORE ${s.name}: ${found.length} listings (raw ${raw.length}, HTTP ${h.status}, '
      '${h.requests} requests, ${h.failures} failed) in ${clock.elapsed.inSeconds}s$cut | '
      'sold out ${raw.where((l) => !l.inStock).length}, stock stated ${n((l) => l.stockKnown)}, '
      'no photo ${n((l) => (l.imageUrl ?? '').isEmpty)}, '
      'bad link ${n((l) => Uri.tryParse(l.url)?.hasAuthority != true)}, '
      'discounted ${n((l) => l.oldPrice != null)} | $cats\n'
      '${[for (final l in found.skip(mid).take(3)) '    ${l.title} = ${l.price}${l.oldPrice == null ? '' : ' (was ${l.oldPrice})'} ${l.url}'].join('\n')}',
    );
    return found.length;
  }

  // All stores at the same time, as the app does.
  final running = <String, Future<int>>{};
  for (final s in sources) {
    test(
      'live: ${s.name}',
      () async {
        // Six stores at a time, as LiveRepository.refresh does.
        final gate = Pool(6);
        for (final x in sources) {
          running.putIfAbsent(
            x.name,
            () => gate.run(() => check(x)).catchError((Object _) => -1),
          );
        }
        expect(await running[s.name], greaterThan(0));
      },
      skip: live ? false : 'set LIVE=1 to hit real stores',
      timeout: const Timeout(Duration(minutes: 15)),
    );
  }
}
