import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_state.dart';
import 'core/locale_notifier.dart';
import 'core/theme.dart';
import 'firebase_options.dart';
import 'screens/welcome_screen.dart';
import 'widgets/app_scaffold.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    // Placeholder/missing firebase_options: run without cloud (guest mode, live prices still work).
    debugPrint('Firebase disabled: $e');
  }
  appState.start(); // fetch prices while the welcome screen is showing
  // Returning user: Firebase keeps the session, so skip the welcome screen.
  if (Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null) {
    appState.signIn();
  }
  runApp(const Sa3arApp());
}

class Sa3arApp extends StatelessWidget {
  const Sa3arApp({super.key});

  @override
  Widget build(BuildContext context) {
    final smoothTransitions = PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    );

    return ListenableBuilder(
      listenable: Listenable.merge([appLocale, appThemeMode]),
      builder: (context, _) {
        final loc = appLocale.value;
        return MaterialApp(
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
            child: child!,
          ),
          initialRoute: appState.signedIn ? '/home' : '/',
          routes: {
            '/': (_) => const WelcomeScreen(),
            '/home': (_) => const AppScaffold(),
          },
        );
      },
    );
  }
}
