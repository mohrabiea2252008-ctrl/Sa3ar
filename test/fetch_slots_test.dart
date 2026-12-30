// Part: #jo-only
// Stores that answer "too many requests" must not hold up the stores that work.
import 'dart:io';

import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('waiting out a 429 does not block other stores', () async {
    final servers = <HttpServer>[];
    for (var i = 1; i <= 6; i++) {
      final s = await HttpServer.bind('127.0.0.$i', 0);
      servers.add(s);
      s.listen((r) {
        if (i <= 5) {
          r.response.statusCode = 429;
          r.response.headers.set('retry-after', '3');
        } else {
          r.response.write('ok');
        }
        r.response.close();
      });
    }
    String url(int i) => 'http://127.0.0.${i + 1}:${servers[i].port}/';
    final busy = [
      for (var i = 0; i < 5; i++)
        for (var n = 0; n < 4; n++) HttpFetcher().get('${url(i)}$n'),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final clock = Stopwatch()..start();
    expect(await HttpFetcher().get(url(5)), 'ok');
    expect(clock.elapsedMilliseconds, lessThan(1500));
    await Future.wait(busy);
    for (final s in servers) {
      await s.close(force: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
  shopifyStarvation();
}

/// Shopify answers: a few laptop collections, and pages that take [delay] to arrive
/// (a store we are waiting on, e.g. after a 429).
class _Shop implements PageFetcher {
  final Duration delay;
  _Shop(this.delay);
  @override
  Future<String?> get(String url, {bool Function()? skip}) async {
    if (url.contains('collections.json')) {
      return '{"collections":[${[for (var i = 0; i < 4; i++) '{"title":"Gaming Laptops $i","handle":"laptops-$i","products_count":3}'].join(',')}]}';
    }
    await Future<void>.delayed(delay);
    return '{"products":[]}';
  }
}

void shopifyStarvation() {
  test('slow Shopify stores do not hold up another Shopify store', () async {
    final slow = [
      for (var i = 0; i < 6; i++)
        StoreSource(
          StoreCfg('Slow $i', 'https://slow$i.test'),
        ).fetch(Ctx(_Shop(const Duration(seconds: 3)), _Shop(Duration.zero))),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final clock = Stopwatch()..start();
    await StoreSource(const StoreCfg('Fast', 'https://fast.test'))
        .fetch(Ctx(_Shop(Duration.zero), _Shop(Duration.zero)));
    expect(clock.elapsedMilliseconds, lessThan(1000));
    await Future.wait(slow);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
