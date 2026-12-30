// Part: #jo-only
// The opening animation and its sound.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// The opening animation. Shows [child] when it ends.
/// Find: #animation #jo-only
class PortalReveal extends StatefulWidget {
  final Widget child;
  const PortalReveal({super.key, required this.child});

  @override
  State<PortalReveal> createState() => _PortalRevealState();
}

class _PortalRevealState extends State<PortalReveal>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2450),
  );
  AudioPlayer? _player;

  @override
  void initState() {
    super.initState();
    _playTudum();
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 380), () {
      if (mounted) HapticFeedback.mediumImpact();
    });
    _ctrl.forward();
  }

  /// Plays the opening sound.
  Future<void> _playTudum() async {
    try {
      final file = File('${Directory.systemTemp.path}/sa3ar_tudum.wav');
      if (!await file.exists()) {
        await file.writeAsBytes(_synthesizeTudumWav(), flush: true);
      }
      if (!mounted) return; // left the screen while the sound was being made
      final player = _player = AudioPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
      await player.play(DeviceFileSource(file.path), volume: 1.0);
    } catch (_) {}
  }

  /// Makes the opening sound from maths, so no audio file is needed.
  Uint8List _synthesizeTudumWav() {
    const sampleRate = 44100;
    const durationSec = 2.0;
    final totalSamples = (sampleRate * durationSec).round();
    final pcm = Int16List(totalSamples);

    for (var i = 0; i < totalSamples; i++) {
      final t = i / sampleRate;
      var sample = 0.toDouble(); // stays a double under lint auto-fixes

      if (t < 0.35) {
        final env = math.sin((t / 0.35) * math.pi) * math.exp(-t * 5.5);
        sample +=
            env *
            (0.65 * math.sin(2 * math.pi * 65.4 * t) +
                0.35 * math.sin(2 * math.pi * 130.8 * t));
      }

      if (t >= 0.25) {
        final dt = t - 0.25;
        final attack = (dt / 0.035).clamp(0.0, 1.0);
        final env = attack * math.exp(-dt * 2.0);
        sample +=
            env *
            (0.50 * math.sin(2 * math.pi * 65.4 * dt) +
                0.35 * math.sin(2 * math.pi * 98.0 * dt) +
                0.30 * math.sin(2 * math.pi * 196.0 * dt) +
                0.20 * math.sin(2 * math.pi * 261.6 * dt) +
                0.15 * math.sin(2 * math.pi * 392.0 * dt));
      }

      pcm[i] = (sample.clamp(-1.0, 1.0) * 31000).round();
    }

    final dataSize = pcm.length * 2;
    final header = ByteData(44);
    header.setUint32(0, 0x52494646, Endian.big);
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint32(8, 0x57415645, Endian.big);
    header.setUint32(12, 0x666d7420, Endian.big);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    header.setUint32(36, 0x64617461, Endian.big);
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setAll(0, header.buffer.asUint8List());
    out.setAll(44, pcm.buffer.asUint8List());
    return out;
  }

  @override
  void dispose() {
    _player?.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final p = palette(context);

    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        // The app always sits at the same place in the tree. Handing back the bare child
        // at the end built the whole screen a second time: a stutter, and two fingerprint
        // prompts on the lock screen.
        final t = still ? 1.0 : _ctrl.value;
        if (t >= 1.0) {
          return Stack(
            fit: StackFit.expand,
            children: [Transform.scale(scale: 1, child: child)],
          );
        }

        // 1. رسم الليزر لتنين Kali Linux (0.0 -> 0.34)
        final dragonTrace = const Interval(
          0.0,
          0.34,
          curve: Curves.easeOutCubic,
        ).transform(t);

        // 2. إضاءة قلب التنين بالنيون الأزرق والأبيض (0.22 -> 0.44)
        final dragonFill = const Interval(
          0.22,
          0.44,
          curve: Curves.easeOutQuart,
        ).transform(t);

        // 3. زووم الكاميرا جوه التنين (0.40 -> 0.76)
        final zoomProgress = const Interval(
          0.40,
          0.76,
          curve: Curves.easeInExpo,
        ).transform(t);

        // 4. تفكك التنين لشرائط Netflix النيون الزرقاء (0.48 -> 0.94)
        final ribbonProgress = const Interval(
          0.48,
          0.94,
          curve: Curves.easeInOutCubic,
        ).transform(t);

        // 5. انكشاف التطبيق (0.80 -> 1.0)
        final revealAlpha =
            1.0 -
            const Interval(0.80, 1.0, curve: Curves.easeOutQuart).transform(t);

        final appScale = 0.94 + (0.06 * (1.0 - revealAlpha));

        return Stack(
          fit: StackFit.expand,
          children: [
            Transform.scale(scale: appScale, child: child),
            if (revealAlpha > 0.005)
              IgnorePointer(
                child: Opacity(
                  opacity: revealAlpha.clamp(0.0, 1.0),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _KaliNetflixMixPainter(
                        trace: dragonTrace,
                        fill: dragonFill,
                        zoom: zoomProgress,
                        ribbons: ribbonProgress,
                        primary: p.green,
                        secondary: p.lavender,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Draws the opening animation.
class _KaliNetflixMixPainter extends CustomPainter {
  final double trace;
  final double fill;
  final double zoom;
  final double ribbons;
  final Color primary;
  final Color secondary;

  _KaliNetflixMixPainter({
    required this.trace,
    required this.fill,
    required this.zoom,
    required this.ribbons,
    required this.primary,
    required this.secondary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // خلفية كحلي حالك زي خلفية كالي لينكس
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF04070F),
    );

    final cx = size.width / 2;
    final cy = size.height / 2;

    // 1. رسم وتكبير تنين Kali Linux النيون قبل تحوله لشرائط Netflix
    if (zoom < 0.88) {
      canvas.save();
      final scale = 1.0 + (zoom * 15.0);
      canvas.translate(cx, cy);
      canvas.scale(scale, scale);

      final dragonAlpha = (1.0 - zoom * 1.12).clamp(0.0, 1.0);
      if (dragonAlpha > 0.01) {
        const boxW = 190.0;
        const boxH = 220.0;

        // هالة نيون زرقاء خلف التنين
        canvas.drawCircle(
          Offset.zero,
          boxW * 0.65,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              boxW * 0.65,
              [
                primary.withValues(alpha: 0.35 * fill * dragonAlpha),
                secondary.withValues(alpha: 0.16 * fill * dragonAlpha),
                Colors.transparent,
              ],
              const [0.0, 0.5, 1.0],
            ),
        );

        final path = _buildKaliDragonS(boxW, boxH);

        // تعبئة التنين بتدرج السيان النيون والأزرق الكهربائي
        if (fill > 0.01) {
          canvas.drawPath(
            path,
            Paint()
              ..shader = ui.Gradient.linear(
                const Offset(-boxW * 0.3, -boxH * 0.4),
                const Offset(boxW * 0.3, boxH * 0.4),
                [
                  primary.withValues(alpha: 0.95 * fill * dragonAlpha),
                  Colors.white.withValues(alpha: 0.90 * fill * dragonAlpha),
                  secondary.withValues(alpha: 0.95 * fill * dragonAlpha),
                ],
                const [0.0, 0.5, 1.0],
              ),
          );
        }

        // خط الليزر النيون اللي بيرسم التنين
        final strokePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.sweep(
            Offset.zero,
            [
              primary.withValues(alpha: dragonAlpha),
              Colors.white.withValues(alpha: dragonAlpha),
              secondary.withValues(alpha: dragonAlpha),
              primary.withValues(alpha: dragonAlpha),
            ],
            const [0.0, 0.3, 0.7, 1.0],
          );

        for (final metric in path.computeMetrics()) {
          final partial = metric.extractPath(0, metric.length * trace);
          canvas.drawPath(partial, strokePaint);
        }
      }
      canvas.restore();
    }
    // 2. شرائط Netflix الضوئية بألوان Kali Neon Blue
    if (ribbons > 0.0) {
      const count = 28;
      final stripW = size.width / count;
      final paletteColors = [
        primary,
        secondary,
        const Color(0xFF00E5FF),
        Colors.white,
        Color.lerp(primary, secondary, 0.5)!,
        const Color(0xFF2979FF),
      ];

      for (var i = 0; i < count; i++) {
        final seed = (i * 7 + 3) % count;
        final color = paletteColors[seed % paletteColors.length];
        final distFromCenter = ((i - count / 2) / (count / 2)).abs();

        final speed = 1.0 + (1.0 - distFromCenter) * 1.45;
        final progress = (ribbons * speed).clamp(0.0, 1.0);
        if (progress <= 0) continue;

        final x = i * stripW;
        final dir = i.isEven ? 1.0 : -1.0;
        final travel = (progress - 0.35) * size.height * 1.35 * dir;
        final barHeight =
            size.height * (0.32 + 1.25 * math.sin(progress * math.pi));
        final alpha = math.sin(progress * math.pi).clamp(0.0, 1.0);

        final rect = Rect.fromLTWH(
          x - 0.5,
          cy - (barHeight / 2) + travel,
          stripW + 1.5,
          barHeight,
        );

        final barPaint = Paint()
          ..shader = ui.Gradient.linear(
            rect.topCenter,
            rect.bottomCenter,
            [
              color.withValues(alpha: 0.0),
              color.withValues(alpha: 0.92 * alpha),
              Colors.white.withValues(alpha: 0.80 * alpha),
              color.withValues(alpha: 0.92 * alpha),
              color.withValues(alpha: 0.0),
            ],
            const [0.0, 0.25, 0.5, 0.75, 1.0],
          );

        canvas.drawRect(rect, barPaint);
      }
    }
  }

  /// مسار تنين Kali Linux المنحني على شكل S متمركز حول (0,0)
  Path _buildKaliDragonS(double w, double h) {
    final ox = -w / 2;
    final oy = -h / 2;
    return Path()
      ..moveTo(ox + w * 0.78, oy + h * 0.16)
      ..quadraticBezierTo(
        ox + w * 0.64,
        oy + h * 0.08,
        ox + w * 0.44,
        oy + h * 0.11,
      )
      ..quadraticBezierTo(
        ox + w * 0.22,
        oy + h * 0.15,
        ox + w * 0.18,
        oy + h * 0.32,
      )
      ..quadraticBezierTo(
        ox + w * 0.15,
        oy + h * 0.47,
        ox + w * 0.46,
        oy + h * 0.52,
      )
      ..lineTo(ox + w * 0.34, oy + h * 0.40)
      ..quadraticBezierTo(
        ox + w * 0.58,
        oy + h * 0.44,
        ox + w * 0.76,
        oy + h * 0.55,
      )
      ..quadraticBezierTo(
        ox + w * 0.88,
        oy + h * 0.66,
        ox + w * 0.76,
        oy + h * 0.81,
      )
      ..quadraticBezierTo(
        ox + w * 0.60,
        oy + h * 0.93,
        ox + w * 0.28,
        oy + h * 0.88,
      )
      ..quadraticBezierTo(
        ox + w * 0.12,
        oy + h * 0.84,
        ox + w * 0.16,
        oy + h * 0.72,
      )
      ..quadraticBezierTo(
        ox + w * 0.24,
        oy + h * 0.81,
        ox + w * 0.52,
        oy + h * 0.80,
      )
      ..quadraticBezierTo(
        ox + w * 0.72,
        oy + h * 0.78,
        ox + w * 0.68,
        oy + h * 0.66,
      )
      ..quadraticBezierTo(
        ox + w * 0.64,
        oy + h * 0.57,
        ox + w * 0.38,
        oy + h * 0.54,
      )
      ..quadraticBezierTo(
        ox + w * 0.10,
        oy + h * 0.49,
        ox + w * 0.12,
        oy + h * 0.30,
      )
      ..quadraticBezierTo(
        ox + w * 0.14,
        oy + h * 0.10,
        ox + w * 0.48,
        oy + h * 0.07,
      )
      ..quadraticBezierTo(
        ox + w * 0.68,
        oy + h * 0.06,
        ox + w * 0.84,
        oy + h * 0.14,
      )
      ..lineTo(ox + w * 0.72, oy + h * 0.19)
      ..close();
  }

  @override
  bool shouldRepaint(_KaliNetflixMixPainter old) =>
      old.trace != trace ||
      old.fill != fill ||
      old.zoom != zoom ||
      old.ribbons != ribbons ||
      old.primary != primary;
}
