// Part: #jo-only
// December 2026 audit: accounts, saved data, online search and the AI loop.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_application_1/core/ai.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/data/sa3ar_repository.dart';
import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

class _Cloud extends Sa3arRepository {
  final remote = <String>{};
  bool offline = false;
  Completer<void>? gate;

  @override
  Future<void> watch(String id, String name, double price) async {
    if (offline) throw StateError('offline');
    remote.add(id);
  }

  @override
  Future<void> unwatch(String id) async {
    if (offline) throw StateError('offline');
    remote.remove(id);
  }

  @override
  Future<Set<String>> mergeWatchlist(
    Map<String, ({String name, double price})> local,
  ) async {
    await gate?.future;
    if (offline) throw StateError('offline');
    remote.addAll(local.keys);
    return {...remote};
  }
}

class _Pages implements PageFetcher {
  final Map<String, String> pages;
  final asked = <String>[];
  _Pages(this.pages);
  @override
  Future<String?> get(String url, {bool Function()? skip}) async {
    asked.add(url);
    for (final e in pages.entries) {
      if (url.contains(e.key)) return e.value;
    }
    return null;
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'a product untracked offline stays untracked after the next sign-in',
    () async {
      final cloud = _Cloud();
      final s = AppState(live: false, seed: buildCatalog(), repository: cloud);
      await s.start();
      s.signIn();
      await settle();
      final p = s.products.first;
      await s.toggleAlert(p);
      expect(cloud.remote, {p.id});
      cloud.offline = true;
      await s.toggleAlert(p); // removed while offline
      cloud.offline = false;
      s.signIn();
      await settle();
      expect(s.alerts, isEmpty);
      expect(cloud.remote, isEmpty);
    },
  );

  test(
    "signing out during the sync does not leave the account's list behind",
    () async {
      final cloud = _Cloud()..gate = Completer<void>();
      final s = AppState(live: false, seed: buildCatalog(), repository: cloud);
      await s.start();
      cloud.remote.add(s.products.first.id);
      s.signIn();
      await settle();
      s.signOut();
      cloud.gate!.complete();
      await settle();
      expect(s.alerts, isEmpty);
    },
  );

  test('one damaged store cache does not wipe the others', () async {
    final at = DateTime.now().toIso8601String();
    SharedPreferences.setMockInitialValues({
      'cache_stores_v3': ['Sigma Computer', 'Compumarts'],
      'cache_v3_Sigma Computer': '{broken',
      'cache_v3_Compumarts': jsonEncode({
        'at': at,
        'items': [
          {
            'feed': 'Compumarts',
            'store': 'Compumarts',
            'title': 'MSI RTX 4060 8GB',
            'url': 'https://c.test/1',
            'category': 'GPU',
            'price': 17000,
            'inStock': true,
          },
        ],
      }),
    });
    final got = await LiveRepository().loadCache();
    expect(got.map((l) => l.store), ['Compumarts']);
  });

  test(
    'a store re-added under the same name starts without the old prices',
    () async {
      final r = LiveRepository();
      await r.loadCustom();
      expect(await r.addStore('My Shop', 'shop-one.com'), isNull);
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('cache_stores_v3', ['My Shop']);
      await sp.setString('cache_v3_My Shop', '{}');
      await r.removeStore('My Shop');
      expect(sp.getString('cache_v3_My Shop'), isNull);
      expect(sp.getStringList('cache_stores_v3'), isEmpty);
    },
  );

  test('online search reaches PrestaShop stores', () async {
    final web = _Pages({
      'controller=search': jsonEncode({
        'products': [
          {
            'name': 'MSI RTX 4060 8GB',
            'price_amount': 17000,
            'url': 'https://p.test/1',
            'availability': 'available',
          },
        ],
      }),
    });
    final r = await StoreSource(const StoreCfg('P', 'https://p.test'))
        .search(Ctx(web, web), 'rtx 4060');
    expect(r.map((l) => l.price), [17000]);
  });

  test('online search reaches OpenCart stores', () async {
    final card =
        '<div class="product-thumb"><div class="name"><a href="/a">MSI RTX 4060 8GB</a></div>'
        '<div class="price">17,000 EGP</div></div>';
    final web = _Pages({'route=product/search': card.padRight(2000)});
    final r = await StoreSource(const StoreCfg('O', 'https://o.test'))
        .search(Ctx(web, web), 'rtx 4060');
    expect(r.map((l) => l.price), [17000]);
  });

  test('a search path encodes spaces as %20, a query string as +', () {
    const path = StoreCfg(
      'E',
      'https://e.test',
      search: 'https://e.test/search/{q}',
    );
    const query = StoreCfg(
      'E',
      'https://e.test',
      search: 'https://e.test/s?q={q}',
    );
    expect(
      path.searchUrl('gaming laptop'),
      endsWith('/search/gaming%20laptop'),
    );
    expect(query.searchUrl('gaming laptop'), endsWith('?q=gaming+laptop'));
  });

  group('AI agent', () {
    AiReply text(String s) => AiReply([
      {'type': 'text', 'text': s},
    ], 'end_turn');

    test('a refused message does not break the next one', () async {
      final sent = <List<Map<String, dynamic>>>[];
      final replies = [const AiReply([], 'refusal'), text('ok')];
      final a = AiAgent(
        system: 's',
        tools: const [],
        ask: (messages, {required answerNow}) async {
          sent.add([...messages]);
          return replies.removeAt(0);
        },
      );
      await a.send('bad');
      expect(await a.send('rtx 4060'), 'ok');
      expect(sent.last.length, 1); // no empty assistant turn in the history
    });

    test('a failed turn is dropped from the history', () async {
      var n = 0;
      final sizes = <int>[];
      final a = AiAgent(
        system: 's',
        tools: const [],
        ask: (messages, {required answerNow}) async {
          sizes.add(messages.length);
          if (n++ == 0) throw const AiException('down');
          return text('ok');
        },
      );
      await expectLater(a.send('one'), throwsA(isA<AiException>()));
      await a.send('two');
      expect(sizes, [1, 1]);
    });
  });
}
