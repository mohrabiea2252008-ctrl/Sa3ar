// Phone sign-in: type the number, get a 6-digit SMS code, and the moment the
// sixth digit is in (typed, or filled by the keyboard from the SMS) it signs in.
// Supabase creates the account the first time a number is used.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/last_sign_in.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/aurora.dart';

typedef SendCode = Future<void> Function(String phone);
typedef VerifyCode = Future<void> Function(String phone, String code);

class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key, this.send, this.verify});

  /// Swapped out in tests; the real ones call Supabase.
  final SendCode? send;
  final VerifyCode? verify;

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo; // normalized number once the code is sent
  String? _error;
  bool _busy = false;
  int _wait = 0;
  Timer? _timer;

  SendCode get _send => widget.send ?? sendPhoneCode;
  VerifyCode get _verify => widget.verify ?? verifyPhoneCode;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final n = normalizePhone(_phone.text);
    if (n == null) {
      setState(() => _error = t('phone_bad'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _send(n);
      if (!mounted) return;
      setState(() {
        _sentTo = n;
        _code.clear();
      });
      _startWait();
    } catch (e) {
      if (mounted) setState(() => _error = authMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startWait() {
    _timer?.cancel();
    setState(() => _wait = 30);
    _timer = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (!mounted || _wait <= 1) {
        tm.cancel();
        if (mounted) setState(() => _wait = 0);
        return;
      }
      setState(() => _wait--);
    });
  }

  Future<void> _check() async {
    final code = _code.text.trim();
    if (code.length != 6 || _busy || _sentTo == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _verify(_sentTo!, code);
      await rememberSignIn(SignInMethod.phone);
      appState.signIn();
      HapticFeedback.lightImpact();
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = authMessage(e);
          _code.clear();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final land = isLandscape(context);
    final codeStep = _sentTo != null;

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          codeStep ? Icons.sms_rounded : Icons.phone_iphone_rounded,
          size: land ? 36 : 44,
          color: p.green,
        ),
        const SizedBox(height: 12),
        Text(
          t(codeStep ? 'phone_code_title' : 'phone_title'),
          style: TextStyle(
            color: p.text,
            fontSize: land ? 22 : 26,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          codeStep ? t('phone_code_sub', {'phone': _sentTo!}) : t('phone_sub'),
          style: TextStyle(color: p.muted, fontSize: 14, height: 1.4),
        ),
      ],
    );

    final field = codeStep
        ? TextField(
            key: const ValueKey('code'),
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            // The keyboard offers the code from the SMS as a suggestion.
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              latinDigitsInput,
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.text,
              fontSize: 26,
              letterSpacing: 10,
              fontWeight: FontWeight.w700,
            ),
            decoration: InputDecoration(
              labelText: t('phone_code_label'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) {
              if (v.length == 6) _check(); // signs in by itself
            },
          )
        : TextField(
            key: const ValueKey('phone'),
            controller: _phone,
            autofocus: true,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            textDirection: TextDirection.ltr,
            inputFormatters: [
              latinDigitsInput,
              FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s\-]')),
            ],
            decoration: InputDecoration(
              labelText: t('phone_label'),
              hintText: '010 1234 5678',
              prefixIcon: const Icon(Icons.phone_rounded),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _sendCode(),
          );

    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: Colors.red.shade400)),
          const SizedBox(height: 10),
        ],
        FilledButton(
          onPressed: _busy ? null : (codeStep ? _check : _sendCode),
          style: FilledButton.styleFrom(
            minimumSize: adaptiveMinSize(context, 54),
            shape: adaptiveShape(
              context,
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
          ),
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(t(codeStep ? 'phone_verify' : 'phone_send')),
        ),
        if (codeStep)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => setState(() {
                  _sentTo = null;
                  _error = null;
                  _timer?.cancel();
                  _wait = 0;
                }),
                child: Text(t('phone_change')),
              ),
              TextButton(
                onPressed: _wait > 0 || _busy ? null : _sendCode,
                child: Text(
                  _wait > 0
                      ? t('phone_resend_in', {'s': '$_wait'})
                      : t('phone_resend'),
                ),
              ),
            ],
          ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: land ? 48 : null,
      ),
      extendBodyBehindAppBar: true,
      body: AuroraBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: land ? 820 : 440),
                // Sideways: heading on the left, the form on the right.
                child: land
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: 32),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                field,
                                const SizedBox(height: 14),
                                actions,
                              ],
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          heading,
                          const SizedBox(height: 24),
                          field,
                          const SizedBox(height: 16),
                          actions,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
