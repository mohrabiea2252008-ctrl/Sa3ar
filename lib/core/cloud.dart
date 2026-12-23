// Supabase: auth (email, Google, phone), the database behind the repository, and the
// "ai" Edge Function that holds the Gemini key.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../engine/live.dart' show latinDigits;
import 'config.dart';
import 'strings.dart';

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
  AuthException(code: 'invalid_credentials') => t('auth_invalid'),
  AuthException(code: 'email_not_confirmed') => t('check_email'),
  AuthException(code: 'user_already_exists' || 'email_exists') => t(
    'auth_exists',
  ),
  AuthException(code: 'weak_password') => t('auth_weak'),
  AuthException(
    code: 'over_request_rate_limit' || 'over_email_send_rate_limit',
  ) =>
    t('auth_wait'),
  AuthRetryableFetchException() => t('auth_no_net'),
  AuthException(:final message) => message,
  _ when !supabaseConfigured => t('auth_off'),
  _ => t('auth_no_net'),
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
  if (alreadyRegistered(r)) {
    throw const AuthException(
      'User already registered',
      code: 'user_already_exists',
    );
  }
  return r.session == null;
}

/// Supabase does not fail when the email is taken: it answers with a user that
/// has no identities, and sends no email. Without this check the app would say
/// "check your email" for a message that never comes.
bool alreadyRegistered(AuthResponse r) =>
    r.session == null && (r.user?.identities?.isEmpty ?? false);

bool _googleInit = false;

/// Native Google account picker, then the Google ID token signs into Supabase.
/// Returns false when the user cancels.
Future<bool> signInGoogle() async {
  final c = cloud ?? (throw StateError('cloud off'));
  final g = GoogleSignIn.instance;
  if (!_googleInit) {
    await g.initialize(
      clientId: isApple(defaultTargetPlatform) ? googleIosClientId : null,
      serverClientId: googleWebClientId,
    );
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

/// "01012345678", "+20 101 234 5678" or "00201012345678" -> "+201012345678".
/// Null when it can't be a phone number.
String? normalizePhone(String raw) {
  var s = latinDigits(raw).replaceAll(RegExp(r'[\s\-()]'), '');
  if (RegExp(r'^20\d{10}$').hasMatch(s)) s = '+$s'; // country code, no plus
  if (s.startsWith('00')) s = '+${s.substring(2)}';
  if (!s.startsWith('+')) {
    if (s.startsWith('0')) s = s.substring(1);
    s = '+20$s'; // Egypt by default
  }
  if (s.startsWith('+20')) {
    // Egyptian mobiles: 010, 011, 012, 015 + 8 digits.
    return RegExp(r'^\+201[0125]\d{8}$').hasMatch(s) ? s : null;
  }
  return RegExp(r'^\+\d{8,15}$').hasMatch(s) ? s : null;
}

/// Texts a 6-digit code to [phone] (already normalized). Creates the account
/// the first time, so there is no separate sign-up.
Future<void> sendPhoneCode(String phone) async {
  final c = cloud ?? (throw StateError('cloud off'));
  await c.auth.signInWithOtp(phone: phone);
}

Future<void> verifyPhoneCode(String phone, String code) async {
  final c = cloud ?? (throw StateError('cloud off'));
  await c.auth.verifyOTP(phone: phone, token: code.trim(), type: OtpType.sms);
}

bool? _phoneOn;

/// True when the Supabase project has phone sign-in switched on (it needs an
/// SMS service). The welcome screen only shows the phone button then.
Future<bool> phoneSignInOn() async {
  if (_phoneOn != null) return _phoneOn!;
  if (!supabaseConfigured) return _phoneOn = false;
  try {
    final r = await http
        .get(
          Uri.parse('$supabaseUrl/auth/v1/settings'),
          headers: {'apikey': supabaseAnonKey},
        )
        .timeout(const Duration(seconds: 6));
    final ext = (jsonDecode(r.body) as Map)['external'] as Map?;
    return _phoneOn = ext?['phone'] == true;
  } catch (_) {
    return false; // offline: try again next time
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
  final mail = (u.email ?? '').split('@').first;
  return mail.isEmpty ? null : mail; // phone accounts have no email
}
