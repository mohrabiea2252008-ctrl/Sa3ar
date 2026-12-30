// Part: #jo-only
// Smoke test of the theme pieces that do not need Firebase.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/strings.dart';
import 'package:flutter_application_1/core/locale_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('strings have no missing keys in Arabic', () {
    appLocale.value = const Locale('ar');
    expect(t('track_price'), isNot('track_price'));
    expect(t('remove_alert'), isNot('remove_alert'));
    appLocale.value = const Locale('en');
    expect(t('status_min_ago', {'n': '5'}), contains('5'));
  });
}
