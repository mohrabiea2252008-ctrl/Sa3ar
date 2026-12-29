// Part: #ahmed-only
// "Delivery to you" pill: tap to locate with GPS. Shows each step live (permission,
// GPS fix, governorate) with a radar ping, then the region delivery is priced for.
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/location.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'ambient.dart';
import 'bouncy_tap.dart';

/// The "Delivery to you" card with its GPS button.
class DeliveryLocator extends StatelessWidget {
  /// Optional shipping line, e.g. "Shipping EGP 85" for the product on screen.
  final String? shipping;
  const DeliveryLocator({super.key, this.shipping});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return ListenableBuilder(
      listenable: Listenable.merge([locationState, appState]),
      builder: (ctx, _) {
        final s = locationState;
        final (icon, line) = switch (s.step) {
          LocateStep.permission => (
            Icons.lock_open_rounded,
            t('loc_permission'),
          ),
          LocateStep.gps => (Icons.satellite_alt_rounded, t('loc_gps')),
          LocateStep.address => (
            Icons.travel_explore_rounded,
            t('loc_address'),
          ),
          LocateStep.done => (
            Icons.location_on_rounded,
            s.outsideEgypt
                ? t('loc_outside')
                : t('loc_done', {
                    'place': s.place ?? t('gov_${appState.governorate.name}'),
                  }),
          ),
          LocateStep.failed => (Icons.location_off_rounded, s.error ?? ''),
          LocateStep.idle => (Icons.my_location_rounded, t('loc_use')),
        };
        return Semantics(
          liveRegion: true,
          child: BouncyTap(
            onTap: s.busy ? null : locationState.locate,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
              decoration: BoxDecoration(
                color: p.card.withValues(alpha: isDark(ctx) ? 0.6 : 0.9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: (s.step == LocateStep.done ? kMint : p.green)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  _Radar(
                    active: s.busy,
                    done: s.step == LocateStep.done,
                    icon: icon,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${t('loc_title')} · ${t('gov_${appState.governorate.name}')}',
                          style: TextStyle(color: p.muted, fontSize: 11),
                        ),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          transitionBuilder: (c, a) => FadeTransition(
                            opacity: a,
                            child: SlideTransition(
                              position: Tween(
                                begin: const Offset(0, 0.4),
                                end: Offset.zero,
                              ).animate(a),
                              child: c,
                            ),
                          ),
                          child: Text(
                            s.busy ? '$line…' : line,
                            key: ValueKey(line),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (shipping != null)
                          Text(
                            shipping!,
                            style: TextStyle(
                              color: mintText(ctx),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The round icon that pulses while it is looking.
class _Radar extends StatefulWidget {
  final bool active, done;
  final IconData icon;
  const _Radar({required this.active, required this.done, required this.icon});

  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didUpdateWidget(_Radar old) {
    super.didUpdateWidget(old);
    loopWhile(context, _c, on: widget.active, rest: 0.5);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopWhile(context, _c, on: widget.active, rest: 0.5);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final col = widget.done ? kMint : palette(context).green;
    return SizedBox(
      width: 34,
      height: 34,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Stack(
          alignment: Alignment.center,
          children: [
            if (widget.active)
              for (final d in [0.0, 0.5])
                Opacity(
                  opacity: (1 - (_c.value + d) % 1).clamp(0, 1),
                  child: Container(
                    width: 34 * ((_c.value + d) % 1),
                    height: 34 * ((_c.value + d) % 1),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: col, width: 1.5),
                    ),
                  ),
                ),
            child!,
          ],
        ),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: col.withValues(alpha: 0.18),
          ),
          child: Icon(widget.icon, size: 15, color: col),
        ),
      ),
    );
  }
}
