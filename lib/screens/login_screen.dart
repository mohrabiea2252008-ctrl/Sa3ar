// Email + password sign in / sign up with Supabase Auth.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/aurora.dart';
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
      HapticFeedback.mediumImpact();
      appState.signIn();
      if (mounted)
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
    } catch (e) {
      HapticFeedback.heavyImpact();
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
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(child: AiOrb(size: 64, busy: _busy)),
                            const SizedBox(height: 16),
                            AnimatedSwitcher(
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
                            ),
                            const SizedBox(height: 24),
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
                              decoration: deco(t('email'), Icons.mail_rounded),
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
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _submit(),
                              decoration:
                                  deco(
                                    t('password'),
                                    Icons.lock_rounded,
                                  ).copyWith(
                                    suffixIcon: IconButton(
                                      tooltip: _hide
                                          ? 'Show password'
                                          : 'Hide password',
                                      onPressed: () =>
                                          setState(() => _hide = !_hide),
                                      icon: Icon(
                                        _hide
                                            ? Icons.visibility_rounded
                                            : Icons.visibility_off_rounded,
                                      ),
                                    ),
                                  ),
                              validator: (v) => (v?.length ?? 0) >= 6
                                  ? null
                                  : t('bad_password'),
                            ),
                            if (_error != null || _info != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Text(
                                  _error ?? _info!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _error != null ? p.red : mintText(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 20),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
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
                                      t(_signUp ? 'create_account' : 'sign_in'),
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
                              ),
                            ),
                          ],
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
