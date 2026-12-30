// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/cloud.dart';
import 'package:flutter_application_1/core/last_sign_in.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/screens/phone_login_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import 'fixtures/catalog.dart';

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.light(),
  routes: {'/home': (_) => const Scaffold(body: Text('HOME'))},
  home: home,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appState = AppState(live: false, seed: buildCatalog());
  });

  test('phone numbers are tidied into +20 form', () {
    expect(normalizePhone('01012345678'), '+201012345678');
    expect(normalizePhone('010 1234 5678'), '+201012345678');
    expect(normalizePhone('+20 115-123-4567'), '+201151234567');
    expect(normalizePhone('00201201234567'), '+201201234567');
    expect(normalizePhone('1512345678'), '+201512345678');
    expect(normalizePhone('+447911123456'), '+447911123456');
    expect(normalizePhone('0101234'), isNull); // too short
    expect(normalizePhone('01312345678'), isNull); // not a mobile prefix
    expect(normalizePhone('hello'), isNull);
  });

  testWidgets('send code, type 6 digits, signed in without pressing anything', (
    tester,
  ) async {
    String? sentTo;
    String? checked;
    await tester.pumpWidget(
      _app(
        PhoneLoginScreen(
          send: (p) async => sentTo = p,
          verify: (p, c) async => checked = '$p/$c',
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '010 1234 5678');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(sentTo, '+201012345678');
    expect(find.text('Enter the code'), findsOneWidget);
    expect(find.text('Send again in 30s'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(checked, '+201012345678/123456');
    expect(find.text('HOME'), findsOneWidget);
    expect(appState.signedIn, isTrue);
    expect(await lastSignIn(), SignInMethod.phone);
  });

  testWidgets('a bad number never reaches the SMS service', (tester) async {
    var sends = 0;
    await tester.pumpWidget(
      _app(
        PhoneLoginScreen(send: (_) async => sends++, verify: (_, _) async {}),
      ),
    );
    await tester.enterText(find.byType(TextField), '0123');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(sends, 0);
    expect(
      find.text('Enter a mobile number like 010 1234 5678'),
      findsOneWidget,
    );
  });

  testWidgets('a wrong code shows the error and clears the box', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PhoneLoginScreen(
          send: (_) async {},
          verify: (_, _) async =>
              throw const AuthException('Token has expired or is invalid'),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '01012345678');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '999999');
    await tester.pump();
    await tester.pump();
    expect(find.text('Token has expired or is invalid'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    await tester.pump(const Duration(seconds: 31)); // let the resend timer end
  });

  testWidgets('sideways the heading sits beside the form', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(860, 400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(PhoneLoginScreen(send: (_) async {}, verify: (_, _) async {})),
    );
    await tester.pump();
    final title = tester.getCenter(find.text('Sign in with your phone'));
    final field = tester.getCenter(find.byType(TextField));
    expect(title.dx, lessThan(field.dx));
    expect(tester.takeException(), isNull);
  });
}
