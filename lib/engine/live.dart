///made by rabiea and jo 
import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/widgets.dart' show Widget, SizedBox, Row;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as hp;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'core.dart';

// ---------------------------------------------------------------------------
// Fetchers
// ---------------------------------------------------------------------------
abstract class PageFetcher {
  Future<String?> get(String url, {bool Function()? skip});
}

/// Limits how many requests run at the same time.
class Pool {
  final int max;
  int _n = 0;
  final List<Completer<void>> _q = [];
  Pool(this.max);

  Future<T> run<T>(Future<T> Function() f) async {
    if (_n >= max) {
      final c = Completer<void>();
      _q.add(c);
      await c.future; // the finishing task hands its slot straight to us
    } else {
      _n++;
    }
    try {
      return await f();
    } finally {
      if (_q.isNotEmpty) {
        _q.removeAt(0).complete();
      } else {
        _n--;
      }
    }
  }
}

/// Pages that are a bot check / captcha instead of the real page (small body + typical words).
final RegExp _blockRe = RegExp(
  r'just a moment|cf-chl|attention required|enter the characters you see|automated access|robot check|access denied|captcha',
  caseSensitive: false,
);
bool looksBlocked(String body) =>
    body.length < 30000 && _blockRe.hasMatch(body);

class HttpFetcher implements PageFetcher {
  static const ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';
  static final http.Client _client = IOClient(
    HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 30)
      ..maxConnectionsPerHost = 6,
  ); // one client = reused connections
  static final Pool _pool = Pool(20); // all stores together
  static final Map<String, Pool> _hosts =
      {}; // each website separately (polite: 4 at a time)
  static const _retryable = {408, 425, 429, 500, 502, 503, 504};

  int status = 0; // last HTTP status seen (0 = no answer)
  int requests = 0, retries = 0, failures = 0; // shown on the Sources screen

  static Duration _backoff(int attempt, String? retryAfter) {
    final ra = int.tryParse(retryAfter ?? '');
    if (ra != null) return Duration(seconds: math.min(8, math.max(1, ra)));
    return Duration(
      milliseconds: 500 * (1 << attempt) + math.Random().nextInt(250),
    );
  }

  /// [accept] overrides the Accept header, e.g. PrestaShop only answers JSON when asked for it.
  @override
  Future<String?> get(String url, {bool Function()? skip, String? accept}) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) return Future.value(null);
    // The per-site limit is taken first, then the global one, so a slow site cannot hog global slots.
    return _hosts
        .putIfAbsent(uri.host, () => Pool(4))
        .run<String?>(
          () => _pool.run<String?>(() => _fetch(uri, skip, accept)),
        );
  }

  Future<String?> _fetch(
    Uri uri,
    bool Function()? skip, [
    String? accept,
  ]) async {
    const attempts = 3;
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (skip?.call() == true) return null;
      requests++;
      try {
        final r = await _client
            .get(
              uri,
              headers: {
                'User-Agent': ua,
                'Accept':
                    accept ??
                    'text/html,application/json,application/xhtml+xml',
                'Accept-Language': 'en,ar;q=0.8',
              },
            )
            .timeout(const Duration(seconds: 20));
        status = r.statusCode;
        if (r.statusCode == 200) {
          final body = utf8.decode(r.bodyBytes, allowMalformed: true);
          return looksBlocked(body)
              ? null
              : body; // bot check: let the WebView try instead
        }
        if (!_retryable.contains(r.statusCode) || attempt == attempts - 1) {
          if (r.statusCode != 404)
            failures++; // 404 is normal when probing for Shopify / WooCommerce
          return null;
        }
        retries++;
        await Future<void>.delayed(_backoff(attempt, r.headers['retry-after']));
      } catch (_) {
        status = 0;
        if (attempt == attempts - 1) {
          failures++;
          return null;
        }
        retries++;
        await Future<void>.delayed(_backoff(attempt, null));
      }
    }
    return null;
  }
}

class _Tab {
  final WebViewController ctl = WebViewController();
  Completer<void>? loaded;
}

String _unq(Object r) {
  var s = r.toString();
  if (s.startsWith('"'))
    s = jsonDecode(s) as String; // Android returns a JSON string
  return s;
}

/// Renders pages in hidden WebViews (they run JavaScript and pass bot checks) and returns the final
/// HTML, or the raw text for JSON endpoints. Three tabs work at the same time.
class WebFetchService implements PageFetcher {
  WebFetchService._();
  static final WebFetchService instance = WebFetchService._();
  static const tabs =
      2; // hidden browser tabs (fewer = steadier on weak phones)

  final List<_Tab> _all = [];
  final List<_Tab> _free = [];
  final Pool _pool = Pool(tabs);

  void init() {
    if (_all.isNotEmpty) return;
    for (var i = 0; i < tabs; i++) {
      final t = _Tab();
      t.ctl
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setUserAgent(HttpFetcher.ua)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              if (!(t.loaded?.isCompleted ?? true)) t.loaded!.complete();
            },
          ),
        );
      _all.add(t);
      _free.add(t);
    }
  }

  /// Put this (3x1 px, invisible) somewhere in the widget tree.
  Widget hostWidget() {
    init();
    return Row(
      children: [
        for (final t in _all)
          SizedBox(
            width: 1,
            height: 1,
            child: WebViewWidget(controller: t.ctl),
          ),
      ],
    );
  }

  @override
  Future<String?> get(String url, {bool Function()? skip}) =>
      _pool.run<String?>(() async {
        if (skip?.call() == true || _free.isEmpty) return null;
        final t = _free.removeLast();
        try {
          return await _load(t, url);
        } finally {
          _free.add(t);
        }
      });

  Future<String?> _load(_Tab t, String url) async {
    try {
      t.loaded = Completer<void>();
      await t.ctl.loadRequest(Uri.parse(url));
      await t.loaded!.future.timeout(const Duration(seconds: 15));
      var last = -1;
      for (var i = 0; i < 40; i++) {
        final r = _unq(
          await t.ctl.runJavaScriptReturningResult(
            "document.contentType + '|' + document.title + '|' + (document.body ? document.body.innerText.length : 0)",
          ),
        );
        final n = int.tryParse(r.split('|').last) ?? 0;
        final check =
            r.contains('Just a moment') ||
            r.contains(
              'Attention Required',
            ); // Cloudflare check: wait for it to pass
        if (r.startsWith('application/json') ||
            (!check && (i >= 9 || (n > 400 && n == last))))
          break;
        last = n;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      return _unq(
        await t.ctl.runJavaScriptReturningResult(
          "document.contentType.indexOf('json') >= 0 ? document.body.innerText : document.documentElement.outerHTML",
        ),
      );
    } catch (e) {
      debugPrint('WebView fetch failed for $url: $e');
      return null;
    }
  }
}

// ---------------------------------------------------------------------------
// Extraction helpers
// ---------------------------------------------------------------------------
String latinDigits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  var out = s;
  for (var i = 0; i < 10; i++) {
    out = out.replaceAll(ar[i], '$i');
  }
  return out;
}

final RegExp _priceRe = RegExp(
  r'(?<![A-Za-z])(?:EGP|L\.?E\.?|E£|£E)\s*([0-9][0-9,]*(?:\.[0-9]+)?)|([0-9][0-9,]*(?:\.[0-9]+)?)\s*(?:EGP|L\.?E\b|E£|ج\.?\s?م|جنيه)',
  caseSensitive: false,
);

/// "EGP 4,590", "4590 EGP", "EGP 4590 00" -> 4590. Returns null if no price.
double? parsePrice(String text) {
  final m = _priceRe.firstMatch(latinDigits(text));
  if (m == null) return null;
  final v = double.tryParse((m[1] ?? m[2])!.replaceAll(',', ''));
  if (v == null || v < 5) return null;
  return v;
}

String _ws(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

final RegExp _oos = RegExp(
  r'out of stock|sold out|currently unavailable|temporarily unavailable|no longer available|نفذت الكمية|نفذ|نفد|غير متوفر|غير متاح',
  caseSensitive: false,
);
final RegExp _oosClass = RegExp(
  r'out[-_ ]?of[-_ ]?stock|sold[-_ ]?out|outofstock|stock[-_ ]?out',
  caseSensitive: false,
);
final RegExp _schemaOos = RegExp(
  r'OutOfStock|SoldOut|Discontinued',
  caseSensitive: false,
);
final RegExp _cartWord = RegExp(
  r'add to cart|buy now|add to bag|اضف|أضف|اشتري|شراء',
  caseSensitive: false,
);

/// All visible text of an element, with a space between text nodes. (`element.text` glues them together:
/// "Nitro 1 Month" + "EGP 299" would become "MonthEGP 299" and the price would be missed.)
String cardText(dom.Node n) {
  final b = StringBuffer();
  void walk(dom.Node x) {
    if (x is dom.Text) {
      b
        ..write(x.data)
        ..write(' ');
    } else if (x is dom.Element) {
      final tag = x.localName;
      if (tag == 'script' || tag == 'style' || tag == 'noscript') return;
      x.nodes.forEach(walk);
    } else {
      x.nodes.forEach(walk);
    }
  }

  walk(n);
  return b.toString();
}

/// True when a product card says (in any way we can read) that the item cannot be bought now.
bool isOutOfStock(dom.Element card) {
  if (_oos.hasMatch(cardText(card))) return true;
  if (_oosClass.hasMatch(card.className)) return true;
  for (final e in card.querySelectorAll('[class]')) {
    if (_oosClass.hasMatch(e.className)) return true;
  }
  for (final e in card.querySelectorAll('[itemprop=availability]')) {
    if (_schemaOos.hasMatch(
      e.attributes['href'] ?? e.attributes['content'] ?? e.text,
    ))
      return true;
  }
  for (final b in card.querySelectorAll('button[disabled]')) {
    if (_cartWord.hasMatch(b.text))
      return true; // the buy button is switched off
  }
  return false;
}

/// Stock flags used by JSON feeds (Noon, Next.js data, generic APIs).
bool _jsonInStock(Map m) {
  const falseKeys = [
    'inStock',
    'in_stock',
    'is_in_stock',
    'available',
    'isAvailable',
    'is_available',
    'is_buyable',
    'isBuyable',
  ];
  const trueKeys = [
    'outOfStock',
    'out_of_stock',
    'is_out_of_stock',
    'soldOut',
    'sold_out',
  ];
  for (final k in falseKeys) {
    if (m[k] == false) return false;
  }
  for (final k in trueKeys) {
    if (m[k] == true) return false;
  }
  final st =
      '${m['availability'] ?? m['stock_status'] ?? m['stockStatus'] ?? ''}';
  return !(_schemaOos.hasMatch(st) ||
      _oosClass.hasMatch(st) ||
      st.toLowerCase() == 'unavailable');
}

final RegExp _oldClass = RegExp(
  r'(^|[\s_-])(old|was|before|compare|strike|regular|original)([\s_-]|$)',
  caseSensitive: false,
);

bool _isOld(dom.Element e) {
  dom.Element? n = e;
  for (var i = 0; i < 4 && n != null; i++) {
    final tag = n.localName ?? '';
    if (tag == 's' || tag == 'del' || tag == 'strike') return true;
    if (_oldClass.hasMatch(n.className)) return true;
    n = n.parent;
  }
  return false;
}

/// First usable <img> inside a card (handles lazy-loading attributes and srcset).
String? _imgOf(dom.Element? card, String pageUrl) {
  if (card == null) return null;
  for (final img in card.querySelectorAll('img')) {
    var src =
        img.attributes['src'] ??
        img.attributes['data-src'] ??
        img.attributes['data-lazy-src'] ??
        '';
    if (src.isEmpty || src.startsWith('data:')) {
      final ss =
          img.attributes['srcset'] ?? img.attributes['data-srcset'] ?? '';
      if (ss.isNotEmpty) src = ss.split(',').first.trim().split(' ').first;
    }
    if (src.isEmpty || src.startsWith('data:') || src.endsWith('.svg'))
      continue;
    try {
      return Uri.parse(pageUrl).resolve(src).toString();
    } catch (_) {}
  }
  return null;
}

/// Image URL from a JSON object (schema.org "image", "imageUrl", Noon "image_key"...).
String? _jsonImage(Map<String, dynamic> m) {
  for (final k in [
    'image',
    'imageUrl',
    'image_url',
    'thumbnail',
    'thumbnailUrl',
    'images',
  ]) {
    var v = m[k];
    if (v is List && v.isNotEmpty) v = v.first;
    if (v is Map) v = v['url'];
    if (v is String && v.startsWith('http')) return v;
  }
  final key = m['image_key'];
  if (key is String && key.isNotEmpty)
    return 'https://f.nooncdn.com/p/$key.jpg';
  return null;
}

int _linkCount(dom.Element e, RegExp re) => e
    .querySelectorAll('a[href]')
    .map((a) => a.attributes['href'] ?? '')
    .where(re.hasMatch)
    .toSet()
    .length;

String _titleFor(dom.Element a, dom.Element card) {
  final cands = <String>[
    a.attributes['title'] ?? '',
    card.querySelector('img')?.attributes['alt'] ?? '',
    card.querySelector('h1,h2,h3,h4,h5')?.text ?? '',
    a.text,
  ];
  for (final c in cands) {
    final t = _ws(c.replaceAll(_priceRe, ''));
    if (t.length >= 4) return t;
  }
  return '';
}

/// Strategy 1: product cards found through product links (e.g. /Product/123/...).
List<Listing> extractCards(
  dom.Document doc, {
  required String pageUrl,
  required String feed,
  required String store,
  required RegExp productLink,
  String? fallback,
}) {
  final out = <Listing>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a[href]')) {
    final href = a.attributes['href'] ?? '';
    if (!productLink.hasMatch(href)) continue;
    final url = Uri.parse(pageUrl).resolve(href).toString();
    if (!seen.add(url)) continue;
    dom.Element card = a;
    for (var i = 0; i < 6; i++) {
      final p = card.parent;
      if (p == null || _linkCount(p, productLink) > 1) break;
      card = p;
    }
    final price = parsePrice(cardText(card));
    if (price == null) continue;
    final title = _titleFor(a, card);
    if (title.isEmpty) continue;
    final cat = Classifier.category(title) ?? fallback;
    if (cat == null) continue;
    out.add(
      Listing(
        feed: feed,
        store: store,
        title: title,
        url: url,
        category: cat,
        price: price,
        inStock: !isOutOfStock(card),
        imageUrl: _imgOf(card, pageUrl),
        oldPrice: _oldPrice(card, price),
      ),
    );
  }
  return out;
}

/// Strategy 2 (works on unknown layouts): find every price on the page, then
/// walk up to the smallest block that holds exactly one price = one product card.
List<Listing> extractByPriceNodes(
  dom.Document doc, {
  required String pageUrl,
  required String feed,
  required String store,
  String? fallback,
  bool storeFromHost = false,
}) {
  final priceNodes = <dom.Element>{};
  for (final e in doc.querySelectorAll('*')) {
    if (e.children.length > 3) continue;
    final t = e.text;
    if (t.length > 40 || parsePrice(t) == null) continue;
    if (e.children.any((c) => parsePrice(c.text) != null)) continue;
    if (_isOld(e)) continue;
    priceNodes.add(e);
  }
  final out = <Listing>[];
  final seen = <String>{};
  final pageHost = Uri.parse(pageUrl).host;
  for (final p in priceNodes) {
    dom.Element card = p;
    for (var i = 0; i < 7; i++) {
      final par = card.parent;
      if (par == null) break;
      if (par.querySelectorAll('*').where(priceNodes.contains).length > 1)
        break;
      card = par;
    }
    final price = parsePrice(p.text)!;
    final cands = <String>[];
    for (final x in card.querySelectorAll('h1,h2,h3,h4,h5,a,img')) {
      cands.add(x.attributes['title'] ?? '');
      cands.add(x.attributes['alt'] ?? '');
      cands.add(x.text);
    }
    final cleaned = cands
        .map((c) => _ws(c.replaceAll(_priceRe, '')))
        .where((c) => c.length >= 8 && c.length <= 200)
        .toList();
    String title = '';
    String? cat;
    for (final c in cleaned) {
      final k = Classifier.category(c);
      if (k != null) {
        title = c;
        cat = k;
        break;
      }
    }
    if (cat == null && fallback != null && cleaned.isNotEmpty) {
      title = cleaned.first;
      cat = fallback;
    }
    if (cat == null) continue;
    var url = pageUrl;
    dom.Element? n = p;
    for (var i = 0; i < 8 && n != null; i++) {
      final h = n.attributes['href'] ?? '';
      if (n.localName == 'a' && h.isNotEmpty && !h.startsWith('#')) {
        url = Uri.parse(pageUrl).resolve(h).toString();
        break;
      }
      n = n.parent;
    }
    if (url == pageUrl) {
      final a = card.querySelector('a[href]');
      final h = a?.attributes['href'] ?? '';
      if (h.isNotEmpty && !h.startsWith('#') && !h.startsWith('javascript'))
        url = Uri.parse(pageUrl).resolve(h).toString();
    }
    if (!seen.add('$title|$price|$url')) continue;
    final host = Uri.tryParse(url)?.host ?? '';
    final st = storeFromHost && host.isNotEmpty && host != pageHost
        ? host.replaceFirst('www.', '')
        : store;
    out.add(
      Listing(
        feed: feed,
        store: st,
        title: title,
        url: url,
        category: cat,
        price: price,
        inStock: !isOutOfStock(card),
        imageUrl: _imgOf(card, pageUrl),
        oldPrice: _oldPrice(card, price),
      ),
    );
  }
  return out;
}

/// The crossed-out "was" price inside a product card, if there is one.
double? _oldPrice(dom.Element card, double price) {
  for (final e in card.querySelectorAll(
    'del,s,strike,[class*=old],[class*=was],[class*=compare],[class*=regular]',
  )) {
    final v = parsePrice(e.text);
    if (v != null && v > price && v < price * 5) return v;
  }
  return null;
}

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '').trim());
  return null;
}

double? _offerPrice(dynamic o) {
  if (o is List) {
    for (final x in o) {
      final p = _offerPrice(x);
      if (p != null) return p;
    }
    return null;
  }
  if (o is Map) return _num(o['price']) ?? _num(o['lowPrice']);
  return null;
}

void _walk(dynamic n, void Function(Map<String, dynamic>) f) {
  if (n is Map) {
    f(Map<String, dynamic>.from(n));
    for (final v in n.values) {
      _walk(v, f);
    }
  } else if (n is List) {
    for (final v in n) {
      _walk(v, f);
    }
  }
}

/// Strategy 3: JSON-LD (schema.org Product/Offer) and embedded JSON (e.g. Next.js __NEXT_DATA__).
List<Listing> extractJson(
  dom.Document doc, {
  required String pageUrl,
  required String feed,
  required String store,
  String? fallback,
  String pageTitle = '',
}) {
  final out = <Listing>[];
  final seen = <String>{};
  void add(
    String name,
    double price,
    String? url,
    bool inStock, [
    String? image,
  ]) {
    final n = _ws(name);
    if (n.length < 3 || price < 5) return;
    var title = n;
    if (pageTitle.isNotEmpty &&
        !n.toLowerCase().contains(pageTitle.toLowerCase().split(' ').first))
      title = '$pageTitle $n';
    final cat = Classifier.category(title) ?? fallback;
    if (cat == null) return;
    if (!seen.add('$title|$price')) return;
    out.add(
      Listing(
        feed: feed,
        store: store,
        title: title,
        url: url ?? pageUrl,
        category: cat,
        price: price,
        inStock: inStock,
        imageUrl: image,
      ),
    );
  }

  for (final s in doc.querySelectorAll('script')) {
    final type = s.attributes['type'] ?? '';
    final id = s.attributes['id'] ?? '';
    if (!type.contains('json') && id != '__NEXT_DATA__') continue;
    dynamic j;
    try {
      j = jsonDecode(s.text);
    } catch (_) {
      continue;
    }
    _walk(j, (m) {
      final t = m['@type'];
      final isProduct = t == 'Product' || (t is List && t.contains('Product'));
      if (isProduct) {
        final p = _offerPrice(m['offers']);
        if (p != null) {
          final off = m['offers'];
          final first = off is List && off.isNotEmpty ? off.first : off;
          final av =
              (first is Map ? first['availability'] : null)?.toString() ?? '';
          add(
            '${m['name'] ?? ''}',
            p,
            m['url']?.toString(),
            !_schemaOos.hasMatch(av),
            _jsonImage(m),
          );
        }
        return;
      }
      final name = m['name'] ?? m['title'] ?? m['label'] ?? m['displayName'];
      final price = _num(
        m['price'] ?? m['sellingPrice'] ?? m['salePrice'] ?? m['amount'],
      );
      if (name is String && price != null)
        add(name, price, null, _jsonInStock(m), _jsonImage(m));
    });
  }
  return out;
}

List<Listing> smartExtract(
  dom.Document d, {
  required String pageUrl,
  required String feed,
  required String store,
  RegExp? productLink,
  String? fallback,
  bool storeFromHost = false,
}) {
  if (productLink != null) {
    final r = extractCards(
      d,
      pageUrl: pageUrl,
      feed: feed,
      store: store,
      productLink: productLink,
      fallback: fallback,
    );
    if (r.isNotEmpty) return r;
  }
  final j = extractJson(
    d,
    pageUrl: pageUrl,
    feed: feed,
    store: store,
    fallback: fallback,
  );
  if (j.isNotEmpty) return j;
  return extractByPriceNodes(
    d,
    pageUrl: pageUrl,
    feed: feed,
    store: store,
    fallback: fallback,
    storeFromHost: storeFromHost,
  );
}

List<String> discover(
  dom.Document d,
  String pageUrl,
  RegExp match, {
  int max = 10,
  RegExp? exclude,
}) {
  final out = <String>{};
  final base = Uri.parse(pageUrl);
  for (final a in d.querySelectorAll('a[href]')) {
    final href = a.attributes['href'] ?? '';
    if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript'))
      continue;
    Uri u;
    try {
      u = base.resolve(href);
    } catch (_) {
      continue;
    }
    if (u.host != base.host) continue;
    if (exclude != null && exclude.hasMatch(u.path)) continue;
    if (match.hasMatch('${u.path} ${_ws(a.text)}'))
      out.add(u.toString().split('#').first);
  }
  return out.take(max).toList();
}

/// Amazon.eg search results page: title, price, photo and /dp/ link for each result.
List<Listing> parseAmazon(dom.Document d, String pageUrl, {String? fallback}) {
  final out = <Listing>[];
  final seen = <String>{};
  for (final r in d.querySelectorAll(
    'div[data-component-type="s-search-result"]',
  )) {
    final asin = r.attributes['data-asin'] ?? '';
    if (asin.isEmpty || !seen.add(asin)) continue;
    final title = _ws(r.querySelector('h2')?.text ?? '');
    if (title.length < 4) continue;
    final price = parsePrice(
      r.querySelector('span.a-price span.a-offscreen')?.text ??
          r.querySelector('span.a-price')?.text ??
          '',
    );
    if (price == null) continue;
    final was = parsePrice(
      r.querySelector('span.a-price.a-text-price span.a-offscreen')?.text ?? '',
    );
    out.add(
      Listing(
        feed: 'Amazon EG',
        store: 'Amazon EG',
        title: title,
        url: 'https://www.amazon.eg/dp/$asin',
        category: Classifier.category(title) ?? fallback ?? 'Electronics',
        price: price,
        inStock: !isOutOfStock(r),
        imageUrl: r.querySelector('img.s-image')?.attributes['src'],
        oldPrice: was != null && was > price ? was : null,
      ),
    );
  }
  if (out.isEmpty &&
      d.querySelectorAll('div[data-component-type="s-search-result"]').isEmpty)
    return [];
  return out;
}

/// Noon.com Egypt search page: reads the product list embedded in __NEXT_DATA__.
List<Listing> parseNoon(dom.Document d, String pageUrl, {String? fallback}) {
  final out = <Listing>[];
  final seen = <String>{};
  for (final sc in d.querySelectorAll('script')) {
    if (sc.attributes['id'] != '__NEXT_DATA__') continue;
    dynamic j;
    try {
      j = jsonDecode(sc.text);
    } catch (_) {
      continue;
    }
    _walk(j, (m) {
      final name = m['name'];
      final sku = m['sku']?.toString();
      final price = _num(m['sale_price']) ?? _num(m['price']);
      if (name is String &&
          sku != null &&
          price != null &&
          price >= 5 &&
          seen.add(sku)) {
        final slug = m['url']?.toString();
        out.add(
          Listing(
            feed: 'Noon EG',
            store: 'Noon EG',
            title: _ws(name),
            url: slug != null && slug.isNotEmpty
                ? 'https://www.noon.com/egypt-en/$slug/$sku/p/'
                : 'https://www.noon.com/egypt-en/search/?q=${Uri.encodeQueryComponent(name)}',
            category: Classifier.category(name) ?? fallback ?? 'Electronics',
            price: price,
            inStock: _jsonInStock(m),
            imageUrl: _jsonImage(m),
            oldPrice: (_num(m['price']) ?? 0) > price ? _num(m['price']) : null,
          ),
        );
      }
    });
  }
  if (out.isEmpty)
    return extractByPriceNodes(
      d,
      pageUrl: pageUrl,
      feed: 'Noon EG',
      store: 'Noon EG',
      fallback: fallback ?? 'Electronics',
    );
  return out;
}

// ---------------------------------------------------------------------------
// Sections, store list, background parsing jobs
// ---------------------------------------------------------------------------
String _unescape(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&#8211;', '-')
    .replaceAll('&#8217;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll('&#038;', '&');

/// A search we run on every store: query + the section the results belong to.
class Sec {
  final String q, cat;
  const Sec(this.q, this.cat);
  bool get force => cat == 'Laptops' || cat == 'Prebuilt PCs';
}

const List<Sec> kSecs = [
  Sec('laptop', 'Laptops'),
  Sec('gaming laptop', 'Laptops'),
  Sec('gaming pc', 'Prebuilt PCs'),
  Sec('desktop computer', 'Prebuilt PCs'),
  Sec('monitor', 'Monitors'),
  Sec('smart tv', 'TVs'),
  Sec('graphics card', 'GPU'),
  Sec('processor', 'CPU'),
  Sec('ram memory', 'RAM'),
  Sec('gift card', 'Gift cards'),
  Sec('motherboard', 'Motherboard'),
  Sec('power supply', 'PSU'),
  Sec('pc case', 'Case'),
  Sec('cpu cooler', 'Cooler'),
  Sec('ssd', 'Storage'),
];

/// Every store the app reads. To add a store, add one line here.
/// search: optional site-search URL with {q}. product: optional regex for product links.
class StoreCfg {
  final String name, home;
  final String? search, product;
  const StoreCfg(this.name, this.home, {this.search, this.product});
}

const List<StoreCfg> kStores = [
  StoreCfg('Sigma Computer', 'https://sigma-computer.com'),
  StoreCfg('Compumarts', 'https://www.compumarts.com'),
  StoreCfg('Maximum Hardware', 'https://maximumhardware.store'),
  StoreCfg('El Badr Group', 'https://elbadrgroupeg.store'),
  StoreCfg('El Nekhely Technology', 'https://www.elnekhelytechnology.com'),
  StoreCfg('AHW Store', 'https://ahw.store'),
  StoreCfg('CompuArt', 'https://compuartstore.com'),
  StoreCfg('El Yamama Store', 'https://elyamamastore.com'),
  StoreCfg('The Game Cave', 'https://thegamecaveegypt.com'),
  StoreCfg('Shamy Stores', 'https://shamystores.com'),
  StoreCfg('Games World', 'https://www.gamesworldegypt.com'),
  StoreCfg(
    '2B',
    'https://2b.com.eg',
    search: 'https://2b.com.eg/en/catalogsearch/result/?q={q}',
  ),
  StoreCfg('B.TECH', 'https://btech.com/en'),
  StoreCfg(
    'Jumia EG',
    'https://www.jumia.com.eg',
    search: 'https://www.jumia.com.eg/catalog/?q={q}',
    product: r'\.html',
  ),
  StoreCfg('Raya Shop', 'https://www.rayashop.com'),
  StoreCfg('Dream 2000', 'https://dream2000.com'),
  // More Egyptian stores. Each one is tried as Shopify, then WooCommerce, then normal HTML pages.
  // If one does not answer, the Sources tab shows why. You can also add stores inside the app.
  StoreCfg('Oscar Stores', 'https://www.oscarstores.com'),
  StoreCfg('Tradeline', 'https://www.tradelinestores.com'),
  StoreCfg('Dubai Phone', 'https://dubaiphone.net'),
  StoreCfg('Raneen', 'https://raneen.com'),
  StoreCfg('El Araby', 'https://www.elarabygroup.com'),
  StoreCfg('Kimo Store', 'https://kimostore.net'),
  StoreCfg('Cairo Sales', 'https://www.cairosales.com'),
  StoreCfg('Egypt Laptop', 'https://egyptlaptop.com'),
  StoreCfg('Ubuy Egypt', 'https://www.ubuy.com.eg'),
  StoreCfg('Carrefour Egypt', 'https://www.carrefouregypt.com'),
  StoreCfg('Hankerz', 'https://hankerz.com'),
  StoreCfg('Carry1st', 'https://carry1st.com'), // gift cards & top-ups
  // Domains checked 2026-12-01 (page title / EGP prices); platform is auto-detected.
  StoreCfg('Arafa Store', 'https://arafastores.com'), // Shopify
  StoreCfg('Baraka Computer', 'https://barakacomputer.net'), // WooCommerce
  StoreCfg('CompuScience', 'https://compuscience.com.eg/en'), // PrestaShop
  StoreCfg('HIGHEND Egypt', 'https://highendstore.net'), // OpenCart
  StoreCfg('Ram Technology', 'https://ram-technology.com'), // PrestaShop
  StoreCfg(
    'Switch Plus',
    'https://switchpluseg.com',
  ), // Shopify (Apple reseller)
];

final RegExp _wanted = RegExp(
  r'laptop|notebook|gaming.?pc|desktop|pre.?built|bundle|ready|build|graphic|gpu|vga|processor|cpu|\bram\b|memory|gift|voucher|psn|steam|xbox|top.?up|recharge|لابتوب|لاب توب|كارت شاشة|معالج|رام|بطاقة|تجميع|monitor|\btv\b|television|screen|شاشة|تلفزيون|تلفاز|motherboard|mainboard|power.?supply|\bpsu\b|\bcases?\b|chassis|cooler|cooling|\bssd\b|nvme|storage|hard.?drive|مازربورد|باور|كيسة|تبريد|هارد',
  caseSensitive: false,
);

/// Which section a category page / collection belongs to, judged from its name.
String? catFromText(String s) {
  final t = s.toLowerCase();
  if (RegExp(r'laptop|notebook|لابتوب|لاب توب').hasMatch(t)) return 'Laptops';
  if (RegExp(r'monitor|gaming.?screen|شاشات? ?(كمبيوتر|جيمنج)').hasMatch(t))
    return 'Monitors';
  if (RegExp(r'\btvs?\b|television|تلفزيون|تلفاز').hasMatch(t)) return 'TVs';
  if (RegExp(
    r'gaming.?pc|prebuilt|pre-built|ready.?pc|pc.?bundle|desktop|تجميع|كمبيوتر مكتبي',
  ).hasMatch(t))
    return 'Prebuilt PCs';
  if (RegExp(r'graphic|gpu|vga|كارت شاشة').hasMatch(t)) return 'GPU';
  if (RegExp(r'processor|cpu|معالج').hasMatch(t)) return 'CPU';
  if (RegExp(r'\bram\b|memory|رام|ذاكرة').hasMatch(t)) return 'RAM';
  if (RegExp(r'motherboard|mainboard|مازربورد|ماذربورد').hasMatch(t)) {
    return 'Motherboard';
  }
  if (RegExp(r'power.?suppl|\bpsu\b|باور').hasMatch(t)) return 'PSU';
  if (RegExp(r'cooler|cooling|تبريد').hasMatch(t)) return 'Cooler';
  if (RegExp(r'\bcases?\b|chassis|كيسة|كيسات').hasMatch(t)) return 'Case';
  if (RegExp(r'\bssd\b|nvme|storage|hard.?(disk|drive)|هارد').hasMatch(t)) {
    return 'Storage';
  }
  if (RegExp(r'gift|voucher|psn|steam|xbox|itunes|google.?play|بطاقة')
      .hasMatch(t))
    return 'Gift cards';
  if (RegExp(r'recharge|vodafone|orange|etisalat|شحن').hasMatch(t))
    return 'Recharge';
  if (RegExp(r'top.?up|pubg|free.?fire').hasMatch(t)) return 'Top-ups';
  return null;
}

Listing _withCat(Listing x, String cat) => Listing(
  feed: x.feed,
  store: x.store,
  title: x.title,
  url: x.url,
  category: cat,
  price: x.price,
  inStock: x.inStock,
  imageUrl: x.imageUrl,
  oldPrice: x.oldPrice,
);

/// On a Laptops / Prebuilt PCs page the page wins, unless the title is clearly a part or a screen.
String _force(String title, String fb) {
  final c = Classifier.category(title);
  return const {
        'GPU', 'CPU', 'RAM', 'Monitors', 'TVs', //
        'Motherboard', 'PSU', 'Case', 'Cooler', 'Storage',
      }.contains(c)
      ? c!
      : fb;
}

/// HTML pages -> listings, run in a background isolate (parsing big pages blocks the UI otherwise).
List<Map<String, dynamic>> parseJob(Map<String, dynamic> a) {
  final doc = hp.parse(a['html'] as String);
  final url = a['url'] as String;
  final feed = a['feed'] as String;
  final store = a['store'] as String;
  final fb = a['fallback'] as String?;
  List<Listing> r;
  switch (a['kind'] as String) {
    case 'amazon':
      r = parseAmazon(doc, url, fallback: fb);
      break;
    case 'noon':
      r = parseNoon(doc, url, fallback: fb);
      break;
    case 'carry1st':
      final title = _ws(doc.querySelector('h1')?.text ?? '');
      r = extractJson(
        doc,
        pageUrl: url,
        feed: feed,
        store: store,
        fallback: 'Top-ups',
        pageTitle: title,
      );
      if (r.isEmpty)
        r = extractByPriceNodes(
          doc,
          pageUrl: url,
          feed: feed,
          store: store,
          fallback: 'Top-ups',
        );
      final og = doc
          .querySelector('meta[property="og:image"]')
          ?.attributes['content'];
      if (og != null && og.isNotEmpty) {
        r = r
            .map(
              (x) => x.imageUrl != null
                  ? x
                  : Listing(
                      feed: x.feed,
                      store: x.store,
                      title: x.title,
                      url: x.url,
                      category: x.category,
                      price: x.price,
                      inStock: x.inStock,
                      imageUrl: og,
                    ),
            )
            .toList();
      }
      break;
    default:
      final link = a['link'] as String?;
      r = smartExtract(
        doc,
        pageUrl: url,
        feed: feed,
        store: store,
        productLink: link == null ? null : RegExp(link, caseSensitive: false),
        fallback: fb,
        storeFromHost: a['host'] == true,
      );
  }
  if (a['force'] == true && fb != null) {
    r = [
      for (final x in r)
        if (!Classifier.isAccessory(x.title)) _withCat(x, _force(x.title, fb)),
    ];
  }
  return [for (final x in r) x.toJson()];
}

/// Shopify /products.json  ->  listings.
List<Map<String, dynamic>> shopifyJob(Map<String, dynamic> a) {
  final base = a['base'] as String, store = a['store'] as String;
  final fb = a['fallback'] as String?;
  final force = a['force'] == true;
  dynamic j;
  try {
    j = jsonDecode(a['body'] as String);
  } catch (_) {
    return [];
  }
  final prods = j is Map ? j['products'] : null;
  if (prods is! List) return [];
  final out = <Map<String, dynamic>>[];
  for (final p in prods) {
    if (p is! Map) continue;
    final title = _ws('${p['title'] ?? ''}');
    if (title.length < 4 || (force && Classifier.isAccessory(title))) continue;
    // Price = cheapest variant that can actually be bought; if none can, the item is out of stock.
    double? price, cmp, anyPrice, anyCmp;
    var avail = false;
    final vs = p['variants'];
    if (vs is List) {
      for (final v in vs) {
        if (v is! Map) continue;
        final pr = _num(v['price']);
        if (pr == null) continue;
        if (anyPrice == null || pr < anyPrice) {
          anyPrice = pr;
          anyCmp = _num(v['compare_at_price']);
        }
        if (v['available'] == true && (price == null || pr < price)) {
          price = pr;
          cmp = _num(v['compare_at_price']);
          avail = true;
        }
      }
    }
    price ??= anyPrice;
    cmp ??= anyCmp;
    if (price == null || price < 5) continue;
    final cat = force && fb != null
        ? _force(title, fb)
        : (Classifier.category('$title ${p['product_type'] ?? ''}') ?? fb);
    if (cat == null) continue;
    final imgs = p['images'];
    String? img;
    if (imgs is List && imgs.isNotEmpty && imgs.first is Map)
      img = (imgs.first as Map)['src']?.toString();
    out.add(
      Listing(
        feed: store,
        store: store,
        title: title,
        url: '$base/products/${p['handle']}',
        category: cat,
        price: price,
        inStock: avail,
        imageUrl: img,
        oldPrice: cmp != null && cmp > price ? cmp : null,
      ).toJson(),
    );
  }
  return out;
}

/// Shopify /search/suggest.json  ->  listings.
List<Map<String, dynamic>> shopifySuggestJob(Map<String, dynamic> a) {
  final base = a['base'] as String, store = a['store'] as String;
  dynamic j;
  try {
    j = jsonDecode(a['body'] as String);
  } catch (_) {
    return [];
  }
  final res = j is Map ? j['resources'] : null;
  final results = res is Map ? res['results'] : null;
  final prods = results is Map ? results['products'] : null;
  if (prods is! List) return [];
  final out = <Map<String, dynamic>>[];
  for (final p in prods) {
    if (p is! Map) continue;
    final title = _ws('${p['title'] ?? ''}');
    final price = _num(p['price']);
    final path = '${p['url'] ?? ''}'.split('?').first;
    if (title.length < 4 || price == null || price < 5 || path.isEmpty)
      continue;
    final img =
        p['image']?.toString() ??
        (p['featured_image'] is Map
            ? (p['featured_image'] as Map)['url']?.toString()
            : null);
    out.add(
      Listing(
        feed: store,
        store: store,
        title: title,
        url: '$base$path',
        category: Classifier.category(title) ?? 'Electronics',
        price: price,
        inStock: p['available'] != false,
        imageUrl: img,
      ).toJson(),
    );
  }
  return out;
}

/// WooCommerce Store API (/wp-json/wc/store/v1/products)  ->  listings.
/// OpenCart search results (div.product-thumb cards). Runs in an isolate.
List<Map<String, dynamic>> opencartJob(Map<String, dynamic> a) {
  final doc = hp.parse(a['body'] as String);
  final store = a['store'] as String;
  final fb = a['fallback'] as String?;
  final force = a['force'] == true;
  final base = Uri.parse(a['base'] as String);
  final out = <Map<String, dynamic>>[];
  for (final card in doc.querySelectorAll('.product-thumb')) {
    final text = card.text.toLowerCase();
    // "Only full PC": the part is only sold inside a full build, not on its own.
    if (text.contains('only full pc') || text.contains('out of stock'))
      continue;
    final link = card.querySelector('.name a') ?? card.querySelector('a[href]');
    final title = _ws(link?.text ?? '');
    final href = link?.attributes['href'];
    final price = parsePrice(
      (card.querySelector('.price-new') ??
                  card.querySelector('.price-normal') ??
                  card.querySelector('.price'))
              ?.text ??
          '',
    );
    if (title.length < 4 || href == null || price == null || price < 5)
      continue;
    final old = parsePrice(card.querySelector('.price-old')?.text ?? '');
    final img = card.querySelector('img');
    final src = img?.attributes['data-src'] ?? img?.attributes['src'];
    final url = base.resolve(href.split('?').first).toString();
    out.add(
      Listing(
        feed: store,
        store: store,
        title: title,
        url: url,
        category: force && fb != null
            ? _force(title, fb)
            : (Classifier.category(title) ?? fb ?? 'Electronics'),
        price: price,
        imageUrl: src == null || src.startsWith('data:')
            ? null
            : base.resolve(src).toString(),
        oldPrice: old != null && old > price ? old : null,
      ).toJson(),
    );
  }
  return out;
}

/// PrestaShop search JSON ({products: [{name, price_amount, url, cover, ...}]}). Runs in an isolate.
List<Map<String, dynamic>> prestaJob(Map<String, dynamic> a) {
  dynamic j;
  try {
    j = jsonDecode(a['body'] as String);
  } catch (_) {
    return [];
  }
  final prods = j is Map ? j['products'] : null;
  if (prods is! List) return [];
  final store = a['store'] as String;
  final fb = a['fallback'] as String?;
  final force = a['force'] == true;
  final out = <Map<String, dynamic>>[];
  for (final p in prods) {
    if (p is! Map) continue;
    final title = _ws(_unescape('${p['name'] ?? ''}'));
    final price = _num(p['price_amount']);
    final url = '${p['url'] ?? p['link'] ?? ''}';
    if (title.length < 4 || price == null || price < 5 || url.isEmpty) continue;
    final reg = _num(p['regular_price_amount']);
    final cover = p['cover'];
    String? img;
    if (cover is Map) {
      final large = cover['large'];
      img = large is Map ? '${large['url']}' : cover['url']?.toString();
    }
    out.add(
      Listing(
        feed: store,
        store: store,
        title: title,
        url: url,
        category: force && fb != null
            ? _force(title, fb)
            : (Classifier.category(title) ?? fb ?? 'Electronics'),
        price: price,
        inStock: '${p['availability'] ?? ''}' != 'unavailable',
        imageUrl: img,
        oldPrice: reg != null && reg > price ? reg : null,
      ).toJson(),
    );
  }
  return out;
}

List<Map<String, dynamic>> wooJob(Map<String, dynamic> a) {
  final store = a['store'] as String;
  final fb = a['fallback'] as String?;
  final force = a['force'] == true;
  dynamic j;
  try {
    j = jsonDecode(a['body'] as String);
  } catch (_) {
    return [];
  }
  if (j is! List) return [];
  final out = <Map<String, dynamic>>[];
  for (final p in j) {
    if (p is! Map) continue;
    final title = _ws(_unescape('${p['name'] ?? ''}'));
    final prices = p['prices'];
    if (title.length < 4 ||
        prices is! Map ||
        (force && Classifier.isAccessory(title)))
      continue;
    final minor = int.tryParse('${prices['currency_minor_unit'] ?? 2}') ?? 2;
    final raw = _num(prices['price']);
    if (raw == null) continue;
    final price = raw / math.pow(10, minor);
    if (price < 5) continue;
    final cat = force && fb != null
        ? _force(title, fb)
        : (Classifier.category(title) ?? fb ?? 'Electronics');
    final reg = _num(prices['regular_price']);
    final was = reg == null ? null : reg / math.pow(10, minor);
    final imgs = p['images'];
    String? img;
    if (imgs is List && imgs.isNotEmpty && imgs.first is Map)
      img = (imgs.first as Map)['src']?.toString();
    out.add(
      Listing(
        feed: store,
        store: store,
        title: title,
        url: '${p['permalink']}',
        category: cat,
        price: price,
        inStock:
            p['is_in_stock'] != false &&
            p['is_purchasable'] != false &&
            '${p['stock_status'] ?? ''}' != 'outofstock',
        imageUrl: img,
        oldPrice: was != null && was > price ? was : null,
      ).toJson(),
    );
  }
  return out;
}

/// Finds category links on a page (runs in a background isolate).
List<List<String>> discoverJob(Map<String, dynamic> a) {
  final doc = hp.parse(a['html'] as String);
  final base = Uri.parse(a['url'] as String);
  final bh = base.host.replaceFirst('www.', '');
  final re = RegExp(a['pattern'] as String, caseSensitive: false);
  final ex = a['exclude'] == null
      ? null
      : RegExp(a['exclude'] as String, caseSensitive: false);
  final max = a['max'] as int;
  final out = <List<String>>[];
  final seen = <String>{};
  for (final x in doc.querySelectorAll('a[href]')) {
    final href = x.attributes['href'] ?? '';
    if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript'))
      continue;
    Uri u;
    try {
      u = base.resolve(href);
    } catch (_) {
      continue;
    }
    if (u.host.replaceFirst('www.', '') != bh) continue;
    if (ex != null && ex.hasMatch(u.path)) continue;
    final text = _ws(x.text);
    if (!re.hasMatch('${u.path} $text')) continue;
    final s = u.toString().split('#').first;
    if (seen.add(s)) out.add([s, text]);
    if (out.length >= max) break;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Sources
// ---------------------------------------------------------------------------
class SourceStatus {
  final String name;
  String state = 'idle'; // running | ok | no data | error
  int count = 0;
  String? error;
  DateTime? updated;
  String note = '';
  int ms = 0, requests = 0, retries = 0, failures = 0; // how the fetch went
  int hidden = 0; // out-of-stock items dropped
  SourceStatus(this.name);
}

class Ctx {
  final PageFetcher http;
  final PageFetcher web;
  String head = '';
  bool _webDead =
      false; // stop using the WebView for this store once it found nothing
  bool stop = false; // set when the store timed out: drop its remaining work
  final List<Listing> got =
      []; // everything parsed so far (kept if the store times out)
  Ctx(this.http, this.web);

  void _head(String b) => head =
      '${b.length} chars, title \"${_ws(RegExp(r'<title[^>]*>([^<]*)', caseSensitive: false).firstMatch(b)?[1] ?? '')}\"';

  /// JSON endpoints: plain HTTP first, then the WebView if the site blocks plain requests.
  Future<String?> text(String url) async {
    final h = http;
    final b = await h.get(url);
    if (b != null || _webDead || stop || (h is HttpFetcher && h.status == 404))
      return b;
    final w = await web.get(url, skip: () => _webDead || stop);
    if (w == null) _webDead = true;
    return w;
  }

  /// JSON-only endpoints (PrestaShop search): plain HTTP with Accept: application/json.
  Future<String?> json(String url) async {
    if (stop) return null;
    final h = http;
    return h is HttpFetcher
        ? h.get(url, accept: 'application/json')
        : h.get(url);
  }

  Future<String?> html(String url, {bool js = false}) async {
    if (stop) return null;
    String? b;
    if (!js) b = await http.get(url);
    if ((b == null || b.length < 1500) && !_webDead) {
      final w = await web.get(url, skip: () => _webDead || stop);
      if (w != null) b = w;
    }
    if (b != null) _head(b);
    return b;
  }

  Future<List<Listing>> parse(String body, Map<String, dynamic> spec) async {
    try {
      final raw = await compute(parseJob, {...spec, 'html': body});
      final r = [
        for (final m in raw) Listing.fromJson(Map<String, dynamic>.from(m)),
      ];
      got.addAll(r);
      return r;
    } catch (e) {
      debugPrint(
        'parse failed for ${spec['url']}: $e',
      ); // one bad page must not sink the whole store
      return [];
    }
  }

  /// Fetch with plain HTTP first; use the WebView only if nothing could be read.
  Future<List<Listing>> scrape(
    String url,
    Map<String, dynamic> spec, {
    bool js = false,
  }) async {
    if (stop) return [];
    final sp = {...spec, 'url': url};
    if (!js) {
      final b = await http.get(url);
      if (b != null) {
        _head(b);
        final r = await parse(b, sp);
        if (r.isNotEmpty) return r;
      }
    }
    if (_webDead) return [];
    final w = await web.get(url, skip: () => _webDead || stop);
    if (w == null) {
      _webDead = true;
      return [];
    }
    _head(w);
    final r = await parse(w, sp);
    if (r.isEmpty) _webDead = true;
    return r;
  }

  Future<List<String>> discoverUrls(
    String body,
    String url,
    String pattern, {
    String? exclude,
    int max = 12,
  }) async {
    final raw = await compute(discoverJob, {
      'html': body,
      'url': url,
      'pattern': pattern,
      'exclude': exclude,
      'max': max,
    });
    return [for (final p in raw) p[0]];
  }

  Future<List<List<String>>> discoverPairs(
    String body,
    String url,
    String pattern, {
    int max = 14,
  }) => compute(discoverJob, {
    'html': body,
    'url': url,
    'pattern': pattern,
    'exclude': null,
    'max': max,
  });
}

Future<List<R>> _pooled<T, R>(
  List<T> items,
  int size,
  Future<R> Function(T) f,
) async {
  final pool = Pool(size);
  return Future.wait(items.map((i) => pool.run(() => f(i))));
}

abstract class LiveSource {
  String get name;
  bool get fast => false; // cheap enough to use for quick lookups (photos)
  Future<List<Listing>> fetch(Ctx c);
  Future<List<Listing>> search(Ctx c, String q) async => const [];
}

/// Any store from [kStores]: tries Shopify JSON, then WooCommerce JSON, then normal HTML pages.
class StoreSource extends LiveSource {
  final StoreCfg cfg;
  StoreSource(this.cfg);
  String _platform =
      ''; // shopify | woo | html, remembered after the first fetch

  @override
  String get name => cfg.name;
  @override
  bool get fast => _platform == 'shopify' || _platform == 'woo';

  Future<List<Listing>> _job(
    String kind,
    String body, {
    String? fb,
    bool force = false,
  }) async {
    final args = {
      'body': body,
      'base': cfg.home,
      'store': cfg.name,
      'fallback': fb,
      'force': force,
    };
    final raw = switch (kind) {
      'shopify' => await compute(shopifyJob, args),
      'suggest' => await compute(shopifySuggestJob, args),
      'presta' => await compute(prestaJob, args),
      'opencart' => await compute(opencartJob, args),
      _ => await compute(wooJob, args),
    };
    return [
      for (final m in raw) Listing.fromJson(Map<String, dynamic>.from(m)),
    ];
  }

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final shop = await _shopify(c);
    if (shop != null) {
      _platform = 'shopify';
      return shop;
    }
    final woo = await _woo(c);
    if (woo != null) {
      _platform = 'woo';
      return woo;
    }
    final presta = await _presta(c);
    if (presta != null) {
      _platform = 'presta';
      return presta;
    }
    final oc = await _opencart(c);
    if (oc != null) {
      _platform = 'opencart';
      return oc;
    }
    _platform = 'html';
    return _html(c);
  }

  String _ocUrl(String q) =>
      '${cfg.home}/index.php?route=product/search&search=${Uri.encodeQueryComponent(q)}&limit=100';

  /// OpenCart stores: their own search page, every section in parallel.
  Future<List<Listing>?> _opencart(Ctx c) async {
    final probe = await c.html(_ocUrl('pc'));
    if (probe == null || !probe.contains('product-thumb')) return null;
    final out = <Listing>[];
    await _pooled<Sec, void>(kSecs, 5, (s) async {
      final b = await c.html(_ocUrl(s.q));
      if (b != null) {
        out.addAll(await _job('opencart', b, fb: s.cat, force: s.force));
      }
    });
    return out;
  }

  String _prestaUrl(String q, {int page = 1}) =>
      '${cfg.home}/search?controller=search&s=${Uri.encodeQueryComponent(q)}&resultsPerPage=60&page=$page';

  /// PrestaShop stores answer their own search as JSON: every section in parallel, up to 3 pages each.
  Future<List<Listing>?> _presta(Ctx c) async {
    final probe = await c.json(_prestaUrl('pc'));
    if (probe == null ||
        !probe.trimLeft().startsWith('{') ||
        !probe.contains('"products"')) {
      return null;
    }
    final out = <Listing>[];
    await _pooled<Sec, void>(kSecs, 5, (s) async {
      final first = await c.json(_prestaUrl(s.q));
      if (first == null) return;
      out.addAll(await _job('presta', first, fb: s.cat, force: s.force));
      final pages =
          int.tryParse(
            RegExp(r'"pages_count"\s*:\s*(\d+)').firstMatch(first)?[1] ?? '',
          ) ??
          1;
      await Future.wait([
        for (var p = 2; p <= math.min(3, pages); p++)
          c.json(_prestaUrl(s.q, page: p)).then((b) async {
            if (b != null) {
              out.addAll(await _job('presta', b, fb: s.cat, force: s.force));
            }
          }),
      ]);
    });
    return out;
  }

  Future<List<Listing>?> _shopify(Ctx c) async {
    final cj = await c.text('${cfg.home}/collections.json?limit=250');
    if (cj == null) return null;
    dynamic j;
    try {
      j = jsonDecode(cj);
    } catch (_) {
      return null;
    }
    final cols = j is Map ? j['collections'] : null;
    if (cols is! List) return null;
    final picks = <MapEntry<String, String?>>[];
    for (final col in cols) {
      if (col is! Map) continue;
      final text = '${col['title']} ${col['handle']}';
      if (!_wanted.hasMatch(text)) continue;
      final n = col['products_count'];
      if (n is int && n == 0) continue;
      picks.add(MapEntry('${col['handle']}', catFromText(text)));
      if (picks.length >= 18) break;
    }
    if (picks.isEmpty)
      picks.add(
        const MapEntry('', null),
      ); // no matching collections: read the whole catalog
    final out = <Listing>[];
    Future<void> grab(MapEntry<String, String?> p) async {
      final path = p.key.isEmpty
          ? '${cfg.home}/products.json'
          : '${cfg.home}/collections/${p.key}/products.json';
      for (var page = 1; page <= 3; page++) {
        final b = await c.text('$path?limit=250&page=$page');
        if (b == null) break;
        out.addAll(
          await _job(
            'shopify',
            b,
            fb: p.value,
            force: p.value == 'Laptops' || p.value == 'Prebuilt PCs',
          ),
        );
        if (RegExp('"handle"').allMatches(b).length < 240) break;
      }
    }

    await Future.wait(picks.map(grab));
    return out;
  }

  Future<List<Listing>?> _woo(Ctx c) async {
    final first = await c.text(
      '${cfg.home}/wp-json/wc/store/v1/products?per_page=1',
    );
    if (first == null || !first.trimLeft().startsWith('[')) return null;
    final out = <Listing>[];
    await Future.wait(
      kSecs.map((s) async {
        final b = await c.text(
          '${cfg.home}/wp-json/wc/store/v1/products?per_page=60&search=${Uri.encodeQueryComponent(s.q)}',
        );
        if (b != null)
          out.addAll(await _job('woo', b, fb: s.cat, force: s.force));
      }),
    );
    return out;
  }

  Future<List<Listing>> _html(Ctx c) async {
    final pages = <MapEntry<String, String?>>[];
    if (cfg.search != null) {
      for (final s in kSecs) {
        pages.add(
          MapEntry(
            cfg.search!.replaceAll('{q}', Uri.encodeQueryComponent(s.q)),
            s.cat,
          ),
        );
      }
    } else {
      final hb = await c.html(cfg.home);
      if (hb == null) return [];
      for (final p in await c.discoverPairs(
        hb,
        cfg.home,
        _wanted.pattern,
        max: 14,
      )) {
        pages.add(MapEntry(p[0], catFromText('${p[0]} ${p[1]}')));
      }
      if (pages.isEmpty) pages.add(MapEntry(cfg.home, null));
    }
    final res = await _pooled<MapEntry<String, String?>, List<Listing>>(
      pages,
      5,
      (p) {
        return c.scrape(p.key, {
          'kind': 'smart',
          'feed': cfg.name,
          'store': cfg.name,
          'link': cfg.product,
          'fallback': p.value,
          'force': p.value == 'Laptops' || p.value == 'Prebuilt PCs',
        });
      },
    );
    return res.expand((e) => e).toList();
  }

  @override
  Future<List<Listing>> search(Ctx c, String q) async {
    final e = Uri.encodeQueryComponent(q);
    if (_platform == 'shopify' || _platform == '') {
      final b = await c.text(
        '${cfg.home}/search/suggest.json?q=$e&resources%5Btype%5D=product&resources%5Blimit%5D=10',
      );
      if (b != null && b.contains('"resources"')) return _job('suggest', b);
      if (_platform == 'shopify') return [];
    }
    if (_platform == 'woo' || _platform == '') {
      final b = await c.text(
        '${cfg.home}/wp-json/wc/store/v1/products?search=$e&per_page=20',
      );
      if (b != null && b.trimLeft().startsWith('[')) return _job('woo', b);
    }
    if (cfg.search != null) {
      return c.scrape(cfg.search!.replaceAll('{q}', e), {
        'kind': 'smart',
        'feed': cfg.name,
        'store': cfg.name,
        'link': cfg.product,
        'fallback': 'Electronics',
      });
    }
    return [];
  }
}

/// Games2Egypt: gift cards, Discord, PSN, Steam...
class Games2EgyptSource extends LiveSource {
  @override
  String get name => 'Games2Egypt';
  static const home = 'https://www.games2egypt.com/';

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final pages = <String>{'https://www.games2egypt.com/Brand/5302/discord'};
    final hb = await c.html(home);
    if (hb != null) {
      pages.addAll(
        await c.discoverUrls(
          hb,
          home,
          r'/(Category|Brand)/\d+/.*(gift|card|digital|psn|steam|xbox|google|itunes|razer|roblox|recharge|topup|top-up|laptop|gaming-pc|graphics|processor|ram)|بطاق|شحن',
          max: 16,
        ),
      );
    }
    final res = await _pooled<String, List<Listing>>(pages.toList(), 5, (p) {
      final cat = catFromText(p);
      return c.scrape(p, {
        'kind': 'smart',
        'feed': name,
        'store': 'Games2Egypt',
        'link': r'/Product/\d+/',
        'fallback': cat ?? 'Gift cards',
        'force': cat == 'Laptops' || cat == 'Prebuilt PCs',
      });
    });
    return res.expand((e) => e).toList();
  }
}

/// Egypt Game Store: a JavaScript app, so it goes through the WebView.
class EgyptGameStoreSource extends LiveSource {
  @override
  String get name => 'Egypt Game Store';
  static const seeds = <String>[
    'https://egyptgamestore.com/',
    'https://egyptgamestore.com/card',
  ];

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final pages = <String>{...seeds};
    final hb = await c.html(seeds.first, js: true);
    if (hb != null) {
      pages.addAll(
        await c.discoverUrls(
          hb,
          seeds.first,
          r'card|categor|gift|recharge|topup|top-up|shop|بطاق|شحن',
          exclude: r'/card/\d+/',
          max: 8,
        ),
      );
    }
    final out = <Listing>[];
    for (final p in pages) {
      out.addAll(
        await c.scrape(p, {
          'kind': 'smart',
          'feed': name,
          'store': 'Egypt Game Store',
          'link': r'/card/\d+/',
          'fallback': 'Gift cards',
        }, js: true),
      );
    }
    return out;
  }
}

/// Carry1st Egypt: listing pages give product links; each product page gives the denominations/prices.
class Carry1stSource extends LiveSource {
  @override
  String get name => 'Carry1st';
  static const base = 'https://shop.carry1st.com/ar/EG';
  static const seeds = <String>[
    base,
    '$base/products/type/most-popular-today',
    '$base/products/type/Direct_Game_Top_Up',
    '$base/products/type/game-top-up',
    '$base/products/type/lifestyle-entertainment',
    '$base/products/type/prepaid',
  ];

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final lists = await _pooled<String, List<String>>(seeds, 6, (s) async {
      final b = await c.html(s);
      return b == null
          ? <String>[]
          : await c.discoverUrls(b, s, r'/product/[^/?#]+', max: 40);
    });
    final urls = lists.expand((e) => e).toSet().take(40).toList();
    final res = await _pooled<String, List<Listing>>(
      urls,
      8,
      (u) =>
          c.scrape(u, {'kind': 'carry1st', 'feed': name, 'store': 'Carry1st'}),
    );
    return res.expand((e) => e).toList();
  }
}

/// price-engine.com electronics: GPUs, CPUs and RAM. Add real category URLs to [extraSeeds].
class PriceEngineSource extends LiveSource {
  @override
  String get name => 'Price Engine';
  static const home = 'https://price-engine.com/?dept=electronics';
  static const extraSeeds = <String>[];

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final pages = <String>{home, ...extraSeeds};
    final hb = await c.html(home);
    if (hb != null) {
      pages.addAll(await c.discoverUrls(hb, home, _wanted.pattern, max: 10));
    }
    final res = await _pooled<String, List<Listing>>(pages.toList(), 4, (p) {
      final cat = catFromText(p);
      return c.scrape(p, {
        'kind': 'smart',
        'feed': name,
        'store': 'Price Engine',
        'host': true,
        'fallback': cat,
        'force': cat == 'Laptops' || cat == 'Prebuilt PCs',
      });
    });
    return res.expand((e) => e).toList();
  }
}

class AmazonEgyptSource extends LiveSource {
  @override
  String get name => 'Amazon EG';
  @override
  bool get fast => true;

  Map<String, dynamic> _spec(String cat, bool force) => {
    'kind': 'amazon',
    'feed': name,
    'store': 'Amazon EG',
    'fallback': cat,
    'force': force,
  };

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final res = await _pooled<Sec, List<Listing>>(kSecs, 4, (s) async {
      final url = 'https://www.amazon.eg/s?k=${Uri.encodeQueryComponent(s.q)}';
      return (await c.scrape(url, _spec(s.cat, s.force))).take(24).toList();
    });
    return res.expand((e) => e).toList();
  }

  @override
  Future<List<Listing>> search(Ctx c, String q) async => (await c.scrape(
    'https://www.amazon.eg/s?k=${Uri.encodeQueryComponent(q)}',
    _spec('Electronics', false),
  )).take(20).toList();
}

class NoonEgyptSource extends LiveSource {
  @override
  String get name => 'Noon EG';
  @override
  bool get fast => true;

  Map<String, dynamic> _spec(String cat, bool force) => {
    'kind': 'noon',
    'feed': name,
    'store': 'Noon EG',
    'fallback': cat,
    'force': force,
  };

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final res = await _pooled<Sec, List<Listing>>(kSecs, 4, (s) async {
      final url =
          'https://www.noon.com/egypt-en/search/?q=${Uri.encodeQueryComponent(s.q)}';
      return (await c.scrape(url, _spec(s.cat, s.force))).take(24).toList();
    });
    return res.expand((e) => e).toList();
  }

  @override
  Future<List<Listing>> search(Ctx c, String q) async => (await c.scrape(
    'https://www.noon.com/egypt-en/search/?q=${Uri.encodeQueryComponent(q)}',
    _spec('Electronics', false),
  )).take(20).toList();
}

// ---------------------------------------------------------------------------
// Repository: refresh (progressive), cache, history, alert targets, photos
// ---------------------------------------------------------------------------
// Cache encode / decode run in a background isolate (big JSON must not block the UI).
String _encodeStore(Map<String, dynamic> m) => jsonEncode(m);
dynamic _decodeStore(String raw) => jsonDecode(raw);

class LiveRepository {
  late final List<LiveSource> _builtin = [
    Games2EgyptSource(),
    EgyptGameStoreSource(),
    Carry1stSource(),
    PriceEngineSource(),
    AmazonEgyptSource(),
    NoonEgyptSource(),
    for (final s in kStores) StoreSource(s),
  ];

  // Stores the user added inside the app (saved on the phone).
  final Map<String, StoreSource> _custom = {};
  List<LiveSource> get sources => [..._builtin, ..._custom.values];
  List<String> get customNames => _custom.keys.toList();

  Future<void> loadCustom() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(
        'custom_stores_v1',
      );
      if (raw == null) return;
      for (final j in jsonDecode(raw) as List) {
        final m = Map<String, dynamic>.from(j as Map);
        _custom['${m['name']}'] = StoreSource(
          StoreCfg('${m['name']}', '${m['home']}'),
        );
      }
    } catch (_) {}
  }

  Future<void> _saveCustom() async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        'custom_stores_v1',
        jsonEncode([
          for (final s in _custom.values)
            {'name': s.cfg.name, 'home': s.cfg.home},
        ]),
      );
    } catch (_) {}
  }

  /// Adds a store by its website. Returns an error message, or null when it was added.
  Future<String?> addStore(String name, String url) async {
    final n = name.trim();
    final home = normalizeStoreUrl(url);
    if (n.isEmpty) return 'Enter the store name.';
    if (home == null) return 'Enter a valid website, like shop.example.com';
    if (sources.any((s) => s.name.toLowerCase() == n.toLowerCase()))
      return 'This store is already in the list.';
    _custom[n] = StoreSource(StoreCfg(n, home));
    await _saveCustom();
    return null;
  }

  Future<void> removeStore(String name) async {
    _custom.remove(name);
    await _saveCustom();
  }

  static const _cacheTtl = Duration(hours: 72); // older store data is discarded
  static const _freshFor = Duration(
    minutes: 4,
  ); // stores refreshed this recently are skipped (unless forced)
  final Map<String, DateTime> _cacheTimes = {};

  /// One cache entry per store, so a store that fails never wipes the others.
  Future<Map<String, List<Listing>>> _cacheMap() async {
    try {
      final p = await SharedPreferences.getInstance();
      final known = sources
          .map((s) => s.name)
          .toSet(); // caches of removed stores are ignored
      final out = <String, List<Listing>>{};
      for (final n in p.getStringList('cache_stores_v3') ?? const <String>[]) {
        if (!known.contains(n)) continue;
        final raw = p.getString('cache_v3_$n');
        if (raw == null) continue;
        final m = await compute(_decodeStore, raw);
        if (m is! Map) continue;
        final at = DateTime.tryParse('${m['at']}');
        if (at == null || DateTime.now().difference(at) > _cacheTtl) continue;
        _cacheTimes[n] = at;
        out[n] =
            [
                  for (final j in m['items'] as List)
                    Listing.fromJson(Map<String, dynamic>.from(j as Map)),
                ]
                .where((l) => l.sellable)
                .toList(); // an old cache may hold items that sold out since
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<List<Listing>> loadCache() async =>
      (await _cacheMap()).values.expand((e) => e).toList();

  /// Unique by store + link, with a believable price.
  List<Listing> _dedupe(List<Listing> ls) {
    final seen = <String>{};
    return ls
        .where(
          (l) =>
              l.price >= 5 &&
              Classifier.trusted(l.title, l.category, l.price) &&
              seen.add('${l.store}|${l.url}'),
        )
        .toList();
  }

  /// Every store refreshes in parallel. [onPartial] fires each time one store finishes,
  /// with everything known so far (fresh data where ready, cached data for the rest).
  /// Stores refreshed less than 4 minutes ago are skipped unless [force] is set.
  Future<List<Listing>> refresh(
    void Function(SourceStatus) onStatus, {
    void Function(List<Listing>)? onPartial,
    bool force = false,
  }) async {
    final cache = await _cacheMap();
    final merged = Map<String, List<Listing>>.from(cache);
    final fresh = <String, List<Listing>>{};
    List<Listing> everything() =>
        merged.values.expand((e) => e).where((l) => l.sellable).toList();

    final gate = Pool(
      6,
    ); // at most 6 stores at once: steadier, kinder to the phone and the stores
    await Future.wait(
      sources.map(
        (s) => gate.run<void>(() async {
          final st = SourceStatus(s.name);
          final cached = cache[s.name];
          final age = _cacheTimes[s.name];
          if (!force &&
              cached != null &&
              cached.isNotEmpty &&
              age != null &&
              DateTime.now().difference(age) < _freshFor) {
            st
              ..state = 'ok'
              ..count = cached.length
              ..updated = age
              ..note = 'Updated a moment ago, skipped.';
            onStatus(st);
            return;
          }
          st.state = 'running';
          onStatus(st);
          final clock = Stopwatch()..start();
          final h = HttpFetcher();
          final c = Ctx(h, WebFetchService.instance);
          try {
            List<Listing> found;
            try {
              found = await s.fetch(c).timeout(const Duration(seconds: 180));
            } on TimeoutException {
              c.stop = true;
              found = List.of(c.got);
            }
            final unique = _dedupe(found);
            final sellable = unique.where((l) => l.sellable).toList();
            st.hidden = unique.length - sellable.length;
            if (unique.isEmpty) {
              st
                ..state = 'no data'
                ..count = (cached ?? []).length
                ..note =
                    'Found 0 items (showing cached prices). HTTP ${h.status}. Last page: ${c.head}';
            } else {
              // The store answered. Even if everything is sold out, its old cache must not come back.
              st
                ..state = 'ok'
                ..count = sellable.length
                ..updated = DateTime.now();
              fresh[s.name] = sellable;
              merged[s.name] = sellable;
              onPartial?.call(everything());
            }
          } catch (e) {
            st
              ..state = 'error'
              ..error = '$e'
              ..count = (cached ?? []).length;
          }
          st
            ..ms = clock.elapsedMilliseconds
            ..requests = h.requests
            ..retries = h.retries
            ..failures = h.failures;
          onStatus(st);
        }),
      ),
    );
    try {
      final p = await SharedPreferences.getInstance();
      final names = <String>{
        ...(p.getStringList('cache_stores_v3') ?? const <String>[]),
        ...fresh.keys,
      };
      final now = DateTime.now().toIso8601String();
      for (final e in fresh.entries) {
        final raw = await compute(_encodeStore, <String, dynamic>{
          'at': now,
          'items': [for (final l in e.value) l.toJson()],
        });
        await p.setString('cache_v3_${e.key}', raw);
      }
      await p.setStringList('cache_stores_v3', names.toList());
      await p.remove('listings_v2'); // old single-blob cache
    } catch (_) {}
    return everything();
  }

  /// Searches every store for [q] at the same time. [onResults] fires per store as answers arrive.
  /// With [fast] only quick JSON stores and Amazon/Noon are asked (used for photo lookups).
  Future<List<Listing>> searchOnline(
    String q, {
    void Function(List<Listing>)? onResults,
    bool fast = false,
  }) async {
    final all = <Listing>[];
    await Future.wait(
      sources.where((s) => !fast || s.fast).map((s) async {
        try {
          final c = Ctx(HttpFetcher(), WebFetchService.instance)
            .._webDead = fast; // photo lookups: plain HTTP only
          final r = _dedupe(
            await s.search(c, q).timeout(const Duration(seconds: 12)),
          ).where((l) => l.sellable).toList();
          if (r.isNotEmpty) {
            all.addAll(r);
            onResults?.call(r);
          }
        } catch (_) {}
      }),
    );
    return all;
  }

  // ---- product photos ----
  final Map<String, String?> _imgCache = {};
  final Map<String, Future<String?>> _imgInflight = {};
  final Pool _imgPool = Pool(4);
  int _imgLookups = 0;

  Future<void> loadImages() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(
        'images_v1',
      );
      if (raw == null) return;
      (jsonDecode(raw) as Map<String, dynamic>).forEach(
        (k, v) => _imgCache[k] = v as String?,
      );
    } catch (_) {}
  }

  /// Photo for a product: looked up by searching the quick stores in parallel.
  /// A result is only accepted when its title shares at least half the words of the query.
  Future<String?> imageFor(String query) {
    final key = query.toLowerCase().trim();
    if (_imgCache.containsKey(key)) return Future.value(_imgCache[key]);
    return _imgInflight.putIfAbsent(key, () async {
      if (_imgLookups >= 150) return null;
      _imgLookups++;
      final url = await _imgPool.run<String?>(() async {
        try {
          final want = Classifier.normTokens(query).toSet();
          if (want.isEmpty) return null;
          for (final l in await searchOnline(query, fast: true)) {
            if (l.imageUrl == null) continue;
            final have = Classifier.normTokens(l.title).toSet();
            if (want.intersection(have).length / want.length >= 0.5)
              return l.imageUrl;
          }
        } catch (_) {}
        return null;
      });
      _imgCache[key] = url;
      if (url != null) {
        try {
          final found = {
            for (final e in _imgCache.entries)
              if (e.value != null) e.key: e.value,
          };
          await (await SharedPreferences.getInstance()).setString(
            'images_v1',
            jsonEncode(found),
          );
        } catch (_) {}
      }
      return url;
    });
  }

  Future<Map<String, List<double>>> loadHistories() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('history_v1');
      if (raw == null) return {};
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in m.entries)
          e.key: [for (final v in e.value as List) (v as num).toDouble()],
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> saveHistories(Map<String, List<double>> h) async =>
      (await SharedPreferences.getInstance()).setString(
        'history_v1',
        jsonEncode(h),
      );

  Future<Map<String, double>> loadTargets() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(
        'targets_v1',
      );
      if (raw == null) return {};
      return (jsonDecode(raw) as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, (v as num).toDouble()),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveTargets(Map<String, double> t) async =>
      (await SharedPreferences.getInstance()).setString(
        'targets_v1',
        jsonEncode(t),
      );

  Future<Map<String, int>> loadSeen() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString('seen_v1');
      if (raw != null)
        return (jsonDecode(raw) as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v as int),
        );
    } catch (_) {}
    return {};
  }

  Future<void> saveSeen(Map<String, int> m) async =>
      (await SharedPreferences.getInstance()).setString(
        'seen_v1',
        jsonEncode(m),
      );

  Future<bool> loadLang() async =>
      (await SharedPreferences.getInstance()).getBool('arabic_v1') ?? false;

  Future<void> saveLang(bool ar) async =>
      (await SharedPreferences.getInstance()).setBool('arabic_v1', ar);

  Future<DateTime?> loadUpdated() async {
    final raw = (await SharedPreferences.getInstance()).getString('updated_v1');
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> saveUpdated(DateTime t) async =>
      (await SharedPreferences.getInstance()).setString(
        'updated_v1',
        t.toIso8601String(),
      );

  /// Small settings kept between runs: payment method, sort order, recent searches.
  Future<Map<String, dynamic>> loadPrefs() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString('prefs_v1');
      if (raw != null) return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    return {};
  }

  Future<void> savePrefs(Map<String, dynamic> m) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        'prefs_v1',
        jsonEncode(m),
      );
    } catch (_) {}
  }
}
