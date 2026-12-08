// What Sa3ar AI can do in the app: search the live catalog, compare offers with
// delivery to the user's governorate, set alerts, open products, and build a PC.
import '../data/models.dart';
import '../engine/builder.dart' show BuildUse, Slot;
import 'ai.dart';
import 'app_state.dart';
import 'build_state.dart';
import 'strings.dart';

/// When [store]'s prices were last read: "live, synced 12 min ago" or "cached".
String _freshness(String store) {
  final s = appState.status[store];
  final at = s?.updated;
  if (at == null || s?.state != 'ok') return 'cached (store not synced this session)';
  final m = DateTime.now().difference(at).inMinutes;
  return m < 1 ? 'live, synced just now' : 'live, synced $m min ago';
}

Map<String, Object?> _brief(Product p) => {
  'product_id': p.id,
  'name': p.name,
  'final_price_egp': p.total?.round(),
  'price': p.price,
  'cheapest_store': p.store,
  'in_stock': true, // the catalog only holds in-stock offers
  'price_freshness': _freshness(p.store),
  'stores': p.offers,
  if (p.dealPct > 0) 'discount_pct': p.dealPct,
  'category': p.category.name,
};

Map<String, Object?> _obj(
  Map<String, Object?> props, [
  List<String> req = const [],
]) => {
  'type': 'object',
  'properties': props,
  'required': req,
  'additionalProperties': false,
};

AiTool _search() => AiTool(
  'search_products',
  'Search the live catalog of Egyptian computer and electronics stores. Returns up to 8 products '
      'with the final price (incl. payment fee and delivery to the user). Use short queries like '
      '"rtx 4060" or "logitech mouse". Call again with other words when results look wrong.',
  _obj(
    {
      'query': {'type': 'string'},
      'max_price_egp': {'type': 'number', 'description': 'Optional budget cap'},
    },
    ['query'],
  ),
  (i) {
    final cap = (i['max_price_egp'] as num?)?.toDouble();
    final r = appState
        .searchProducts(i['query'] as String, limit: 20)
        .where((p) => cap == null || (p.total ?? 0) <= cap)
        .take(8)
        .map(_brief)
        .toList();
    return r.isEmpty
        ? {'results': [], 'note': 'No matches in the catalog.'}
        : {'results': r};
  },
);

AiTool _offers() => AiTool(
  'get_offers',
  'Every store selling a product, ranked by what the user really pays delivered to their '
      'governorate (the user can set it with GPS on the product page).',
  _obj(
    {
      'product_id': {'type': 'string'},
    },
    ['product_id'],
  ),
  (i) {
    final p = appState.productById(i['product_id'] as String);
    if (p == null) return {'error': 'Unknown product_id'};
    return {
      'governorate': t('gov_${appState.governorate.name}'),
      'offers': [
        for (final o in appState.offersFor(p).take(6))
          {
            'store': o.store,
            'final_egp': o.total?.round(),
            'delivery_egp': o.amounts?.delivery.round(),
            'verified_store': o.verified,
            'delivery_time': o.deliveryNote,
          },
      ],
    };
  },
);

AiTool _alert() => AiTool(
  'set_alert',
  'Track a product so the user is alerted when its price drops.',
  _obj(
    {
      'product_id': {'type': 'string'},
    },
    ['product_id'],
  ),
  (i) async {
    final p = appState.productById(i['product_id'] as String);
    if (p == null) return {'error': 'Unknown product_id'};
    if (!appState.alerts.contains(p)) await appState.toggleAlert(p);
    return {'ok': true, 'tracking': p.name};
  },
);

AiTool _open(void Function(Product) open) => AiTool(
  'open_product',
  'Open a product page on the user\'s screen. Use when the user asks to see or buy one.',
  _obj(
    {
      'product_id': {'type': 'string'},
    },
    ['product_id'],
  ),
  (i) {
    final p = appState.productById(i['product_id'] as String);
    if (p == null) return {'error': 'Unknown product_id'};
    open(p);
    return {'ok': true};
  },
);

Map<String, Object?> _buildSummary() => {
  'parts': {
    for (final e in buildState.parts.entries)
      e.key.name: {'product_id': e.value.id, 'name': e.value.name},
  },
  'total_delivered_egp': buildState.delivered.round(),
  'budget_egp': buildState.budget.round(),
  'estimated_watts': buildState.watts,
  'checks': [
    for (final c in buildState.checks) '${c.level.name}: ${t(c.key, c.args)}',
  ],
};

AiTool _build() => AiTool(
  'build_pc',
  'Generate a complete compatible PC (CPU, motherboard, GPU, RAM, storage, PSU, case, cooler) '
      'from live prices, keeping the delivered total within budget, and put it in the user\'s '
      'builder. use: gaming, work (editing, office, coding) or security (cybersecurity labs, VMs).',
  _obj(
    {
      'budget_egp': {'type': 'number'},
      'use': {
        'type': 'string',
        'enum': ['gaming', 'work', 'security'],
      },
    },
    ['budget_egp', 'use'],
  ),
  (i) {
    buildState
      ..setBudget((i['budget_egp'] as num).toDouble())
      ..setUse(BuildUse.values.byName(i['use'] as String))
      ..generate();
    if (buildState.parts.isEmpty) {
      return {
        'error':
            'Not enough parts in the catalog yet. Minimum ~${buildState.minimum.round()} EGP.',
      };
    }
    return _buildSummary();
  },
);

AiTool _pick() => AiTool(
  'pick_part',
  'Put a specific product into one slot of the user\'s build (e.g. after search_products when '
      'the user prefers a brand). Check the returned compatibility checks.',
  _obj(
    {
      'slot': {
        'type': 'string',
        'enum': [for (final s in Slot.values) s.name],
      },
      'product_id': {'type': 'string'},
    },
    ['slot', 'product_id'],
  ),
  (i) {
    final id = i['product_id'] as String;
    final p = appState.catalog.where((e) => e.id == id).firstOrNull;
    if (p == null) return {'error': 'Unknown product_id'};
    buildState.pick(Slot.values.byName(i['slot'] as String), p);
    return _buildSummary();
  },
);

AiTool _current() => AiTool(
  'current_build',
  'Read the user\'s current PC build, total and compatibility checks.',
  _obj({}),
  (_) => _buildSummary(),
);

const _base =
    'You are Sa3ar AI inside Sa3ar, an Egyptian price-comparison app for computers and electronics. '
    'Prices are in EGP from live store data; always use the tools for prices and never invent a '
    'price, store or product. Answer in the language the user writes in (Egyptian Arabic or English). '
    'Keep replies short for a phone screen: a few lines or a compact list with name, final price and '
    'store. Mention delivery to the user when you compared offers.';

AiAgent shopAgent(void Function(Product) open) => AiAgent(
  system:
      '$_base You help people find the cheapest real price, compare stores, and decide what '
      'to buy. Offer to set a price alert when a price looks high.',
  tools: [_search(), _offers(), _alert(), _open(open), _build(), _current()],
);

AiAgent builderAgent() => AiAgent(
  system:
      '$_base You are the PC builder. From the user\'s description, pick a budget and use, call '
      'build_pc, then adjust with search_products + pick_part for their preferences. Finish with '
      'the parts (one line each), the delivered total, and any compatibility warnings. If the user '
      'gives no budget, ask once, then assume 50,000 EGP.',
  tools: [_build(), _search(), _pick(), _current(), _offers()],
);
