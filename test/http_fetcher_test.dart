// Part: #jo-only
// HttpFetcher against a local server that behaves like the Cloudflare-fronted stores
// measured on 2026-12-07 (no network needed).
import 'dart:io';

import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoWeb implements PageFetcher {
  @override
  Future<String?> get(String url, {bool Function()? skip}) async => null;
}

void main() {
  late HttpServer server;
  final seen = <(String ua, String accept)>[];
  String url(String path) => 'http://127.0.0.1:${server.port}$path';

  setUp(() async {
    seen.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((rq) {
      final ua = rq.headers.value('user-agent') ?? '';
      seen.add((ua, rq.headers.value('accept') ?? ''));
      // Like Games2Egypt: a fake Chrome is refused, an honest app is served.
      rq.response
        ..statusCode = ua == HttpFetcher.honestUa ? 200 : 403
        ..write('[{"ok": true}]');
      rq.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  test(
    '113: a website that does not exist is asked once, not for every page',
    () async {
      final f = HttpFetcher();
      expect(await f.get('https://no-such-store.invalid/a'), isNull);
      expect(f.why, 'address');
      final asked = f.requests;
      for (var i = 0; i < 20; i++) {
        expect(await f.get('https://no-such-store.invalid/$i'), isNull);
      }
      expect(f.requests, asked);
      expect(f.why, 'address');
    },
  );

  // Runs first: the learned identity is per host and lasts for the whole run.
  test(
    'a 403 is retried once as the honest app, then remembered per host',
    () async {
      final f = HttpFetcher();
      expect(await f.get(url('/a')), '[{"ok": true}]');
      expect(
        [for (final r in seen) r.$1],
        [HttpFetcher.ua, HttpFetcher.honestUa],
      );
      expect(await f.get(url('/b')), '[{"ok": true}]');
      expect(seen.length, 3, reason: 'the next page goes honest straight away');
      expect(seen.last.$1, HttpFetcher.honestUa);
    },
  );

  test('JSON endpoints are requested as JSON, not as a page visit', () async {
    expect(
      await Ctx(HttpFetcher(), _NoWeb()).text(url('/products.json')),
      isNotNull,
    );
    expect(seen, isNotEmpty);
    expect(seen.every((r) => r.$2 == 'application/json'), isTrue);
  });
}
