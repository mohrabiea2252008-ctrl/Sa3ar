// Password help for sign-up: what is missing, in plain words, and a strong one on request.
import 'dart:math' as math;

const kMinPassword = 8;
const _symbols = r'!@#$%&*?-_=+';

/// One rule of the checklist.
enum PwRule { length, letters, number, symbol }

/// The rules [s] still breaks.
Set<PwRule> passwordMisses(String s) => {
  if (s.length < kMinPassword) PwRule.length,
  if (!RegExp('[a-z]').hasMatch(s) || !RegExp('[A-Z]').hasMatch(s))
    PwRule.letters,
  if (!RegExp('[0-9٠-٩]').hasMatch(s)) PwRule.number,
  if (!RegExp(r'[^A-Za-z0-9٠-٩\s]').hasMatch(s)) PwRule.symbol,
};

/// Passwords everybody tries first. Long enough on paper, useless in practice.
final RegExp _common = RegExp(
  r'^(password|passw0rd|p@ssw0rd|qwerty|azerty|iloveyou|welcome|admin|letmein|12345|11111|00000|abc123|abcd1234)',
  caseSensitive: false,
);

/// 0 (empty) to 4 (strong). Length counts most; an easy guess never passes 1.
int passwordScore(String s) {
  if (s.isEmpty) return 0;
  if (_common.hasMatch(s) || RegExp(r'^(.)\1*$').hasMatch(s)) return 1;
  final met = PwRule.values.length - passwordMisses(s).length;
  if (s.length < kMinPassword) return math.min(met, 1).clamp(1, 1);
  if (s.length >= 14 && met >= 3) return 4;
  return met.clamp(1, 4);
}

/// A random password with every kind of character. No look-alikes (0/O, 1/l/I), so it can
/// be read off the screen.
String strongPassword({int length = 16, math.Random? random}) {
  final r = random ?? math.Random.secure();
  const sets = [
    'abcdefghjkmnpqrstuvwxyz',
    'ABCDEFGHJKMNPQRSTUVWXYZ',
    '23456789',
    _symbols,
  ];
  final all = sets.join();
  final c = [
    for (final s in sets) s[r.nextInt(s.length)],
    for (var i = sets.length; i < length; i++) all[r.nextInt(all.length)],
  ]..shuffle(r);
  return c.join();
}
