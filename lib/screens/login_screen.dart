import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _otpFocus = FocusNode();
  // Getter, not a field: FirebaseAuth.instance throws when Firebase failed to start.
  FirebaseAuth get _auth => FirebaseAuth.instance;

  String? _verificationId;
  int? _resendToken;
  bool _loading = false;
  String? _error;
  bool _smsUnavailable = false; // offer guest / Google instead of a dead end

  /// Plain-language message for a Firebase phone-auth error (never raw Firebase text).
  String _friendly(FirebaseAuthException e) {
    final c = e.code;
    final m = (e.message ?? '').toUpperCase();
    if (c == 'billing-not-enabled' ||
        m.contains('BILLING_NOT_ENABLED') ||
        c == 'operation-not-allowed' ||
        c == 'app-not-authorized' ||
        m.contains('REGION')) {
      _smsUnavailable = true;
      return t('phone_billing');
    }
    return switch (c) {
      'invalid-phone-number' => t('phone_invalid'),
      'too-many-requests' || 'quota-exceeded' => t('phone_too_many'),
      'invalid-verification-code' => t('phone_bad_code'),
      'session-expired' || 'code-expired' => t('phone_expired'),
      'network-request-failed' => t('phone_network'),
      _ => t('phone_failed', {'e': e.message ?? c}),
    };
  }

  Timer? _timer;
  int _secondsLeft = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _secondsLeft = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsLeft <= 1) {
        t.cancel();
        if (mounted) setState(() => _secondsLeft = 0);
      } else if (mounted) {
        setState(() => _secondsLeft--);
      }
    });
  }

  String _formatNumber(String raw) {
    final n = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (n.startsWith('+')) return n;
    return '+20${n.replaceFirst(RegExp(r'^0'), '')}';
  }

  Future<void> _sendCode({bool isResend = false}) async {
    final cleaned = _phone.text.trim().replaceAll(' ', '');
    if (cleaned.length < 10) {
      setState(() => _error = t('phone_invalid'));
      return;
    }

    HapticFeedback.lightImpact();
    setState(() {
      _loading = true;
      _error = null;
      _smsUnavailable = false;
    });

    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: _formatNumber(cleaned),
        timeout: const Duration(seconds: 60),
        forceResendingToken: isResend ? _resendToken : null,
        // Android can read the SMS itself and sign in without the user typing the code.
        verificationCompleted: (cred) async {
          try {
            await _auth.signInWithCredential(cred);
            _done();
          } on FirebaseAuthException catch (e) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = _friendly(e);
            });
          }
        },
        verificationFailed: (e) {
          if (!mounted) return;
          setState(() {
            _loading = false;
            _error = _friendly(e);
          });
        },
        codeSent: (id, token) {
          if (!mounted) return;
          _startTimer();
          setState(() {
            _verificationId = id;
            _resendToken = token;
            _loading = false;
          });
          Future.delayed(const Duration(milliseconds: 250), () {
            if (mounted) _otpFocus.requestFocus();
          });
        },
        codeAutoRetrievalTimeout: (id) => _verificationId = id,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendly(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = t('phone_failed', {'e': '$e'});
      });
    }
  }

  Future<void> _verifyCode() async {
    if (_verificationId == null || _code.text.trim().length < 6) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final cred = PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: _code.text.trim(),
      );
      await _auth.signInWithCredential(cred);
      _done();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _loading = false;
        _error = _friendly(e);
      });
    }
  }

  void _done() {
    if (!mounted) return;
    _timer?.cancel();
    appState.signIn();
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final codeStep = _verificationId != null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: p.text, size: 20),
          onPressed: () {
            if (codeStep) {
              setState(() {
                _verificationId = null;
                _code.clear();
                _error = null;
              });
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (_, box) => SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: p.green.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          codeStep
                              ? Icons.mark_email_read_rounded
                              : Icons.phonelink_lock_rounded,
                          color: p.green,
                          size: 28,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: codeStep
                              ? _buildOtpStep(p)
                              : _buildPhoneStep(p),
                        ),
                      ),
                      if (_error != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _error!,
                                style: const TextStyle(
                                  color: Colors.red,
                                  fontSize: 13,
                                ),
                              ),
                              if (_smsUnavailable)
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: _done,
                                      icon: const Icon(Icons.person_outline),
                                      label: Text(t('browse_guest')),
                                    ),
                                    TextButton.icon(
                                      // Back to the welcome screen, where the Google button is.
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                      icon: const Icon(Icons.g_mobiledata),
                                      label: Text(t('use_google')),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.chip,
                            foregroundColor: p.chipText,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          onPressed: _loading
                              ? null
                              : (codeStep
                                    ? (_code.text.length == 6
                                          ? _verifyCode
                                          : null)
                                    : () => _sendCode()),
                          child: _loading
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: p.chipText,
                                  ),
                                )
                              : Text(
                                  codeStep ? 'Verify & Continue' : 'Send Code',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneStep(dynamic p) {
    return Column(
      key: const ValueKey('phone_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Enter your phone',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: p.text,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          "We'll send a 6-digit verification code to secure your account",
          style: TextStyle(fontSize: 15, color: p.muted, height: 1.4),
        ),
        const SizedBox(height: 28),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: p.muted.withValues(alpha: 0.25),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                const Text(
                  'EG',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                Text(
                  '+20',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                Container(
                  height: 24,
                  width: 1.5,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  color: p.muted.withValues(alpha: 0.25),
                ),
                Expanded(
                  child: TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    autofocus: true,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(11),
                    ],
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                      letterSpacing: 1.2,
                    ),
                    decoration: InputDecoration(
                      hintText: '010 5006 0932',
                      hintStyle: TextStyle(
                        color: p.muted.withValues(alpha: 0.5),
                      ),
                      border: InputBorder.none,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOtpStep(dynamic p) {
    return Column(
      key: const ValueKey('otp_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Verification Code',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: p.text,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Code sent to ',
              style: TextStyle(fontSize: 15, color: p.muted),
            ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                _formatNumber(_phone.text),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
            ),
            TextButton(
              onPressed: _loading
                  ? null
                  : () => setState(() {
                      _verificationId = null;
                      _code.clear();
                      _error = null;
                    }),
              child: Text(
                'Edit',
                style: TextStyle(color: p.green, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Directionality(
          textDirection: TextDirection.ltr,
          child: GestureDetector(
            onTap: () => _otpFocus.requestFocus(),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _code,
                    focusNode: _otpFocus,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (val) {
                      setState(() => _error = null);
                      if (val.length == 6) _verifyCode();
                    },
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(6, (index) {
                    final text = _code.text;
                    final hasChar = index < text.length;
                    final isCurrent =
                        index == text.length && _otpFocus.hasFocus;

                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 46,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: hasChar
                            ? p.green.withValues(alpha: 0.1)
                            : p.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isCurrent
                              ? p.green
                              : (hasChar
                                    ? p.green.withValues(alpha: 0.6)
                                    : p.muted.withValues(alpha: 0.25)),
                          width: isCurrent ? 2 : 1.5,
                        ),
                      ),
                      child: Text(
                        hasChar ? text[index] : '',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: _secondsLeft > 0
              ? Text(
                  'Resend code in ${_secondsLeft}s',
                  style: TextStyle(color: p.muted, fontSize: 14),
                )
              : TextButton.icon(
                  onPressed: _loading ? null : () => _sendCode(isResend: true),
                  icon: Icon(Icons.refresh_rounded, size: 18, color: p.green),
                  label: Text(
                    'Resend Code',
                    style: TextStyle(
                      color: p.green,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
