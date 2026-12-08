import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/strings.dart';
import '../core/theme.dart';

/// Bottom sheet with a hue slider + presets; the whole app recolours live.
Future<void> showAccentPicker(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: kSheetMotion,
      showDragHandle: true,
      builder: (_) => const _AccentPicker(),
    );

class _AccentPicker extends StatelessWidget {
  const _AccentPicker();

  static const _presets = [
    (kWhiteAccent, 'White'),
    (158.0, 'Emerald'),
    (190.0, 'Teal'),
    (212.0, 'Ocean'),
    (22.0, 'Sunset'),
    (42.0, 'Gold'),
    (348.0, 'Rose'),
    (0.0, 'Ruby'),
    (90.0, 'Lime'),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: appAccentHue,
      builder: (ctx, hue, _) {
        final p = palette(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('accent'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 16),
                // Live preview of the accent on a card, like the home deal cards.
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 72,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    // Same tonal fill as the home deal cards.
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [p.chip, p.deep],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Sa3ar  سعر',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: 14,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: LinearGradient(
                          colors: [
                            for (var h = 0; h <= 360; h += 30)
                              HSLColor.fromAHSL(
                                1,
                                h % 360,
                                0.7,
                                0.55,
                              ).toColor(),
                          ],
                        ),
                      ),
                    ),
                    SliderTheme(
                      data: SliderTheme.of(ctx).copyWith(
                        trackHeight: 0,
                        activeTrackColor: Colors.transparent,
                        inactiveTrackColor: Colors.transparent,
                        thumbColor: p.green,
                        overlayColor: p.green.withValues(alpha: 0.2),
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 13,
                          elevation: 4,
                        ),
                      ),
                      child: Slider(
                        min: 0,
                        max: 360,
                        value: hue < 0 ? 0 : hue, // White sits off the hue wheel
                        label: '${hue.round()}°',
                        semanticFormatterCallback: (v) =>
                            '${t('accent')} ${v.round()}°',
                        onChanged: (v) => appAccentHue.value = v,
                        onChangeEnd: (_) => HapticFeedback.selectionClick(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (h, name) in _presets)
                      Tooltip(
                        message: name,
                        child: Semantics(
                          button: true,
                          selected: (hue - h).abs() < 1,
                          label: name,
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              appAccentHue.value = h;
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: h < 0
                                    ? Colors.white
                                    : HSLColor.fromAHSL(
                                        1,
                                        h,
                                        0.7,
                                        0.5,
                                      ).toColor(),
                                border: Border.all(
                                  color: (hue - h).abs() < 1
                                      ? p.text
                                      : h < 0
                                      ? p.muted.withValues(alpha: 0.5)
                                      : Colors.transparent,
                                  width: (hue - h).abs() < 1 ? 3 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
