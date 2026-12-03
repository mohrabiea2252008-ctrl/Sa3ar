import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/app_state.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/lang_toggle.dart';
import '../widgets/product_card.dart' show categoryIcon;
import 'login_screen.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  static bool _googleInitialized = false;
  bool _googleLoading = false;
  late final AnimationController _animCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  Timer? _dealTimer;
  int _dealIndex = 0;

  /// Top live deals for the preview card (empty until real prices arrive: never sample data).
  List<Map<String, dynamic>> get _liveDeals {
    final ps = appState.products;
    final deals = ps.where((x) => x.dealPct > 0).toList()
      ..sort((x, y) => y.dealPct.compareTo(x.dealPct));
    return [
      for (final x in (deals.isNotEmpty ? deals : ps).take(3))
        {
          'title': x.name,
          'store': x.store,
          'price': x.price,
          'saveEn': x.dealPct > 0 ? '-${x.dealPct}%' : '',
          'saveAr': x.dealPct > 0 ? '-${x.dealPct}%' : '',
          'icon': categoryIcon(x.category),
        },
    ];
  }

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic));

    _animCtrl.forward();

    _dealTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) {
        setState(() => _dealIndex++);
      }
    });
  }

  @override
  void dispose() {
    _dealTimer?.cancel();
    _animCtrl.dispose();
    super.dispose();
  }

  void _enterAsGuest(BuildContext context) {
    HapticFeedback.selectionClick();
    appState.signIn();
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
  }

  void _openPhoneLogin(BuildContext context) {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const LoginScreen(),
        transitionsBuilder: (_, anim, __, child) {
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position:
                  Tween<Offset>(
                    begin: const Offset(0.05, 0),
                    end: Offset.zero,
                  ).animate(
                    CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
                  ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Future<void> _signInWithGoogle(BuildContext context) async {
    HapticFeedback.lightImpact();
    setState(() => _googleLoading = true);
    void fail(String key, [String detail = '']) {
      if (!mounted) return;
      setState(() => _googleLoading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t(key, {'e': detail}))));
    }

    try {
      if (!_googleInitialized) {
        // No serverClientId: the plugin reads default_web_client_id, which the
        // google-services Gradle plugin generates from the type-3 OAuth client.
        await GoogleSignIn.instance.initialize();
        _googleInitialized = true;
      }
      final googleUser = await GoogleSignIn.instance.authenticate();
      final credential = GoogleAuthProvider.credential(
        idToken: googleUser.authentication.idToken,
      );
      await FirebaseAuth.instance.signInWithCredential(credential);
      if (!mounted) return;
      appState.signIn();
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        if (mounted) setState(() => _googleLoading = false);
        return;
      }
      final d = (e.description ?? '').toLowerCase();
      if (e.code == GoogleSignInExceptionCode.clientConfigurationError ||
          d.contains('client') ||
          d.contains('developer')) {
        fail('google_misconfigured');
      } else if (d.contains('credential') || d.contains('account')) {
        fail('google_no_account');
      } else {
        fail('google_failed', e.description ?? e.code.name);
      }
    } on FirebaseAuthException catch (e) {
      fail('google_failed', e.message ?? e.code);
    } catch (e) {
      fail('google_failed', '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final isAr = appLocale.value.languageCode == 'ar';
      final deals = _liveDeals;
      final deal = deals.isEmpty ? null : deals[_dealIndex % deals.length];

      return Scaffold(
        body: Stack(
          children: [
            Positioned(
              top: -90,
              left: -60,
              right: -60,
              child: Container(
                height: 320,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      p.green.withValues(alpha: 0.16),
                      p.green.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: FadeTransition(
                opacity: _fadeAnim,
                child: SlideTransition(
                  position: _slideAnim,
                  child: LayoutBuilder(
                    // Scrolls only when the screen is too short; Spacers still spread content otherwise.
                    builder: (_, box) => SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: IntrinsicHeight(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Flexible(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.green.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.auto_awesome,
                                                size: 14,
                                                color: p.green,
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  isAr
                                                      ? 'أفضل سعر مضمون'
                                                      : 'Smart Price Finder',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: p.green,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const LangToggle(),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  width: 112,
                                  height: 112,
                                  decoration: BoxDecoration(
                                    color: p.card,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: p.green.withValues(alpha: 0.25),
                                      width: 2,
                                    ),
                                    boxShadow: isDark(ctx)
                                        ? null
                                        : [
                                            BoxShadow(
                                              color: p.green.withValues(
                                                alpha: 0.15,
                                              ),
                                              blurRadius: 24,
                                              offset: const Offset(0, 8),
                                            ),
                                          ],
                                  ),
                                  child: ClipOval(
                                    child: Image.asset(
                                      'assets/icon/logo.png',
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Icon(
                                        Icons.local_offer_rounded,
                                        size: 48,
                                        color: p.green,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  isAr ? 'سعر' : 'Sa3ar',
                                  style: TextStyle(
                                    fontSize: 34,
                                    fontWeight: FontWeight.w900,
                                    color: p.text,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  t('tagline'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: p.muted,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final (icon, key) in const [
                                      (
                                        Icons.storefront_outlined,
                                        'compare_every_store',
                                      ),
                                      (
                                        Icons.receipt_long_outlined,
                                        'real_final_price',
                                      ),
                                      (
                                        Icons.notifications_none,
                                        'price_alerts',
                                      ),
                                    ])
                                      Chip(
                                        avatar: Icon(
                                          icon,
                                          size: 16,
                                          color: p.green,
                                        ),
                                        label: Text(t(key)),
                                        labelStyle: TextStyle(
                                          color: p.text,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        backgroundColor: p.card,
                                        side: BorderSide(
                                          color: p.green.withValues(
                                            alpha: 0.25,
                                          ),
                                        ),
                                        shape: const StadiumBorder(),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 18),
                                if (deal != null)
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: cardDecoration(ctx, r: 20),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: p.green.withValues(
                                              alpha: 0.14,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Icon(
                                            deal['icon'] as IconData,
                                            color: p.green,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                deal['title'] as String,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 14,
                                                  color: p.text,
                                                ),
                                              ),
                                              Text(
                                                t('best_overall', {
                                                  'store':
                                                      deal['store'] as String,
                                                }),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: p.muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              deal['price'] as String,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                fontSize: 15,
                                                color: p.green,
                                              ),
                                            ),
                                            Text(
                                              (isAr
                                                      ? deal['saveAr']
                                                      : deal['saveEn'])
                                                  as String,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: p.green,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                const Spacer(),
                                SizedBox(
                                  width: double.infinity,
                                  height: 54,
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: p.green,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    onPressed: _googleLoading
                                        ? null
                                        : () => _openPhoneLogin(context),
                                    icon: const Icon(
                                      Icons.phone_android_rounded,
                                    ),
                                    label: Text(
                                      t('continue_phone'),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  height: 54,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(
                                        color: p.muted.withValues(alpha: 0.3),
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    onPressed: _googleLoading
                                        ? null
                                        : () => _signInWithGoogle(context),
                                    icon: _googleLoading
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: p.green,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.g_mobiledata_rounded,
                                            size: 28,
                                          ),
                                    label: Text(
                                      isAr
                                          ? 'المتابعة باستخدام Google'
                                          : 'Continue with Google',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: p.text,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: () => _enterAsGuest(context),
                                  child: Text(
                                    t('browse_guest'),
                                    style: TextStyle(
                                      color: p.muted,
                                      fontWeight: FontWeight.w700,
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
              ),
            ),
          ],
        ),
      );
    });
  }
}
