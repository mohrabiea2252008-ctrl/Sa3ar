// Part: #jo-only
// "Is this deal real?" A small line of the last 30 days and an honest badge. Both come
// only from prices this app read itself; with too little history there is no badge.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../engine/insight.dart';

/// The verdict for [p], or null when there is not enough history to be fair.
PriceTruth? truthOf(Product p) => p.amounts == null || !p.forSale
    ? null
    : priceTruth(p.amounts!.base, p.wasBase, p.history, p.historyTimes);

/// The honest price badge.
/// Find: #fake-discount #jo-only
class TruthBadge extends StatelessWidget {
  final PriceTruth truth;
  const TruthBadge(this.truth, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final (color, icon) = switch (truth) {
      PriceTruth.lowest => (mintText(context), Icons.south_rounded),
      PriceTruth.normal => (p.muted, Icons.horizontal_rule_rounded),
      PriceTruth.markedUp => (p.red, Icons.north_rounded),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            t('truth_${truth.name}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// The last 30 days as a line. Nothing with fewer than three readings.
class Sparkline extends StatelessWidget {
  final Product p;
  final double width, height;
  const Sparkline(this.p, {super.key, this.width = 54, this.height = 18});

  @override
  Widget build(BuildContext context) {
    final v = last30Days(p.history, p.historyTimes).prices;
    if (v.length < 3) return const SizedBox.shrink();
    final pal = palette(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, height),
        painter: SparkPainter(v, v.last > v.first ? pal.red : pal.green),
      ),
    );
  }
}

/// Draws the small price line.
/// Find: #custom-drawing #jo-only
class SparkPainter extends CustomPainter {
  final List<double> v;
  final Color color;
  const SparkPainter(this.v, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = hi - lo;
    Offset at(int i) => Offset(
      2 + (size.width - 4) * i / (v.length - 1),
      // A price that never moved is a flat line through the middle.
      span == 0
          ? size.height / 2
          : 2 + (size.height - 4) * (1 - (v[i] - lo) / span),
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < v.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(at(v.length - 1), 2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(SparkPainter o) =>
      o.v.length != v.length || o.v.last != v.last || o.color != color;
}

/// Line and badge together, for product cards. Empty when there is nothing to show.
class DealTrust extends StatelessWidget {
  final Product p;
  const DealTrust(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    final truth = truthOf(p);
    final line = last30Days(p.history, p.historyTimes).prices.length >= 3;
    if (truth == null && !line) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (line) Sparkline(p),
          if (truth != null) TruthBadge(truth),
        ],
      ),
    );
  }
}
