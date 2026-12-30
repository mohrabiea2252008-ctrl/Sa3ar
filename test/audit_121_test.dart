// Part: #jo-only
// The 1.2.1 audit: screens must keep their state through animations and rotation.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/widgets/adaptive.dart';
import 'package:flutter_application_1/widgets/portal_reveal.dart';
import 'package:flutter_test/flutter_test.dart';

int born = 0;

class _Probe extends StatefulWidget {
  const _Probe();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    born++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  setUp(() => born = 0);

  testWidgets('the intro does not build the first screen twice', (t) async {
    await t.pumpWidget(const MaterialApp(home: PortalReveal(child: _Probe())));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(born, 1);
  });

  testWidgets('turning the phone keeps the field focused and its text', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(400, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        builder: (_, child) => LandscapeButtons(child: child!),
        home: const Scaffold(body: TextField()),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'rtx 4060');
    await t.pump();
    final focus = FocusManager.instance.primaryFocus;
    t.view.physicalSize = const Size(800, 400);
    await t.pump();
    await t.pump();
    expect(find.text('rtx 4060'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, focus);
    expect(focus!.hasFocus, isTrue);
  });
}
