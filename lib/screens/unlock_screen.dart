// Shown on launch when fingerprint unlock is on. Asks once by itself; the big
// button asks again. "Use another account" signs out back to the welcome screen.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/bio_lock.dart';
import '../core/cloud.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/aurora.dart';
import '../widgets/topo_lines.dart';

class UnlockScreen extends StatefulWidget {
  /// True when shown over the app after it sat in the background: unlocking
  /// returns to where the user was instead of starting over at Home.
  final bool relock;
  const UnlockScreen({super.key, this.relock = false});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  bool _busy = false;
  bool _face = false;

  @override
  void initState() {
    super.initState();
    bioCheck.hasFace().then((f) {
      if (mounted) setState(() => _face = f);
    });
    // Let the first frame paint before the system sheet covers it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() => _busy = true);
    bioNotSetUp = false;
    var ok = await bioCheck.verify(t('bio_reason'));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok && bioNotSetUp) {
      // Screen lock removed from the phone: turn the app lock off and let them in.
      await setBioLock(false);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(t('bio_turned_off'))));
      ok = true;
    }
    if (ok) {
      HapticFeedback.lightImpact();
      _BioRelock.unlocked();
      if (widget.relock) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
      }
    }
  }

  Future<void> _other() async {
    try {
      await signOutCloud();
    } catch (_) {} // offline: the local session still ends
    await setBioLock(false);
    if (!mounted) return;
    appState.signOut();
    Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final land = isLandscape(context);
    final icon = _face ? Icons.face_retouching_natural : Icons.fingerprint;
    final ring = Semantics(
      button: true,
      label: t(_face ? 'bio_unlock_face' : 'bio_unlock'),
      child: GestureDetector(
        onTap: _unlock,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: land ? 96 : 120,
          height: land ? 96 : 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: p.green.withValues(alpha: _busy ? 0.22 : 0.12),
            border: Border.all(color: p.green.withValues(alpha: 0.5), width: 2),
          ),
          child: Icon(icon, size: land ? 52 : 64, color: p.green),
        ),
      ),
    );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: land
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          t('bio_locked'),
          textAlign: land ? TextAlign.start : TextAlign.center,
          style: TextStyle(
            color: p.text,
            fontSize: 26,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          t('bio_locked_sub'),
          textAlign: land ? TextAlign.start : TextAlign.center,
          style: TextStyle(color: p.muted, fontSize: 15, height: 1.4),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy ? null : _unlock,
          style: FilledButton.styleFrom(
            minimumSize: adaptiveMinSize(context, 54),
            shape: adaptiveShape(
              context,
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
          ),
          icon: Icon(icon),
          label: Text(t(_face ? 'bio_unlock_face' : 'bio_unlock')),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: _other, child: Text(t('bio_other'))),
      ],
    );
    return PopScope(
      // Back must not skip the lock when it came back over the app.
      canPop: !widget.relock,
      child: Scaffold(
        body: AuroraBackground(
          child: Stack(
            children: [
              const Positioned.fill(child: TopoLines()),
              SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: land ? 720 : 420),
                      // Sideways the fingerprint sits beside the text.
                      child: land
                          ? Row(
                              children: [
                                ring,
                                const SizedBox(width: 32),
                                Expanded(child: text),
                              ],
                            )
                          : Column(
                              children: [
                                ring,
                                const SizedBox(height: 28),
                                text,
                              ],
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

/// Asked once, after a real account sign-in (not guest). Turning it on needs a
/// fingerprint straight away, so it is never switched on by mistake.
Future<void> offerBioLock(BuildContext context) async {
  if (await bioLockAsked() || await bioLockOn()) return;
  if (!await bioCheck.available()) return;
  final face = await bioCheck.hasFace();
  if (!context.mounted) return;
  final yes = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final p = palette(ctx);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                face ? Icons.face_retouching_natural : Icons.fingerprint,
                size: 40,
                color: p.green,
              ),
              const SizedBox(height: 12),
              Text(
                t('bio_offer_title'),
                style: TextStyle(
                  color: p.text,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                t('bio_offer_body'),
                style: TextStyle(color: p.muted, fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(t('bio_offer_no')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(t('bio_offer_yes')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (yes == true) {
    final on = await enableBioLock(t('bio_reason'));
    if (on && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(t(face ? 'bio_on_face' : 'bio_on'))),
      );
    }
  } else {
    await setBioLock(false); // answered "not now": don't ask again
  }
}

/// Header button: fingerprint icon, filled when unlock is on. Tap toggles it.
class BioLockButton extends StatefulWidget {
  const BioLockButton({super.key});

  @override
  State<BioLockButton> createState() => _BioLockButtonState();
}

class _BioLockButtonState extends State<BioLockButton> {
  bool? _on;
  bool _face = false;

  String get _kind => _face ? '_face' : '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final av = await bioCheck.available();
    final on = await bioLockOn();
    final face = await bioCheck.hasFace();
    if (!mounted) return;
    setState(() {
      _on = av ? on : null;
      _face = face;
    });
  }

  Future<void> _toggle() async {
    final m = ScaffoldMessenger.maybeOf(context);
    bool now;
    bioNotSetUp = false;
    if (_on == true) {
      await setBioLock(false);
      now = false;
    } else {
      now = await enableBioLock(t('bio_reason'));
    }
    if (!mounted) return;
    setState(() => _on = now);
    m?.showSnackBar(
      SnackBar(
        content: Text(
          t(bioNotSetUp ? 'bio_none' : '${now ? 'bio_on' : 'bio_off'}$_kind'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_on == null) return const SizedBox.shrink(); // no lock on this phone
    final p = palette(context);
    return IconButton(
      tooltip: t('bio_toggle$_kind'),
      isSelected: _on,
      onPressed: _toggle,
      icon: Icon(
        _face ? Icons.face_retouching_natural : Icons.fingerprint,
        color: _on! ? p.green : p.muted,
        size: 22,
      ),
    );
  }
}

/// Brings the lock screen back when the app returns after [relockAfter] in the
/// background. Installed once from main().
class _BioRelock {
  static DateTime? _awaySince;
  static bool _showing = false;
  static AppLifecycleListener? _listener;

  static void unlocked() => _showing = false;

  static void install(GlobalKey<NavigatorState> nav) {
    _listener ??= AppLifecycleListener(
      onHide: () => _awaySince ??= DateTime.now(),
      onShow: () async {
        final since = _awaySince;
        _awaySince = null;
        if (since == null || _showing) return;
        final relock = shouldRelock(
          signedIn: cloudUser != null,
          lockOn: await bioLockOn(),
          away: DateTime.now().difference(since),
        );
        final n = nav.currentState;
        if (!relock || n == null) return;
        _showing = true;
        await n.push(
          PageRouteBuilder<void>(
            opaque: true,
            pageBuilder: (_, _, _) => const UnlockScreen(relock: true),
            transitionsBuilder: (_, a, _, child) =>
                FadeTransition(opacity: a, child: child),
          ),
        );
        _showing = false;
      },
    );
  }
}

/// The app opened on the lock screen: do not stack a second one on top.
void markBioLockShowing() => _BioRelock._showing = true;

/// Call once after runApp.
void installBioRelock(GlobalKey<NavigatorState> nav) => _BioRelock.install(nav);
