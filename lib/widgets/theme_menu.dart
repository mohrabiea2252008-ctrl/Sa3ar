import 'package:flutter/material.dart';

import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';

class ThemeMenu extends StatelessWidget {
  const ThemeMenu({super.key});

  static IconData _icon(ThemeMode m) => switch (m) {
    ThemeMode.light => Icons.light_mode_outlined,
    ThemeMode.dark => Icons.dark_mode_outlined,
    ThemeMode.system => Icons.brightness_auto_outlined,
  };

  static String _label(ThemeMode m) => switch (m) {
    ThemeMode.light => t('theme_light'),
    ThemeMode.dark => t('theme_dark'),
    ThemeMode.system => t('theme_system'),
  };

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return PopupMenuButton<ThemeMode>(
      tooltip: t('theme'),
      icon: Icon(_icon(appThemeMode.value), color: p.green),
      onSelected: (m) => appThemeMode.value = m,
      itemBuilder: (_) => [
        for (final m in ThemeMode.values)
          PopupMenuItem<ThemeMode>(
            value: m,
            child: Row(
              children: [
                Icon(_icon(m), size: 18),
                const SizedBox(width: 8),
                Text(_label(m)),
              ],
            ),
          ),
      ],
    );
  }
}
