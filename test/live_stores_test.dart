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

void main() {
  final live = Platform.environment['LIVE'] == '1';
  final only = Platform.environment['STORES']?.split(',');

  // Custom sources too (no WebView here, so JS-only stores need the device).
  final sources = <LiveSource>[
    Games2EgyptSource(),
    EgyptGameStoreSource(),
    for (final cfg in kStores) StoreSource(cfg),
  ];
  for (final s in sources) {
    if (only != null && !only.contains(s.name)) continue;
    test(
      'live: ${s.name}',
      () async {
        final clock = Stopwatch()..start();
        final h = HttpFetcher();
        final c = Ctx(h, _NoWeb());
        // Like the app: after the time limit, keep what was already read.
        List<Listing> raw;
        try {
          raw = await s.fetch(c).timeout(const Duration(seconds: 170));
        } on TimeoutException {
          c.stop = true;
          raw = List.of(c.got);
        }
        // What users would see: in stock and passing the trust filter.
        final found = [
          for (final l in raw)
            if (l.sellable && Classifier.trusted(l.title, l.category, l.price))
              l,
        ];
        final cats = <String, int>{};
        for (final l in found) {
          cats[l.category] = (cats[l.category] ?? 0) + 1;
        }
        // ignore: avoid_print
        print(
          '${s.name}: ${found.length} listings (raw ${raw.length}, last HTTP ${h.status}, '
          '${h.requests} requests) in ${clock.elapsed.inSeconds}s $cats\n'
          '  e.g. ${found.take(3).map((l) => '${l.title} = ${l.price}').join(' | ')}',
        );
        expect(found, isNotEmpty);
      },
      skip: live ? false : 'set LIVE=1 to hit real stores',
      timeout: const Timeout(Duration(minutes: 4)),
    );
  }
}
