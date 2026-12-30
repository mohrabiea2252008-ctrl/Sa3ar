// Part: #jo-only
// App 1.2.4: the phone's Back button on the tabs, Face ID wording, Google sign-in on an
// iPhone, and an iPhone project that is allowed to use Face ID.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/bio_lock.dart';
import 'package:flutter_application_1/core/config.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/screens/builder_screen.dart';
import 'package:flutter_application_1/screens/search_screen.dart';
import 'package:flutter_application_1/screens/unlock_screen.dart';
import 'package:flutter_application_1/widgets/app_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

class _Bio implements BioCheck {
  _Bio({this.face = true, this.ok = true, this.none = false});
  final bool face, ok, none;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> hasFace() async => face;
  @override
  Future<bool> verify(String reason) async {
    bioNotSetUp = none;
    return ok;
  }
}

Future<void> show(WidgetTester t, Widget w) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(400, 860);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: w));
  await t.pump(const Duration(milliseconds: 700));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appLocale.value = const Locale('en');
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  testWidgets('Back on another tab goes to Home first, then leaves the app', (
    t,
  ) async {
    final left = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'SystemNavigator.pop') left.add(c.method);
        return null;
      },
    );
    await show(t, const AppScaffold());
    await t.tap(find.text('Build'));
    await t.pump();
    expect(find.byType(BuilderScreen).hitTestable(), findsOneWidget);

    await t.binding.handlePopRoute();
    await t.pump();
    expect(left, isEmpty);
    expect(find.byType(SearchScreen).hitTestable(), findsOneWidget);
    expect(find.byType(BuilderScreen), findsNothing);

    await t.binding.handlePopRoute();
    await t.pump();
    expect(left, hasLength(1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  group('Face ID', () {
    const row = Scaffold(body: Center(child: BioLockButton()));

    testWidgets('a face phone says Face ID, not fingerprint', (t) async {
      bioCheck = _Bio();
      await show(t, row);
      expect(find.byTooltip('Face ID unlock'), findsOneWidget);
      expect(find.byIcon(Icons.fingerprint), findsNothing);
      await t.tap(find.byType(IconButton));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Face ID unlock is on'), findsOneWidget);
      expect(await bioLockOn(), isTrue);
    });

    testWidgets('a fingerprint phone still says fingerprint', (t) async {
      bioCheck = _Bio(face: false);
      await show(t, row);
      expect(find.byTooltip('Fingerprint unlock'), findsOneWidget);
      expect(find.byIcon(Icons.fingerprint), findsOneWidget);
    });

    testWidgets('nothing set up on the phone: says what to do', (t) async {
      bioCheck = _Bio(ok: false, none: true);
      await show(t, row);
      await t.tap(find.byType(IconButton));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Set up'), findsOneWidget);
      expect(await bioLockOn(), isFalse);
    });
  });

  test('Google sign-in on an iPhone needs its own client ID', () {
    expect(googleReadyOn(TargetPlatform.android, web: 'w', ios: ''), isTrue);
    expect(googleReadyOn(TargetPlatform.iOS, web: 'w', ios: ''), isFalse);
    expect(googleReadyOn(TargetPlatform.iOS, web: 'w', ios: 'i'), isTrue);
    expect(googleReadyOn(TargetPlatform.android, web: '', ios: 'i'), isFalse);
  });

  test('the iPhone project asks for everything the app uses', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in [
      'NSFaceIDUsageDescription', // unlock
      'NSCameraUsageDescription', // scanner
      'NSPhotoLibraryUsageDescription', // scanner, from the gallery
      'NSLocationWhenInUseUsageDescription', // nearest shops
      'LSApplicationQueriesSchemes', // is WhatsApp there?
    ]) {
      expect(plist, contains('<key>$key</key>'), reason: key);
    }
  });
}
