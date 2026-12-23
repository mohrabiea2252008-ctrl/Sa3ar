// Project keys come from .env at build time, never from source:
//   flutter run --dart-define-from-file=.env
// (copy .env.example to .env first). Only the Supabase publishable key goes here; it is
// meant to ship inside apps and Row Level Security protects the data. The Gemini key
// lives only in the Supabase Edge Function's secrets. Without .env the app runs as a guest.
import 'package:flutter/foundation.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Google Cloud "Web application" OAuth client id (Supabase -> Auth -> Google uses the same).
/// Empty hides the Google button.
const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

/// Google Cloud "iOS" OAuth client id. Only iPhones and Macs need it; its reversed form
/// also goes into ios/Runner/Info.plist (CFBundleURLTypes).
const googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

bool get supabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

bool isApple(TargetPlatform p) =>
    p == TargetPlatform.iOS || p == TargetPlatform.macOS;

/// Google sign-in cannot work on an iPhone without an iOS client id, so the button only
/// shows where it can.
bool googleReadyOn(
  TargetPlatform p, {
  required String web,
  required String ios,
}) => web.isNotEmpty && (!isApple(p) || ios.isNotEmpty);

bool get googleReady => googleReadyOn(
  defaultTargetPlatform,
  web: googleWebClientId,
  ios: googleIosClientId,
);
