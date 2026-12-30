// Part: #jo-only
// Sign-in page touches from the 20 Dec reel: "last used" badge, Google first, Privacy & Terms.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/last_sign_in.dart';
import 'package:flutter_application_1/core/strings.dart' as s;
import 'package:flutter_application_1/widgets/legal_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('nothing is remembered before the first sign-in', () async {
    expect(await lastSignIn(), isNull);
  });

  test('the last method used is remembered', () async {
    await rememberSignIn(SignInMethod.google);
    expect(await lastSignIn(), SignInMethod.google);
    await rememberSignIn(SignInMethod.guest);
    expect(await lastSignIn(), SignInMethod.guest);
  });

  test('an unknown saved value is ignored', () async {
    SharedPreferences.setMockInitialValues({'last_sign_in_v1': 'apple'});
    expect(await lastSignIn(), isNull);
  });

  testWidgets('the badge shows only on the method used last', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              LastUsedBadge(show: true, child: Text('email')),
              LastUsedBadge(show: false, child: Text('guest')),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(t_('last_used')), findsOneWidget);
  });

  testWidgets('Privacy and Terms open and say what leaves the phone', (
    t,
  ) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: LegalLinks())));
    await t.tap(find.text(t_('privacy')));
    await t.pumpAndSettle();
    expect(find.textContaining('Gemini'), findsWidgets);
    expect(find.textContaining('location', findRichText: true), findsWidgets);
    Navigator.of(t.element(find.byType(LegalLinks))).pop();
    await t.pumpAndSettle();
    await t.tap(find.text(t_('terms')));
    await t.pumpAndSettle();
    expect(find.textContaining('before you buy'), findsOneWidget);
  });
}

// `t` is the WidgetTester here, so reach the app's string lookup by another name.
String t_(String key) => s.t(key);
