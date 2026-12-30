// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/widgets/adaptive.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester t, Size size, Widget child) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

Widget _list(int n) => CustomScrollView(
  slivers: [
    TwoUpSliverList(
      itemCount: n,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text('item $i')),
    ),
  ],
);

void main() {
  testWidgets('portrait: one item per row', (t) async {
    await _pump(t, const Size(400, 800), _list(4));
    final y0 = t.getTopLeft(find.text('item 0')).dy;
    final y1 = t.getTopLeft(find.text('item 1')).dy;
    expect(y1, greaterThan(y0));
  });

  testWidgets('landscape: two items per row, odd count leaves a gap', (
    t,
  ) async {
    await _pump(t, const Size(900, 400), _list(3));
    final a = t.getTopLeft(find.text('item 0'));
    final b = t.getTopLeft(find.text('item 1'));
    final c = t.getTopLeft(find.text('item 2'));
    expect(b.dy, a.dy); // same row
    expect(b.dx, greaterThan(a.dx));
    expect(c.dy, greaterThan(a.dy)); // next row
    expect(c.dx, a.dx);
  });

  testWidgets('side rail in landscape or 840+ wide, pill in narrow portrait', (
    t,
  ) async {
    late bool rail, short;
    Widget probe() => Builder(
      builder: (c) {
        rail = useSideRail(c);
        short = isShort(c);
        return const SizedBox();
      },
    );
    await _pump(t, const Size(400, 800), probe());
    expect(rail, isFalse);
    expect(short, isFalse);
    await _pump(t, const Size(800, 400), probe());
    expect(rail, isTrue);
    expect(short, isTrue);
    await _pump(t, const Size(900, 1200), probe());
    expect(rail, isTrue); // tablet portrait, wide enough
  });

  testWidgets('buttons change their look when the phone turns', (t) async {
    late BuildContext ctx;
    Widget app() => MaterialApp(
      builder: (c, child) => LandscapeButtons(child: child!),
      home: Scaffold(
        body: Builder(
          builder: (c) {
            ctx = c;
            return Column(
              children: [
                TextButton(onPressed: () {}, child: const Text('Open store')),
                IconButton(onPressed: () {}, icon: const Icon(Icons.menu)),
              ],
            );
          },
        ),
      ),
    );
    OutlinedBorder? textShape() =>
        Theme.of(ctx).textButtonTheme.style?.shape?.resolve({});
    Color? iconBacking() =>
        Theme.of(ctx).iconButtonTheme.style?.backgroundColor?.resolve({});

    await _pump(t, const Size(400, 800), app());
    expect(textShape(), isNot(isA<StadiumBorder>()));
    expect(iconBacking(), isNull);
    expect(adaptiveShape(ctx, const CircleBorder()), isA<CircleBorder>());
    expect(adaptiveMinSize(ctx, 54).height, 54);

    await _pump(t, const Size(800, 400), app());
    expect(textShape(), isA<StadiumBorder>());
    expect(iconBacking(), isNotNull);
    expect(adaptiveShape(ctx, const CircleBorder()), isA<StadiumBorder>());
    expect(adaptiveMinSize(ctx, 54).height, 40);
    expect(t.takeException(), isNull);
  });
}
