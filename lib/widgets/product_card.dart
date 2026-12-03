import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart';

import 'package:cached_network_image/cached_network_image.dart';

import 'bouncy_tap.dart';
import 'product_detail.dart';

IconData categoryIcon(ProductCategory c) => switch (c) {
  ProductCategory.laptop => Icons.laptop_mac,
  ProductCategory.prebuilt => Icons.desktop_windows,
  ProductCategory.gpu => Icons.developer_board,
  ProductCategory.cpu => Icons.memory,
  ProductCategory.ram => Icons.sd_storage,
  ProductCategory.monitor => Icons.monitor,
  ProductCategory.tv => Icons.tv,
  ProductCategory.digital => Icons.card_giftcard,
  ProductCategory.motherboard => Icons.dashboard_outlined,
  ProductCategory.psu => Icons.power_outlined,
  ProductCategory.pcCase => Icons.dns_outlined,
  ProductCategory.cooler => Icons.ac_unit,
  ProductCategory.storage => Icons.storage,
  ProductCategory.all => Icons.image_outlined,
};

// Some stores refuse image requests that do not look like a browser on their own site.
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

  const ProductImage({
    super.key,
    required this.url,
    this.radius = 14,
    this.category = ProductCategory.all,
    this.referer = '',
    this.heroTag,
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
    Widget icon([double alpha = 1]) => Center(
      child: Icon(
        categoryIcon(category),
        size: 32,
        color: p.green.withValues(alpha: alpha),
      ),
    );

    final img = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: p.bg,
        child: url.isEmpty
            ? icon()
            : LayoutBuilder(
                builder: (ctx, c) => CachedNetworkImage(
                  imageUrl: url,
                  httpHeaders: {
                    'User-Agent': _ua,
                    if (referer.isNotEmpty) 'Referer': referer,
                  },
                  fit: BoxFit.contain,
                  // Decode at display size: a 2000px store photo in a 72px tile wastes memory and frames.
                  memCacheWidth: c.maxWidth.isFinite
                      ? (c.maxWidth * MediaQuery.devicePixelRatioOf(ctx))
                            .round()
                      : null,
                  fadeInDuration: const Duration(milliseconds: 150),
                  placeholder: (_, __) => icon(0.3),
                  errorWidget: (_, __, ___) => icon(),
                ),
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
      DealVerdict.allTimeLow => (p.green, Icons.south_rounded),
      DealVerdict.greatDeal => (
        p.green.withValues(alpha: 0.75),
        Icons.thumb_up_alt_outlined,
      ),
      DealVerdict.fairPrice => (p.muted, Icons.horizontal_rule_rounded),
      DealVerdict.inflated => (p.red, Icons.north_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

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

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: drop ? pal.green : pal.red,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        drop ? '↓$percent%' : '-$percent%',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

/// Vertical list tile used on the Deals screen.
class ProductTile extends StatelessWidget {
  final Product p;
  const ProductTile({super.key, required this.p});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: BouncyTap(
        scale: 0.97,
        onTap: () => openProduct(context, p, heroTag: 'tile-${p.id}'),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: cardDecoration(context),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                height: 72,
                child: ProductImage.of(p, radius: 16, heroTag: 'tile-${p.id}'),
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
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: pal.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      p.store,
                      style: TextStyle(color: pal.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (DiscountBadge.of(p) case final b?) b,
                  const SizedBox(height: 6),
                  Text(
                    p.price,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: pal.text,
                    ),
                  ),
                  if (p.oldPrice != null)
                    Text(
                      p.oldPrice!,
                      style: TextStyle(
                        color: pal.muted,
                        fontSize: 12,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                ],
              ),
            ],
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

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: BouncyTap(
        scale: 0.96,
        onTap: () => openProduct(context, p, heroTag: 'hot-${p.id}'),
        child: Container(
          width: 170,
          padding: const EdgeInsets.all(12),
          decoration: cardDecoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  SizedBox(
                    height: 110,
                    width: double.infinity,
                    child: ProductImage.of(p, heroTag: 'hot-${p.id}'),
                  ),
                  if (DiscountBadge.of(p) case final b?)
                    PositionedDirectional(top: 6, end: 6, child: b),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                p.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: pal.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                p.price,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: pal.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Placeholder row with a moving shine, shown while the first live prices arrive.
class SkeletonTile extends StatefulWidget {
  const SkeletonTile({super.key});

  @override
  State<SkeletonTile> createState() => _SkeletonTileState();
}

class _SkeletonTileState extends State<SkeletonTile>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(8),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment(-1 + 3 * _c.value - 1, 0),
            end: Alignment(3 * _c.value - 1, 0),
            colors: [p.bg, p.card, p.bg],
          ).createShader(r),
          child: child,
        ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: cardDecoration(context),
          child: Row(
            children: [
              bar(72, 72),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(double.infinity, 14),
                    const SizedBox(height: 8),
                    bar(120, 12),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              bar(64, 16),
            ],
          ),
        ),
      ),
    );
  }
}
