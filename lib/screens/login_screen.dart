// Email + password sign in / sign up with Supabase Auth.
import 'package:flutter/material.dart';

import '../widgets/adaptive.dart';

import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/last_sign_in.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../core/password.dart';
import '../widgets/aurora.dart';
import '../widgets/password_help.dart';
import '../widgets/toast.dart';
import '../widgets/ai_orb.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _signUp = false, _busy = false, _hide = true;
  String? _error, _info;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  /// Fills a strong password, shows it, and copies it so it can be saved somewhere.
  bool _suggest() {
    final pw = strongPassword();
    _password.text = pw;
    setState(() => _hide = false);
    copyText(context, pw, t('pw_copied'));
    return true;
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = _info = null;
    });
    try {
      if (_signUp) {
        final needsConfirm = await signUpEmail(
          _email.text,
          _password.text,
          _name.text,
        );
        if (!mounted) return;
        if (needsConfirm) {
          setState(() {
            _info = t('check_email');
            _signUp = false;
          });
          return;
        }
      } else {
        await signInEmail(_email.text, _password.text);
      }
      await rememberSignIn(SignInMethod.email);
      HapticFeedback.mediumImpact();
      appState.signIn();
      if (mounted)
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _error = authMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    InputDecoration deco(String label, IconData icon) => InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      filled: true,
      fillColor: p.card.withValues(alpha: 0.7),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    );
    final land = isLandscape(context);
    final title = AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: Text(
        t(_signUp ? 'create_account' : 'sign_in'),
        key: ValueKey(_signUp),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w900,
          color: p.text,
        ),
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AuroraBackground(
        horizon: 0.75,
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: BackButton(color: p.text),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: land
                        ? const EdgeInsets.fromLTRB(24, 0, 24, 16)
                        : const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: land ? 760 : 420),
                      child: _Sides(
                        // Sideways the title moves beside the form, so the fields and
                        // the button stay above the keyboard.
                        land: land,
                        head: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AiOrb(size: land ? 52 : 64, busy: _busy),
                            const SizedBox(height: 16),
                            title,
                          ],
                        ),
                        form: Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AnimatedSize(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOutCubic,
                                child: _signUp
                                    ? Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 12,
                                        ),
                                        child: TextFormField(
                                          controller: _name,
                                          textInputAction: TextInputAction.next,
                                          decoration: deco(
                                            t('full_name'),
                                            Icons.person_rounded,
                                          ),
                                        ),
                                      )
                                    : const SizedBox(width: double.infinity),
                              ),
                              TextFormField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                textInputAction: TextInputAction.next,
                                decoration: deco(
                                  t('email'),
                                  Icons.mail_rounded,
                                ),
                                validator: (v) =>
                                    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                        .hasMatch(v?.trim() ?? '')
                                    ? null
                                    : t('bad_email'),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _password,
                                obscureText: _hide,
                                autofillHints: [
                                  _signUp
                                      ? AutofillHints.newPassword
                                      : AutofillHints.password,
                                ],
                                onFieldSubmitted: (_) => _submit(),
                                decoration:
                                    deco(
                                      t('password'),
                                      Icons.lock_rounded,
                                    ).copyWith(
                                      suffixIcon: IconButton(
                                        tooltip: _hide
                                            ? t('show_password')
                                            : t('hide_password'),
                                        onPressed: () =>
                                            setState(() => _hide = !_hide),
                                        icon: Icon(
                                          _hide
                                              ? Icons.visibility_rounded
                                              : Icons.visibility_off_rounded,
                                        ),
                                      ),
                                    ),
                                // Old accounts may have 6; new ones need 8.
                                validator: (v) {
                                  final n = v?.length ?? 0;
                                  if (_signUp) {
                                    return n >= kMinPassword
                                        ? null
                                        : t('pw_short', {
                                            'n': '${kMinPassword - n}',
                                          });
                                  }
                                  return n >= 6 ? null : t('bad_password');
                                },
                              ),
                              AnimatedSize(
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOutCubic,
                                alignment: Alignment.topCenter,
                                child: _signUp
                                    ? PasswordHelp(
                                        controller: _password,
                                        onSuggest: _suggest,
                                      )
                                    : const SizedBox(width: double.infinity),
                              ),
                              if (_error != null || _info != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 14),
                                  child: Text(
                                    _error ?? _info!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: _error != null
                                          ? p.red
                                          : mintText(context),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 20),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: adaptiveMinSize(context, 54),
                                  shape: adaptiveShape(
                                    context,
                                    RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                ),
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(
                                        t(
                                          _signUp
                                              ? 'create_account'
                                              : 'sign_in',
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16,
                                        ),
                                      ),
                              ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _signUp = !_signUp;
                                        _error = null;
                                      }),
                                child: Text(
                                  t(_signUp ? 'have_account' : 'no_account'),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Title over the form when upright, beside it when sideways. The form keeps its place in
/// the tree either way, so turning the phone never drops what was typed.
class _Sides extends StatelessWidget {
  final bool land;
  final Widget head, form;
  const _Sides({required this.land, required this.head, required this.form});

  @override
  Widget build(BuildContext context) => Flex(
    direction: land ? Axis.horizontal : Axis.vertical,
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        flex: land ? 2 : 0,
        child: Center(heightFactor: 1, child: head),
      ),
      SizedBox(width: land ? 32 : 0, height: land ? 0 : 24),
      Flexible(flex: land ? 3 : 0, child: form),
    ],
  );
}
