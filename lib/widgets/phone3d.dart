// Part: #jo-only
// A 3D iPhone Pro that floats, swings and does a full turn,
// with real titanium depth, sapphire camera lenses, and subtle glass glare.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import 'ambient.dart';

/// The 3D phone that can be turned with a finger.
class Phone3D extends StatefulWidget {
  final Widget screen;
  final double width;
  const Phone3D({super.key, required this.screen, this.width = 190});

  @override
  State<Phone3D> createState() => _Phone3DState();
}

class _Phone3DState extends State<Phone3D> with TickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );
  late final _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );

  static final _angle = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: -0.45,
        end: 0.38,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.38,
        end: 2 * math.pi - 0.45,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 22,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 2 * math.pi - 0.45, end: 2 * math.pi - 0.45),
      weight: 38,
    ),
  ]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopWhile(context, _spin);
    loopWhile(context, _float, reverse: true, rest: 0.5);
  }

  @override
  void dispose() {
    _spin.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width, h = w * 2.08;
    final still = MediaQuery.disableAnimationsOf(context);
    final dark = isDark(context);

    return Semantics(
      label: t('phone3d_label'),
      button: true,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          // One turn on demand, then back to the slow swing.
          _spin.forward(from: 0.38).then((_) {
            if (mounted) loopWhile(this.context, _spin);
          });
        },
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_spin, _float]),
            builder: (_, __) {
              final a = still ? -0.22 : _angle.transform(_spin.value);
              final f = still ? 0.5 : Curves.easeInOut.transform(_float.value);
              final front = math.cos(a) >= 0;

              Matrix4 m(double z) => Matrix4.identity()
                ..setEntry(3, 2, 0.0010)
                ..translateByDouble(0, -10 * f, 0, 1)
                ..rotateX(0.12 - 0.06 * f)
                ..rotateZ(-0.04 + 0.05 * f)
                ..rotateY(a)
                ..translateByDouble(0, 0, z, 1);

              final layers = [
                for (var i = 1; i <= 6; i++) (front ? 1.0 : -1.0) * i * 1.3,
              ];

              return SizedBox(
                width: w * 1.32,
                height: h + 32,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      bottom: 2,
                      child: Transform.scale(
                        scale: 1 - 0.14 * f,
                        child: Container(
                          width: w * 0.85,
                          height: 16,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(40),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: (dark ? 0.65 : 0.35) - 0.15 * f,
                                ),
                                blurRadius: 8,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final z in layers.reversed)
                      Transform(
                        alignment: Alignment.center,
                        transform: m(z),
                        child: _body(w, h, dark),
                      ),
                    Transform(
                      alignment: Alignment.center,
                      transform: m(0),
                      child: front
                          ? _front(context, w, h, a, dark)
                          : Transform.flip(
                              flipX: true,
                              child: _back(w, h, dark),
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// The frame between front and back.
  Widget _body(double w, double h, bool dark) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(w * 0.18),
      gradient: LinearGradient(
        colors: dark
            ? const [Color(0xFF4A4E58), Color(0xFF23262E), Color(0xFF525662)]
            : const [Color(0xFF8E929B), Color(0xFF5C606A), Color(0xFF9EA2AB)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
    ),
  );
  /// The front, with the screen.
  Widget _front(BuildContext context, double w, double h, double a, bool dark) {
    final r = w * 0.18;
    return Container(
      width: w,
      height: h,
      padding: EdgeInsets.all(w * 0.026),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: const LinearGradient(
          colors: [Color(0xFF7B7F8A), Color(0xFF181A20), Color(0xFF8C909C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? 0.18 : 0.35),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: palette(context).green.withValues(alpha: dark ? 0.20 : 0.25),
            blurRadius: 8,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(r * 0.86),
        child: Stack(
          children: [
            Positioned.fill(child: widget.screen),
            Align(
              alignment: const Alignment(0, -0.962),
              child: Container(
                width: w * 0.28,
                height: w * 0.072,
                padding: EdgeInsets.symmetric(horizontal: w * 0.02),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: w * 0.032,
                    height: w * 0.032,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF101828),
                      border: Border.all(
                        color: const Color(0xFF1E3A5F),
                        width: 0.8,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(-1.6 + a * 2, -1),
                      end: Alignment(-0.6 + a * 2, 1),
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: dark ? 0.08 : 0.15),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The back, with the cameras.
  Widget _back(double w, double h, bool dark) {
    final r = w * 0.18;
    final bumpSize = w * 0.44;
    final lensSize = w * 0.165;

    Widget lens(double left, double top) => Positioned(
      left: left,
      top: top,
      child: Container(
        width: lensSize,
        height: lensSize,
        padding: EdgeInsets.all(w * 0.014),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            colors: [Color(0xFF9EA3AE), Color(0xFF3E424B), Color(0xFF8A8F9A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 4,
              offset: const Offset(1, 2),
            ),
          ],
        ),
        child: Container(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFF0A0C10),
          ),
          child: Center(
            child: Container(
              width: lensSize * 0.52,
              height: lensSize * 0.52,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: Alignment(-0.3, -0.3),
                  colors: [Color(0xFF2B4C7E), Color(0xFF0E1726), Colors.black],
                  stops: [0.0, 0.55, 1.0],
                ),
              ),
              child: Align(
                alignment: const Alignment(-0.4, -0.4),
                child: Container(
                  width: lensSize * 0.14,
                  height: lensSize * 0.14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Container(
      width: w,
      height: h,
      padding: EdgeInsets.all(w * 0.014),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: const LinearGradient(
          colors: [Color(0xFF7B7F8A), Color(0xFF262932), Color(0xFF8C909C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r * 0.94),
          gradient: LinearGradient(
            colors: dark
                ? const [
                    Color(0xFF262932),
                    Color(0xFF171920),
                    Color(0xFF1E2129),
                  ]
                : const [
                    Color(0xFF474B56),
                    Color(0xFF2E323B),
                    Color(0xFF3A3E48),
                  ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: w * 0.065,
              left: w * 0.065,
              child: Container(
                width: bumpSize,
                height: bumpSize,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(w * 0.11),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(2, 3),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    lens(w * 0.032, w * 0.032),
                    lens(w * 0.032, bumpSize - lensSize - w * 0.032),
                    lens(
                      bumpSize - lensSize - w * 0.032,
                      (bumpSize - lensSize) / 2,
                    ),
                    Positioned(
                      right: w * 0.072,
                      top: w * 0.052,
                      child: Container(
                        width: w * 0.055,
                        height: w * 0.055,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [Color(0xFFFFF8E1), Color(0xFFD7CCC8)],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.5),
                            width: 0.6,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: w * 0.072,
                      bottom: w * 0.052,
                      child: Container(
                        width: w * 0.052,
                        height: w * 0.052,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF0B0D12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                            width: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
