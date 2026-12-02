// Hits real store websites. Skipped unless LIVE=1:  LIVE=1 flutter test test/live_stores_test.dart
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

  for (final cfg in kStores) {
    if (only != null && !only.contains(cfg.name)) continue;
    test(
      'live: ${cfg.name}',
      () async {
        final clock = Stopwatch()..start();
        final s = StoreSource(cfg);
        final c = Ctx(HttpFetcher(), _NoWeb());
        final raw = await s.fetch(c).timeout(const Duration(seconds: 120));
        // What users would see: in stock and passing the trust filter.
        final found = [
          for (final l in raw)
            if (l.sellable && Classifier.trusted(l.title, l.category, l.price)) l,
        ];
        final cats = <String, int>{};
        for (final l in found) {
          cats[l.category] = (cats[l.category] ?? 0) + 1;
        }
        // ignore: avoid_print
        print(
          '${cfg.name}: ${found.length} listings in ${clock.elapsed.inSeconds}s $cats\n'
          '  e.g. ${found.take(3).map((l) => '${l.title} = ${l.price}').join(' | ')}',
        );
        expect(found, isNotEmpty);
      },
      skip: live ? false : 'set LIVE=1 to hit real stores',
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
