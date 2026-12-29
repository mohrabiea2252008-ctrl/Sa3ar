// Part: #ahmed-only
// The EN / ع switch at the top of the pages.
import 'package:flutter/material.dart';

import '../core/locale_notifier.dart';
import '../core/theme.dart';
import 'bouncy_tap.dart';

/// The EN / ع switch.
class LangToggle extends StatelessWidget {
  const LangToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocale,
      builder: (context, loc, _) {
        final p = palette(context);
        final ar = loc.languageCode == 'ar';

        Widget option(String text, bool selected, String code) {
          return Semantics(
            selected: selected,
            child: BouncyTap(
              onTap: () => appLocale.value = Locale(code),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: selected ? p.chip : Colors.transparent,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  text,
                  style: TextStyle(
                    color: selected ? p.chipText : p.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [option('EN', !ar, 'en'), option('ع', ar, 'ar')],
          ),
        );
      },
    );
  }
}
