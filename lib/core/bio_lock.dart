// Fingerprint / Face ID unlock. Set up once after signing in; from then on the
// app asks for the fingerprint (or face, or the phone's PIN) each time it opens.
// The Supabase session stays on the phone either way: this only guards opening.
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's lock check. Swapped out in tests.
abstract class BioCheck {
  Future<bool> available();
  Future<bool> hasFace();
  Future<bool> verify(String reason);
}

class _DeviceBio implements BioCheck {
  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasFace() async {
    try {
      return (await _auth.getAvailableBiometrics()).contains(
        BiometricType.face,
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> verify(String reason) async {
    try {
      // biometricOnly false: someone whose finger won't read can use the PIN.
      return await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (e) {
      // The phone no longer has any screen lock (PIN, pattern or fingerprint):
      // nothing can ever be verified, so the app must not stay locked forever.
      bioNotSetUp = const {
        LocalAuthExceptionCode.noCredentialsSet,
        LocalAuthExceptionCode.noBiometricHardware,
        LocalAuthExceptionCode.noBiometricsEnrolled,
      }.contains(e.code);
      return false;
    } catch (_) {
      return false; // cancelled or locked out: stay locked
    }
  }
}

BioCheck bioCheck = _DeviceBio();

/// Set when the last check failed because the phone has no screen lock at all.
bool bioNotSetUp = false;

/// Away this long (app in the background) and the lock screen comes back.
const relockAfter = Duration(minutes: 2);

/// True when coming back after [away] should show the lock screen again.
bool shouldRelock({
  required bool signedIn,
  required bool lockOn,
  required Duration away,
}) => signedIn && lockOn && away >= relockAfter;

const _onKey = 'bio_lock_on_v1';
const _askedKey = 'bio_lock_asked_v1';

Future<bool> bioLockOn() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_onKey) ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> setBioLock(bool on) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_onKey, on);
    await p.setBool(_askedKey, true);
  } catch (_) {}
}

/// True once the one-time "unlock with fingerprint?" offer was answered.
Future<bool> bioLockAsked() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_askedKey) ?? false;
  } catch (_) {
    return true; // no storage: never nag
  }
}

/// Turning it on needs a real fingerprint first, so nobody locks themselves out.
Future<bool> enableBioLock(String reason) async {
  if (!await bioCheck.available()) return false;
  if (!await bioCheck.verify(reason)) return false;
  await setBioLock(true);
  return true;
}
