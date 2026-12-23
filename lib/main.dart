import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'widgets/adaptive.dart';

import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_state.dart';
import 'core/bio_lock.dart';
import 'core/cloud.dart';
import 'core/locale_notifier.dart';
import 'core/perf_probe.dart';
import 'core/theme.dart';
import 'engine/live.dart' show WebFetchService;
import 'screens/assistant_screen.dart' show rootNav;
import 'screens/unlock_screen.dart';
import 'screens/welcome_screen.dart';
import 'widgets/app_scaffold.dart';
import 'widgets/depth_transition.dart';
import 'widgets/portal_reveal.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Touch samples arrive out of step with a 120/140 Hz vsync; resampling keeps
  // drags and swipes from stuttering.
  GestureBinding.instance.resamplingEnabled = true;
  await Future.wait([initCloud(), _highRefreshRate(), _loadAccent()]);
  appState.start(); // fetch prices while the welcome screen is showing
  // Returning user: Supabase keeps the session, so skip the welcome screen.
  if (cloudUser != null) appState.signIn();
  // Fingerprint unlock on: open on the lock screen instead of straight into the app.
  _startLocked = cloudUser != null && await bioLockOn();
  if (_startLocked) markBioLockShowing();
  runApp(const Sa3arApp());
  installBioRelock(rootNav);
  AppLifecycleListener(
    onHide: () => appState.setOnScreen(false),
    onShow: () => appState.setOnScreen(true),
  );
  startPerfProbe();
}

bool _startLocked = false;

/// Restores the user's accent colour, UI style, light/dark choice and language, and saves every change.
Future<void> _loadAccent() async {
  try {
    final sp = await SharedPreferences.getInstance();
    appAccentHue.value = sp.getDouble('accent_hue') ?? appAccentHue.value;
    appAccentHue.addListener(
      () => sp.setDouble('accent_hue', appAccentHue.value),
    );
    final v = sp.getString('vibe');
    appVibe.value =
        Vibe.values.where((e) => e.name == v).firstOrNull ?? appVibe.value;
    appVibe.addListener(() => sp.setString('vibe', appVibe.value.name));
    final m = sp.getString('theme_mode');
    appThemeMode.value =
        ThemeMode.values.where((e) => e.name == m).firstOrNull ??
        appThemeMode.value;
    appThemeMode.addListener(
      () => sp.setString('theme_mode', appThemeMode.value.name),
    );
    appState.tab = sp.getInt('tab_v1') ?? 0; // read before the first frame
    await keepLocale();
  } catch (_) {} // no storage: default colour and style
}

/// Runs at the screen's fastest refresh rate, capped at 140 Hz (Flutter draws one
/// frame per vsync, so this caps the frame rate too). Android only.
Future<void> _highRefreshRate() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final modes = await FlutterDisplayMode.supported;
    final active = await FlutterDisplayMode.active;
    final ok = modes.where(
      (m) =>
          m.refreshRate <= 140.5 &&
          m.width == active.width &&
          m.height == active.height,
    );
    if (ok.isEmpty) return;
    final best = ok.reduce((a, b) => a.refreshRate >= b.refreshRate ? a : b);
    await FlutterDisplayMode.setPreferredMode(best);
  } catch (_) {} // older devices: keep the default rate
}

class Sa3arApp extends StatelessWidget {
  const Sa3arApp({super.key});

  @override
  Widget build(BuildContext context) {
    const smoothTransitions = PageTransitionsTheme(
      builders: {
        TargetPlatform.android: DepthPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    );

    return ListenableBuilder(
      listenable: Listenable.merge([
        appLocale,
        appThemeMode,
        appAccentHue,
        appVibe,
      ]),
      builder: (context, _) {
        final loc = appLocale.value;
        return MaterialApp(
          navigatorKey: rootNav,
          debugShowCheckedModeBanner: false,
          title: 'Sa3ar',
          theme: AppTheme.light().copyWith(
            pageTransitionsTheme: smoothTransitions,
          ),
          darkTheme: AppTheme.dark().copyWith(
            pageTransitionsTheme: smoothTransitions,
          ),
          themeMode: appThemeMode.value,
          locale: loc,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (ctx, child) => Directionality(
            textDirection: loc.languageCode == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: Stack(
              children: [
                LandscapeButtons(child: child!),
                // Hidden browser tabs for stores that block plain requests or render
                // with JavaScript. App-wide because prices load from the welcome
                // screen on. Without it every such store silently returns nothing.
                Positioned(
                  left: 0,
                  top: 0,
                  width: 3,
                  height: 1,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: 0.01,
                      child: WebFetchService.instance.hostWidget(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          initialRoute: _startLocked
              ? '/unlock'
              : appState.signedIn
              ? '/home'
              : '/',
          // Omar's portal intro plays on whichever screen opens first and again on
          // entering home. Not in `builder` too: a signed-in launch would play it twice.
          routes: {
            '/': (_) => const PortalReveal(child: WelcomeScreen()),
            '/home': (_) => const PortalReveal(child: AppScaffold()),
            '/unlock': (_) => const PortalReveal(child: UnlockScreen()),
          },
        );
      },
    );
  }
}
