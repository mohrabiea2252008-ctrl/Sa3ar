// Part: #jo-only
// Colours, corners, fonts and button looks for light and dark, plus the accent
// colour and the Formal / Playful / Gaming styles.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../widgets/press_feel.dart' show withFeel;

/// Every colour of one theme. Read it with [palette].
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
  final Color deep;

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
    required this.deep,
  });
}

// Neutral backgrounds + one accent colour the user picks with a hue slider
// (Settings -> Colour). `green` is the accent, `sage` its soft tint, `chip` the
// deep accent for filled buttons, `deep` a darker step of the same hue for card
// gradients, `lavender` a neighbouring hue (+24°, Omar's neon two-tone: a second
// chart series, tags, the space scene and the intro).
/// A colour from hue, saturation and lightness.
Color _hsl(double h, double s, double l) =>
    HSLColor.fromAHSL(1, h % 360, s, l).toColor();

/// [_hsl], lightened until it reads as text on the dark card at 4.5:1.
/// Blue and violet hues are dark at the same lightness, so a fixed L is not enough.
Color onDark(double h, double s, double l) {
  final card = const Color(0xFF0C1222).computeLuminance();
  var c = _hsl(h, s, l);
  while ((c.computeLuminance() + 0.05) / (card + 0.05) < 4.5 && l < 0.95) {
    c = _hsl(h, s, l += 0.02);
  }
  return c;
}

/// [_hsl], darkened until white text on it (or it as text on white) reaches 4.5:1.
/// Yellow and lime hues are bright at the same lightness, so a fixed L is not enough.
Color onWhite(double h, double s, double l) {
  var c = _hsl(h, s, l);
  while ((1.05 / (c.computeLuminance() + 0.05)) < 4.5 && l > 0.05) {
    c = _hsl(h, s, l -= 0.02);
  }
  return c;
}

/// Hue value that means the "White" accent: no hue, the accent becomes ink
/// (near-black) in light mode and pure white in dark mode.
const kWhiteAccent = -1.0;

/// The light colours for accent hue [h]. Below 0 means the white accent.
AppPalette lightPaletteFor(double h) {
  final c = h < 0 ? 0.0 : 1.0; // White accent: same lightness ramp, zero chroma
  return AppPalette(
    bg: const Color(0xFFF3F7FB),
    card: Colors.white,
    text: const Color(0xFF0A111F),
    muted: const Color(0xFF52627A),
    green: onWhite(h, 0.85 * c, h < 0 ? 0.15 : 0.40),
    sage: _hsl(h, 0.70 * c, 0.92),
    red: const Color(0xFFD13438),
    chip: onWhite(h, 0.85 * c, h < 0 ? 0.12 : 0.32),
    chipText: Colors.white,
    lavender: _hsl((h + 24) % 360, 0.75 * c, 0.56),
    deep: onWhite(h, 0.75 * c, h < 0 ? 0.06 : 0.22),
  );
}

// Omar's neon look: deep navy-black surfaces, saturated accent.
/// The dark colours made from an accent colour.
/// Find: #dark-mode #jo-only
AppPalette darkPaletteFor(double h) => AppPalette(
  bg: const Color(0xFF050811),
  card: const Color(0xFF0C1222),
  text: const Color(0xFFF0F6FF),
  muted: const Color(0xFF8CA0BE),
  green: h < 0 ? const Color(0xFFFFFFFF) : onDark(h, 0.92, 0.56),
  sage: _hsl(h, h < 0 ? 0 : 0.45, 0.18),
  red: const Color(0xFFFF4D5A),
  chip: onWhite(h, h < 0 ? 0 : 0.85, 0.36),
  chipText: Colors.white,
  lavender: _hsl(h < 0 ? 0 : (h + 24) % 360, h < 0 ? 0 : 0.85, 0.55),
  deep: onWhite(h, h < 0 ? 0 : 0.75, 0.16),
);

/// The three interface styles. Each one is a full set of shape, motion and
/// copy decisions; widgets read them with [vibe] and never branch on taste.
enum Vibe { formal, playful, gaming }

/// The chosen style: Formal, Playful or Gaming.
final appVibe = ValueNotifier<Vibe>(Vibe.formal);

/// How the chosen style (Formal, Playful, Gaming) changes corners and motion.
@immutable
class VibeStyle extends ThemeExtension<VibeStyle> {
  final Vibe vibe;
  const VibeStyle(this.vibe);

  /// True in the Gaming style.
  bool get gaming => vibe == Vibe.gaming;
  /// True in the Playful style.
  bool get playful => vibe == Vibe.playful;

  /// Corner radius for a surface that is [r] in the formal style.
  double radius(double r) => switch (vibe) {
    Vibe.formal => r,
    Vibe.playful => r + 6,
    Vibe.gaming => r >= 12 ? 4 : 2, // cut, HUD-like corners
  };

  /// Curve for things that move into place.
  Curve get curve => switch (vibe) {
    Vibe.formal => Curves.easeOutCubic,
    Vibe.playful => Curves.easeOutBack, // overshoot is the point here
    Vibe.gaming => Curves.easeOutQuart, // fast in, hard stop
  };

  /// An animation time: a little longer in Playful, shorter in Gaming.
  Duration ms(int base) => Duration(
    milliseconds: switch (vibe) {
      Vibe.formal => base,
      Vibe.playful => (base * 1.25).round(),
      Vibe.gaming => (base * 0.7).round(),
    },
  );

  /// How far a pressed control shrinks.
  double get press => switch (vibe) {
    Vibe.formal => 0.98,
    Vibe.playful => 0.92,
    Vibe.gaming => 0.97,
  };

  /// Multiplier for the 3D tilt of deal cards.
  double get tilt => switch (vibe) {
    Vibe.formal => 1,
    Vibe.playful => 1.8,
    Vibe.gaming => 0.5,
  };

  /// Spring for page snaps: playful bounces, gaming snaps, formal settles.
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.5,
    // Stiff enough that a released swipe settles in ~140 ms.
    stiffness: switch (vibe) {
      Vibe.formal => 800,
      Vibe.playful => 600,
      Vibe.gaming => 1000,
    },
    ratio: switch (vibe) {
      Vibe.formal => 1.0,
      Vibe.playful => 0.6,
      Vibe.gaming => 1.1,
    },
  );

  @override
  VibeStyle copyWith({Vibe? vibe}) => VibeStyle(vibe ?? this.vibe);

  @override
  VibeStyle lerp(VibeStyle? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Bottom sheets open and close quickly instead of drifting in.
const kSheetMotion = AnimationStyle(
  duration: Duration(milliseconds: 220),
  reverseDuration: Duration(milliseconds: 180),
);

/// The style in use on this screen.
VibeStyle vibe(BuildContext c) =>
    Theme.of(c).extension<VibeStyle>() ?? const VibeStyle(Vibe.formal);

/// Accent hue in degrees (0-360). Default: Omar's neon cyan-blue.
final appAccentHue = ValueNotifier<double>(198)..addListener(_applyHue);
AppPalette lightPalette = lightPaletteFor(198),
    darkPalette = darkPaletteFor(198);
/// Rebuilds both palettes when the accent changes.
void _applyHue() {
  lightPalette = lightPaletteFor(appAccentHue.value);
  darkPalette = darkPaletteFor(appAccentHue.value);
}

/// Neon cyan highlight (live, success) for dark surfaces and the space scene.
const kMint = Color(0xFF00D4FF);

/// [kMint] as text: on light surfaces it is ~1.6:1, so light mode uses the accent.
Color mintText(BuildContext c) => isDark(c) ? kMint : palette(c).green;

/// True when the screen is dark.
bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

/// The colours to draw with here.
AppPalette palette(BuildContext c) => isDark(c) ? darkPalette : lightPalette;

/// The look every card shares.
BoxDecoration cardDecoration(BuildContext c, {double r = 20}) => BoxDecoration(
  // Translucent in dark mode so the aurora glows through, like frosted glass.
  color: isDark(c) ? palette(c).card.withValues(alpha: 0.78) : palette(c).card,
  // Gaming: a brighter accent edge, like a HUD panel. Dark: a faint neon edge.
  border: vibe(c).gaming
      ? Border.all(color: palette(c).green.withValues(alpha: 0.35))
      : isDark(c)
      ? Border.all(color: palette(c).green.withValues(alpha: 0.12))
      : null,
  borderRadius: BorderRadius.circular(vibe(c).radius(r)),
  // Dark cards have their edge; light ones one small shadow. Dozens of cards are on
  // screen while a list moves, and a wide blur on each is what made it stutter.
  boxShadow: isDark(c)
      ? null
      : const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
);

/// Builds the Flutter theme from our palettes.
/// Find: #dark-mode #jo-only
class AppTheme {
  /// The light theme.
  static ThemeData light() => _build(Brightness.light, lightPalette);
  /// The dark theme.
  static ThemeData dark() => _build(Brightness.dark, darkPalette);

  /// Shared recipe for both themes.
  static ThemeData _build(Brightness b, AppPalette p) {
    final base = ThemeData(
      useMaterial3: true,
      extensions: [VibeStyle(appVibe.value)],
      brightness: b,
      scaffoldBackgroundColor: p.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: p.green,
        brightness: b,
        primary: b == Brightness.dark ? p.chip : p.green,
        onPrimary: Colors.white,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.card,
        indicatorColor: p.sage,
      ),
    );

    // Text/outlined buttons use the accent as text. On dark, `primary` is the fill
    // shade (`chip`, ~4.2:1 on the navy bg); the bright accent passes 4.5:1.
    return base.copyWith(
      // Every button presses, lights up and ticks the same way (press_feel.dart).
      textButtonTheme: TextButtonThemeData(
        style: withFeel(TextButton.styleFrom(foregroundColor: p.green)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: withFeel(OutlinedButton.styleFrom(foregroundColor: p.green)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: withFeel(null, primary: true),
      ),
      iconButtonTheme: IconButtonThemeData(style: withFeel(null)),
      textTheme: base.textTheme.apply(
        fontFamily: GoogleFonts.cairo().fontFamily,
        bodyColor: p.text,
        displayColor: p.text,
      ),
    );
  }
}
