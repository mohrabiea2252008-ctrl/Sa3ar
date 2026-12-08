// Supabase: auth (email + Google), the database behind the repository, and the
// "ai" Edge Function that holds the Claude key.
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

bool _ready = false;

/// Null when Supabase is not configured or failed to start (the app then runs as guest).
SupabaseClient? get cloud => _ready ? Supabase.instance.client : null;

User? get cloudUser => cloud?.auth.currentUser;

Future<void> initCloud() async {
  if (!supabaseConfigured) return;
  try {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    _ready = true;
  } catch (e) {
    debugPrint('Supabase disabled: $e');
  }
}

/// Readable message for the auth errors people actually hit.
String authMessage(Object e) => switch (e) {
  AuthException(:final message) => message,
  _ when !supabaseConfigured =>
    'Accounts are off: add your Supabase keys in lib/core/config.dart.',
  _ => 'Could not reach the server. Check your connection and try again.',
};

Future<void> signInEmail(String email, String password) async {
  final c = cloud ?? (throw StateError('cloud off'));
  await c.auth.signInWithPassword(email: email.trim(), password: password);
}

/// Returns true when the account still needs its email confirmed.
Future<bool> signUpEmail(String email, String password, String name) async {
  final c = cloud ?? (throw StateError('cloud off'));
  final r = await c.auth.signUp(
    email: email.trim(),
    password: password,
    data: {'full_name': name.trim()},
  );
  return r.session == null;
}

bool _googleInit = false;

/// Native Google account picker, then the Google ID token signs into Supabase.
/// Returns false when the user cancels.
Future<bool> signInGoogle() async {
  final c = cloud ?? (throw StateError('cloud off'));
  final g = GoogleSignIn.instance;
  if (!_googleInit) {
    await g.initialize(serverClientId: googleWebClientId);
    _googleInit = true;
  }
  try {
    final acct = await g.authenticate();
    final idToken = acct.authentication.idToken;
    if (idToken == null) throw const AuthException('Google gave no ID token.');
    await c.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
    return true;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) return false;
    throw AuthException('Google sign-in failed: ${e.description ?? e.code}');
  }
}

Future<void> signOutCloud() async {
  try {
    if (_googleInit) await GoogleSignIn.instance.signOut();
  } catch (_) {}
  await cloud?.auth.signOut();
}

/// First name for the greeting, or null for guests.
String? get firstName {
  final u = cloudUser;
  if (u == null) return null;
  final n = (u.userMetadata?['full_name'] ?? u.userMetadata?['name'] ?? '')
      .toString()
      .trim();
  if (n.isNotEmpty) return n.split(' ').first;
  return u.email?.split('@').first;
}
