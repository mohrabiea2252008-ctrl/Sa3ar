// Part: #ahmed-only
// One product in a list: photo, name, price and discount.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../core/app_state.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'bouncy_tap.dart';
import 'price_truth.dart';
import 'product_actions.dart';
import 'product_detail.dart';

/// The icon of a category.
IconData categoryIcon(ProductCategory c) => switch (c) {
  ProductCategory.laptop => Icons.laptop_mac,
  ProductCategory.prebuilt => Icons.desktop_windows,
  ProductCategory.gpu => Icons.developer_board,
  ProductCategory.cpu => Icons.memory,
  ProductCategory.ram => Icons.sd_storage,
  ProductCategory.monitor => Icons.monitor,
  ProductCategory.tv => Icons.tv,
  ProductCategory.phone => Icons.smartphone_rounded,
  ProductCategory.digital => Icons.card_giftcard,
  ProductCategory.motherboard => Icons.dashboard_outlined,
  ProductCategory.psu => Icons.power_outlined,
  ProductCategory.pcCase => Icons.dns_outlined,
  ProductCategory.cooler => Icons.ac_unit,
  ProductCategory.storage => Icons.storage,
  ProductCategory.all => Icons.image_outlined,
};

// Some stores refuse image requests that do not look like a browser on their own site.
/// The browser name sent when asking for a photo.
const _ua =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';

/// Product photo: disk + memory cached, decoded at the size it is shown,
/// sent with browser headers, and a category icon when it is missing or fails.
class ProductImage extends StatelessWidget {
  final String url;
  final double radius;
  final ProductCategory category;
  final String referer;
  final String? heroTag;

  /// The one big photo of a product page.
  final bool large;

  const ProductImage({
    super.key,
    required this.url,
    this.radius = 14,
    this.category = ProductCategory.all,
    this.referer = '',
    this.heroTag,
    this.large = false,
  });

  /// The image for [p], with its category and store filled in.
  factory ProductImage.of(Product p, {double radius = 14, String? heroTag}) =>
      ProductImage(
        url: p.imageUrl,
        radius: radius,
        category: p.category,
        referer: p.referer,
        heroTag: heroTag,
      );

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    // No photo (or the store refused it): a lit tile with the category glyph,
    // sized to the box, so a missing image still looks intentional.
    Widget icon([double alpha = 1]) => LayoutBuilder(
      builder: (_, c) {
        final side = c.biggest.shortestSide.isFinite
            ? c.biggest.shortestSide
            : 72.0;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                p.sage.withValues(alpha: isDark(context) ? 0.9 : 1),
                p.card,
              ],
            ),
          ),
          child: Center(
            child: Icon(
              categoryIcon(category),
              size: (side * 0.42).clamp(16, 48),
              color: p.green.withValues(alpha: 0.8 * alpha),
            ),
          ),
        );
      },
    );

    final img = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        // Store photos are shot on white; a white tile keeps them clean in dark mode.
        color: url.isEmpty ? p.bg : Colors.white,
        child: url.isEmpty
            ? icon()
            : CachedNetworkImage(
                imageUrl: url,
                httpHeaders: {
                  'User-Agent': _ua,
                  if (referer.isNotEmpty) 'Referer': referer,
                },
                fit: BoxFit.contain,
                // Decode small: a 2000px store photo in a 72px tile wastes memory and
                // frames. Only the big photo of a product page needs more.
                memCacheWidth: large ? 600 : 250,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, __) => icon(0.3),
                errorWidget: (_, __, ___) => icon(),
              ),
      ),
    );
    return heroTag == null ? img : Hero(tag: heroTag!, child: img);
  }
}

/// Price that rolls to its new value when fees, region or the build change.
class AnimatedEgp extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle style;
  const AnimatedEgp(
    this.value, {
    super.key,
    required this.format,
    required this.style,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value),
    duration: const Duration(milliseconds: 600),
    curve: Curves.easeOutCubic,
    builder: (_, v, __) => Text(
      format(v),
      maxLines: 1,
      // Fixed-width digits so the number does not jitter while it rolls.
      style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
  );
}

/// "All-time low" / "Great deal" / "Fair price" / "Inflated" pill.
class VerdictChip extends StatelessWidget {
  final DealVerdict verdict;
  final String label;
  const VerdictChip(this.verdict, this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final (bg, icon) = switch (verdict) {
      DealVerdict.allTimeLow => (p.chip, Icons.south_rounded),
      DealVerdict.greatDeal => (p.deep, Icons.thumb_up_alt_outlined),
      DealVerdict.fairPrice => (
        const Color(0xFF4A5562),
        Icons.horizontal_rule_rounded,
      ),
      DealVerdict.inflated => (_badgeRed, Icons.north_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Discount red that keeps white text at 4.5:1 on light and dark surfaces.
const _badgeRed = Color(0xFFC4313A);

/// Red "-N%" for a store discount; green "↓N%" for a drop the app recorded itself.
class DiscountBadge extends StatelessWidget {
  final int percent;
  final bool drop;
  const DiscountBadge({super.key, required this.percent, this.drop = false});

  /// Badge for [p], or nothing when it has neither a discount nor a recorded drop.
  static Widget? of(Product p) => p.discount != null
      ? DiscountBadge(percent: p.discount!)
      : p.drop != null
      ? DiscountBadge(percent: p.drop!, drop: true)
      : null;

  /// Badge text per UI style: plain figure, a cheer, or a telemetry readout.
  static String label(Vibe v, int percent, bool drop) => switch (v) {
    Vibe.formal => drop ? '↓$percent%' : '−$percent%',
    Vibe.playful =>
      '${t(percent >= 50
          ? 'fun_steal'
          : percent >= 25
          ? 'fun_saved'
          : 'fun_nice')} −$percent%',
    Vibe.gaming => drop ? '▼ Δ$percent%' : '▼ $percent%',
  };

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    final v = vibe(context);
    final text = label(v.vibe, percent, drop);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: drop ? pal.chip : _badgeRed,
        borderRadius: BorderRadius.circular(v.radius(8)),
      ),
      constraints: const BoxConstraints(maxWidth: 148),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        // Figures read left to right even in Arabic; the cheer follows the locale.
        textDirection: v.playful && appLocale.value.languageCode == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr,
        style: TextStyle(
          color: Colors.white,
          fontSize: 12,
          height: 1.2,
          fontWeight: FontWeight.w600,
          fontFamily: v.gaming ? 'monospace' : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Final price with the old one struck through, at the end of a product row [row] wide.
/// Never wider than a third of it: a long price or big system text shrinks to fit.
class PriceColumn extends StatelessWidget {
  final Product p;
  final double row;
  final Widget? badge;
  final Color? color;
  const PriceColumn(
    this.p, {
    super.key,
    required this.row,
    this.badge,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    const fig = [FontFeature.tabularFigures()];
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(160, row / 3)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (badge != null) ...[
            FittedBox(fit: BoxFit.scaleDown, child: badge),
            const SizedBox(height: 8),
          ],
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              priceText(p),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: p.forSale ? color ?? pal.text : pal.muted,
                fontFeatures: fig,
              ),
            ),
          ),
          if (p.oldPrice != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                p.oldPrice!,
                style: TextStyle(
                  color: pal.muted,
                  fontSize: 12,
                  decoration: TextDecoration.lineThrough,
                  fontFeatures: fig,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Updated 40m ago", only when the price on screen is old enough to matter: more than
/// half an hour, or any age while the stores cannot be reached.
String? staleText(Product p) {
  final at = p.readAt;
  if (at == null) return null;
  final old = DateTime.now().difference(at) > const Duration(minutes: 30);
  return old || appState.allFailed ? agoText(at) : null;
}

/// A product row with its [BestPriceBadge] on a line of its own, where it always fits.
Widget withBestPrice(Product p, Widget row) => p.saves == null
    ? row
    : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [row, BestPriceBadge.under(p)],
      );

/// Vertical list tile used on the Deals screen.
class ProductTile extends StatelessWidget {
  final Product p;
  const ProductTile({super.key, required this.p});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: BouncyTap(
        scale: 0.98,
        onTap: () => openProduct(context, p, heroTag: 'tile-${p.id}'),
        onLongPress: () => showProductActions(context, p),
        child: RepaintBoundary(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: cardDecoration(context, r: 16),
            child: LayoutBuilder(
              builder: (_, box) => withBestPrice(
                p,
                Row(
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: ProductImage.of(
                        p,
                        radius: 8,
                        heroTag: 'tile-${p.id}',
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
                              fontWeight: FontWeight.w500,
                              fontSize: 15,
                              height: 1.3,
                              color: pal.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [p.store, ?staleText(p)].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: pal.muted, fontSize: 13),
                          ),
                          DealTrust(p),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PriceColumn(
                      p,
                      row: box.maxWidth,
                      badge: DiscountBadge.of(p),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal card used for Hot deals on the Search screen.
class HotDealCard extends StatelessWidget {
  final Product p;
  const HotDealCard({super.key, required this.p});

  /// Height of the row of cards: photo and paddings, plus three lines that grow with the
  /// phone's text size.
  static double rowHeight(BuildContext context) =>
      160 + MediaQuery.textScalerOf(context).scale(66);

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: BouncyTap(
        scale: 0.98,
        onTap: () => openProduct(context, p, heroTag: 'hot-${p.id}'),
        onLongPress: () => showProductActions(context, p),
        child: RepaintBoundary(
          child: Container(
            width: 168,
            padding: const EdgeInsets.all(12),
            decoration: cardDecoration(context, r: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  children: [
                    SizedBox(
                      height: 110,
                      width: double.infinity,
                      child: ProductImage.of(
                        p,
                        radius: 8,
                        heroTag: 'hot-${p.id}',
                      ),
                    ),
                    if (DiscountBadge.of(p) case final b?)
                      PositionedDirectional(top: 4, end: 4, child: b),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  p.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                    height: 1.3,
                    color: pal.text,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  priceText(p),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: pal.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Best Price — Save 1,200 EGP": the cheapest in-stock store against the dearest
/// comparable one, on final prices. Nothing for a product only one store sells.
class BestPriceBadge extends StatelessWidget {
  final double saves;
  const BestPriceBadge(this.saves, {super.key});

  /// White on this green is 5:1 on light and dark surfaces.
  static const green = Color(0xFF15803D);

  static final _fmt = NumberFormat.decimalPattern('en');

  /// Badge for [p] under its row, or nothing.
  static Widget under(Product p) => p.saves == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: BestPriceBadge(p.saves!),
          ),
        );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: green,
      borderRadius: BorderRadius.circular(vibe(context).radius(8)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.verified_rounded, size: 14, color: Colors.white),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            t('best_price_save', {'n': _fmt.format(saves)}),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Placeholder row, shown while live prices are on their way: the photo, two title lines
/// and the price as still blocks. Nothing moves, so waiting costs no frames.
class SkeletonTile extends StatelessWidget {
  const SkeletonTile({super.key});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final fill = BoxDecoration(
      color: Color.lerp(p.card, p.text, 0.09),
      borderRadius: const BorderRadius.all(Radius.circular(8)),
    );
    Widget bar(double share, double h) => FractionallySizedBox(
      widthFactor: share,
      child: Container(height: h, decoration: fill),
    );
    return Semantics(
      label: t('loading_prices'),
      child: Container(
        height: 96,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: cardDecoration(context, r: 16),
        child: Row(
          spacing: 12,
          children: [
            Container(width: 72, decoration: fill),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [bar(1, 14), bar(0.7, 14), bar(0.4, 10)],
              ),
            ),
            Container(width: 56, height: 16, decoration: fill),
          ],
        ),
      ),
    );
  }
}
