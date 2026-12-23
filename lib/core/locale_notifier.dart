import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/live.dart' show latinDigits;

final ValueNotifier<Locale> appLocale = ValueNotifier(const Locale('en'));
final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.dark);

/// Turns ٠-٩ into 0-9 while typing. Goes before any digits-only filter, which
/// would otherwise swallow what an Arabic keyboard types.
final latinDigitsInput = TextInputFormatter.withFunction(
  (_, v) =>
      v.copyWith(text: latinDigits(v.text)), // same length, so the cursor stays
);

/// Restores the saved language, then saves every change.
Future<void> keepLocale() async {
  final sp = await SharedPreferences.getInstance();
  final ar = sp.getBool('arabic_v1');
  if (ar != null) appLocale.value = Locale(ar ? 'ar' : 'en');
  appLocale.addListener(() => sp.setBool('arabic_v1', isAr));
}

bool get isAr => appLocale.value.languageCode == 'ar';
