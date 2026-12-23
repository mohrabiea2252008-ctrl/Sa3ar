// The plain-word meter in the PC builder: do the CPU, graphics card, memory and power
// supply work together, and about how fast is the PC in games.
import 'package:flutter/material.dart';

import '../core/build_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import '../engine/insight.dart';

enum _Fits { missing, unknown, ok, warn, bad }

class FitMeter extends StatelessWidget {
  final Map<Slot, eng.Product> parts;
  const FitMeter({super.key, required this.parts});

  static const _rules = {
    Slot.cpu: ['chk_socket'],
    Slot.gpu: ['chk_fit'],
    Slot.ram: ['chk_ram', 'chk_ddr'],
    Slot.psu: ['chk_psu'],
  };

  _Fits _of(Slot s, List<Check> checks) {
    if (parts[s] == null) return _Fits.missing;
    final mine = checks.where((c) => _rules[s]!.any(c.key.startsWith));
    if (mine.any((c) => c.level == CheckLevel.error)) return _Fits.bad;
    if (mine.any((c) => c.level == CheckLevel.warn)) return _Fits.warn;
    return mine.isEmpty ? _Fits.unknown : _Fits.ok;
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final checks = buildState.checks;
    final state = {for (final s in _rules.keys) s: _of(s, checks)};
    final all =
        parts[Slot.motherboard] != null &&
        !state.values.contains(_Fits.missing);
    final (say, color) = checks.any((c) => c.level == CheckLevel.error)
        ? ('meter_bad', p.red)
        : !all
        ? ('meter_wait', p.muted)
        : checks.any((c) => c.level == CheckLevel.warn)
        ? ('meter_warn', p.text)
        : ('meter_ok', mintText(context));
    final cpu = parts[Slot.cpu], gpu = parts[Slot.gpu];
    final speed = cpu == null || gpu == null
        ? null
        : pcCheck(cpu.name, gpu.name);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('meter_title'),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: p.text,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (i, e) in state.entries.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _Bar(slot: e.key, state: e.value),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            t(say),
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
          if (speed != null) ...[
            const SizedBox(height: 14),
            Text(
              t('fps_title'),
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final (size, fps) in [
                  ('1080p', speed.fhd),
                  ('1440p', speed.qhd),
                  ('4K', speed.uhd),
                ])
                  Expanded(child: _Speed(size, fps)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t('hold_${speed.holds.name}'),
              style: TextStyle(
                color: p.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(t('fps_note'), style: TextStyle(color: p.muted, fontSize: 11)),
          ],
        ],
      ),
    );
  }
}

class _Speed extends StatelessWidget {
  final String size;
  final int fps;
  const _Speed(this.size, this.fps);

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '~$fps fps',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: p.text,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Text(size, style: TextStyle(color: p.muted, fontSize: 12)),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  final Slot slot;
  final _Fits state;
  const _Bar({required this.slot, required this.state});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final (color, icon) = switch (state) {
      _Fits.missing => (p.muted.withValues(alpha: 0.35), Icons.add_rounded),
      _Fits.unknown => (p.muted, Icons.remove_rounded),
      _Fits.ok => (p.green, Icons.check_rounded),
      _Fits.warn => (p.lavender, Icons.priority_high_rounded),
      _Fits.bad => (p.red, Icons.close_rounded),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 300,
          ),
          height: 6,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            children: [
              // A mark as well as a colour, for anyone who cannot tell them apart.
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 2),
              Text(
                slot.name.toUpperCase(),
                style: TextStyle(
                  color: p.text,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
