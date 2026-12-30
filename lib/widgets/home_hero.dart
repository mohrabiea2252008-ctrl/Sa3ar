// Part: #jo-only
// Home header in the "wallet" style: rolling tracked-count, a stack of deal cards
// you can shuffle with Kali Neon Blue & Cyan glow, and round quick actions.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'adaptive.dart';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'bouncy_tap.dart';
import 'product_card.dart';
import 'product_detail.dart' show openProduct;
import 'ambient.dart';

/// Big count that rolls up from 0; the eye turns it into dots.
class BalanceHeader extends StatefulWidget {
  final int tracked, drops, stores;
  final VoidCallback onDrops;
  const BalanceHeader({
    super.key,
    required this.tracked,
    required this.drops,
    required this.stores,
    required this.onDrops,
  });

  @override
  State<BalanceHeader> createState() => _BalanceHeaderState();
}

class _BalanceHeaderState extends State<BalanceHeader> {
  bool _hidden = false;
  static final _fmt = NumberFormat.decimalPattern('en');

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                t('products_tracked'),
                style: TextStyle(color: p.muted, fontWeight: FontWeight.w500),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: p.muted,
              tooltip: t('products_tracked'),
              onPressed: () {
                setState(() => _hidden = !_hidden);
              },
              icon: Icon(
                _hidden
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
              ),
            ),
          ],
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: widget.tracked.toDouble()),
          duration: const Duration(milliseconds: 1400),
          curve: Curves.easeOutExpo,
          builder: (_, v, __) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: _hidden ? '••••' : _fmt.format(v.round())),
                  TextSpan(
                    text: '  ${t(appState.demo ? 'saved' : 'live')}',
                    style: TextStyle(
                      fontSize: 16,
                      color: p.muted,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
              style: TextStyle(
                fontSize: 48,
                height: 1.1,
                fontWeight: FontWeight.w600,
                letterSpacing: -1,
                color: p.text,
                fontFamily: vibe(context).gaming ? 'monospace' : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            BouncyTap(
              onTap: widget.onDrops,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: p.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.trending_down_rounded, size: 16, color: p.green),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        t('drops_active', {'n': '${widget.drops}'}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.green,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFamily: vibe(context).gaming ? 'monospace' : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              '${widget.stores} ${t('stores_compared')}',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          ],
        ),
      ],
    );
  }
}

/// Up to 3 top deals as stacked cards: tap the front one to open it, tap a back
/// one or swipe the front one sideways to shuffle.
class DealStack extends StatefulWidget {
  final List<Product> deals;
  const DealStack({super.key, required this.deals});

  @override
  State<DealStack> createState() => _DealStackState();
}

class _DealStackState extends State<DealStack>
    with SingleTickerProviderStateMixin {
  static const _peek = 30.0, _cardH = 190.0;
  late final _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  /// The idle wobble plays a couple of times, then rests (no endless repaint).
  void _wobble() {
    _shine.stop();
    loopWhile(context, _shine, count: 2);
  }

  List<String> _order = [];
  double _drag = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopWhile(context, _shine, count: 2);
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  /// The top three deals in the order they are stacked.
  List<Product> get _cards {
    final top = widget.deals.take(3).toList();
    final ids = top.map((e) => e.id).toList();
    _order = [
      ...ids.reversed.where((id) => !_order.contains(id)),
      ..._order.where(ids.contains),
    ];
    return [for (final id in _order) top.firstWhere((e) => e.id == id)];
  }

  /// Brings one card to the front.
  void _toFront(String id) {
    setState(() => _order = [..._order.where((e) => e != id), id]);
    _wobble();
  }

  /// Sends the front card to the back.
  void _sendBack() {
    HapticFeedback.lightImpact();
    setState(() {
      _order = [_order.last, ..._order.take(_order.length - 1)];
      _drag = 0;
    });
    _wobble();
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    if (cards.isEmpty) return const SizedBox.shrink();
    final n = cards.length;
    final v = vibe(context);
    return SizedBox(
      height: _cardH + _peek * (n - 1),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < n; i++)
            AnimatedPositioned(
              key: ValueKey(cards[i].id),
              duration: v.ms(260),
              curve: v.curve,
              top: _peek * i,
              left: 0,
              right: 0,
              height: _cardH,
              child: AnimatedScale(
                duration: v.ms(260),
                curve: v.curve,
                scale: 1 - 0.05 * (n - 1 - i),
                alignment: Alignment.topCenter,
                child: i == n - 1 ? _front(cards[i]) : _back(cards[i]),
              ),
            ),
        ],
      ),
    );
  }

  /// A card behind the front one.
  Widget _back(Product p) => BouncyTap(
    onTap: () => _toFront(p.id),
    child: _DealCard(p: p, colors: _colorsFor(p), shine: null),
  );

  /// The front card, which can be swiped.
  Widget _front(Product p) => GestureDetector(
    onHorizontalDragUpdate: (d) => setState(() => _drag += d.delta.dx),
    onHorizontalDragEnd: (d) {
      if (_drag.abs() > 80 || d.primaryVelocity!.abs() > 600) {
        _sendBack();
      } else {
        setState(() => _drag = 0);
      }
    },
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: _drag),
      duration: const Duration(milliseconds: 120),
      builder: (_, dx, child) => AnimatedBuilder(
        animation: _shine,
        builder: (_, c) {
          final k = _shine.value * 2 * math.pi;
          final tilt = vibe(context).tilt;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..translateByDouble(dx, 0, 0, 1)
              ..rotateY(tilt * (dx / 260 + 0.07 * math.sin(k)))
              ..rotateX(tilt * 0.05 * math.cos(k))
              ..rotateZ(tilt * dx / 1400),
            child: c,
          );
        },
        child: child,
      ),
      child: BouncyTap(
        scale: 0.97,
        onTap: () => openProduct(context, p, heroTag: 'stack-${p.id}'),
        // Cached picture: the wobble only moves it, it does not redraw shadows and photo.
        child: RepaintBoundary(
          child: _DealCard(p: p, colors: _colorsFor(p), shine: _shine),
        ),
      ),
    ),
  );

  /// Background colours of a card.
  List<Color> _colorsFor(Product p) {
    final c = palette(context);
    if (!isDark(context)) {
      return [c.card, Color.lerp(c.card, c.sage, 0.7)!];
    }
    return p.id.hashCode.isEven
        ? [
            Color.lerp(c.chip, const Color(0xFF060C18), 0.35)!,
            Color.lerp(c.deep, const Color(0xFF040812), 0.45)!,
          ]
        : [
            Color.lerp(c.deep, const Color(0xFF040812), 0.40)!,
            Color.lerp(c.chip, const Color(0xFF071124), 0.35)!,
          ];
  }
}

/// One deal card.
class _DealCard extends StatelessWidget {
  final Product p;
  final List<Color> colors;
  final Animation<double>? shine;
  const _DealCard({required this.p, required this.colors, this.shine});

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    final v = vibe(context);
    final pal = palette(context);
    // Omar's neon two-tone, taken from the accent so the colour slider drives it
    // (at his default hue 198 these are his cyan and blue).
    final neonCyan = pal.green, neonBlue = pal.lavender;
    final light = !isDark(context);
    final isFront = shine != null;
    final fg = light ? pal.text : white;
    final r = v.radius(24);

    final card = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          width: isFront ? 1.5 : 1.1,
          color: light
              ? pal.green.withValues(alpha: 0.35)
              : isFront
              ? neonCyan.withValues(alpha: 0.85)
              : neonBlue.withValues(alpha: 0.45),
        ),
        boxShadow: light
            ? [
                BoxShadow(
                  color: pal.green.withValues(alpha: 0.14),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.store,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (DiscountBadge.of(p) case final b?) b,
            ],
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: 64,
                height: 64,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: light ? pal.bg : white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(v.radius(14)),
                  border: light
                      ? null
                      : Border.all(
                          color: neonCyan.withValues(alpha: 0.35),
                          width: 0.8,
                        ),
                ),
                child: ProductImage.of(
                  p,
                  radius: 10,
                  heroTag: shine == null ? null : 'stack-${p.id}',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: light ? pal.muted : white.withValues(alpha: 0.9),
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        p.price,
                        style: TextStyle(
                          color: light ? pal.green : white,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          fontFamily: v.gaming ? 'monospace' : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final s = shine;
    if (s == null) return card;
    return Stack(
      children: [
        card,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(r),
              child: AnimatedBuilder(
                animation: s,
                builder: (_, __) {
                  final x = -1.5 + 3 * Curves.easeInOut.transform(s.value);
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(x - 0.6, -1),
                        end: Alignment(x + 0.6, 1),
                        colors: [
                          neonCyan.withValues(alpha: 0),
                          neonCyan.withValues(alpha: 0.14),
                          white.withValues(alpha: 0.12),
                          neonCyan.withValues(alpha: 0),
                        ],
                        stops: const [0.25, 0.45, 0.55, 0.75],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Quick-action buttons in the colours of the deal deck.
class QuickActions extends StatelessWidget {
  final List<(IconData, String, VoidCallback)> actions;
  const QuickActions({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final light = !isDark(context);
    final neonCyan = p.green; // accent-driven, see _DealCard
    // Sideways: each action is a wide pill, icon beside its label.
    final wide = isLandscape(context);
    final tile = wide ? 40.0 : 56.0;

    return Row(
      children: [
        for (var i = 0; i < actions.length; i++)
          Expanded(
            child: BouncyTap(
              scale: 0.96,
              onTap: actions[i].$3,
              child: Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: tile,
                    height: tile,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        vibe(context).radius(16),
                      ),
                      gradient: light
                          ? null
                          : LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(
                                  p.card,
                                  const Color(0xFF0B1936),
                                  0.65,
                                )!,
                                const Color(0xFF050A17),
                              ],
                            ),
                      color: light ? p.card.withValues(alpha: 0.9) : null,
                      border: Border.all(
                        width: 1.25,
                        color: light
                            ? p.green.withValues(alpha: 0.30)
                            : neonCyan.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Icon(
                      actions[i].$1,
                      size: wide ? 20 : 24,
                      color: light ? p.green : neonCyan,
                    ),
                  ),
                  const SizedBox(height: 8, width: 8),
                  Flexible(
                    // Flex only sideways; upright the column has no height limit.
                    flex: wide ? 1 : 0,
                    child: Text(
                      actions[i].$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontSize: wide ? 13 : 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Sa3ar's live-price dot: still when prices are settled, breathes only while
/// stores are being asked, so motion always means "fetching now".
class LiveDot extends StatefulWidget {
  final bool live;

  /// Amber and still: the prices on screen are saved ones (Demo Snapshot Mode).
  final bool saved;
  const LiveDot({super.key, required this.live, this.saved = false});

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_begun) _sync(null);
    _begun = true;
  }

  @override
  void didUpdateWidget(LiveDot old) {
    super.didUpdateWidget(old);
    _sync(old);
  }

  /// Starts or stops the pulse when "live" changes.
  void _sync(LiveDot? old) {
    if (widget.live && !(old?.live ?? false)) {
      // A few pulses say "syncing", then it rests lit: a sync can run for
      // minutes and an endless pulse redraws the screen the whole time.
      loopWhile(context, _c, reverse: true, count: 6);
    } else if (!widget.live) {
      _c.animateTo(0, duration: const Duration(milliseconds: 200));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.saved ? const Color(0xFFE8A33D) : palette(context).green;
    return FadeTransition(
      opacity: Tween<double>(begin: 1, end: 0.35).animate(_c),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
    );
  }
}
