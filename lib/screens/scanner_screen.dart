// Scan a product with the camera: Gemini identifies it from the photo, Sa3ar finds
// the closest match in the live catalog (searching the stores when needed) and
// shows its cheapest price delivered to the user's governorate.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../widgets/adaptive.dart';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/ai.dart';
import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../widgets/aurora.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/delivery_locator.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart' show openProduct;
import '../widgets/ambient.dart';

enum _Phase { idle, reading, matching, pricing, result, failed }

/// Real type of a picked photo: gallery images can be PNG or WebP, not only JPEG.
String imageType(Uint8List b) {
  bool at(int i, List<int> sig) =>
      b.length >= i + sig.length &&
      [for (var k = 0; k < sig.length; k++) b[i + k] == sig[k]].every((x) => x);
  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) &&
      at(8, const [0x57, 0x45, 0x42, 0x50])) {
    return 'image/webp';
  }
  if (at(4, const [0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69]))
    return 'image/heic';
  return 'image/jpeg';
}

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  _Phase _phase = _Phase.idle;
  bool _picking = false;
  Uint8List? _photo;
  String? _detected, _error;
  List<String> _queries = const [];
  List<Product> _matches = const [];

  static const _schema = {
    'type': 'object',
    'properties': {
      'is_product': {'type': 'boolean'},
      'name': {
        'type': 'string',
        'description': 'Brand + model, e.g. "Logitech G502 HERO"',
      },
      'category': {
        'type': 'string',
        'enum': [
          'laptop',
          'prebuilt',
          'gpu',
          'cpu',
          'ram',
          'monitor',
          'tv',
          'motherboard',
          'psu',
          'pcCase',
          'cooler',
          'storage',
          'mouse',
          'keyboard',
          'headset',
          'phone',
          'console',
          'other',
        ],
      },
      'search_queries': {
        'type': 'array',
        'items': {'type': 'string'},
        'description': '1-3 short store search queries, most specific first',
      },
    },
    'required': ['is_product', 'name', 'category', 'search_queries'],
    'additionalProperties': false,
  };

  Future<void> _scan(ImageSource src) async {
    if (_picking) return; // a second tap while the camera is opening
    _picking = true;
    final XFile? file;
    final Uint8List bytes;
    try {
      file = await ImagePicker().pickImage(
        source: src,
        maxWidth: 1280,
        imageQuality: 80,
      );
      if (file == null) return; // cancelled
      bytes = await file.readAsBytes(); // a cloud photo may fail to download
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _error = switch (e) {
          PlatformException(code: 'camera_access_denied') => t('scan_denied'),
          PlatformException() => t('scan_no_camera'),
          _ => t('scan_unreadable'),
        };
      });
      return;
    } finally {
      _picking = false;
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _photo = bytes;
      _phase = _Phase.reading;
      _error = null;
      _detected = null;
      _matches = const [];
    });
    try {
      final r = await askClaude(
        messages: [
          {
            'role': 'user',
            'content': [
              {
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': imageType(bytes),
                  'data': base64Encode(bytes),
                },
              },
              {
                'type': 'text',
                'text':
                    'Identify the main product in this photo (brand and exact model if '
                    'visible) so it can be searched in Egyptian electronics stores. If there '
                    'is no product, set is_product to false.',
              },
            ],
          },
        ],
        format: _schema,
      );
      final j = jsonDecode(r.text) as Map<String, dynamic>;
      if (j['is_product'] != true) {
        throw AiException(t('scan_no_product'));
      }
      if (!mounted) return;
      setState(() {
        _detected = j['name'] as String;
        _queries = [
          for (final q in (j['search_queries'] as List? ?? const [])) '$q',
          _detected!,
        ];
        _phase = _Phase.matching;
      });
      var found = _match();
      if (found.isEmpty) {
        await appState.searchOnline(_queries.first); // ask the stores live
        found = _match();
      }
      if (!mounted) return;
      setState(() => _phase = _Phase.pricing);
      await Future<void>.delayed(
        const Duration(milliseconds: 500),
      ); // let the step read
      if (!mounted) return;
      setState(() {
        _matches = found;
        _phase = _Phase.result;
      });
      HapticFeedback.mediumImpact();
      appState.saveScan(_detected!, found.firstOrNull);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _error = e is AiException ? e.message : t('scan_unreadable');
      });
    }
  }

  List<Product> _match() {
    final seen = <String>{};
    return [
      for (final q in _queries)
        for (final p in appState.searchProducts(q, limit: 6))
          if (seen.add(p.id)) p,
    ].take(8).toList();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    return AuroraBackground(
      horizon: 0.78,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Text(
            t('scan_title'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.96, end: 1).animate(a),
                    child: c,
                  ),
                ),
                child: switch (_phase) {
                  _Phase.idle => _idle(p),
                  _Phase.result => _result(p),
                  _Phase.failed => _failed(p),
                  _ => _working(p),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buttons() => Row(
    children: [
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: adaptiveMinSize(context, 56),
            backgroundColor: palette(context).chip,
            foregroundColor: Colors.white,
            shape: adaptiveShape(
              context,
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          onPressed: () => _scan(ImageSource.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(t('scan_camera')),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: adaptiveMinSize(context, 56),
            foregroundColor: palette(context).text,
            side: BorderSide(
              color: palette(context).text.withValues(alpha: 0.16),
            ),
            shape: adaptiveShape(
              context,
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          onPressed: () => _scan(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(t('scan_gallery')),
        ),
      ),
    ],
  );

  Widget _idle(AppPalette p) => ListView(
    key: const ValueKey('idle'),
    padding: const EdgeInsets.all(20),
    children: [
      const SizedBox(height: 12),
      const Center(child: _Viewfinder(size: 232)),
      const SizedBox(height: 32),
      Text(
        t('scan_hint'),
        textAlign: TextAlign.center,
        style: TextStyle(color: p.muted, fontSize: 15, height: 1.5),
      ),
      const SizedBox(height: 32),
      _buttons(),
    ],
  );

  Widget _working(AppPalette p) {
    final steps = [
      (_Phase.reading, 'scan_reading'),
      (_Phase.matching, 'scan_matching'),
      (_Phase.pricing, 'scan_pricing'),
    ];
    final now = steps.indexWhere((s) => s.$1 == _phase);
    return ListView(
      key: const ValueKey('working'),
      padding: const EdgeInsets.all(20),
      children: [
        Center(child: _ScanningPhoto(bytes: _photo!)),
        const SizedBox(height: 24),
        if (_detected != null)
          Center(
            child: Chip(
              avatar: Icon(
                Icons.center_focus_strong_outlined,
                size: 18,
                color: p.green,
              ),
              label: Text('${t('scan_detected')}: $_detected'),
            ),
          ),
        const SizedBox(height: 8),
        for (final (i, s) in steps.indexed)
          AnimatedOpacity(
            duration: const Duration(milliseconds: 300),
            opacity: i <= now ? 1 : 0.35,
            child: ListTile(
              leading: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: i < now
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: kMint,
                        key: ValueKey('ok'),
                      )
                    : i == now
                    ? SizedBox(
                        key: const ValueKey('spin'),
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: p.green,
                        ),
                      )
                    : Icon(Icons.radio_button_unchecked, color: p.muted),
              ),
              title: Text(
                t(s.$2),
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
          ),
      ],
    );
  }

  Widget _failed(AppPalette p) => ListView(
    key: const ValueKey('failed'),
    padding: const EdgeInsets.all(20),
    children: [
      if (_photo != null)
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.memory(_photo!, height: 220, fit: BoxFit.cover),
          ),
        ),
      const SizedBox(height: 20),
      Icon(Icons.error_outline_rounded, color: p.red, size: 40),
      const SizedBox(height: 12),
      Text(
        _error ?? '',
        textAlign: TextAlign.center,
        style: TextStyle(color: p.text, fontSize: 15),
      ),
      const SizedBox(height: 24),
      _buttons(),
    ],
  );

  Widget _result(AppPalette p) {
    final best = _matches.firstOrNull;
    return ListView(
      key: const ValueKey('result'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                _photo!,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('scan_detected'),
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                  Text(
                    _detected ?? '',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (best == null) ...[
          Text(t('scan_none'), style: TextStyle(color: p.muted, height: 1.4)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              appState.setQuery(_detected ?? '');
              Navigator.pop(context, _detected);
            },
            icon: const Icon(Icons.search_rounded),
            label: Text(t('scan_search')),
          ),
        ] else ...[
          _BestCard(p: best),
          const SizedBox(height: 12),
          DeliveryLocator(
            shipping: best.amounts == null
                ? null
                : '${t('loc_ship')}: ${formatEgp(best.amounts!.delivery)}',
          ),
          if (_matches.length > 1) ...[
            const SizedBox(height: 20),
            Text(
              t('scan_more'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
            const SizedBox(height: 8),
            for (final m in _matches.skip(1)) ProductTile(p: m),
          ],
        ],
        const SizedBox(height: 20),
        _buttons(),
      ],
    );
  }
}

/// Closest match: tilts in from 3D, price counts up.
class _BestCard extends StatelessWidget {
  final Product p;
  const _BestCard({required this.p});

  @override
  Widget build(BuildContext context) {
    final pal = palette(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0015)
          ..rotateX((1 - v) * 0.9),
        child: Opacity(opacity: v.clamp(0, 1), child: child),
      ),
      child: BouncyTap(
        scale: 0.97,
        onTap: () => openProduct(context, p, heroTag: 'scan-${p.id}'),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            // Same tonal fill as the home deal cards; white text stays 4.5:1.
            gradient: LinearGradient(
              colors: [pal.chip, pal.deep],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('scan_best'),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 92,
                    height: 92,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ProductImage.of(
                      p,
                      radius: 8,
                      heroTag: 'scan-${p.id}',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (p.total case final total?)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: total * 1.6, end: total),
                              duration: const Duration(milliseconds: 1300),
                              curve: Curves.easeOutExpo,
                              builder: (_, v, __) => Text(
                                formatEgp(v),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          )
                        else
                          Text(
                            priceText(p),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        Text(
                          '${p.store} · ${storesLabel(p.offers)}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 12,
                          ),
                        ),
                      ],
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

/// Animated viewfinder brackets with a sweeping beam, shown before the first scan.
class _Viewfinder extends StatefulWidget {
  final double size;
  const _Viewfinder({required this.size});

  @override
  State<_Viewfinder> createState() => _ViewfinderState();
}

class _ViewfinderState extends State<_Viewfinder>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopWhile(context, _c, reverse: true, rest: 0.5);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final s = widget.size;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final v = Curves.easeInOut.transform(_c.value);
        return SizedBox(
          width: s,
          height: s,
          child: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _Brackets(p.green))),
              Center(
                child: Icon(
                  Icons.mouse_outlined,
                  size: s * 0.36,
                  color: p.muted,
                ),
              ),
              Positioned(
                left: s * 0.1,
                right: s * 0.1,
                top: s * (0.12 + 0.76 * v),
                child: const _Beam(),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Beam extends StatelessWidget {
  const _Beam();
  @override
  Widget build(BuildContext context) => Container(
    height: 2,
    decoration: BoxDecoration(
      color: kMint,
      borderRadius: BorderRadius.circular(1),
      boxShadow: [
        BoxShadow(color: kMint.withValues(alpha: 0.5), blurRadius: 6),
      ],
    ),
  );
}

class _Brackets extends CustomPainter {
  final Color c;
  _Brackets(this.c);
  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = c
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final l = s.width * 0.18;
    for (final (x, y, dx, dy) in [
      (0.0, 0.0, 1, 1),
      (s.width, 0.0, -1, 1),
      (0.0, s.height, 1, -1),
      (s.width, s.height, -1, -1),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * l)
          ..lineTo(x, y + dy * 8)
          ..quadraticBezierTo(x, y, x + dx * 8, y)
          ..lineTo(x + dx * l, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Brackets o) => o.c != c;
}

/// The user's photo with a scan beam and grid sweeping over it while the AI reads it.
class _ScanningPhoto extends StatefulWidget {
  final Uint8List bytes;
  const _ScanningPhoto({required this.bytes});

  @override
  State<_ScanningPhoto> createState() => _ScanningPhotoState();
}

class _ScanningPhotoState extends State<_ScanningPhoto>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopWhile(context, _c, reverse: true, rest: 0.5);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const h = 300.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        width: 260,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(widget.bytes, fit: BoxFit.cover),
            CustomPaint(painter: _Brackets(Colors.white)),
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) {
                final y = Curves.easeInOut.transform(_c.value) * (h - 60);
                return Stack(
                  children: [
                    // Lit band trailing the beam.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: y,
                      height: 60,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              kMint.withValues(alpha: 0),
                              kMint.withValues(alpha: 0.18),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: y + 58,
                      child: const _Beam(),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
