// Part: #jo-only
import 'package:flutter_application_1/core/share_build.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

Product _p(String name, String cat, String store, double base) => Product(
  id: name,
  name: name,
  category: cat,
  offers: [
    Offer(store: store, base: base, fees: StoreProfile.fees(store, base)),
  ],
  history: const [],
);

void main() {
  test(
    'share text lists each part, its store and price, then the total in EGP',
    () {
      final gpu = _p('MSI RTX 4060 Ventus 8GB', 'GPU', 'Sigma Computer', 16000);
      final psu = _p(
        'Cooler Master 650W Bronze PSU',
        'PSU',
        'Compumarts',
        3000,
      );
      final parts = {Slot.gpu: gpu, Slot.psu: psu};
      final plan = CartPlan(
        {gpu: gpu.offers.first, psu: psu.offers.first},
        19180, // 19,000 shelf + 180 delivery & fees
        const {'Sigma Computer': 16090, 'Compumarts': 3090},
      );
      final text = buildShareText(parts, plan);
      expect(text, contains('GPU: MSI RTX 4060 Ventus 8GB'));
      expect(text, contains('Sigma Computer · ${egp(16000)}'));
      expect(text, contains('Compumarts · ${egp(3000)}'));
      expect(text, contains('Delivery & fees: ${egp(180)}'));
      expect(text, contains('Total: ${egp(19180)}'));
      expect(text.trimRight(), endsWith(kShareTagline));
    },
  );

  test(
    'without a cart plan the total is the shelf sum and no fee line appears',
    () {
      final ram = _p('Kingston Fury 2x8GB DDR5', 'RAM', 'Sigma Computer', 3000);
      final text = buildShareText({Slot.ram: ram}, null);
      expect(text, contains('Total: ${egp(3000)}'));
      expect(text, isNot(contains('Delivery & fees')));
    },
  );
}
