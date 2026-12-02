import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppPalette {
  final Color bg;
  final Color card;
  final Color text;
  final Color muted;
  final Color green;
  final Color sage;
  final Color red;
  final Color chip;
  final Color chipText;
  final Color lavender;

  const AppPalette({
    required this.bg,
    required this.card,
    required this.text,
    required this.muted,
    required this.green,
    required this.sage,
    required this.red,
    required this.chip,
    required this.chipText,
    required this.lavender,
  });
}

const lightPalette = AppPalette(
  bg: Color(0xFFEEF5EE),
  card: Colors.white,
  text: Color(0xFF1E2A22),
  muted: Color(0xFF6E7F72),
  green: Color(0xFF4B7655),
  sage: Color(0xFFA3BFA0),
  red: Color(0xFFD9534F),
  chip: Color(0xFF1E2A22),
  chipText: Colors.white,
  lavender: Color(0xFFC9C9E6),
);

const darkPalette = AppPalette(
  bg: Color(0xFF101712),
  card: Color(0xFF1A241E),
  text: Color(0xFFE6EEE7),
  muted: Color(0xFF93A397),
  green: Color(0xFF8DBB98),
  sage: Color(0xFF3E5C48),
  red: Color(0xFFE07A76),
  chip: Color(0xFFA3BFA0),
  chipText: Color(0xFF101712),
  lavender: Color(0xFF4A4A6A),
);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

AppPalette palette(BuildContext c) => isDark(c) ? darkPalette : lightPalette;

BoxDecoration cardDecoration(BuildContext c, {double r = 20}) => BoxDecoration(
  color: palette(c).card,
  borderRadius: BorderRadius.circular(r),
  boxShadow: isDark(c)
      ? null
      : [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
);

class AppTheme {
  static ThemeData light() => _build(Brightness.light, lightPalette);
  static ThemeData dark() => _build(Brightness.dark, darkPalette);

  static ThemeData _build(Brightness b, AppPalette p) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: b,
      scaffoldBackgroundColor: p.bg,
      colorScheme: ColorScheme.fromSeed(seedColor: p.green, brightness: b),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.card,
        indicatorColor: p.sage,
      ),
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: GoogleFonts.cairo().fontFamily,
        bodyColor: p.text,
        displayColor: p.text,
      ),
    );
  }
}
