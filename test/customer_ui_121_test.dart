// Part: #jo-only
// The new buttons, pressed for real: press feel, spinner and tick, password help, search
// chips, tabs, rotation in the middle of something, alerts with Undo, compare, coming soon.
import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/build_state.dart';
import 'package:flutter_application_1/core/compare_state.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/core/password.dart';
import 'package:flutter_application_1/core/strings.dart' as tr;
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/engine/builder.dart';
import 'package:flutter_application_1/engine/core.dart' as eng;
import 'package:flutter_application_1/screens/assistant_screen.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/screens/compare_screen.dart';
import 'package:flutter_application_1/screens/login_screen.dart';
import 'package:flutter_application_1/screens/welcome_screen.dart';
import 'package:flutter_application_1/widgets/adaptive.dart';
import 'package:flutter_application_1/widgets/ai_orb.dart';
import 'package:flutter_application_1/widgets/app_scaffold.dart';
import 'package:flutter_application_1/widgets/bouncy_tap.dart';
import 'package:flutter_application_1/widgets/cart_split.dart';
import 'package:flutter_application_1/widgets/phone3d.dart';
import 'package:flutter_application_1/widgets/press_feel.dart';
import 'package:flutter_application_1/widgets/product_detail.dart';
import 'package:flutter_application_1/widgets/search_box.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

const upright = Size(400, 860), sideways = Size(860, 400);

/// What the phone was asked to do: vibrate, copy.
final calls = <MethodCall>[];
int get ticks =>
    calls.where((c) => c.method == 'HapticFeedback.vibrate').length;
String? clip;

Future<void> show(
  WidgetTester t,
  Widget w, {
  Size size = upright,
  bool still = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: w,
    ),
  );
  await t.pump(const Duration(milliseconds: 700));
}

Future<void> settle(WidgetTester t, [int ms = 700]) async {
  await t.pump();
  await t.pump(Duration(milliseconds: ms));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    clip = null;
    appLocale.value = const Locale('en');
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
    compareState.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (c) async {
          calls.add(c);
          return switch (c.method) {
            'Clipboard.setData' => () {
              clip = (c.arguments as Map)['text'] as String?;
              return null;
            }(),
            'Clipboard.getData' => clip == null ? null : {'text': clip},
            'Clipboard.hasStrings' => {'value': clip != null},
            _ => null,
          };
        });
  });

  group('press feel', () {
    double scaleOf(WidgetTester t, Type of) => t
        .widget<ScaleTransition>(
          find.descendant(
            of: find.byType(of),
            matching: find.byType(ScaleTransition),
          ),
        )
        .scale
        .value;

    testWidgets('a card shrinks under the finger and ticks once, on the tap', (
      t,
    ) async {
      var taps = 0;
      await show(
        t,
        Center(
          child: BouncyTap(
            onTap: () => taps++,
            child: const SizedBox.square(dimension: 100),
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.byType(BouncyTap)));
      await t.pump(const Duration(milliseconds: 200));
      await t.pump(const Duration(milliseconds: 200));
      expect(scaleOf(t, BouncyTap), closeTo(0.96, 0.005));
      expect(ticks, 0);
      await g.up();
      await t.pumpAndSettle();
      expect((taps, ticks), (1, 1));
      expect(scaleOf(t, BouncyTap), closeTo(1, 0.002));
    });

    testWidgets('scrolling away from it neither taps nor ticks', (t) async {
      var taps = 0;
      await show(
        t,
        ListView(
          children: [
            for (var i = 0; i < 40; i++)
              BouncyTap(onTap: () => taps++, child: SizedBox(height: 60)),
          ],
        ),
      );
      await t.drag(find.byType(ListView), const Offset(0, -300));
      await t.pumpAndSettle();
      expect((taps, ticks), (0, 0));
    });

    testWidgets('with reduced motion nothing moves, but the tap still lands', (
      t,
    ) async {
      var taps = 0;
      await show(
        t,
        Center(
          child: BouncyTap(
            onTap: () => taps++,
            child: const SizedBox.square(dimension: 100),
          ),
        ),
        still: true,
      );
      final g = await t.startGesture(t.getCenter(find.byType(BouncyTap)));
      await t.pump(const Duration(milliseconds: 400));
      expect(scaleOf(t, BouncyTap), 1);
      await g.up();
      await t.pumpAndSettle();
      expect((taps, ticks), (1, 1));
    });

    testWidgets('a mouse passing over does not reset what is inside', (
      t,
    ) async {
      await show(
        t,
        Center(
          child: BouncyTap(onTap: () {}, child: const _Counted()),
        ),
      );
      final made = _CountedState.made;
      final m = await t.createGesture(kind: PointerDeviceKind.mouse);
      await m.addPointer(location: Offset.zero);
      await m.moveTo(t.getCenter(find.byType(BouncyTap)));
      await t.pump();
      await m.moveTo(Offset.zero);
      await t.pump();
      expect(_CountedState.made, made);
    });

    testWidgets('theme buttons shrink and tick once', (t) async {
      await show(
        t,
        Scaffold(
          body: FilledButton(onPressed: () {}, child: const Text('Go')),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.text('Go')));
      await t.pump(const Duration(milliseconds: 150));
      await t.pump(const Duration(milliseconds: 200));
      final s = t.widget<AnimatedScale>(
        find.ancestor(
          of: find.text('Go'),
          matching: find.byType(AnimatedScale),
        ),
      );
      expect(s.scale, 0.96);
      await g.up();
      await t.pumpAndSettle();
      expect(ticks, 1);
    });

    testWidgets('an action button: spinner, tick, then ready again', (t) async {
      final work = Completer<bool>();
      await show(
        t,
        Scaffold(
          body: ActionButton(
            icon: Icons.save,
            label: 'Save',
            onPressed: () => work.future,
          ),
        ),
      );
      await t.tap(find.text('Save'));
      await settle(t, 300);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      work.complete(true);
      await settle(t, 300);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      await settle(t, 1400);
      await settle(t, 300);
      expect(find.byIcon(Icons.save), findsOneWidget);
    });

    testWidgets('an action button with nothing to do is off', (t) async {
      await show(
        t,
        const Scaffold(
          body: ActionButton(icon: Icons.save, label: 'Save', onPressed: null),
        ),
      );
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(ticks, 0);
      expect(
        t
            .widget<ButtonStyleButton>(
              find.byWidgetPredicate((w) => w is TextButton),
            )
            .enabled,
        isFalse,
      );
    });
  });

  testWidgets('with reduced motion every idle loop rests', (t) async {
    // pumpAndSettle only returns when no frame is being asked for any more.
    await show(
      t,
      const Scaffold(
        body: Column(
          children: [
            AiOrb(busy: true),
            Phone3D(screen: SizedBox(), width: 100),
          ],
        ),
      ),
      still: true,
    );
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
  });

  testWidgets('welcome screen lets go of every ticker and timer', (t) async {
    await show(t, const WelcomeScreen());
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    expect(t.takeException(), isNull);
  });

  group('sign-up', () {
    Finder field(int i) => find.byType(TextField).at(i);

    Future<void> openSignUp(WidgetTester t, Size size) async {
      await show(t, const LoginScreen(), size: size);
      final go = find.text(tr.t('no_account'));
      if (find.text('Suggest strong password').evaluate().isEmpty) {
        await t.ensureVisible(go.last);
        await t.tap(go.last);
        await settle(t);
      }
    }

    testWidgets('hints follow the typing; suggest fills, copies and shows it', (
      t,
    ) async {
      await openSignUp(t, upright);
      await t.enterText(field(2), 'abcd');
      await settle(t);
      expect(find.text('Too short: add 4 more'), findsOneWidget);
      expect(find.text('Needs a symbol like @ or #'), findsOneWidget);
      await t.ensureVisible(find.text('Suggest strong password'));
      await t.tap(find.text('Suggest strong password'));
      await settle(t);
      final made = t.widget<TextField>(field(2)).controller!.text;
      expect(passwordScore(made), 4);
      expect(clip, made);
      expect(t.widget<TextField>(field(2)).obscureText, isFalse);
      expect(find.textContaining('Too short'), findsNothing);
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets(
      'sideways with the keyboard up, the password box is reachable',
      (t) async {
        await openSignUp(t, sideways);
        await t.enterText(field(1), 'someone@example.com');
        t.view.viewInsets = const FakeViewPadding(bottom: 210);
        await settle(t);
        await t.showKeyboard(field(2));
        await settle(t);
        expect(
          t.getRect(field(2)).bottom,
          lessThanOrEqualTo(sideways.height - 210),
        );
        t.view.viewInsets = FakeViewPadding.zero;
        t.view.physicalSize = upright; // turn the phone: nothing typed is lost
        await settle(t);
        expect(
          t.widget<TextField>(field(1)).controller!.text,
          'someone@example.com',
        );
      },
    );
  });

  group('tabs, search and rotation', () {
    testWidgets('typed search and the open tab survive a turn', (t) async {
      await show(t, const AppScaffold());
      await t.ensureVisible(find.byType(TextField).first);
      await settle(t);
      await t.enterText(find.byType(TextField).first, 'rtx');
      await settle(t);
      t.view.physicalSize = sideways;
      await settle(t);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        'rtx',
      );
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.byIcon(Icons.sell_outlined),
        ),
      );
      await settle(t);
      expect(appState.tab, 2);
      t.view.physicalSize = upright;
      await settle(t);
      expect(appState.tab, 2);
      expect(find.text('Pay with').hitTestable(), findsWidgets);
    });

    testWidgets('112: typing a search never moves the search box', (t) async {
      await show(t, const AppScaffold(), size: const Size(400, 1600));
      final box = find.byType(SearchBox);
      final before = t.getTopLeft(box).dy;
      await t.enterText(find.byType(TextField).first, 'zzzz nothing');
      await settle(t);
      expect(appState.filteredProducts, isEmpty);
      expect(t.getTopLeft(box).dy, before);
    });

    testWidgets('X empties the box; recents and the copied item search again', (
      t,
    ) async {
      clip = 'https://shop.example/products/amd-ryzen-5-7600';
      await show(t, const AppScaffold());
      await settle(t);
      final box = find.byType(TextField).first;
      await t.ensureVisible(box);
      await settle(t);
      expect(find.text('Search copied item'), findsOneWidget);
      // Nothing was read yet: only "is there text".
      expect(calls.where((c) => c.method == 'Clipboard.getData'), isEmpty);
      await t.tap(find.text('Search copied item'));
      await settle(t);
      expect(t.widget<TextField>(box).controller!.text, 'amd ryzen 5 7600');
      await t.tap(find.byTooltip('Clear search'));
      await settle(t);
      expect(t.widget<TextField>(box).controller!.text, isEmpty);
      expect(find.text('Search copied item'), findsNothing); // once per copy
      await t.tap(find.text('amd ryzen 5 7600').first);
      await settle(t);
      expect(t.widget<TextField>(box).controller!.text, 'amd ryzen 5 7600');
    });

    testWidgets('the open tab tapped again goes to the top', (t) async {
      await show(t, const AppScaffold(), size: const Size(400, 600));
      await t.tap(find.text('Sources').last);
      await settle(t);
      final list = find.byType(Scrollable).hitTestable();
      final pos = t
          .stateList<ScrollableState>(find.byType(Scrollable))
          .map((s) => s.position)
          .where((p) => p.axis == Axis.vertical && p.maxScrollExtent > 0)
          .last;
      await t.drag(list.last, const Offset(0, -400));
      await settle(t);
      expect(pos.pixels, greaterThan(100));
      await t.tap(find.text('Sources').last);
      await t.pumpAndSettle(const Duration(milliseconds: 50));
      expect(pos.pixels, 0);
    });
  });

  group('product page', () {
    testWidgets('"10% cheaper" sets the alert, Undo takes it back', (t) async {
      final p = appState.products.firstWhere(
        (x) => x.forSale && x.total != null,
      );
      await show(t, ProductScreen(product: p));
      await t.scrollUntilVisible(
        find.text('10% cheaper'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('10% cheaper'));
      await settle(t, 400);
      expect(appState.alerts.any((x) => x.id == p.id), isTrue);
      expect(appState.targetFor(p), closeTo(p.total! * 0.9, 1));
      await t.tap(find.text('Undo'));
      await settle(t, 400);
      expect(appState.alerts.any((x) => x.id == p.id), isFalse);
      expect(appState.targetFor(p), isNull);
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('coming soon: says so, no price, no "add to build"', (t) async {
      appState = AppState(
        live: false,
        seed: eng.ProductMatcher.group([
          eng.Listing(
            feed: 'Sigma',
            store: 'Sigma',
            title: 'MSI GeForce RTX 5060 Ventus 2X 8GB',
            url: 'https://sigma.example/x',
            category: 'GPU',
            price: 0,
            inStock: false,
            comingSoon: true,
          ),
        ], {}),
      );
      await appState.start();
      await show(t, ProductScreen(product: appState.products.single));
      expect(find.textContaining('Coming soon'), findsWidgets);
      expect(find.textContaining(RegExp(r'EGP 0\b|\b0 EGP')), findsNothing);
      await t.scrollUntilVisible(
        find.text('It arrives'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('10% cheaper'), findsNothing);
      expect(find.text('Add to build'), findsNothing);
    });

    testWidgets('opens twice in a row, scrolled, without trouble', (t) async {
      final p = appState.products.first;
      for (var i = 0; i < 2; i++) {
        await show(t, ProductScreen(product: p));
        await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await settle(t);
        t.view.physicalSize = i.isEven ? sideways : upright;
        await settle(t);
        expect(t.takeException(), isNull);
      }
    });
  });

  testWidgets('compare: two picks open side by side', (t) async {
    await show(t, const AppScaffold());
    final two = appState.products.where((p) => p.forSale).take(2).toList();
    compareState.toggle(two[0]);
    await settle(t);
    expect(find.text('Now pick a second one'), findsOneWidget);
    compareState.toggle(two[1]);
    await settle(t);
    // On a tab with the round AI button, the tray leaves it alone.
    await t.tap(find.text('Sources').last);
    await settle(t);
    expect(
      t
          .getRect(find.byType(CompareTray))
          .overlaps(t.getRect(find.byType(AiOrb))),
      isFalse,
    );
    await t.tap(
      find.descendant(
        of: find.byType(CompareTray),
        matching: find.byType(FilledButton),
      ),
    );
    await settle(t);
    await settle(t);
    expect(find.text('Side by side'), findsOneWidget);
    expect(find.text(two[0].name), findsWidgets);
    expect(find.text(two[1].name), findsWidgets);
    t.view.physicalSize = sideways;
    await settle(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('cart: the toggle shows both ways and what is saved', (t) async {
    eng.Product part(String id, String cat, Map<String, double> at) =>
        eng.Product(
          id: id,
          name: id,
          category: cat,
          history: [],
          offers: [
            for (final e in at.entries)
              eng.Offer(
                store: e.key,
                base: e.value,
                fees: const {eng.PayMethod.card: 0},
              ),
          ],
        );
    final r = optimizeCart(
      [
        part('Card', 'GPU', {'Sigma Computer': 20000, 'Compumarts': 23000}),
        part('Chip', 'CPU', {'Sigma Computer': 9000, 'Compumarts': 6000}),
      ],
      eng.PayMethod.card,
      Governorate.cairoGiza,
    );
    expect(r.saved, greaterThan(0));
    await show(t, Scaffold(body: SingleChildScrollView(child: CartSplit(r))));
    expect(find.textContaining('Splitting saves'), findsOneWidget);
    await t.tap(find.text('One store'));
    await settle(t);
    expect(find.textContaining('One store costs'), findsOneWidget);
  });

  testWidgets('builder: turning the phone keeps the place in the list', (
    t,
  ) async {
    autoFill();
    await show(t, const Scaffold(body: BuilderScreen()));
    await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
    await settle(t);
    t.view.physicalSize = sideways;
    await settle(t);
    // Sideways: parts on the left, the total on the right, both on screen.
    final total = t.getCenter(find.text('Build total'));
    expect(total.dx, greaterThan(sideways.width / 2));
    t.view.physicalSize = upright;
    await settle(t);
    final pos = t
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((s) => s.position)
        .firstWhere((p) => p.axis == Axis.vertical);
    expect(pos.pixels, greaterThan(100));
    expect(t.takeException(), isNull);
    buildState.clear();
  });

  testWidgets('sideways: the chat send button stays dark, like upright', (
    t,
  ) async {
    for (final size in [upright, sideways]) {
      await show(
        t,
        LandscapeButtons(
          child: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showAssistant(c, shopChat),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        size: size,
      );
      await t.tap(find.text('open'));
      await settle(t);
      final send = find.ancestor(
        of: find.byIcon(Icons.arrow_upward_rounded),
        matching: find.byType(Material),
      );
      final scheme = Theme.of(t.element(send.first)).colorScheme;
      expect(
        t.widget<Material>(send.first).color,
        scheme.primary,
        reason: '$size',
      );
      await t.pumpWidget(const SizedBox());
    }
  });
}

void autoFill() {
  for (final p in appState.catalog) {
    final s = BuildState.slotFor(p.category);
    if (s != null && buildState.parts[s] == null) buildState.pick(s, p);
  }
}

class _Counted extends StatefulWidget {
  const _Counted();
  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  static int made = 0;
  @override
  void initState() {
    super.initState();
    made++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 80);
}
