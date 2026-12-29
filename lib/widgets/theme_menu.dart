// Part: #ahmed-only
// The menu for light, dark or same as the phone, and for the style.
import 'package:flutter/material.dart';

import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'accent_picker.dart';

/// The light, dark and style menu.
/// Find: #dark-mode #ahmed-only
class ThemeMenu extends StatelessWidget {
  const ThemeMenu({super.key});

  /// Icon of a theme choice.
  static IconData _icon(ThemeMode m) => switch (m) {
    ThemeMode.light => Icons.light_mode_outlined,
    ThemeMode.dark => Icons.dark_mode_outlined,
    ThemeMode.system => Icons.brightness_auto_outlined,
  };

  /// Name of a theme choice.
  static String _label(ThemeMode m) => switch (m) {
    ThemeMode.light => t('theme_light'),
    ThemeMode.dark => t('theme_dark'),
    ThemeMode.system => t('theme_system'),
  };

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return PopupMenuButton<Object>(
      tooltip: t('theme'),
      icon: Icon(_icon(appThemeMode.value), color: p.green),
      // 'accent' opens the colour slider, 'white' picks the White accent,
      // a ThemeMode switches light / dark, a Vibe switches the UI style.
      onSelected: (m) => switch (m) {
        ThemeMode m => appThemeMode.value = m,
        Vibe v => appVibe.value = v,
        'white' => appAccentHue.value = kWhiteAccent,
        _ => showAccentPicker(context),
      },
      itemBuilder: (_) => [
        PopupMenuItem<Object>(
          value: 'accent',
          child: Row(
            children: [
              Icon(Icons.palette_rounded, size: 18, color: p.green),
              const SizedBox(width: 8),
              Text(t('accent')),
            ],
          ),
        ),
        CheckedPopupMenuItem<Object>(
          value: 'white',
          checked: appAccentHue.value < 0,
          child: Text(t('accent_white')),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<Object>(
          enabled: false,
          height: 32,
          child: Text(
            t('vibe'),
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
        ),
        for (final (v, icon) in const [
          (Vibe.formal, Icons.work_outline_rounded),
          (Vibe.playful, Icons.celebration_outlined),
          (Vibe.gaming, Icons.sports_esports_outlined),
        ])
          CheckedPopupMenuItem<Object>(
            value: v,
            checked: appVibe.value == v,
            child: Row(
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 8),
                Text(t('vibe_${v.name}')),
              ],
            ),
          ),
        const PopupMenuDivider(),
        for (final m in ThemeMode.values)
          PopupMenuItem<Object>(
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
