// First screen: split hero (compact 3D iPhone on the left + animated Kali-style
// dragon 'S' emblem with laser trace & spectrum glow on the right).
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/cloud.dart';
import '../core/config.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/aurora.dart';
import '../widgets/lang_toggle.dart';
import '../widgets/phone3d.dart';
import '../widgets/product_card.dart' show ProductImage;
import '../widgets/theme_menu.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _googleBusy = false;

  void _go() =>
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);

  void _guest() {
    HapticFeedback.selectionClick();
    appState.signIn();
    _go();
  }

  Future<void> _google() async {
    setState(() => _googleBusy = true);
    try {
      if (await signInGoogle()) {
        appState.signIn();
        if (mounted) _go();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(authMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 760;
    final phoneW = wide ? 155.0 : (size.width * 0.29).clamp(105.0, 128.0);

    final hero = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Reactive(
          (ctx) => Phone3D(width: phoneW, screen: const _MiniApp()),
        ),
        SizedBox(width: wide ? 28 : 14),
        Expanded(
          child: Center(
            child: _LinuxPrismEmblem(
              size: wide ? 210 : (size.width * 0.44).clamp(150.0, 195.0),
            ),
          ),
        ),
      ],
    );

    final copy = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
          shaderCallback: (r) =>
              LinearGradient(colors: [p.text, p.green, p.lavender])
                  .createShader(r),
          child: const Text(
            'Sa3ar  سعر',
            style: TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -1,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          t('tagline'),
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: TextStyle(fontSize: 15, color: p.muted, height: 1.4),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: wide ? WrapAlignment.start : WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (icon, key) in const [
              (Icons.document_scanner_rounded, 'feat_scan'),
              (Icons.auto_awesome_rounded, 'feat_ai'),
              (Icons.my_location_rounded, 'feat_gps'),
            ])
              _Feature(icon: icon, label: t(key)),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
          icon: const Icon(Icons.mail_rounded),
          label: Text(
            t('continue_email'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        if (googleWebClientId.isNotEmpty) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: _googleBusy ? null : _google,
            icon: _googleBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(
                    'G',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                  ),
            label: Text(t('continue_google')),
          ),
        ],
        const SizedBox(height: 6),
        TextButton(onPressed: _guest, child: Text(t('browse_guest'))),
      ],
    );
    return Scaffold(
      body: AuroraBackground(
        horizon: 0.58,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: kMint.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: kMint.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const _LiveDot(),
                              const SizedBox(width: 6),
                              Text(
                                'Live prices',
                                style: TextStyle(
                                  color: mintText(context),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const ThemeMenu(),
                    const LangToggle(),
                  ],
                ),
              ),
              Expanded(
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (_, box) => SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: box.maxHeight - 16,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: wide ? 920 : 480,
                            ),
                            child: wide
                                ? Row(
                                    children: [
                                      Expanded(flex: 6, child: hero),
                                      const SizedBox(width: 32),
                                      Expanded(flex: 5, child: copy),
                                    ],
                                  )
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      hero,
                                      const SizedBox(height: 10),
                                      copy,
                                    ],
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
        ),
      ),
    );
  }
}

/// لوجو تنين Kali Linux المنحني على شكل S بأنترو رسم الليزر وتدرج الألوان (120FPS)
class _LinuxPrismEmblem extends StatefulWidget {
  final double size;
  const _LinuxPrismEmblem({required this.size});

  @override
  State<_LinuxPrismEmblem> createState() => _LinuxPrismEmblemState();
}

class _LinuxPrismEmblemState extends State<_LinuxPrismEmblem>
    with TickerProviderStateMixin {
  late final _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..forward();

  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat();

  @override
  void dispose() {
    _intro.dispose();
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        _intro.forward(from: 0.0);
      },
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size * 1.15,
          child: AnimatedBuilder(
            animation: Listenable.merge([_intro, _cycle]),
            builder: (_, __) => CustomPaint(
              painter: _ArchPrismPainter(
                intro: Curves.easeOutQuart.transform(_intro.value),
                phase: _cycle.value * 2 * math.pi,
                primary: p.green,
                secondary: p.lavender,
                dark: isDark(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}class _ArchPrismPainter extends CustomPainter {
  final double intro;
  final double phase;
  final Color primary;
  final Color secondary;
  final bool dark;

  _ArchPrismPainter({
    required this.intro,
    required this.phase,
    required this.primary,
    required this.secondary,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    final pulse = 0.88 + 0.12 * math.sin(phase);
    canvas.drawCircle(
      Offset(cx, h * 0.50),
      w * 0.48 * pulse * intro,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx, h * 0.50),
          w * 0.48,
          [
            primary.withValues(alpha: (dark ? 0.28 : 0.16) * intro),
            secondary.withValues(alpha: (dark ? 0.14 : 0.08) * intro),
            Colors.transparent,
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    final dragonS = Path()
      ..moveTo(w * 0.78, h * 0.16)
      ..quadraticBezierTo(w * 0.64, h * 0.08, w * 0.44, h * 0.11)
      ..quadraticBezierTo(w * 0.22, h * 0.15, w * 0.18, h * 0.32)
      ..quadraticBezierTo(w * 0.15, h * 0.47, w * 0.46, h * 0.52)
      ..lineTo(w * 0.34, h * 0.40)
      ..quadraticBezierTo(w * 0.58, h * 0.44, w * 0.76, h * 0.55)
      ..quadraticBezierTo(w * 0.88, h * 0.66, w * 0.76, h * 0.81)
      ..quadraticBezierTo(w * 0.60, h * 0.93, w * 0.28, h * 0.88)
      ..quadraticBezierTo(w * 0.12, h * 0.84, w * 0.16, h * 0.72)
      ..quadraticBezierTo(w * 0.24, h * 0.81, w * 0.52, h * 0.80)
      ..quadraticBezierTo(w * 0.72, h * 0.78, w * 0.68, h * 0.66)
      ..quadraticBezierTo(w * 0.64, h * 0.57, w * 0.38, h * 0.54)
      ..quadraticBezierTo(w * 0.10, h * 0.49, w * 0.12, h * 0.30)
      ..quadraticBezierTo(w * 0.14, h * 0.10, w * 0.48, h * 0.07)
      ..quadraticBezierTo(w * 0.68, h * 0.06, w * 0.84, h * 0.14)
      ..lineTo(w * 0.72, h * 0.19)
      ..close();

    final c1 = Color.lerp(
      primary,
      const Color(0xFF00E5FF),
      (math.sin(phase) + 1) / 2,
    )!;
    final c2 = Color.lerp(
      secondary,
      const Color(0xFFFFD54F),
      (math.cos(phase) + 1) / 2,
    )!;

    final fillAlpha = const Interval(0.45, 1.0).transform(intro);
    if (fillAlpha > 0.01) {
      canvas.drawPath(
        dragonS.shift(const Offset(4, 6)),
        Paint()..color = Colors.black.withValues(alpha: 0.45 * fillAlpha),
      );

      canvas.drawPath(
        dragonS,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(w * 0.2, h * 0.1),
            Offset(w * 0.8, h * 0.9),
            [
              c1.withValues(alpha: 0.95 * fillAlpha),
              Colors.white.withValues(alpha: 0.85 * fillAlpha),
              c2.withValues(alpha: 0.90 * fillAlpha),
            ],
            const [0.0, 0.48, 1.0],
          ),
      );
    }

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.sweep(
        Offset(cx, h * 0.50),
        [c1, Colors.white, c2, c1],
        const [0.0, 0.3, 0.7, 1.0],
        TileMode.clamp,
        0,
        math.pi * 2,
      );

    for (final metric in dragonS.computeMetrics()) {
      final trace = metric.extractPath(0, metric.length * intro);
      canvas.drawPath(trace, strokePaint);
    }
  }

  @override
  bool shouldRepaint(_ArchPrismPainter old) =>
      old.intro != intro ||
      old.phase != phase ||
      old.primary != primary ||
      old.secondary != secondary;
}

class _Feature extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Feature({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: p.card.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.green.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: p.green),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: p.text,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.3, end: 1.0).animate(_c),
    child: Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(color: kMint, shape: BoxShape.circle),
    ),
  );
}
class _MiniApp extends StatefulWidget {
  const _MiniApp();
  @override
  State<_MiniApp> createState() => _MiniAppState();
}

class _MiniAppState extends State<_MiniApp> {
  Timer? _timer;
  int _i = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => setState(() => _i++),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deals = appState.products.where((x) => x.dealPct > 0).toList()
      ..sort((a, b) => b.dealPct.compareTo(a.dealPct));
    final rows = <Product>[
      for (var k = 0; k < 4 && deals.isNotEmpty; k++)
        deals[(_i + k) % deals.length],
    ];
    final pal = palette(context);
    return LayoutBuilder(
      builder: (_, c) {
        final u = c.maxWidth / 180;
        TextStyle s(
          double size, {
          Color color = Colors.white,
          FontWeight w = FontWeight.w600,
        }) => TextStyle(
          fontSize: size * u,
          color: color,
          fontWeight: w,
          height: 1.15,
        );
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(pal.chip, Colors.black, 0.6)!,
                const Color(0xFF07090C),
              ],
            ),
          ),
          padding: EdgeInsets.fromLTRB(10 * u, 30 * u, 10 * u, 8 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Today's prices", style: s(15, w: FontWeight.w600)),
              SizedBox(height: 6 * u),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 8 * u,
                  vertical: 6 * u,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20 * u),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 11 * u,
                      color: Colors.white70,
                    ),
                    SizedBox(width: 4 * u),
                    Text('RTX 4060', style: s(9, color: Colors.white70)),
                    const Spacer(),
                    Icon(
                      Icons.document_scanner_rounded,
                      size: 11 * u,
                      color: kMint,
                    ),
                  ],
                ),
              ),
              SizedBox(height: 8 * u),
              for (final (k, x) in rows.indexed)
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 500),
                  child: Container(
                    key: ValueKey('${x.id}-$k'),
                    margin: EdgeInsets.only(bottom: 6 * u),
                    padding: EdgeInsets.all(5 * u),
                    decoration: BoxDecoration(
                      color: k == 0
                          ? pal.green.withValues(alpha: 0.3)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10 * u),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 26 * u,
                          height: 26 * u,
                          child: ProductImage.of(x, radius: 6 * u),
                        ),
                        SizedBox(width: 6 * u),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                x.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s(8),
                              ),
                              Text(
                                x.store,
                                maxLines: 1,
                                style: s(7, color: Colors.white54),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              x.price.replaceAll('EGP ', ''),
                              style: s(8.5, w: FontWeight.w900),
                            ),
                            Text(
                              '-${x.dealPct}%',
                              style: s(7, color: kMint, w: FontWeight.w800),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              if (rows.isEmpty)
                for (var k = 0; k < 4; k++)
                  Container(
                    height: 34 * u,
                    margin: EdgeInsets.only(bottom: 6 * u),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10 * u),
                    ),
                  ),
              const Spacer(),
              Center(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10 * u,
                    vertical: 5 * u,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [pal.chip, pal.deep]),
                    borderRadius: BorderRadius.circular(20 * u),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 10 * u,
                        color: Colors.white,
                      ),
                      SizedBox(width: 4 * u),
                      Text('Ask Sa3ar AI', style: s(8, w: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

