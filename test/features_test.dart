// Part: #jo-only
// Honest-discount check, target prices and the interaction moments (December 2026).
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/screens/scanner_screen.dart'
    show imageType;
import 'package:flutter_application_1/widgets/motion.dart';
import 'package:flutter_application_1/widgets/product_detail.dart'
    show parseTypedEgp;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/catalog.dart';

void main() {
  final today = DateTime(2026, 12, 20);
  List<DateTime?> days(List<int> ago) => [
    for (final d in ago) today.subtract(Duration(days: d)),
  ];

  group('discount check', () {
    test('a price under every recorded one is a real discount', () {
      final c = checkDiscount(
        9000,
        10500,
        [10000, 10200, 10000],
        days([20, 12, 5]),
        today: today,
      );
      expect(c?.kind, DiscountCheck.real);
    });
    test('a "sale" at the usual price is flagged', () {
      final c = checkDiscount(
        10000,
        13000,
        [10000, 10000, 10000],
        days([25, 15, 3]),
        today: today,
      );
      expect(c?.kind, DiscountCheck.inflatedWas);
      final d = checkDiscount(
        10000,
        10400,
        [10000, 10300, 10100],
        days([25, 15, 3]),
        today: today,
      );
      expect(d?.kind, DiscountCheck.seenBefore);
    });
    test('too little history says nothing', () {
      expect(
        checkDiscount(
          9000,
          11000,
          [10000, 10000, 10000],
          days([3, 2, 1]),
          today: today,
        ),
        isNull,
      );
      expect(
        checkDiscount(
          9000,
          null,
          [10000, 10000, 10000],
          days([20, 12, 5]),
          today: today,
        ),
        isNull,
      );
      expect(
        checkDiscount(9000, 11000, [10000, 10000], [null, null], today: today),
        isNull,
      );
    });
  });

  test('target price is reached at or under the delivered total', () async {
    final s = AppState(live: false, seed: buildCatalog());
    await s.start();
    final p = s.products.first;
    await s.setTarget(p, p.total! + 1);
    expect(s.targetReached(p), isTrue);
    await s.setTarget(p, p.total! - 1);
    expect(s.targetReached(p), isFalse);
    await s.setTarget(p, null);
    expect(s.targetFor(p), isNull);
  });

  test('typed target accepts Arabic digits and separators', () {
    expect(parseTypedEgp('١٧٬٠٠٠'), 17000);
    expect(parseTypedEgp('17,000 EGP'), 17000);
    expect(parseTypedEgp(''), isNull);
  });

  test('photo type is read from its bytes', () {
    expect(
      imageType(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0])),
      'image/png',
    );
    expect(imageType(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0])), 'image/jpeg');
    expect(
      imageType(
        Uint8List.fromList([
          0x52,
          0x49,
          0x46,
          0x46,
          0,
          0,
          0,
          0,
          0x57,
          0x45,
          0x42,
          0x50,
        ]),
      ),
      'image/webp',
    );
  });

  Widget host(Widget w, {bool still = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Scaffold(body: Center(child: w)),
    ),
  );

  testWidgets('a short tap does not confirm; holding does, once', (t) async {
    var n = 0, hints = 0;
    await t.pumpWidget(
      host(
        HoldToConfirm(
          semanticLabel: 'Remove',
          onConfirmed: () => n++,
          onTapHint: () => hints++,
          builder: (_, v) => SizedBox(width: 80, height: 40, child: Text('$v')),
        ),
      ),
    );
    await t.tap(find.byType(HoldToConfirm));
    await t.pumpAndSettle();
    expect((n, hints), (0, 1));
    final g = await t.startGesture(t.getCenter(find.byType(HoldToConfirm)));
    await t.pump(const Duration(milliseconds: 150)); // tap-down deadline
    await t.pump(const Duration(milliseconds: 1000));
    await g.up();
    await t.pumpAndSettle();
    expect(n, 1);
  });

  testWidgets('track button shows its end state at once with animations off', (
    t,
  ) async {
    Widget b(bool on) => host(
      SizedBox(
        width: 240,
        height: 52,
        child: LiquidTrackButton(
          tracked: on,
          label: on ? 'Remove alert' : 'Track price',
          onPressed: () {},
          fill: Colors.black,
          base: Colors.white,
          onBase: Colors.black,
          onFill: Colors.white,
        ),
      ),
      still: true,
    );
    await t.pumpWidget(b(false));
    await t.pumpWidget(b(true));
    await t.pump();
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
