// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/widgets/topo_lines.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('reduced motion: the wordmark is fully shown at once', (t) async {
    await t.pumpWidget(
      _wrap(const WordmarkReveal(child: Text('Sa3ar')), still: true),
    );
    await t.pump();
    expect(find.text('Sa3ar'), findsOneWidget);
    // Finished state renders the child with no mask around it.
    expect(
      find.descendant(
        of: find.byType(WordmarkReveal),
        matching: find.byType(ShaderMask),
      ),
      findsNothing,
    );
  });

  testWidgets('the wordmark wipes in, then drops the mask', (t) async {
    await t.pumpWidget(
      _wrap(
        const WordmarkReveal(
          delay: Duration(milliseconds: 10),
          child: Text('Sa3ar'),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 20));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(ShaderMask), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.byType(ShaderMask), findsNothing);
  });

  testWidgets('topo rings paint and hold still under reduced motion', (
    t,
  ) async {
    await t.pumpWidget(_wrap(const TopoLines(), still: true));
    final paint = t.widget<CustomPaint>(
      find.descendant(
        of: find.byType(TopoLines),
        matching: find.byType(CustomPaint),
      ),
    );
    final painter = paint.painter! as TopoPainter;
    expect(painter.t.value, 0.2);
    expect(painter.t, isA<AlwaysStoppedAnimation<double>>());
    // No ticker left running means the test can finish without settling.
    await t.pump(const Duration(seconds: 1));
    expect(t.binding.transientCallbackCount, 0);
  });
}
