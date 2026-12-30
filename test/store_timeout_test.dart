// Part: #jo-only
// A store cut off by the time limit must keep what it already read (no network).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_application_1/engine/live.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Shopify store whose "laptops" collection answers and whose "graphics-cards" hangs.
class _HalfShop implements PageFetcher {
  @override
  Future<String?> get(String url, {bool Function()? skip}) {
    if (url.contains('/collections.json')) {
      return Future.value(
        jsonEncode({
          'collections': [
            {'title': 'Laptops', 'handle': 'laptops', 'products_count': 1},
            {
              'title': 'Graphics cards',
              'handle': 'graphics-cards',
              'products_count': 1,
            },
          ],
        }),
      );
    }
    if (url.contains('/laptops/products.json')) {
      return Future.value(
        jsonEncode({
          'products': [
            {
              'title': 'Lenovo LOQ 15 RTX 4060 Gaming Laptop',
              'handle': 'lenovo-loq-15',
              'variants': [
                {'price': '52999.00', 'available': true},
              ],
            },
          ],
        }),
      );
    }
    return Completer<String?>().future; // never answers
  }
}

class _NoWeb implements PageFetcher {
  @override
  Future<String?> get(String url, {bool Function()? skip}) async => null;
}

void main() {
  test(
    'a Shopify store that times out keeps the collections it already read',
    () async {
      final c = Ctx(_HalfShop(), _NoWeb());
      final s = StoreSource(
        const StoreCfg('Half Shop', 'https://half.example'),
      );
      await expectLater(
        s.fetch(c).timeout(const Duration(milliseconds: 300)),
        throwsA(isA<TimeoutException>()),
      );
      // What LiveRepository keeps after a timeout.
      expect(
        c.got.map((l) => l.title),
        contains('Lenovo LOQ 15 RTX 4060 Gaming Laptop'),
      );
    },
  );
}
