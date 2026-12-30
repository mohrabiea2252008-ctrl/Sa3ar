// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/bio_lock.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/screens/unlock_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

class _FakeBio implements BioCheck {
  _FakeBio({this.ok = true, this.has = true});
  bool ok;
  bool has;
  int asks = 0;

  @override
  Future<bool> available() async => has;
  @override
  Future<bool> hasFace() async => false;
  @override
  Future<bool> verify(String reason) async {
    asks++;
    return ok;
  }
}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.light(),
  routes: {
    '/home': (_) => const Scaffold(body: Text('HOME')),
    '/welcome': (_) => const Scaffold(body: Text('WELCOME')),
  },
  home: home,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appState = AppState(live: false, seed: buildCatalog());
  });

  test('turning it on needs a real fingerprint first', () async {
    bioCheck = _FakeBio(ok: false);
    expect(await enableBioLock('x'), isFalse);
    expect(await bioLockOn(), isFalse);

    bioCheck = _FakeBio(ok: true);
    expect(await enableBioLock('x'), isTrue);
    expect(await bioLockOn(), isTrue);

    bioCheck = _FakeBio(has: false); // phone without any lock
    await setBioLock(false);
    expect(await enableBioLock('x'), isFalse);
  });

  testWidgets('lock screen asks on open and goes home on a good fingerprint', (
    tester,
  ) async {
    final bio = _FakeBio(ok: true);
    bioCheck = bio;
    await tester.pumpWidget(_app(const UnlockScreen()));
    await tester.pumpAndSettle();
    expect(bio.asks, 1);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('a failed fingerprint keeps it locked; the button asks again', (
    tester,
  ) async {
    final bio = _FakeBio(ok: false);
    bioCheck = bio;
    await tester.pumpWidget(_app(const UnlockScreen()));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Sa3ar is locked'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);

    bio.ok = true;
    await tester.tap(
      find.widgetWithText(FilledButton, 'Unlock with fingerprint'),
    );
    await tester.pumpAndSettle();
    expect(bio.asks, 2);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('lock screen puts the fingerprint beside the text sideways', (
    tester,
  ) async {
    bioCheck = _FakeBio(ok: false);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(400, 860);
    await tester.pumpWidget(_app(const UnlockScreen()));
    await tester.pump(const Duration(milliseconds: 500));
    final upIcon = tester.getCenter(find.byIcon(Icons.fingerprint).first);
    final upTitle = tester.getCenter(find.text('Sa3ar is locked'));
    expect(upIcon.dy, lessThan(upTitle.dy)); // above

    tester.view.physicalSize = const Size(860, 400);
    await tester.pump(const Duration(milliseconds: 500));
    final sideIcon = tester.getCenter(find.byIcon(Icons.fingerprint).first);
    final sideTitle = tester.getCenter(find.text('Sa3ar is locked'));
    expect(sideIcon.dx, lessThan(sideTitle.dx)); // beside
    expect(tester.takeException(), isNull);
  });

  testWidgets('the one-time offer: "Not now" never asks again', (tester) async {
    bioCheck = _FakeBio();
    late BuildContext ctx;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    offerBioLock(ctx);
    await tester.pumpAndSettle();
    expect(find.text('Faster sign-in next time?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(await bioLockOn(), isFalse);
    expect(await bioLockAsked(), isTrue);

    offerBioLock(ctx);
    await tester.pumpAndSettle();
    expect(find.text('Faster sign-in next time?'), findsNothing);
  });

  testWidgets('the one-time offer: "Turn on" checks the fingerprint', (
    tester,
  ) async {
    final bio = _FakeBio();
    bioCheck = bio;
    late BuildContext ctx;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    offerBioLock(ctx);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(bio.asks, 1);
    expect(await bioLockOn(), isTrue);
    expect(find.text('Fingerprint unlock is on'), findsOneWidget);
  });

  test('comes back locked only after 2 minutes away, signed in, lock on', () {
    expect(
      shouldRelock(
        signedIn: true,
        lockOn: true,
        away: const Duration(minutes: 3),
      ),
      isTrue,
    );
    expect(
      shouldRelock(
        signedIn: true,
        lockOn: true,
        away: const Duration(seconds: 30),
      ),
      isFalse,
    );
    expect(
      shouldRelock(
        signedIn: false,
        lockOn: true,
        away: const Duration(hours: 1),
      ),
      isFalse,
    );
    expect(
      shouldRelock(
        signedIn: true,
        lockOn: false,
        away: const Duration(hours: 1),
      ),
      isFalse,
    );
  });

  testWidgets(
    'phone screen lock removed: lock turns off and lets the user in',
    (tester) async {
      await setBioLock(true);
      bioCheck = _NoLockBio();
      await tester.pumpWidget(_app(const UnlockScreen()));
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
      expect(await bioLockOn(), isFalse);
    },
  );

  testWidgets(
    'relock over the app returns to the same screen, back cannot skip it',
    (tester) async {
      final bio = _FakeBio(ok: false);
      bioCheck = bio;
      await tester.pumpWidget(_app(const Scaffold(body: Text('WHERE I WAS'))));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const UnlockScreen(relock: true),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await nav.maybePop(); // system back
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Sa3ar is locked'), findsOneWidget);

      bio.ok = true;
      await tester.tap(
        find.widgetWithText(FilledButton, 'Unlock with fingerprint'),
      );
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('WHERE I WAS'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);
    },
  );
}

/// A phone whose screen lock was removed: every check fails as "not set up".
class _NoLockBio implements BioCheck {
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> hasFace() async => false;
  @override
  Future<bool> verify(String reason) async {
    bioNotSetUp = true;
    return false;
  }
}
