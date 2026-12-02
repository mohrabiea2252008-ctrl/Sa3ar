// Values from android/app/google-services.json (Firebase project sa3ar-c854f).
// Only Android is registered; add other platforms with `flutterfire configure`.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return android;
    }
    throw UnsupportedError(
      'Firebase is only configured for Android. Run "flutterfire configure" to add this platform.',
    );
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDBW5gpJ9i7hjTC45dHG8KbW81J163AnZ4',
    appId: '1:691568474834:android:7f8627296c8c2e2e724b0b',
    messagingSenderId: '691568474834',
    projectId: 'sa3ar-c854f',
    storageBucket: 'sa3ar-c854f.firebasestorage.app',
  );
}
