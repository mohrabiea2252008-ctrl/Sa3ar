// Part: #ahmed-only
// "Closest store near you": GPS (or a picked area) -> the nearest tech-retail
// area, its distance and drive time, and one-tap Maps searches for each chain's
// real branches there.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'adaptive.dart';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/locale_notifier.dart';
import '../core/location.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import 'bouncy_tap.dart';

/// A tech-retail area. Coordinates are the area's well-known centre (a mall or
/// main street), not a single shop: Maps resolves the exact branch.
typedef TechArea = ({String name, String city, double lat, double lng});

/// Computer shopping areas and where they are.
const techAreas = <TechArea>[
  (name: 'Bostan Mall, Downtown', city: 'Cairo', lat: 30.0473, lng: 31.2405),
  (name: 'Nasr City', city: 'Cairo', lat: 30.0596, lng: 31.3366),
  (name: 'Maadi', city: 'Cairo', lat: 29.9602, lng: 31.2569),
  (name: 'Heliopolis', city: 'Cairo', lat: 30.0911, lng: 31.3254),
  (name: 'Dokki', city: 'Giza', lat: 30.0383, lng: 31.2121),
  (name: 'Mohandessin', city: 'Giza', lat: 30.0566, lng: 31.2006),
  (name: 'Smouha', city: 'Alexandria', lat: 31.2156, lng: 29.9426),
];

/// Computer shop chains to look for near the user.
const techChains = [
  'Sigma Computer',
  'El Badr Group',
  'Maximum Hardware',
  'CompuMarts',
  'El Nekhely Technology',
  'B.TECH',
  '2B',
];

/// Manual starting points when location is off: the three cities, then
/// neighbourhoods (a [t] key or a plain place name, and its centre).
const _manual = [
  ('area_cairo', 30.0444, 31.2357), // Tahrir Square
  ('area_giza', 30.0131, 31.2089), // Giza Square
  ('area_alex', 31.2001, 29.9187), // Raml Station
  ('El Basatin', 29.9806, 31.2750),
  ('Maadi', 29.9602, 31.2569),
  ('Nasr City', 30.0596, 31.3366),
  ('Bostan Mall', 30.0473, 31.2405), // Downtown
  ('Heliopolis', 30.0911, 31.3254),
  ('Dokki', 30.0383, 31.2121),
  ('Mohandessin', 30.0566, 31.2006),
  ('Smouha', 31.2156, 29.9426),
];

/// Place names in Arabic. Maps searches keep the English ones.
const _arabicPlaces = {
  'El Basatin': 'البساتين',
  'Maadi': 'المعادي',
  'Nasr City': 'مدينة نصر',
  'Bostan Mall': 'مول البستان',
  'Bostan Mall, Downtown': 'مول البستان، وسط البلد',
  'Heliopolis': 'مصر الجديدة',
  'Dokki': 'الدقي',
  'Mohandessin': 'المهندسين',
  'Smouha': 'سموحة',
  'Cairo': 'القاهرة',
  'Giza': 'الجيزة',
  'Alexandria': 'الإسكندرية',
};

/// A place name in the app's language.
String _place(String k) => k.startsWith('area_')
    ? t(k)
    : isAr
    ? _arabicPlaces[k] ?? k
    : k;

/// "Area, City" in the app's language.
String _areaLabel(TechArea a) =>
    '${_place(a.name)}${isAr ? '،' : ','} ${_place(a.city)}';

/// Great-circle distance in km.
/// Find: #near-store #ahmed-only
double distanceKm(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371.0;
  // Degrees to radians.
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

/// Walking time in minutes (5 km/h, x1.25 for street detours).
int walkMinutes(double km) => math.max(1, (km * 1.25 / 5 * 60).round());

/// Drive time in minutes.
// shortcut: straight line x1.35 road factor at 22 km/h city average, ignores
// live traffic; upgrade to the Google Routes API if the estimate must be exact.
/// A rough drive time from the distance.
int driveMinutes(double km) => math.max(1, (km * 1.35 / 22 * 60).round());

/// Areas sorted nearest first from ([lat], [lng]).
List<(TechArea, double)> nearestAreas(double lat, double lng) =>
    [for (final a in techAreas) (a, distanceKm(lat, lng, a.lat, a.lng))]
      ..sort((x, y) => x.$2.compareTo(y.$2));

/// Opens Google Maps on a search.
/// Find: #near-store #ahmed-only
Future<void> openMaps(String query) => launchUrl(
  Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': query}),
  mode: LaunchMode.externalApplication,
);

/// The card with the closest computer shops.
/// Find: #near-store #ahmed-only
class NearStoreCard extends StatefulWidget {
  const NearStoreCard({super.key});

  @override
  State<NearStoreCard> createState() => _NearStoreCardState();
}

class _NearStoreCardState extends State<NearStoreCard> {
  (String, double, double)? _picked; // chosen by hand; wins over GPS
  bool _choosing = false; // "Change area" was tapped

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final v = vibe(context);
    return ListenableBuilder(
      listenable: locationState,
      builder: (ctx, _) {
        final s = locationState;
        final gps = s.lat != null && s.lng != null && !s.outsideEgypt;
        final origin = _choosing
            ? null
            : _picked != null
            ? (_place(_picked!.$1), _picked!.$2, _picked!.$3)
            : gps
            ? (s.place ?? '', s.lat!, s.lng!)
            : null;
        final ranked = origin == null
            ? null
            : nearestAreas(origin.$2, origin.$3);

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: cardDecoration(ctx, r: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.storefront_outlined, size: 20, color: p.green),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t('near_title'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                  ),
                  if (s.busy)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.green,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                t('near_sub'),
                style: TextStyle(color: p.muted, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 16),
              if (ranked == null)
                ..._ask(ctx, p, s)
              else
                ..._result(ctx, p, v, origin!, ranked),
            ],
          ),
        );
      },
    );
  }

  /// What the card shows before it knows where the user is.
  List<Widget> _ask(BuildContext ctx, AppPalette p, LocationState s) => [
    if (s.step == LocateStep.failed && s.error != null) ...[
      Text(s.error!, style: TextStyle(color: p.red, fontSize: 13)),
      const SizedBox(height: 12),
    ],
    FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: p.chip,
        foregroundColor: Colors.white,
        minimumSize: adaptiveMinSize(ctx, 44),
        shape: adaptiveShape(
          ctx,
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(vibe(ctx).radius(12)),
          ),
        ),
      ),
      onPressed: s.busy
          ? null
          : () {
              setState(() {
                _picked = null;
                _choosing = false;
              });
              locationState.locate();
            },
      icon: const Icon(Icons.my_location_rounded, size: 18),
      label: Text(t(s.busy ? 'near_locating' : 'near_locate')),
    ),
    const SizedBox(height: 12),
    Text(t('near_manual'), style: TextStyle(color: p.muted, fontSize: 12)),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final m in _manual)
          ActionChip(
            label: Text(_place(m.$1)),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() {
                _picked = m;
                _choosing = false;
              });
            },
          ),
      ],
    ),
  ];

  /// The shops, closest first.
  List<Widget> _result(
    BuildContext ctx,
    AppPalette p,
    VibeStyle v,
    (String, double, double) origin,
    List<(TechArea, double)> ranked,
  ) {
    final (area, km) = ranked.first;
    final figure = TextStyle(
      color: p.text,
      fontSize: 28,
      fontWeight: FontWeight.w600,
      fontFamily: v.gaming ? 'monospace' : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              origin.$1.isEmpty ? '' : t('near_from', {'place': origin.$1}),
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.green),
            onPressed: () => setState(() => _choosing = true),
            child: Text(t('near_change')),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        _areaLabel(area),
        style: TextStyle(
          color: p.text,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(t('near_km', {'km': km.toStringAsFixed(1)}), style: figure),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                [
                  t('near_eta', {'min': '${driveMinutes(km)}'}),
                  // Walking only makes sense for short hops.
                  if (km < 3) t('near_walk', {'min': '${walkMinutes(km)}'}),
                ].join(' · '),
                style: TextStyle(color: p.muted, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          minimumSize: adaptiveMinSize(context, 44),
          side: BorderSide(color: p.text.withValues(alpha: 0.16)),
          shape: adaptiveShape(
            context,
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(v.radius(12)),
            ),
          ),
        ),
        onPressed: () =>
            openMaps('computer store ${area.name} ${area.city} Egypt'),
        icon: const Icon(Icons.map_outlined, size: 18),
        label: Text(t('near_open')),
      ),
      const SizedBox(height: 16),
      // Each chain: a Maps search for its branch in this area.
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final chain in techChains)
            ActionChip(
              avatar: Icon(Icons.place_outlined, size: 16, color: p.green),
              label: Text(chain),
              onPressed: () =>
                  openMaps('$chain ${area.name} ${area.city} Egypt'),
            ),
        ],
      ),
      const SizedBox(height: 16),
      for (final (a, d) in ranked.skip(1).take(2))
        BouncyTap(
          onTap: () => openMaps('computer store ${a.name} ${a.city} Egypt'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _areaLabel(a),
                    style: TextStyle(color: p.text, fontSize: 14),
                  ),
                ),
                Text(
                  '${t('near_km', {'km': d.toStringAsFixed(1)})} · ${t('near_min', {'min': '${driveMinutes(d)}'})}',
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 13,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }
}
