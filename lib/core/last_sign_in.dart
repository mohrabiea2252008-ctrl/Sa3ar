// Remembers how the user signed in last, so the welcome screen can mark that button
// "Last used" (people forget whether they used Google or email).
import 'package:shared_preferences/shared_preferences.dart';

enum SignInMethod { email, google, guest, phone }

const _key = 'last_sign_in_v1';

Future<SignInMethod?> lastSignIn() async {
  try {
    final v = (await SharedPreferences.getInstance()).getString(_key);
    for (final m in SignInMethod.values) {
      if (m.name == v) return m;
    }
  } catch (_) {} // no storage: just show no badge
  return null;
}

Future<void> rememberSignIn(SignInMethod m) async {
  try {
    await (await SharedPreferences.getInstance()).setString(_key, m.name);
  } catch (_) {}
}
