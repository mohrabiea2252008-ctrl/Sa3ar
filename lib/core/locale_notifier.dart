import 'package:flutter/material.dart';

final ValueNotifier<Locale> appLocale = ValueNotifier(const Locale('en'));
final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.system);

bool get isAr => appLocale.value.languageCode == 'ar';
