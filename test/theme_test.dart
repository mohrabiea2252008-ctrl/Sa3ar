// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accent hue slider recolours both palettes', () {
    appAccentHue.value = 212;
    final ocean = HSLColor.fromColor(darkPalette.green).hue;
    appAccentHue.value = 22;
    expect(HSLColor.fromColor(darkPalette.green).hue, closeTo(22, 1));
    expect(HSLColor.fromColor(lightPalette.green).hue, closeTo(22, 1));
    expect(ocean, closeTo(212, 1));
    appAccentHue.value = 198;
  });

  test('dark-mode accent reads as text on the dark card for every hue', () {
    final card = darkPaletteFor(0).card.computeLuminance();
    for (var h = 0.0; h < 360; h += 5) {
      final g = darkPaletteFor(h).green.computeLuminance();
      expect(
        (g + 0.05) / (card + 0.05),
        greaterThanOrEqualTo(4.5),
        reason: '@$h',
      );
    }
  });

  test(
    'white text on accent fills and card gradients is 4.5:1 for every hue',
    () {
      double ratio(Color c) => 1.05 / (c.computeLuminance() + 0.05);
      for (final h in [kWhiteAccent, for (var h = 0.0; h < 360; h += 5) h]) {
        for (final p in [lightPaletteFor(h), darkPaletteFor(h)]) {
          expect(ratio(p.chip), greaterThanOrEqualTo(4.5), reason: 'chip @$h');
          expect(ratio(p.deep), greaterThanOrEqualTo(4.5), reason: 'deep @$h');
        }
        // Light-mode accent is also used as text on white cards.
        expect(ratio(lightPaletteFor(h).green), greaterThanOrEqualTo(4.5));
      }
    },
  );
}
