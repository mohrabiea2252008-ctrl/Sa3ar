import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

class AuroraBackground extends StatefulWidget {
  final Widget child;
  final double horizon;
  const AuroraBackground({super.key, required this.child, this.horizon = 0.62});

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: SpacePainter(
                still ? const AlwaysStoppedAnimation(0.15) : _ctrl,
                palette(context),
                isDark(context),
                widget.horizon,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class SpacePainter extends CustomPainter {
  final Animation<double> t;
  final AppPalette p;
  final bool dark;
  final double horizon;
  SpacePainter(this.t, this.p, this.dark, this.horizon) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height, k = t.value * 2 * math.pi;

    // تدرج خلفي ناعم ومتواصل بدون أي فصلة حادة
    canvas.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w / 2, h * 0.2),
          h * 1.1,
          dark
              ? [const Color(0xFF12182B), p.bg]
              : [Color.lerp(Colors.white, p.sage, 0.35)!, p.bg],
        ),
    );

    void beam(double y, double angle, Color c, double phase) {
      canvas.save();
      canvas.translate(w / 2, h * y + math.sin(k + phase) * h * 0.03);
      canvas.rotate(angle + math.sin(k + phase) * 0.04);
      final r = Rect.fromCenter(
        center: Offset.zero,
        width: w * 1.8,
        height: h * 0.24,
      );
      canvas.drawOval(
        r,
        Paint()
          ..shader = ui.Gradient.linear(
            r.centerLeft,
            r.centerRight,
            [
              c.withValues(alpha: 0),
              c.withValues(alpha: dark ? 0.12 : 0.07),
              c.withValues(alpha: 0),
            ],
            const [0.1, 0.48, 0.9],
          ),
      );
      canvas.restore();
    }

    beam(0.18, -0.28, p.lavender, 0);
    beam(0.48, 0.19, p.green, 2);

    void orb(double x, double y, double r, Color c, double a) =>
        canvas.drawCircle(
          Offset(x * w, y * h),
          r * w,
          Paint()
            ..shader = ui.Gradient.radial(Offset(x * w, y * h), r * w, [
              c.withValues(alpha: a),
              c.withValues(alpha: 0),
            ]),
        );
    final o = dark ? 1.0 : 0.75;
    orb(
      0.84 - 0.12 * math.sin(k),
      0.14 + 0.06 * math.cos(k),
      0.65,
      p.green,
      0.22 * o,
    );
    orb(
      0.08 + 0.14 * math.cos(k * 2),
      0.38 - 0.05 * math.sin(k),
      0.58,
      p.lavender,
      0.20 * o,
    );
    orb(
      0.6 + 0.1 * math.sin(k * 3),
      0.62 + 0.04 * math.cos(k),
      0.48,
      p.chip,
      0.12 * o,
    );

    // شبكة أرضية ناعمة بتتلاشى تدريجياً من غير خط أفق قاطع في نص الشاشة
    final hy = h * horizon;
    final line = (dark ? const Color(0xFF8CAAFF) : const Color(0xFF533AFD));
    final floorH = h - hy;
    final scroll = (t.value * 24) % 1;
    for (var i = 0; i < 14; i++) {
      final z = (i + scroll) / 14;
      if (z <= 0.05) continue;
      final y = hy + floorH * z * z;
      final fade = Curves.easeIn.transform(z);
      canvas.drawLine(
        Offset(0, y),
        Offset(w, y),
        Paint()
          ..color = line.withValues(alpha: (dark ? 0.14 : 0.08) * fade)
          ..strokeWidth = 1,
      );
    }
    final vp = Offset(w / 2, hy);
    for (var i = -12; i <= 12; i++) {
      final x = w / 2 + i * w * 0.22;
      canvas.drawLine(
        vp,
        Offset(x, h),
        Paint()
          ..shader = ui.Gradient.linear(
            vp,
            Offset(x, h),
            [
              line.withValues(alpha: 0),
              line.withValues(alpha: 0),
              line.withValues(alpha: dark ? 0.14 : 0.08),
            ],
            const [0.0, 0.25, 1.0],
          )
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(SpacePainter o) =>
      o.p != p || o.dark != dark || o.t != t || o.horizon != horizon;
}
/// One floating-nav destination.
class PillNavItem {
  final IconData icon, selectedIcon;
  final String label;
  final int badge;
  const PillNavItem(this.icon, this.selectedIcon, this.label, {this.badge = 0});
}

/// Floating bar; the selected tab sits on a sliding surface step that follows
/// the finger during a swipe (pass the tab [controller]).
class PillNav extends StatelessWidget {
  final int index;
  final List<PillNavItem> items;
  final ValueChanged<int> onTap;
  final PageController? controller;
  const PillNav({
    super.key,
    required this.index,
    required this.items,
    required this.onTap,
    this.controller,
  });

  double _page() {
    final c = controller;
    return c != null && c.hasClients && c.position.haveDimensions
        ? c.page ?? index.toDouble()
        : index.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final v = vibe(context);
    final outer = v.radius(24), inner = math.max(2.0, outer - 6);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(outer),
        child: RepaintBoundary(
          child: Container(
            height: 68,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: p.card.withValues(alpha: isDark(context) ? 0.92 : 0.96),
              borderRadius: BorderRadius.circular(outer),
              border: Border.all(
                color: v.gaming
                    ? p.green.withValues(alpha: 0.3)
                    : p.text.withValues(alpha: 0.08),
              ),
            ),
            child: LayoutBuilder(
              builder: (_, c) {
                final w = c.maxWidth / items.length;
                return Stack(
                  children: [
                    AnimatedBuilder(
                      animation: controller ?? const AlwaysStoppedAnimation(0),
                      builder: (_, child) {
                        final pg = _page();
                        final f = pg - pg.floorToDouble();
                        final stretch =
                            math.sin(f * math.pi) *
                            switch (v.vibe) {
                              Vibe.formal => 0.15,
                              Vibe.playful => 0.45,
                              Vibe.gaming => 0.0,
                            };
                        return PositionedDirectional(
                          start: w * pg - w * stretch / 2,
                          top: 0,
                          bottom: 0,
                          width: w * (1 + stretch),
                          child: child!,
                        );
                      },
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(inner),
                          color: p.green.withValues(alpha: 0.12),
                          border: Border.all(
                            color: p.green.withValues(
                              alpha: v.gaming ? 0.6 : 0.16,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(child: _item(context, i, i == index)),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, int i, bool sel) {
    final p = palette(context);
    final it = items[i];
    final col = sel ? p.green : p.muted;
    Widget icon = Icon(sel ? it.selectedIcon : it.icon, color: col, size: 22);
    if (it.badge > 0) {
      icon = Badge(label: Text('${it.badge}'), child: icon);
    }
    return Semantics(
      button: true,
      selected: sel,
      label: it.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!sel) HapticFeedback.selectionClick();
          onTap(i);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(height: 4),
            Text(
              it.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: col,
                fontSize: 11,
                fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
