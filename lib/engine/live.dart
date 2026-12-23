// Live price fetching, built for speed and reliability.
// - Cached prices show instantly; every store refreshes in parallel and the list
//   updates as each store answers (no waiting for the slowest one).
// - Requests retry with backoff (429/5xx/timeouts), are limited per store (polite, fewer bans)
//   and bot-check pages are detected so the WebView takes over.
// - OUT-OF-STOCK items are detected from text, CSS classes, schema.org, JSON flags and
//   disabled buy buttons, and are dropped before anything reaches the UI or the cache.
// - Each store has its own cache entry (72 h) so one bad store never wipes the rest.
// - Shopify and WooCommerce stores are read through their fast JSON endpoints.
// - Other sites are parsed in a background isolate so the UI never freezes.
// - A hidden WebView is only used when a page needs JavaScript or blocks plain requests.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, SocketException, TlsException;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/widgets.dart'
    show ExcludeSemantics, Row, SizedBox, Widget;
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

/// True for a web page with nothing on it: how Carrefour answers a visitor it does not
/// want (200 with `<body><p></p></body>`). JSON answers can be this short too, and those
/// are fine.
bool _isBlankPage(String body) =>
    body.length < 400 &&
    body.contains('<html') &&
    body.replaceAll(RegExp(r'<[^>]*>'), '').trim().isEmpty;

/// Why a page could not be read, as a short key the Sources screen translates:
/// timeout | address | certificate | site.
String failureReason(Object e) {
  if (e is TimeoutException) return 'timeout';
  if (e is TlsException) {
    return '$e'.toLowerCase().contains('certificate') ? 'certificate' : 'site';
  }
  if (e is SocketException && '$e'.contains('host lookup')) return 'address';
  return 'site';
}

class HttpFetcher implements PageFetcher {
  static const ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static final http.Client _client = IOClient(
    HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 30)
      ..maxConnectionsPerHost = 6,
  ); // one client = reused connections
  static final Pool _pool = Pool(20); // all stores together

  /// Shopify limits each visitor across all its shops, so a dozen of them syncing at
  /// once made every one answer 429. Their JSON calls share these slots.
  static final Pool _shopify = Pool(6);
  static bool _isShopifyJson(Uri u) =>
      u.path.endsWith('/products.json') || u.path.endsWith('/collections.json');

  /// The slots one network call needs: the global ones, plus Shopify's for its JSON.
  static Future<T> _slot<T>(Uri u, Future<T> Function() call) =>
      _isShopifyJson(u) ? _shopify.run(() => _pool.run(call)) : _pool.run(call);
  static final Map<String, Pool> _hosts =
      {}; // each website separately (polite: 4 at a time)
  static const _retryable = {408, 425, 429, 500, 502, 503, 504};

  // Polite pacing per website: 0 ms until a site says "too many requests" (429),
  // then requests to it are spaced out (doubling up to 6 s) and relax again on success.
  static final Map<String, int> _gapMs = {};
  static final Map<String, DateTime> _nextAt = {};

  static Future<void> _pace(String host) async {
    final gap = _gapMs[host] ?? 0;
    if (gap == 0) return;
    final now = DateTime.now();
    final at = _nextAt[host];
    final start = at != null && at.isAfter(now) ? at : now;
    _nextAt[host] = start.add(Duration(milliseconds: gap));
    final wait = start.difference(now);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  static void _slowDown(String host) =>
      _gapMs[host] = math.min(6000, math.max(400, (_gapMs[host] ?? 0) * 2));

  /// Cloudflare refuses some stores' pages (403) to a client that claims to be Chrome
  /// but is not (TLS fingerprint), yet serves an honest app. Measured 2026-12-07:
  /// Games2Egypt and Carrefour 403 the Chrome UA and 200 this one. Learned per host
  /// on the first 403; a 403 in honest mode switches the host back.
  static const honestUa = 'Sa3ar/1.0 (price comparison app)';
  static final Set<String> _honest = {};

  static void _relax(String host) {
    final g = _gapMs[host];
    if (g != null && g > 0) _gapMs[host] = g ~/ 2 < 100 ? 0 : g ~/ 2;
  }

  /// Cookies each store gave us, kept in memory like a browser tab does: some stores
  /// answer the second page only when the first page's session cookie comes back.
  static final Map<String, Map<String, String>> _cookies = {};

  static void _keepCookies(String host, http.Response r) {
    for (final line in r.headersSplitValues['set-cookie'] ?? const <String>[]) {
      final pair = line.split(';').first, i = pair.indexOf('=');
      if (i < 1) continue;
      final name = pair.substring(0, i).trim(), value = pair.substring(i + 1);
      final jar = _cookies.putIfAbsent(host, () => {});
      final gone =
          value.isEmpty || line.toLowerCase().contains(RegExp(r'max-age=0\b'));
      gone ? jar.remove(name) : jar[name] = value.trim();
    }
  }

  static String? _cookieFor(String host) {
    final jar = _cookies[host];
    return jar == null || jar.isEmpty
        ? null
        : [for (final e in jar.entries) '${e.key}=${e.value}'].join('; ');
  }

  int status = 0; // last HTTP status seen (0 = no answer)
  int pages = 0; // pages that were answered and readable

  /// Why the last failed page failed (see [failureReason]), or `blocked` / `busy`.
  String why = '';
  int requests = 0, retries = 0, failures = 0; // shown on the Sources screen

  static Duration _backoff(int attempt, String? retryAfter) {
    final ra = int.tryParse(retryAfter ?? '');
    if (ra != null) return Duration(seconds: math.min(8, math.max(1, ra)));
    return Duration(
      milliseconds: 500 * (1 << attempt) + math.Random().nextInt(250),
    );
  }

  /// The website itself is gone (no such address, expired certificate) and nothing was
  /// ever read. The store's other pages would each wait for the same answer.
  bool unreachable = false;

  /// [accept] overrides the Accept header, e.g. PrestaShop only answers JSON when asked for it.
  @override
  Future<String?> get(String url, {bool Function()? skip, String? accept}) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority || unreachable) {
      return Future.value(null);
    }
    // The global slot is taken inside _fetch, for the network call only: a site that makes
    // us wait (429) must not hold up the stores that work.
    return _hosts
        .putIfAbsent(uri.host, () => Pool(4))
        .run<String?>(() => _fetch(uri, skip, accept));
  }

  Future<String?> _fetch(
    Uri uri,
    bool Function()? skip, [
    String? accept,
  ]) async {
    const attempts = 3; // first try + 2 retries with backoff
    var flipped = false; // switched identity after a 403 (once per page)
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (skip?.call() == true || unreachable) return null;
      await _pace(uri.host);
      requests++;
      final honest = _honest.contains(uri.host);
      final cookie = _cookieFor(uri.host);
      try {
        final r = await _slot(
          uri,
          () => _client
              .get(
                uri,
                headers: honest
                    ? {
                        'User-Agent': honestUa,
                        'Accept': accept ?? '*/*',
                        'Accept-Language': 'en-US,en;q=0.9,ar;q=0.8',
                        'Cookie': ?cookie,
                      }
                    // The full header set a real Chrome sends on a page visit (or a
                    // fetch() for JSON). Some stores reject a bare User-Agent.
                    : {
                        'User-Agent': ua,
                        'Accept':
                            accept ??
                            'text/html,application/xhtml+xml,application/xml;q=0.9,'
                                'application/json;q=0.8,*/*;q=0.7',
                        'Accept-Language': 'en-US,en;q=0.9,ar;q=0.8',
                        'Referer': '${uri.origin}/',
                        'Sec-Fetch-Dest': accept == null ? 'document' : 'empty',
                        'Sec-Fetch-Mode': accept == null ? 'navigate' : 'cors',
                        'Sec-Fetch-Site': 'same-origin',
                        if (accept == null) 'Upgrade-Insecure-Requests': '1',
                        'Cookie': ?cookie,
                      },
              )
              .timeout(
                const Duration(seconds: 10),
              ), // one slow page can't stall a store
        );
        status = r.statusCode;
        _keepCookies(uri.host, r);
        final blank = r.statusCode == 200 && _isBlankPage(r.body);
        if ((r.statusCode == 403 || blank) &&
            !flipped &&
            attempt < attempts - 1) {
          // Try the other identity once before giving up on this page.
          flipped = true;
          honest ? _honest.remove(uri.host) : _honest.add(uri.host);
          retries++;
          continue;
        }
        if (r.statusCode == 429) _slowDown(uri.host);
        if (r.statusCode == 200) {
          _relax(uri.host);
          final body = utf8.decode(r.bodyBytes, allowMalformed: true);
          if (blank || looksBlocked(body)) {
            why = 'blocked';
            return null; // bot check: let the WebView try instead
          }
          pages++;
          return body;
        }
        if (!_retryable.contains(r.statusCode) || attempt == attempts - 1) {
          if (r.statusCode != 404) {
            failures++; // 404 is normal when probing for Shopify / WooCommerce
            // 202 with no page is how some stores answer a client they do not trust.
            why = switch (r.statusCode) {
              202 || 401 || 403 => 'blocked',
              429 || 503 => 'busy',
              _ => 'site',
            };
          }
          return null;
        }
        retries++;
        await Future<void>.delayed(_backoff(attempt, r.headers['retry-after']));
      } catch (e) {
        status = 0;
        why = failureReason(e);
        // An expired certificate will not fix itself in half a second, and a name
        // that does not exist gets one more look (a phone's DNS can hiccup).
        if (attempt == attempts - 1 ||
            why == 'certificate' ||
            (why == 'address' && attempt > 0)) {
          if (pages == 0 && (why == 'address' || why == 'certificate')) {
            unreachable = true;
          }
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

/// Interstitial bot checks that pass by themselves in a real browser after a few seconds.
final RegExp _challengeRe = RegExp(
  r'Just a moment|Attention Required|Checking your browser|Verifying you are human|DDoS protection',
  caseSensitive: false,
);

class _Tab {
  String host = ''; // site of the page this tab loaded last
  final WebViewController ctl = WebViewController();
  Completer<void>? loaded;
  Timer? rest;

  /// Leaves the store's page once no other page is wanted. An open page keeps running its
  /// scripts and animations, and every one of its frames redraws the app.
  void restSoon() {
    rest?.cancel();
    rest = Timer(const Duration(seconds: 3), () {
      host = '';
      ctl.loadRequest(Uri.parse('about:blank')).ignore();
    });
  }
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
            onPageFinished: (url) {
              if (url == 'about:blank') return;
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
    // Hidden from screen readers too: TalkBack was reading the stores' own pages out.
    return ExcludeSemantics(
      child: Row(
        children: [
          for (final t in _all)
            SizedBox(
              width: 1,
              height: 1,
              child: WebViewWidget(controller: t.ctl),
            ),
        ],
      ),
    );
  }

  @override
  Future<String?> get(String url, {bool Function()? skip}) {
    // The tabs only exist once hostWidget() is mounted (main.dart). It was lost once
    // in a UI refactor and every browser-only store returned nothing, silently.
    assert(
      _all.isNotEmpty,
      'WebFetchService.hostWidget() is not in the widget tree',
    );
    return _pool.run<String?>(() async {
      if (skip?.call() == true || _free.isEmpty) return null;
      final t = _free.removeLast();
      t.rest?.cancel();
      try {
        return await _load(t, url);
      } finally {
        _free.add(t);
        t.restSoon();
      }
    });
  }

  Future<String?> _load(_Tab t, String url) async {
    try {
      final before = t.host, host = Uri.parse(url).host;
      t.host = host;
      t.loaded = Completer<void>();
      await t.ctl.loadRequest(Uri.parse(url));
      await t.loaded!.future.timeout(const Duration(seconds: 15));
      // Wait until the page is really done: a bot check has passed, the
      // JavaScript has filled the product grid (no skeleton placeholders left)
      // and the text has stopped growing for three polls in a row.
      var last = -1, steady = 0;
      for (var i = 0; i < 60; i++) {
        final r = _unq(
          await t.ctl.runJavaScriptReturningResult(
            "document.contentType + '|' + document.title + '|' + "
            "document.querySelectorAll('.skeleton,[class*=\"skeleton\"],[class*=\"placeholder-glow\"]').length + '|' + "
            "(document.body ? document.body.innerText.length : 0)",
          ),
        );
        final parts = r.split('|');
        final n = int.tryParse(parts.last) ?? 0;
        final skeletons = int.tryParse(parts[parts.length - 2]) ?? 0;
        final check = _challengeRe.hasMatch(r);
        if (r.startsWith('application/json')) break;
        steady = n == last ? steady + 1 : 0;
        last = n;
        if (!check) {
          final settled = n > 400 && steady >= 3 && skeletons == 0;
          if (settled || i >= 25)
            break; // 25 polls = 5 s cap once past the check
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      // A slow page from the previous store can finish while this one loads. Its products
      // must not be saved under this store's name.
      final at = _unq(
        await t.ctl.runJavaScriptReturningResult('document.location.host'),
      );
      if (before.isNotEmpty && before != host && at == before) return null;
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
/// Arabic and Persian digits and separators -> Latin, one character for one.
String latinDigits(String s) => s.replaceAllMapped(
  RegExp(r'[٠-٩۰-۹٬٫]|(?<=[0-9٠-٩۰-۹])،(?=[0-9٠-٩۰-۹]{3})'),
  (m) {
    final c = m[0]!.codeUnitAt(0);
    return switch (c) {
      0x66C || 0x60C => ',', // thousands separator, or the comma typed instead
      0x66B => '.',
      >= 0x6F0 => '${c - 0x6F0}',
      _ => '${c - 0x660}',
    };
  },
);

/// The number in "12,500", "12.500,00", "12 500" (no-break space) or "4590.50".
/// Egyptian prices have at most two decimals, so one separator followed by exactly
/// three digits groups thousands, whichever sign the store typed.
double? parseAmount(String raw) {
  var s = raw.replaceAll(RegExp(r'[\s\u00A0\u202F\u2009]'), '');
  s = s.replaceAll(RegExp(r'[.,]+$'), '');
  final dot = s.lastIndexOf('.'), comma = s.lastIndexOf(',');
  if (dot >= 0 && comma >= 0) {
    s = dot > comma
        ? s.replaceAll(',', '')
        : s.replaceAll('.', '').replaceAll(',', '.');
  } else if (dot >= 0 || comma >= 0) {
    final sep = dot >= 0 ? '.' : ',';
    final at = math.max(dot, comma), after = s.length - at - 1;
    final grouped = sep.allMatches(s).length > 1 || (after == 3 && at <= 3);
    if (grouped || (sep == ',' && after > 2)) {
      s = s.replaceAll(sep, '');
    } else if (sep == ',') {
      s = s.replaceAll(',', '.');
    }
  }
  return double.tryParse(s);
}

const _number =
    r'([0-9](?:[0-9.,]|[\u00A0\u202F\u2009](?=[0-9]{3}(?![0-9])))*)';
const _gap = r'[\s\u200E\u200F]*';
final RegExp _priceRe = RegExp(
  '(?<![A-Za-z])(?:EGP|L\\.?E\\.?|E£|£E|ج\\.?\\s?م\\.?)$_gap$_number'
  '|$_number$_gap(?:EGP|L\\.?E\\b|E£|ج\\.?\\s?م|جنيه)',
  caseSensitive: false,
);
final RegExp _nextNumber = RegExp('^$_gap$_number');
final RegExp _modelBefore = RegExp(
  r'(rtx|gtx|rx|arc|ryzen\s?\d|core\s?i\d|i\d|ddr\d?|iphone|galaxy|series|model)[\s-]*$',
  caseSensitive: false,
);

/// First price in [s]: where it starts and ends, and its value.
({int start, int end, double? value})? _findPrice(String s) {
  final m = _priceRe.firstMatch(s);
  if (m == null) return null;
  if (m[2] != null) {
    // "RTX 4060 EGP 17,450": the currency belongs to the number after it.
    final next = _nextNumber.firstMatch(s.substring(m.end));
    if (next != null) {
      final sep = RegExp(r'[.,]\d');
      final left = m[2]!, right = next[1]!;
      if (!sep.hasMatch(left) &&
          (sep.hasMatch(right) ||
              _modelBefore.hasMatch(s.substring(0, m.start)))) {
        return (
          start: m.start + left.length,
          end: m.end + next.end,
          value: parseAmount(right),
        );
      }
    }
  }
  return (start: m.start, end: m.end, value: parseAmount((m[1] ?? m[2])!));
}

/// "EGP 4,590", "4590 EGP", "١٢٬٥٠٠ جنيه" -> the number. Returns null if no price.
double? parsePrice(String text) {
  final v = _findPrice(latinDigits(text))?.value;
  return v == null || v < 5 ? null : v;
}

/// [text] without its prices (titles that came glued to one).
String _noPrices(String text) {
  var s = text;
  for (var i = 0; i < 6; i++) {
    final p = _findPrice(latinDigits(s)); // same length, so the positions match
    if (p == null) break;
    s = s.replaceRange(p.start, p.end, ' ');
  }
  return s;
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

/// "Coming soon" in the words stores use, English and Arabic. "قريب" alone is left out:
/// "قريب منك" means "near you", and "تقريبا" means "about".
final RegExp _soonRe = RegExp(
  r'\bcoming[\s-]?soon\b|\bsoon to arrive\b|\b(?:arriving|available) soon\b|\bpre[\s-]?orders?\b'
  r'|(?<![\u0600-\u06FF])(?:قريب[\u0627\u064B]{1,2}(?![\u0600-\u06FF])|(?:حجز|طلب|اطلب|احجز)\s+مسبق)',
  caseSensitive: false,
);

/// "Notify me" alone also means "coming soon", unless the card says it is sold out
/// or has a working buy button.
final RegExp _notifyRe = RegExp(
  r'\bnotify me\b|[أا](?:بلغني|علمني|خبرني)|نبهني',
  caseSensitive: false,
);
final RegExp _schemaSoon = RegExp(
  r'PreOrder|PreSale|BackOrder|on[_-]?backorder|coming[\s_-]?soon',
  caseSensitive: false,
);

/// True when [s] says the item is not here yet.
bool saysComingSoon(String s) => _soonRe.hasMatch(s) || _notifyRe.hasMatch(s);

/// The text a visitor sees in [card] (hidden buttons and templates left out).
String _seenText(dom.Element card) {
  final b = StringBuffer();
  void walk(dom.Node x) {
    if (x is dom.Text) {
      b
        ..write(x.data)
        ..write(' ');
    } else if (x is dom.Element) {
      if (const {'script', 'style', 'noscript'}.contains(x.localName)) return;
      if (!identical(x, card) && _hiddenHere(x)) return;
      x.nodes.forEach(walk);
    }
  }

  walk(card);
  return b.toString();
}

/// True when a product card says the item is announced but not for sale yet.
bool isComingSoon(dom.Element card) {
  final text = _seenText(card);
  if (_soonRe.hasMatch(text)) return true;
  for (final e in card.querySelectorAll('[itemprop=availability]')) {
    if (_schemaSoon.hasMatch(
      e.attributes['href'] ?? e.attributes['content'] ?? '',
    )) {
      return true;
    }
  }
  return _notifyRe.hasMatch(text) &&
      !_cartWord.hasMatch(text) &&
      !isOutOfStock(card);
}

/// A listing for an item that is announced only. Whatever price the store typed
/// (0, 1, 99,999) is a placeholder, so it is dropped here.
Listing _soonListing({
  required String feed,
  required String store,
  required String title,
  required String url,
  required String category,
  String? imageUrl,
}) => Listing(
  feed: feed,
  store: store,
  title: title,
  url: url,
  category: category,
  price: 0,
  inStock: false,
  comingSoon: true,
  imageUrl: imageUrl,
);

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

final RegExp _inWord = RegExp(
  r'\bin stock\b|only \d+ left|متوفر|متاح',
  caseSensitive: false,
);

/// True when the card says anything about stock: sold out, in stock, or a working buy button.
bool stockStated(dom.Element card) =>
    isOutOfStock(card) ||
    _inWord.hasMatch(cardText(card)) ||
    card.querySelectorAll('[itemprop=availability]').isNotEmpty ||
    card
        .querySelectorAll('button,a,input')
        .any(
          (b) => _cartWord.hasMatch(
            '${b.text} ${b.attributes['title'] ?? ''} '
            '${b.attributes['aria-label'] ?? ''} ${b.attributes['value'] ?? ''}',
          ),
        );

bool _no(dynamic v) =>
    v == false || v == 0 || '$v'.toLowerCase() == 'false' || v == '0';
bool _yes(dynamic v) =>
    v == true || v == 1 || '$v'.toLowerCase() == 'true' || v == '1';

/// Whether a JSON product says anything about its stock.
bool _jsonStockStated(Map m) => const [
  'inStock', 'in_stock', 'is_in_stock', 'is_stock', 'available', //
  'isAvailable', 'is_available', 'is_buyable', 'isBuyable', 'outOfStock',
  'out_of_stock', 'is_out_of_stock', 'soldOut', 'sold_out', 'availability',
  'stock_status', 'stockStatus',
].any((k) => m[k] != null);

/// "Coming soon" flags and labels in a JSON product.
bool _jsonSoon(Map m) {
  const flags = [
    'is_preorder', 'isPreorder', 'isPreOrder', 'preorder', 'pre_order', //
    'preOrder', 'coming_soon', 'comingSoon', 'is_coming_soon', 'isComingSoon',
    'is_on_backorder',
  ];
  if (flags.any((k) => _yes(m[k]))) return true;
  for (final k in const [
    'availability', 'stock_status', 'stockStatus', 'availability_message', //
    'status', 'label', 'badge',
  ]) {
    final v = m[k];
    if (v is String && (_schemaSoon.hasMatch(v) || _soonRe.hasMatch(v))) {
      return true;
    }
  }
  final tags = m['tags'];
  if (tags is List &&
      tags.any((x) {
        final s = x is Map ? '${x['name'] ?? x['slug']}' : '$x';
        return _soonRe.hasMatch(s) || _schemaSoon.hasMatch(s);
      })) {
    return true;
  }
  return _soonRe.hasMatch('${m['name'] ?? m['title'] ?? ''}');
}

/// Stock flags used by JSON feeds (Noon, Next.js data, generic APIs).
bool _jsonInStock(Map m) {
  if (_jsonSoon(m)) return false;
  const falseKeys = [
    'inStock',
    'in_stock',
    'is_in_stock',
    'is_stock', // Sigma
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
    if (m[k] != null && _no(m[k])) return false;
  }
  for (final k in trueKeys) {
    if (_yes(m[k])) return false;
  }
  final st =
      '${m['availability'] ?? m['stock_status'] ?? m['stockStatus'] ?? ''}';
  return !(_schemaOos.hasMatch(st) ||
      _oosClass.hasMatch(st) ||
      st.toLowerCase() == 'unavailable');
}

final RegExp _oldClass = RegExp(
  // line-through: Tailwind's strike-out class (Raya). Missing it, the old price
  // counted as a second price and every card was split in two and dropped.
  r'(^|[\s_-])(old|was|before|compare|strike|regular|original)([\s_-]|$)|line-through',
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

/// "Save EGP 21,900", "EGP 500 off", "وفر 300 جنيه": a discount amount, not a price.
final RegExp _saveRe = RegExp(
  r'\bsave\b|\bsaving|\boff\b|وفر|توفير',
  caseSensitive: false,
);

/// Card buttons that are links but not the product page.
final RegExp _actionLink = RegExp(
  r'wishlist|compare|/cart|checkout|login|account',
  caseSensitive: false,
);

/// A short element that holds exactly one price of its own (not inside a child).
bool _isPriceNode(dom.Element e) {
  if (e.children.length > 3) return false;
  final t = e.text;
  if (t.length > 40 || parsePrice(t) == null) return false;
  return !e.children.any((c) => parsePrice(c.text) != null);
}

/// A discount amount rather than a price: "Save EGP 21,900" (2B) or a badge
/// "-13,300 EGP" whose minus sits just outside the price (Raya).
bool _isDiscount(dom.Element e) {
  if (_saveRe.hasMatch(e.text)) return true;
  final minus = RegExp(r'^\s*[-−–]');
  return minus.hasMatch(e.text) || minus.hasMatch(e.parent?.text ?? '');
}

/// The price a card sells at: the first price that is neither crossed out (old /
/// was) nor a discount amount. 2B cards list the saving and the old price first.
double? _cardPrice(dom.Element card) {
  for (final e in card.querySelectorAll('*')) {
    if (_isPriceNode(e) && !_isOld(e) && !_isDiscount(e)) {
      return parsePrice(e.text);
    }
  }
  return parsePrice(cardText(card));
}

/// First usable <img> inside a card (handles lazy-loading attributes and srcset).
String? _imgOf(dom.Element? card, String pageUrl) {
  if (card == null) return null;
  for (final img in card.querySelectorAll('img')) {
    var src =
        // Lazy-loading pages put a placeholder in src and the photo in data-*.
        img.attributes['data-src'] ??
        img.attributes['data-lazy-src'] ??
        img.attributes['data-lazy'] ??
        img.attributes['data-original'] ??
        img.attributes['src'] ??
        '';
    if (src.isEmpty || src.startsWith('data:')) {
      final ss =
          img.attributes['data-srcset'] ??
          img.attributes['data-lazy-srcset'] ??
          img.attributes['srcset'] ??
          img.parent?.querySelector('source[srcset]')?.attributes['srcset'] ??
          '';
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

/// The photo of the product at [url] when the price block itself has none: a card may
/// keep its picture in a sibling block (Raya, when it also prints the money saved).
/// Climbs only while every link still points at this one product.
String? _photoFor(dom.Element card, String url, String pageUrl) {
  final found = _imgOf(card, pageUrl);
  if (found != null) return found;
  final base = Uri.parse(pageUrl);
  dom.Element? n = card.parent;
  for (var i = 0; i < 5 && n != null; i++, n = n.parent) {
    final links = {
      for (final a in n.querySelectorAll('a[href]'))
        if (!(a.attributes['href'] ?? '').startsWith('#') &&
            !_actionLink.hasMatch(a.attributes['href'] ?? ''))
          base.resolve(a.attributes['href'] ?? '').toString(),
    };
    if (links.length > 1 || (links.length == 1 && links.first != url)) break;
    final img = _imgOf(n, pageUrl);
    if (img != null) return img;
  }
  return null;
}

/// Fills missing photos from the page's own data (JSON-LD, Next.js) by product name,
/// and drops a "photo" that several products share: that is a button icon, such as
/// Carrefour's "+".
List<Listing> _withPhotos(dom.Document d, List<Listing> r, String pageUrl) {
  final uses = <String, Set<String>>{};
  for (final l in r) {
    if (l.imageUrl case final u?) uses.putIfAbsent(u, () => {}).add(l.title);
  }
  bool real(String? u) => u != null && (uses[u]?.length ?? 0) < 3;
  if (r.every((l) => real(l.imageUrl))) return r;
  final byName = <String, String>{};
  for (final j in _pageJson(d)) {
    _walk(j, (m) {
      final n = m['name'] ?? m['productName'] ?? m['title'];
      final u = _jsonImage(m, pageUrl);
      if (n is String && u != null)
        byName.putIfAbsent(_ws(n).toLowerCase(), () => u);
    });
  }
  return [
    for (final l in r)
      real(l.imageUrl) ? l : l.withPhoto(byName[l.title.toLowerCase()]),
  ];
}

/// Image URL from a JSON object (schema.org "image", "imageUrl", Noon "image_key"...).
/// [base] is the store's image host, for bare paths like B.TECH's `6/d/8/6/x.jpg`.
String? _jsonImage(Map<String, dynamic> m, [String? pageUrl, String? base]) {
  for (final k in [
    'image',
    'imageUrl',
    'image_url',
    'thumbnail',
    'thumbnailUrl',
    'thumbnail_url',
    'images',
  ]) {
    var v = m[k];
    if (v is List && v.isNotEmpty) v = v.first;
    if (v is Map) v = v['url'] ?? v['src'];
    if (v is! String || v.isEmpty || v.startsWith('data:')) continue;
    if (v.startsWith('http')) return v;
    if (v.startsWith('//')) return 'https:$v';
    if (v.startsWith('/') && pageUrl != null) {
      return Uri.parse(pageUrl).resolve(v).toString();
    }
    if (base != null &&
        RegExp(
          r'^[\w-][\w./-]*\.(jpe?g|png|webp|avif)$',
          caseSensitive: false,
        ).hasMatch(v)) {
      return '$base$v';
    }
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

/// A card's buttons. 2B's first link is one, and five products were named after it.
final RegExp _buttonText = RegExp(
  r'^(add to (wish ?list|cart|compare|bag|basket)|quick (view|look)|buy now|view (details|product)|أضف (إلى|الى|للسلة).*)$',
  caseSensitive: false,
);

String _titleFor(dom.Element a, dom.Element card) {
  final h = card.querySelector('h1,h2,h3,h4,h5');
  final cands = <String>[
    a.attributes['title'] ?? '',
    card.querySelector('img')?.attributes['alt'] ?? '',
    // cardText, not .text: Magento puts a <style> block inside the product link,
    // which became the title ("... { width: 500px; }") on El Araby.
    h == null ? '' : cardText(h),
    cardText(a),
  ];
  for (final c in cands) {
    final t = _ws(_noPrices(c));
    if (t.length >= 4 && !_buttonText.hasMatch(t)) return t;
  }
  return '';
}

/// Strategy 1: product cards found through product links (e.g. /Product/123/...).
final RegExp _shownAgain = RegExp(
  r'^(sm|md|lg|xl|2xl):(block|flex|grid|inline|inline-block|inline-flex|table|contents)$|^d-(sm|md|lg|xl)-',
);

/// True when [x] itself is hidden (see [_hiddenFromVisitors]).
bool _hiddenHere(dom.Element x) {
  final at = x.attributes;
  if (at['aria-hidden'] == 'true' || at.containsKey('hidden')) return true;
  final style = (at['style'] ?? '').replaceAll(' ', '').toLowerCase();
  if (style.contains('display:none')) return true;
  final cls = (at['class'] ?? '').split(RegExp(r'\s+'));
  return (cls.contains('hidden') ||
          cls.contains('d-none') ||
          cls.contains('sr-only')) &&
      !cls.any(_shownAgain.hasMatch);
}

/// True when no visitor can see [e]: it or a parent is aria-hidden, has the `hidden`
/// attribute, is styled display:none, or carries a "hidden" class that no screen size
/// shows again. Sigma hides a fake product card like this as a scraper trap.
bool _hiddenFromVisitors(dom.Element e) {
  for (dom.Element? x = e; x != null; x = x.parent) {
    if (_hiddenHere(x)) return true;
  }
  return false;
}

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
    if (!productLink.hasMatch(href) || _hiddenFromVisitors(a)) continue;
    final url = Uri.parse(pageUrl).resolve(href).toString();
    if (!seen.add(url)) continue;
    dom.Element card = a;
    for (var i = 0; i < 6; i++) {
      final p = card.parent;
      if (p == null || _linkCount(p, productLink) > 1) break;
      card = p;
    }
    final soon = isComingSoon(card);
    final price = _cardPrice(card);
    if (price == null && !soon) continue;
    final title = _titleFor(a, card);
    if (title.isEmpty) continue;
    final cat = Classifier.category(title) ?? fallback;
    if (cat == null) continue;
    if (soon) {
      out.add(
        _soonListing(
          feed: feed,
          store: store,
          title: title,
          url: url,
          category: cat,
          imageUrl: _imgOf(card, pageUrl),
        ),
      );
      continue;
    }
    out.add(
      Listing(
        feed: feed,
        store: store,
        title: title,
        url: url,
        category: cat,
        price: price!,
        inStock: !isOutOfStock(card),
        stockKnown: stockStated(card),
        imageUrl: _imgOf(card, pageUrl),
        oldPrice: _oldPrice(card, price),
      ),
    );
  }
  return out;
}

/// Announced products found by their "Coming soon" label, for pages where Strategy 2
/// (which starts from prices) cannot see them because they show no price.
List<Listing> _soonByLabel(
  dom.Document doc, {
  required String pageUrl,
  required String feed,
  required String store,
  String? fallback,
}) {
  final out = <Listing>[], seen = <String>{};
  final base = Uri.parse(pageUrl);
  for (final e in doc.querySelectorAll('*')) {
    final own = e.nodes.whereType<dom.Text>().map((x) => x.data).join(' ');
    if (own.length > 60 || !_soonRe.hasMatch(own) || _hiddenFromVisitors(e)) {
      continue;
    }
    dom.Element? card = e;
    for (var i = 0; i < 6 && card != null; i++, card = card.parent) {
      final links = {
        for (final a in card.querySelectorAll('a[href]'))
          if (!(a.attributes['href'] ?? '').startsWith('#') &&
              !_actionLink.hasMatch(a.attributes['href'] ?? ''))
            a.attributes['href']!,
      };
      if (links.length > 1) break; // several products: a banner, not a card
      if (links.isEmpty || card.querySelector('img') == null) continue;
      final a = card
          .querySelectorAll('a[href]')
          .firstWhere((a) => a.attributes['href'] == links.first);
      final title = _ws(_titleFor(a, card).replaceAll(_soonRe, ' '));
      final cat = Classifier.category(title) ?? fallback;
      final url = base.resolve(links.first).toString();
      if (title.length >= 8 && cat != null && seen.add(url)) {
        out.add(
          _soonListing(
            feed: feed,
            store: store,
            title: title,
            url: url,
            category: cat,
            imageUrl: _imgOf(card, pageUrl),
          ),
        );
      }
      break;
    }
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
    // A "Save EGP X" banner counted as a second price split 2B's cards in two.
    if (_isPriceNode(e) &&
        !_isOld(e) &&
        !_isDiscount(e) &&
        !_hiddenFromVisitors(e)) {
      priceNodes.add(e);
    }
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
      cands.add(
        cardText(x),
      ); // not .text: skips <style> inside links (see _titleFor)
    }
    final cleaned = cands
        .map((c) => _ws(_noPrices(c)))
        .where((c) => !_buttonText.hasMatch(c))
        // Up to 320: Raya's full spec titles run past 200 and those cards were lost.
        .where((c) => c.length >= 8 && c.length <= 320)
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
      // The first real link, not the first <a>: 2B's cards open with a "#" wishlist
      // button, every product got the page URL and the store collapsed to 1 item.
      for (final a in card.querySelectorAll('a[href]')) {
        final h = a.attributes['href'] ?? '';
        if (h.isEmpty || h.startsWith('#') || h.startsWith('javascript'))
          continue;
        if (_actionLink.hasMatch(h)) continue;
        url = Uri.parse(pageUrl).resolve(h).toString();
        break;
      }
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
        stockKnown: stockStated(card),
        imageUrl: _photoFor(card, url, pageUrl),
        oldPrice: _oldPrice(card, price),
      ),
    );
  }
  return out;
}

/// The crossed-out "was" price inside a product card, if there is one.
double? _oldPrice(dom.Element card, double price) {
  for (final e in card.querySelectorAll(
    'del,s,strike,[class*=old],[class*=was],[class*=compare],[class*=regular],[class*=line-through]',
  )) {
    // cardText: `.text` glues "was" + "EGP 80,899" into "wasEGP" and the price is missed.
    final v = parsePrice(cardText(e));
    if (v != null && v > price && v < price * 5) return v;
  }
  return null;
}

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is! String) return null;
  final s = latinDigits(v).trim();
  // Machine data: a dot is always the decimal point. "17450,00" uses a decimal comma.
  if (!s.contains('.') && RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
    return double.tryParse(s.replaceFirst(',', '.'));
  }
  return double.tryParse(s.replaceAll(',', '')) ?? parsePrice(s);
}

/// True when a JSON price names a currency other than the Egyptian pound.
bool _foreign(Map m) {
  var c =
      m['priceCurrency'] ??
      m['currency_code'] ??
      m['currencyCode'] ??
      m['currency'];
  if (c is Map) c = c['code'];
  return c is String &&
      RegExp(r'^[A-Za-z]{3}$').hasMatch(c) &&
      c.toUpperCase() != 'EGP';
}

/// The offer to show from a schema.org "offers" value: cheapest one in stock, in EGP.
({double price, bool inStock, bool stated})? _bestOffer(dynamic o) {
  ({double price, bool inStock, bool stated})? best;
  for (final x in o is List ? o : [o]) {
    if (x is! Map || _foreign(x)) continue;
    final spec = x['priceSpecification'];
    if (spec is Map && _foreign(spec)) continue;
    final p =
        _num(x['price']) ??
        _num(x['lowPrice']) ??
        (spec is Map ? _num(spec['price']) : null);
    if (p == null) continue;
    final av = x['availability']?.toString() ?? '';
    final got = (
      price: p,
      inStock: !_schemaOos.hasMatch(av) && !_schemaSoon.hasMatch(av),
      stated: av.isNotEmpty,
    );
    if (best == null ||
        (got.inStock && !best.inStock) ||
        (got.inStock == best.inStock && got.price < best.price)) {
      best = got;
    }
  }
  return best;
}

/// True when a schema.org "offers" value only promises the item (PreOrder, BackOrder).
bool _offersSoon(dynamic o) => (o is List ? o : [o]).any(
  (x) => x is Map && _schemaSoon.hasMatch('${x['availability'] ?? ''}'),
);

/// Scraper traps: Sigma puts a fake product with a made-up "47% off" under "decoy"
/// (seen 2026-12-20). Anything under such a key, or flagged like this, is skipped.
final RegExp _trapKey = RegExp(
  r'^(decoy|honeypot|honey_pot|trap|bait)s?$',
  caseSensitive: false,
);
bool _isTrap(Map n) => n.entries.any(
  (e) =>
      e.value == true &&
      RegExp(
        r'^(is_?)?(decoy|honeypot|trap)$',
        caseSensitive: false,
      ).hasMatch('${e.key}'),
);

void _walk(dynamic n, void Function(Map<String, dynamic>) f) {
  if (n is Map) {
    if (_isTrap(n)) return;
    f(Map<String, dynamic>.from(n));
    for (final e in n.entries) {
      if (_trapKey.hasMatch('${e.key}')) continue;
      _walk(e.value, f);
    }
  } else if (n is List) {
    for (final v in n) {
      _walk(v, f);
    }
  }
}

/// Strategy 3: JSON-LD (schema.org Product/Offer) and embedded JSON (e.g. Next.js __NEXT_DATA__).
/// JSON values streamed by a Next.js App Router page: `self.__next_f.push([1, "..."])`
/// scripts carry text made of `<id>:<json>` lines (B.TECH's products live only there).
List<dynamic> _nextFlight(dom.Document doc) {
  final text = StringBuffer();
  final push = RegExp(r'self\.__next_f\.push\((\[[\s\S]*\])\)\s*;?\s*$');
  for (final s in doc.querySelectorAll('script')) {
    final m = push.firstMatch(s.text.trim());
    if (m == null) continue;
    try {
      final a = jsonDecode(m[1]!);
      if (a is List && a.length > 1 && a[0] == 1 && a[1] is String) {
        text.write(a[1]);
      }
    } catch (_) {}
  }
  final out = <dynamic>[];
  for (final line in text.toString().split('\n')) {
    final i = line.indexOf(':');
    if (i < 1 || i + 1 >= line.length) continue;
    final body = line.substring(i + 1);
    if (!body.startsWith('[') && !body.startsWith('{')) continue;
    try {
      out.add(jsonDecode(body));
    } catch (_) {}
  }
  return out;
}

/// Every JSON block on the page: JSON-LD, __NEXT_DATA__ and the streamed Next.js data.
List<dynamic> _pageJson(dom.Document doc) {
  final blobs = <dynamic>[];
  for (final s in doc.querySelectorAll('script')) {
    final type = s.attributes['type'] ?? '';
    final id = s.attributes['id'] ?? '';
    if (!type.contains('json') && id != '__NEXT_DATA__') continue;
    try {
      blobs.add(jsonDecode(s.text));
    } catch (_) {}
  }
  return blobs..addAll(_nextFlight(doc));
}

/// A price that is a number, a numeric string, or an object such as B.TECH's
/// `{final_price, base_price}` or Sigma's `{current, base}`: (selling, before).
(double?, double?) _jsonPrice(dynamic v) {
  if (v is Map) {
    if (_foreign(v)) return (null, null);
    final now = _num(
      v['final_price'] ??
          v['current'] ??
          v['special'] ??
          v['price'] ??
          v['amount'] ??
          v['value'],
    );
    final was = _num(
      v['base_price'] ?? v['base'] ?? v['regular'] ?? v['original'],
    );
    return (now, was != null && now != null && was > now ? was : null);
  }
  return (_num(v), null);
}

/// [template] like `/en/p/{slug}?offering_id={offer_id}`, filled from [m].
String? _fillItemUrl(String? template, Map<String, dynamic> m, String pageUrl) {
  if (template == null) return null;
  var missing = false;
  final path = template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (x) {
    final v = m[x[1]];
    if (v == null || '$v'.isEmpty) missing = true;
    return Uri.encodeComponent('$v');
  });
  return missing ? null : Uri.parse(pageUrl).resolve(path).toString();
}

List<Listing> extractJson(
  dom.Document doc, {
  required String pageUrl,
  required String feed,
  required String store,
  String? fallback,
  String pageTitle = '',
  String? itemUrl,
  String? imageBase,
}) {
  final out = <Listing>[];
  final seen = <String>{};
  void add(
    String name,
    double price,
    String? url,
    bool inStock, [
    String? image,
    double? oldPrice,
    bool stockKnown = false,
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
        // No link of its own: keep it apart with a fragment. The page URL alone
        // made the repository's store+URL dedupe collapse a whole page to one item.
        url: url ?? '$pageUrl#${Uri.encodeComponent(n)}',
        category: cat,
        price: price,
        inStock: inStock,
        stockKnown: stockKnown,
        imageUrl: image,
        oldPrice: oldPrice,
      ),
    );
  }

  void addSoon(String name, String? url, String? image) {
    final n = _ws(name);
    // No price to go by, so the name itself must be tech.
    final cat = Classifier.category(n);
    if (n.length < 3 || cat == null || !seen.add('$n|soon')) return;
    out.add(
      _soonListing(
        feed: feed,
        store: store,
        title: n,
        url: url ?? '$pageUrl#${Uri.encodeComponent(n)}',
        category: cat,
        imageUrl: image,
      ),
    );
  }

  for (final j in _pageJson(doc)) {
    _walk(j, (m) {
      final t = m['@type'];
      final isProduct = t == 'Product' || (t is List && t.contains('Product'));
      if (isProduct) {
        final o = _bestOffer(m['offers']);
        if ((o == null || !o.inStock) && _offersSoon(m['offers'])) {
          final link = m['url']?.toString() ?? '';
          addSoon(
            '${m['name'] ?? ''}',
            link.isEmpty ? null : Uri.parse(pageUrl).resolve(link).toString(),
            _jsonImage(m, pageUrl, imageBase),
          );
          return;
        }
        if (o != null) {
          final link = m['url']?.toString() ?? '';
          add(
            '${m['name'] ?? ''}',
            o.price,
            link.isEmpty ? null : Uri.parse(pageUrl).resolve(link).toString(),
            o.inStock,
            _jsonImage(m, pageUrl, imageBase),
            null,
            o.stated,
          );
        }
        return;
      }
      final name = m['name'] ?? m['title'] ?? m['label'] ?? m['displayName'];
      if (name is! String || _foreign(m)) return;
      var (price, was) = _jsonPrice(
        m['price'] ?? m['sellingPrice'] ?? m['salePrice'] ?? m['amount'],
      );
      if (m.containsKey('price') && _jsonSoon(m)) {
        final link = m['url'] ?? m['permalink'] ?? m['link'] ?? m['href'];
        addSoon(
          name,
          link is String && link.isNotEmpty && !link.startsWith('#')
              ? Uri.parse(pageUrl).resolve(link).toString()
              : _fillItemUrl(itemUrl, m, pageUrl),
          _jsonImage(m, pageUrl, imageBase),
        );
        return;
      }
      if (price == null) return;
      // A feed with both prices: the buyer pays the lower one.
      final sale = _num(
        m['salePrice'] ?? m['sale_price'] ?? m['special_price'],
      );
      if (sale != null && sale >= 5 && sale < price) {
        was ??= price;
        price = sale;
      }
      final link = m['url'] ?? m['permalink'] ?? m['link'] ?? m['href'];
      final url = link is String && link.isNotEmpty && !link.startsWith('#')
          ? Uri.parse(pageUrl).resolve(link).toString()
          : _fillItemUrl(itemUrl, m, pageUrl);
      add(
        name,
        price,
        url,
        _jsonInStock(m),
        _jsonImage(m, pageUrl, imageBase),
        was,
        _jsonStockStated(m),
      );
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
  String? itemUrl,
  String? imageBase,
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
    if (r.isNotEmpty) return _withPhotos(d, r, pageUrl);
  }
  final j = extractJson(
    d,
    pageUrl: pageUrl,
    feed: feed,
    store: store,
    fallback: fallback,
    itemUrl: itemUrl,
    imageBase: imageBase,
  );
  if (j.isNotEmpty) return j;
  final soon = _soonByLabel(
    d,
    pageUrl: pageUrl,
    feed: feed,
    store: store,
    fallback: fallback,
  );
  final announced = {for (final l in soon) l.url};
  final priced = extractByPriceNodes(
    d,
    pageUrl: pageUrl,
    feed: feed,
    store: store,
    fallback: fallback,
    storeFromHost: storeFromHost,
  );
  return _withPhotos(d, [
    for (final l in priced)
      if (!announced.contains(l.url)) l,
    ...soon,
  ], pageUrl);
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
    if (isComingSoon(r)) {
      out.add(
        _soonListing(
          feed: 'Amazon EG',
          store: 'Amazon EG',
          title: title,
          url: 'https://www.amazon.eg/dp/$asin',
          category: Classifier.category(title) ?? fallback ?? 'Electronics',
          imageUrl: r.querySelector('img.s-image')?.attributes['src'],
        ),
      );
      continue;
    }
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
        stockKnown: stockStated(r),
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

/// One product in the data Noon's page streams as JavaScript since December 2026:
/// `{offer_code:"...",sku:"N703...",name:"...",price:62870,sale_price:null,url:"..."...}`.
final RegExp _noonHit = RegExp(
  r'\{offer_code:"[^"]*"[\s\S]*?[,{]sku:"([^"]+)"[\s\S]*?[,{]name:("(?:[^"\\]|\\.)*")'
  r'[\s\S]*?[,{]price:(\d+(?:\.\d+)?),sale_price:(null|\d+(?:\.\d+)?),url:"([^"]*)"'
  r'(?:[^{}]*?image_key:"([^"]*)")?(?:[^{}]*?is_buyable:(!0|!1))?',
);

/// Noon.com Egypt search page: reads the product list embedded in __NEXT_DATA__,
/// or in the streamed data of the newer page.
/// The last look at every listing, fresh or saved: a clean name, a link without tracking
/// codes and the right category. Null when it is not something this app sells.
Listing? tidyListing(Listing l) {
  final title = l.store == 'Noon EG' ? noonName(l.title) : l.title;
  if (_buttonText.hasMatch(title)) return null;
  final cat = Classifier.settle(title, l.category);
  if (cat == null) return null;
  final url = l.url.contains('?') ? _noTracking(l.url) : l.url;
  return title == l.title && cat == l.category && url == l.url
      ? l
      : l.copyWith(title: title, category: cat, url: url);
}

/// Noon and Ubuy put a different code in the link on every visit, so one offer looked
/// like two.
String _noTracking(String url) => url
    .replaceAll(
      RegExp(r'(?<=[?&])(nav_ctx|pcl|utm\w*)=[^&#]*&?', caseSensitive: false),
      '',
    )
    .replaceFirst(RegExp(r'[?&]$'), '');

/// Noon's seller code changes too, but the page is the product.
String _samePage(Listing l) =>
    l.store == 'Noon EG' ? l.url.split('?').first : l.url;

/// Noon's card text runs on after the name: rating, review count, old price, rank and
/// delivery day. The name changed with every new review, so price history never stuck.
String noonName(String text) => _ws(text)
    .replaceFirst(
      RegExp(r'^((Best Seller|Sponsored|Ad|Deal|Official Distributor)\s+)+'),
      '',
    )
    .replaceFirst(
      RegExp(
        r'(?<!\b(usb|hdmi|bluetooth|gen|pcie|atx|version|v|wi-?fi|dp|displayport))\s[1-5]\.\d\s+\d[\d.,]*K?(?=$|\s+[A-Z0-9#]).*$',
        caseSensitive: true,
      ),
      '',
    )
    .replaceFirst(RegExp(r'(\s[\d,]{4,})?\s\d{1,2}% Off\b.*$'), '')
    .replaceFirst(
      RegExp(
        r'\s(Only \d+ left|Get it (by|in|today|tomorrow)|Lowest price in|#\d+ in|Selling out fast|Free Delivery)\b.*$',
      ),
      '',
    )
    .replaceFirst(RegExp(r'\s(LED|QLED|OLED|LCD) \| \d{2,3}"$'), '')
    .trim();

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
            stockKnown: _jsonStockStated(m),
            imageUrl: _jsonImage(m),
            oldPrice: (_num(m['price']) ?? 0) > price ? _num(m['price']) : null,
          ),
        );
      }
    });
  }
  if (out.isEmpty) {
    for (final sc in d.querySelectorAll('script')) {
      final text = sc.text;
      if (!text.contains('offer_code:')) continue;
      for (final m in _noonHit.allMatches(text)) {
        String name;
        try {
          name = _ws(jsonDecode(m[2]!) as String);
        } catch (_) {
          continue;
        }
        final full = double.parse(m[3]!), sale = double.tryParse(m[4]!);
        final price = sale != null && sale >= 5 && sale < full ? sale : full;
        final soon = saysComingSoon(name);
        if (!seen.add(m[1]!) || (price < 5 && !soon)) continue;
        out.add(
          Listing(
            feed: 'Noon EG',
            store: 'Noon EG',
            title: name,
            url: 'https://www.noon.com/egypt-en/${m[5]}/${m[1]}/p/',
            category: Classifier.category(name) ?? fallback ?? 'Electronics',
            price: soon ? 0 : price,
            inStock: !soon && m[7] != '!1',
            stockKnown: m[7] != null,
            comingSoon: soon,
            imageUrl: (m[6] ?? '').isEmpty
                ? null
                : 'https://f.nooncdn.com/p/${m[6]}.jpg',
            oldPrice: !soon && price < full ? full : null,
          ),
        );
      }
    }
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
String _unescape(String s) =>
    s.contains('&') ? hp.parseFragment(s).text ?? s : s;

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
  Sec('smartphone', 'Phones'),
];

/// Marketplaces show 20-odd results a search, so one word misses most phones: ask by brand.
const List<Sec> kPhoneSecs = [
  Sec('iphone', 'Phones'),
  Sec('samsung galaxy phone', 'Phones'),
  Sec('xiaomi redmi phone', 'Phones'),
  Sec('oppo realme phone', 'Phones'),
];

/// Every store the app reads. To add a store, add one line here.
/// search: optional site-search URL with {q}. product: optional regex for product links.
/// cats: category pages to read instead (path -> fallback section), for stores whose
/// menu is built by JavaScript so the home page shows no category links.
/// pages: how many pages of each search / category to read, using [pageParam]
/// (`page=2` by default; Magento uses `p=2`).
/// item: product link for JSON products that carry no URL, filled from their
/// fields, e.g. `/en/p/{slug}?offering_id={offer_id}`.
/// img: the image host for JSON products whose photo is a bare path (B.TECH).
/// js: the pages are empty without JavaScript, so go straight to the hidden browser.
class StoreCfg {
  final String name, home;
  final String? search, product, item, img;
  final Map<String, String?>? cats;
  final int pages;

  /// Pages to read of a 'Phones' category; [pages] when 0. Some shops show 12 a page.
  final int phonePages;
  final String pageParam;
  final bool js;
  const StoreCfg(
    this.name,
    this.home, {
    this.search,
    this.product,
    this.item,
    this.img,
    this.cats,
    this.pages = 1,
    this.phonePages = 0,
    this.pageParam = 'page',
    this.js = false,
  });

  /// The search page for [q]. A path needs %20 for a space; only a query string reads "+".
  String searchUrl(String q) {
    final s = search!, i = s.indexOf('{q}');
    return s.replaceAll(
      '{q}',
      s.substring(0, i).contains('?')
          ? Uri.encodeQueryComponent(q)
          : Uri.encodeComponent(q),
    );
  }

  /// [url] and its next pages, up to [pages].
  Iterable<String> paged(String url, [String? cat]) sync* {
    yield url;
    final sep = url.contains('?') ? '&' : '?';
    final last = cat == 'Phones' && phonePages > 0 ? phonePages : pages;
    for (var n = 2; n <= last; n++) {
      yield '$url$sep$pageParam=$n';
    }
  }
}

const List<StoreCfg> kStores = [
  // Next.js site (2026-12): no Shopify/Woo JSON and UUID category links, but its
  // search pages are server-rendered cards (17 a page).
  StoreCfg(
    'Sigma Computer',
    'https://sigma-computer.com',
    search: 'https://sigma-computer.com/en/search?q={q}',
    product: r'/en/item\?id=',
    item: '/en/item?id={slug}',
    pages: 3,
  ),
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
  // Magento. Search results load by JavaScript, but category pages are
  // server-rendered (40+ cards a page); paths from its sitemap (2026-12).
  StoreCfg(
    '2B',
    'https://2b.com.eg',
    search: 'https://2b.com.eg/en/catalogsearch/result/?q={q}',
    cats: {
      '/en/computers/laptops.html': 'Laptops',
      '/en/computers/desktops-all-in-ones.html': 'Prebuilt PCs',
      '/en/computers/component.html': null,
      '/en/computers/monitor-projector.html': 'Monitors',
      '/en/computers/storage.html': 'Storage',
      '/en/televisions/tvs.html': 'TVs',
      '/en/mobile-and-tablet/mobiles.html': 'Phones',
    },
    pages: 3,
    phonePages: 5,
    pageParam: 'p',
  ),
  // Next.js: products only exist in the page's streamed data (20 per category page,
  // `?page=` is ignored), so read several sub-categories. Slugs from its filters (2026-12).
  StoreCfg(
    'B.TECH',
    'https://btech.com/en',
    item: '/en/p/{slug}?offering_id={offer_id}',
    img: 'https://media.btech.com/catalogs/', // checked 2026-12-20 on a product page
    cats: {
      '/c/laptops': 'Laptops',
      '/c/pcs': 'Prebuilt PCs',
      '/c/monitors': 'Monitors',
      '/c/graphics-cards': 'GPU',
      '/c/processors': 'CPU',
      '/c/internal-storage': 'Storage',
      '/c/smart-tvs': 'TVs',
      '/c/laptop-pc': null,
      '/c/mobiles-tablets': 'Phones',
      '/c/mobiles-tablets/mobile-phones/smartphones': 'Phones',
    },
  ),
  StoreCfg(
    'Jumia EG',
    'https://www.jumia.com.eg',
    search: 'https://www.jumia.com.eg/catalog/?q={q}',
    product: r'\.html',
  ),
  // Nuxt: the home page links products, not categories, so name the categories
  // (20 server-rendered cards a page, `?page=2` works; checked 2026-12).
  StoreCfg(
    'Raya Shop',
    'https://www.rayashop.com',
    cats: {
      '/en/laptops-pcs': 'Laptops',
      '/en/monitors': 'Monitors',
      '/en/televisions-and-receivers': 'TVs',
      '/en/mobiles-and-tablets': 'Phones',
    },
    pages: 3,
    phonePages: 5,
  ),
  StoreCfg('Dream 2000', 'https://dream2000.com'),
  // More Egyptian stores. Each one is tried as Shopify, then WooCommerce, then normal HTML pages.
  // If one does not answer, the Sources tab shows why. You can also add stores inside the app.
  StoreCfg('Oscar Stores', 'https://www.oscarstores.com'),
  StoreCfg('Tradeline', 'https://www.tradelinestores.com'),
  StoreCfg('Dubai Phone', 'https://dubaiphone.net'),
  StoreCfg('Raneen', 'https://raneen.com'),
  // Magento. Plain requests get an empty 202 page (2026-12-22), a browser gets the
  // products. Category paths from its sitemap; it sells TVs and a few laptops.
  StoreCfg(
    'El Araby',
    'https://www.elarabygroup.com',
    search: 'https://www.elarabygroup.com/en/search/{q}',
    cats: {
      '/en/tvs-and-electronics/televisions': 'TVs',
      '/en/business-products/laptops-notebook-computers': 'Laptops',
    },
    pages: 2,
    pageParam: 'p',
    js: true,
  ),
  StoreCfg('Kimo Store', 'https://kimostore.net'),
  // PrestaShop. www.cairosales.com answers 403; its own links use the bare name, which
  // works (2026-12-22). Prices are in the category pages, 12 or so a page.
  StoreCfg(
    'Cairo Sales',
    'https://cairosales.com/en',
    cats: {
      '/tvs-screens/': 'TVs',
      '/computer-accessories/computer-monitors/': 'Monitors',
      '/gaming-accessories/gaming-monitors/': 'Monitors',
      '/computer-accessories/laptops-desktop-computers/': 'Laptops',
      '/computer-accessories/hard-drive/': 'Storage',
      '/mobiles-tablets/mobiles/': 'Phones',
    },
    pages: 3,
    phonePages: 2, // the pages after these are phones no longer sold
    pageParam: 'p',
  ),
  StoreCfg('Egypt Laptop', 'https://egyptlaptop.com'),
  StoreCfg(
    'Ubuy Egypt',
    'https://www.ubuy.com.eg',
    // Its robots.txt asks bots to stay out of /search/, so read the category pages,
    // which it allows. JavaScript fills them (2026-12-22).
    product: r'/en/product/',
    cats: {
      '/en/category/laptops-21457': 'Laptops',
      '/en/category/gaming-laptops-23062': 'Laptops',
      '/en/category/monitors-21458': 'Monitors',
      '/en/category/tower-computers-21487': 'Prebuilt PCs',
    },
    js: true,
  ),
  // Next.js. Its robots.txt closes the search but leaves the category pages open. Plain
  // requests from the app get a blank page, so the hidden browser reads them (2026-12-22).
  StoreCfg(
    'Carrefour Egypt',
    'https://www.carrefouregypt.com',
    product: r'/p/\d+',
    cats: {
      '/mafegy/en/c/NFEGY4070500': 'Laptops',
      '/mafegy/en/c/NFEGY4070600': 'Monitors',
      '/mafegy/en/c/NFEGY4080400': 'TVs',
      '/mafegy/en/c/NFEGY4070300':
          null, // drives, mixed with USB sticks and cards
    },
    js: true,
  ),
  StoreCfg(
    'Hankerz',
    'https://hankerz.com.eg',
  ), // moved from hankerz.com (dead) 2026-12; WooCommerce
  // Carry1st is read by Carry1stSource (shop.carry1st.com). A second 'Carry1st' entry
  // here shared its name, so the two overwrote each other's status and cache.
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

/// A shop section of phones, by its name or its address...
final RegExp _phoneShelf = RegExp(
  r'\b(mobiles?|smart[ -]?phones?|cell[ -]?phones?|mobile[ -]phones?|iphones?)\b|موبايل|هواتف',
  caseSensitive: false,
);

/// ...and not of their covers, chargers, or a banner that repeats other sections.
final RegExp _phoneBits = RegExp(
  r'case|cover|bumper|accessor|ear|head|charg|protect|cable|wallet|strap|power|holder|stand|lens|glass|skin|gaming|controller|tablet|watch|repair|app\b|offer|discount|carousel|best|new|pre-?order|test|جراب|اكسسوار|إكسسوار|شاحن|سماع',
  caseSensitive: false,
);

/// Shop sections that match [_wanted] by accident ("food-processors" has "processor",
/// "body-weight-scales" came along too). Crawling them spends the store's rate limit
/// on products that are dropped anyway.
final RegExp _offTopic = RegExp(
  r'food|kitchen|blender|juicer|fryer|\bscales?\b|\bhair|shaver|vacuum|cooker|microwave|refrigerator|fridge|washing',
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
  if (_phoneShelf.hasMatch(t) && !_phoneBits.hasMatch(t)) return 'Phones';
  if (RegExp(r'top.?up|pubg|free.?fire').hasMatch(t)) return 'Top-ups';
  return null;
}

Listing _withCat(Listing x, String cat) => x.copyWith(category: cat);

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
      r = [
        for (final x in parseNoon(doc, url, fallback: fb))
          x.copyWith(
            title: noonName(x.title),
            category: Classifier.category(noonName(x.title)),
          ),
      ];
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
            .map((x) => x.imageUrl != null ? x : x.copyWith(imageUrl: og))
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
        itemUrl: a['item'] as String?,
        imageBase: a['img'] as String?,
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

/// A variant title that names a configuration rather than a colour.
final RegExp _configRe = RegExp(
  r'\d\s?(gb|tb|w|hz|mm|inch)\b|\bi[3579]\b|ryzen|ultra \d',
  caseSensitive: false,
);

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
    final soon = _jsonSoon(p);
    if (!soon && (price == null || price < 5)) continue;
    final cat = force && fb != null
        ? _force(title, fb)
        : (Classifier.category('$title ${p['product_type'] ?? ''}') ?? fb);
    if (cat == null) continue;
    if (_foreign(p)) continue;
    final imgs = p['images'];
    String? img;
    if (imgs is List && imgs.isNotEmpty && imgs.first is Map)
      img = (imgs.first as Map)['src']?.toString();
    if (soon) {
      out.add(
        _soonListing(
          feed: store,
          store: store,
          title: title,
          url: '$base/products/${p['handle']}',
          category: cat,
          imageUrl: img,
        ).toJson(),
      );
      continue;
    }
    // One page, several configurations (8GB / 16GB, 50 / 100 EGP cards): each is its own
    // listing, so one size's price is never shown for another. Colours at one price are not split.
    final options = [
      if (vs is List)
        for (final v in vs)
          if (v is Map && (_num(v['price']) ?? 0) >= 5) v,
    ];
    // Without names there is nothing to tell them apart: the cheapest available one is used below.
    final named = options.every((v) => '${v['title'] ?? ''}'.trim().isNotEmpty);
    if (named &&
        options.length > 1 &&
        (options.map((v) => _num(v['price'])).toSet().length > 1 ||
            options.any((v) => _configRe.hasMatch('${v['title']}')))) {
      for (final v in options.take(20)) {
        final pr = _num(v['price'])!, was = _num(v['compare_at_price']);
        out.add(
          Listing(
            feed: store,
            store: store,
            title: _ws('$title - ${v['title']}'),
            url: '$base/products/${p['handle']}?variant=${v['id']}',
            category: cat,
            price: pr,
            inStock: v['available'] == true,
            imageUrl: img,
            oldPrice: was != null && was > pr ? was : null,
          ).toJson(),
        );
      }
      continue;
    }
    out.add(
      Listing(
        feed: store,
        store: store,
        title: title,
        url: '$base/products/${p['handle']}',
        category: cat,
        price: price!,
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
    final soon = _jsonSoon(p);
    if (title.length < 4 ||
        path.isEmpty ||
        (!soon && (price == null || price < 5)))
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
        price: soon ? 0 : price!,
        comingSoon: soon,
        inStock: !soon && p['available'] != false,
        stockKnown: p['available'] != null,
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
    if (text.contains('only full pc')) continue;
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
    final soon = isComingSoon(card);
    if (title.length < 4 ||
        href == null ||
        (!soon && (price == null || price < 5)))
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
        price: soon ? 0 : price!,
        comingSoon: soon,
        inStock: !soon && !isOutOfStock(card),
        stockKnown: stockStated(card),
        imageUrl: src == null || src.startsWith('data:')
            ? null
            : base.resolve(src).toString(),
        oldPrice: !soon && old != null && old > price! ? old : null,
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
    final soon = _jsonSoon(p);
    if (title.length < 4 ||
        url.isEmpty ||
        (!soon && (price == null || price < 5)))
      continue;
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
        price: soon ? 0 : price!,
        comingSoon: soon,
        inStock:
            !soon &&
            '${p['availability'] ?? ''}' != 'unavailable' &&
            !(p['available_for_order'] != null &&
                _no(p['available_for_order'])),
        stockKnown: p['availability'] != null,
        imageUrl: img,
        oldPrice: !soon && reg != null && reg > price! ? reg : null,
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
    final soon = _jsonSoon(p);
    if ((raw == null && !soon) || _foreign(prices)) continue;
    final price = soon ? 0.0 : raw! / math.pow(10, minor);
    if (price < 5 && !soon) continue;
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
        comingSoon: soon,
        inStock:
            !soon &&
            p['is_in_stock'] != false &&
            p['is_purchasable'] != false &&
            '${p['stock_status'] ?? ''}' != 'outofstock',
        stockKnown: p['is_in_stock'] != null || p['stock_status'] != null,
        imageUrl: img,
        oldPrice: !soon && was != null && was > price ? was : null,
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

  /// Why it gave no prices: timeout | address | certificate | blocked | busy | site |
  /// nomatch ('' = it did). The Sources screen shows this in the user's language.
  String why = '';
  int ms = 0, requests = 0, retries = 0, failures = 0; // how the fetch went
  int hidden = 0; // out-of-stock items dropped
  int http = 0; // last HTTP status the store answered with
  SourceStatus(this.name);
}

class Ctx {
  final PageFetcher http;
  final PageFetcher web;
  String head = '';
  bool _noWeb = false; // stop using the WebView once it found nothing
  bool get _webDead {
    final h = http;
    return _noWeb || (h is HttpFetcher && h.unreachable);
  }

  int _webMisses = 0; // browser pages in a row that gave nothing
  String webWhy = ''; // why the browser could not read the last page
  bool stop = false; // set when the store timed out: drop its remaining work
  final List<Listing> got =
      []; // everything parsed so far (kept if the store times out)
  Ctx(this.http, this.web);

  void _head(String b) => head =
      '${b.length} chars, title \"${_ws(RegExp(r'<title[^>]*>([^<]*)', caseSensitive: false).firstMatch(b)?[1] ?? '')}\"';

  /// JSON endpoints: plain HTTP first, then the WebView if the site blocks plain requests.
  Future<String?> text(String url) async {
    final h = http;
    // Asked for like a script's fetch(), not a page visit: Cloudflare answers a busy
    // store's JSON with 429 (we back off and retry) instead of a hard 403.
    final b = h is HttpFetcher
        ? await h.get(url, accept: 'application/json')
        : await h.get(url);
    if (b != null || _webDead || stop || (h is HttpFetcher && h.status == 404))
      return b;
    final w = await web.get(url, skip: () => _webDead || stop);
    if (w == null) _noWeb = true;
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
    if (w == null || looksBlocked(w)) {
      if (!_webDead && !stop) webWhy = w == null ? 'timeout' : 'blocked';
      _webMiss(dead: w != null);
      return [];
    }
    _head(w);
    final r = await parse(w, sp);
    if (r.isEmpty) {
      _webMiss();
    } else {
      _webMisses = 0;
    }
    return r;
  }

  /// One search with no results (a store without gift cards) says nothing about the
  /// next one. Two misses before anything was read, or a bot check, end it.
  void _webMiss({bool dead = false}) {
    if (dead || (++_webMisses >= 2 && got.isEmpty) || _webMisses >= 4) {
      _noWeb = true;
    }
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
    String? exclude,
    int max = 14,
  }) => compute(discoverJob, {
    'html': body,
    'url': url,
    'pattern': pattern,
    'exclude': exclude,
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
  // shopify | woo | html, remembered after the first fetch
  late String _platform = cfg.js ? 'html' : '';

  @override
  String get name => cfg.name;
  @override
  bool get fast => _platform == 'shopify' || _platform == 'woo';

  Future<List<Listing>> _job(
    Ctx c,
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
    final r = [
      for (final m in raw) Listing.fromJson(Map<String, dynamic>.from(m)),
    ];
    // Kept in Ctx.got like HTML pages: a store cut off by the time limit keeps what
    // it already read instead of losing every collection (Compumarts did).
    c.got.addAll(r);
    return r;
  }

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    if (cfg.js)
      return _html(c); // nothing to probe: only the browser gets pages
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
        out.addAll(await _job(c, 'opencart', b, fb: s.cat, force: s.force));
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
      out.addAll(await _job(c, 'presta', first, fb: s.cat, force: s.force));
      final pages =
          int.tryParse(
            RegExp(r'"pages_count"\s*:\s*(\d+)').firstMatch(first)?[1] ?? '',
          ) ??
          1;
      await Future.wait([
        for (var p = 2; p <= math.min(3, pages); p++)
          c.json(_prestaUrl(s.q, page: p)).then((b) async {
            if (b != null) {
              out.addAll(await _job(c, 'presta', b, fb: s.cat, force: s.force));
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
      if (!_wanted.hasMatch(text) || _offTopic.hasMatch(text)) continue;
      final n = col['products_count'];
      if (n is int && n == 0) continue;
      picks.add(MapEntry('${col['handle']}', catFromText(text)));
      if (picks.length >= 18) break;
    }
    if (picks.isEmpty)
      picks.add(
        const MapEntry('', null),
      ); // no matching collections: read the whole catalog
    picks.addAll(await _phoneShelves(c, cols));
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
            c,
            'shopify',
            b,
            fb: p.value,
            force: p.value == 'Laptops' || p.value == 'Prebuilt PCs',
          ),
        );
        if (RegExp('"handle"').allMatches(b).length < 240) break;
      }
    }

    // Not all 18 at once: Shopify answers a burst like that with 429 for minutes.
    // Shopify's limit covers all its shops together: HttpFetcher shares slots between
    // them, taken for each network call only, so a store we are waiting on never
    // holds a slot while it sleeps.
    await _pooled(picks, 4, grab);
    return out;
  }

  /// The shop's biggest phone collections. Shops with one section per model (Tradeline)
  /// have hundreds, so the second page of the list is read too when the first is full.
  Future<List<MapEntry<String, String?>>> _phoneShelves(
    Ctx c,
    List<dynamic> first,
  ) async {
    final cols = [...first];
    if (first.length >= 250) {
      final b = await c.text('${cfg.home}/collections.json?limit=250&page=2');
      try {
        final more = (jsonDecode(b!) as Map)['collections'];
        if (more is List) cols.addAll(more);
      } catch (_) {} // the first page is enough
    }
    final found = <(String, int)>[];
    for (final col in cols) {
      if (col is! Map) continue;
      final handle = '${col['handle']}', title = '${col['title']}';
      final text = '$title ${handle.replaceAll('-', ' ')}';
      if (!_phoneShelf.hasMatch(text) || _phoneBits.hasMatch(text)) continue;
      final n = col['products_count'];
      if (n is int && n > 0) found.add((handle, n));
    }
    found.sort((a, b) => b.$2.compareTo(a.$2));
    // One big shelf holds everything; otherwise take the model sections.
    final take = found.isNotEmpty && found.first.$2 >= 200 ? 1 : 8;
    return [for (final f in found.take(take)) MapEntry(f.$1, 'Phones')];
  }

  Future<List<Listing>?> _woo(Ctx c) async {
    final first = await c.text(
      '${cfg.home}/wp-json/wc/store/v1/products?per_page=1',
    );
    if (first == null || !first.trimLeft().startsWith('[')) return null;
    final out = <Listing>[];
    // Two searches at a time: WooCommerce hosts rate-limit bursts (Hankerz
    // answered 429 to ~20 parallel searches).
    await _pooled<Sec, void>(kSecs, 2, (s) async {
      final b = await c.text(
        '${cfg.home}/wp-json/wc/store/v1/products?per_page=60&search=${Uri.encodeQueryComponent(s.q)}',
      );
      if (b != null) {
        out.addAll(await _job(c, 'woo', b, fb: s.cat, force: s.force));
      }
    });
    return out;
  }

  Future<List<Listing>> _html(Ctx c) async {
    final pages = <MapEntry<String, String?>>[];
    if (cfg.cats != null) {
      for (final e in cfg.cats!.entries) {
        for (final u in cfg.paged('${cfg.home}${e.key}', e.value)) {
          pages.add(MapEntry(u, e.value));
        }
      }
    } else if (cfg.search != null) {
      for (final s in [...kSecs, if (cfg.name == 'Jumia EG') ...kPhoneSecs]) {
        final u = cfg.searchUrl(s.q);
        for (final p in cfg.paged(u)) {
          pages.add(MapEntry(p, s.cat));
        }
      }
    } else {
      final hb = await c.html(cfg.home);
      if (hb == null) return [];
      for (final p in await c.discoverPairs(
        hb,
        cfg.home,
        _wanted.pattern,
        exclude: _offTopic.pattern,
        max: 14,
      )) {
        pages.add(MapEntry(p[0], catFromText('${p[0]} ${p[1]}')));
      }
      // Looked for on their own, so phones never push a parts page off the list.
      final have = {for (final p in pages) p.key};
      for (final p in await c.discoverPairs(
        hb,
        cfg.home,
        _phoneShelf.pattern,
        exclude: _phoneBits.pattern,
        max: 3,
      )) {
        if (have.add(p[0])) pages.add(MapEntry(p[0], 'Phones'));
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
          'item': cfg.item,
          'img': cfg.img,
          'fallback': p.value,
          'force': p.value == 'Laptops' || p.value == 'Prebuilt PCs',
        }, js: cfg.js);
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
      if (b != null && b.contains('"resources"')) return _job(c, 'suggest', b);
      if (_platform == 'shopify') return [];
    }
    if (_platform == 'woo' || _platform == '') {
      final b = await c.text(
        '${cfg.home}/wp-json/wc/store/v1/products?search=$e&per_page=20',
      );
      if (b != null && b.trimLeft().startsWith('[')) return _job(c, 'woo', b);
    }
    if (_platform == 'presta' || _platform == '') {
      final b = await c.json(_prestaUrl(q));
      if (b != null &&
          b.trimLeft().startsWith('{') &&
          b.contains('"products"')) {
        return _job(c, 'presta', b);
      }
    }
    if (_platform == 'opencart' || (_platform == '' && cfg.search == null)) {
      final b = await c.html(_ocUrl(q));
      if (b != null && b.contains('product-thumb')) {
        return _job(c, 'opencart', b);
      }
    }
    if (cfg.search != null) {
      return c.scrape(cfg.searchUrl(q), {
        'kind': 'smart',
        'feed': cfg.name,
        'store': cfg.name,
        'link': cfg.product,
        'item': cfg.item,
        'img': cfg.img,
        'fallback': 'Electronics',
      }, js: cfg.js);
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

/// Egypt Game Store's product feed (the one its own website reads) -> listings.
/// [kind] is `product` or `card`; it is also the path of the item's page.
List<Listing> parseEgs(List<dynamic> items, String kind, String? fallback) {
  final today = DateTime.now().toIso8601String().substring(0, 10);
  final out = <Listing>[];
  for (final p in items) {
    if (p is! Map) continue;
    final title = _ws('${p['name'] ?? ''}'), full = _num(p['price']);
    final cat = fallback == 'Laptops'
        ? _force(title, 'Laptops')
        : Classifier.category(title) ?? fallback;
    if (title.length < 3 || cat == null) continue;
    final url = 'https://egyptgamestore.com/$kind/${p['id']}';
    final img = (p['main_image'] ?? p['img'])?.toString();
    if (_jsonSoon(p)) {
      out.add(
        _soonListing(
          feed: 'Egypt Game Store',
          store: 'Egypt Game Store',
          title: title,
          url: url,
          category: cat,
          imageUrl: img,
        ),
      );
      continue;
    }
    if (full == null || full < 5) continue;
    // The lower price only counts between its two dates.
    final cut = _num(p['price_after_discount']);
    final from = '${p['date_start'] ?? ''}', to = '${p['date_end'] ?? ''}';
    final onSale =
        cut != null &&
        cut >= 5 &&
        cut < full &&
        (from.isEmpty || from == 'null' || from.compareTo(today) <= 0) &&
        (to.isEmpty || to == 'null' || to.compareTo(today) >= 0);
    out.add(
      Listing(
        feed: 'Egypt Game Store',
        store: 'Egypt Game Store',
        title: title,
        url: url,
        category: cat,
        price: onSale ? cut : full,
        // The feed was asked for in-stock items only. A count of 0 means "ordered from
        // abroad" for laptops and "code, no count" for cards: listed, not confirmed.
        stockKnown: (_num(p['stock']) ?? 0) > 0,
        imageUrl: img,
        oldPrice: onSale ? full : null,
      ),
    );
  }
  return out;
}

/// Egypt Game Store: read from its own product feed. Its pages are an empty shell
/// without JavaScript, so the WebView is only the backup if the feed ever goes away.
class EgyptGameStoreSource extends LiveSource {
  static const _api = 'https://api.egyptgamestore.com/api';

  /// Category ids from the feed (2026-12-22): parts, laptops, bundles.
  static const _products = <int, String>{
    52: 'CPU', 54: 'Motherboard', 55: 'GPU', 56: 'Case', 57: 'RAM', //
    58: 'PSU', 79: 'Storage', 80: 'Monitors', 83: 'Cooler', 81: 'Prebuilt PCs',
    59: 'Laptops', 60: 'Laptops', 61: 'Laptops', 62: 'Laptops', 73: 'Laptops',
    78: 'Laptops',
  };

  /// Gift cards and top-ups: (category, region). Region 2 = USA, 12 = global.
  static const _cards = <(int, int, String)>[
    (1, 2, 'Gift cards'), (20, 2, 'Gift cards'), (7, 2, 'Gift cards'), //
    (28, 2, 'Gift cards'), (17, 2, 'Gift cards'), (17, 12, 'Gift cards'),
    (49, 2, 'Gift cards'), (10, 2, 'Gift cards'), (32, 12, 'Top-ups'),
    (15, 12, 'Top-ups'), (33, 12, 'Top-ups'), (19, 12, 'Top-ups'),
    (74, 12, 'Top-ups'),
  ];

  static List<dynamic> _items(String? body, String key) {
    try {
      final d = (jsonDecode(body!) as Map)['data'] as Map;
      final v = d[key];
      return (v is Map ? v[key] : v) as List;
    } catch (_) {
      return const [];
    }
  }

  @override
  String get name => 'Egypt Game Store';
  static const seeds = <String>[
    'https://egyptgamestore.com/',
    'https://egyptgamestore.com/card',
  ];

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    final feed = [
      for (final e in _products.entries)
        (
          '$_api/products/category?category_id=${e.key}&instock=true&per_page=50&page=1',
          'product',
          e.value,
        ),
      for (final (cat, region, name) in _cards)
        (
          '$_api/cards/category?category_id=$cat&country_id=$region&per_page=50&page=1',
          'card',
          name,
        ),
    ];
    final got = await _pooled(feed, 4, (f) async {
      final r = parseEgs(_items(await c.json(f.$1), '${f.$2}s'), f.$2, f.$3);
      c.got.addAll(r);
      return r;
    });
    final all = got.expand((e) => e).toList();
    return all.isNotEmpty ? all : _site(c);
  }

  @override
  Future<List<Listing>> search(Ctx c, String q) async {
    final b = await c.json(
      '$_api/products/search?search=${Uri.encodeQueryComponent(q)}',
    );
    return [
      // Search also lists sold-out hardware, and only the count tells them apart.
      for (final l in parseEgs(_items(b, 'products'), 'product', 'Electronics'))
        if (l.stockKnown || l.comingSoon) l,
      ...parseEgs(_items(b, 'cards'), 'card', 'Gift cards'),
    ];
  }

  Future<List<Listing>> _site(Ctx c) async {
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

// Price Engine (price-engine.com) was removed 2026-12: its search API requires a
// Cloudflare Turnstile token (a human check), so it cannot be read automatically.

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
    const secs = [...kSecs, ...kPhoneSecs];
    final res = await _pooled<Sec, List<Listing>>(secs, 4, (s) async {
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
  // Read in the hidden browser: Noon leaves the app's plain requests hanging until
  // they time out, which used to burn the store's whole 90 seconds (2026-12-22).
  @override
  String get name => 'Noon EG';

  Map<String, dynamic> _spec(String cat, bool force) => {
    'kind': 'noon',
    'feed': name,
    'store': 'Noon EG',
    'fallback': cat,
    'force': force,
  };

  @override
  Future<List<Listing>> fetch(Ctx c) async {
    const secs = [...kSecs, ...kPhoneSecs];
    final res = await _pooled<Sec, List<Listing>>(secs, 4, (s) async {
      final url =
          'https://www.noon.com/egypt-en/search/?q=${Uri.encodeQueryComponent(s.q)}';
      return c.scrape(url, _spec(s.cat, s.force), js: true);
    });
    return res.expand((e) => e).toList();
  }

  @override
  Future<List<Listing>> search(Ctx c, String q) async => (await c.scrape(
    'https://www.noon.com/egypt-en/search/?q=${Uri.encodeQueryComponent(q)}',
    _spec('Electronics', false),
    js: true,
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

  /// Adds a store by its website. Returns the translation key of the problem, or
  /// null when it was added.
  Future<String?> addStore(String name, String url) async {
    final n = name.trim();
    final home = normalizeStoreUrl(url);
    if (n.isEmpty) return 'store_need_name';
    if (home == null) return 'store_bad_url';
    String host(String url) =>
        Uri.parse(url).host.toLowerCase().replaceFirst('www.', '');
    // The same website under another name would list every offer twice.
    if (sources.any(
      (s) =>
          s.name.toLowerCase() == n.toLowerCase() ||
          (s is StoreSource && host(s.cfg.home) == host(home)),
    )) {
      return 'store_exists';
    }
    _custom[n] = StoreSource(StoreCfg(n, home));
    await _saveCustom();
    return null;
  }

  Future<void> removeStore(String name) async {
    _custom.remove(name);
    _merged?.remove(name); // a running sync must not bring it back
    _cacheTimes.remove(name);
    await _saveCustom();
    try {
      // Otherwise a new store added under the same name starts with the old one's prices.
      final p = await SharedPreferences.getInstance();
      await p.remove('cache_v3_$name');
      await p.setStringList('cache_stores_v3', [
        for (final n in p.getStringList('cache_stores_v3') ?? const <String>[])
          if (n != name) n,
      ]);
    } catch (_) {}
  }

  static const _cacheTtl = Duration(hours: 72); // older store data is discarded
  // A store still crawling after this keeps what it parsed and frees its slot.
  static const _storeCap = Duration(seconds: 90);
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
        try {
          final raw = p.getString('cache_v3_$n');
          if (raw == null) continue;
          final m = await compute(_decodeStore, raw);
          final at = m is Map ? DateTime.tryParse('${m['at']}') : null;
          if (at == null || DateTime.now().difference(at) > _cacheTtl) continue;
          final oldest = DateTime.now()
              .subtract(_cacheTtl)
              .millisecondsSinceEpoch;
          _cacheTimes[n] = at;
          out[n] =
              [
                    for (final j in (m as Map)['items'] as List)
                      Listing.fromJson(Map<String, dynamic>.from(j as Map)),
                  ]
                  // sold out since, or carried over from a sync that is now too old
                  .where((l) => l.shown && (l.at ?? oldest) >= oldest)
                  .toList();
          // Saved by an older version, or carried over since: today's rules apply.
          out[n] = _dedupe(out[n]!);
        } catch (e) {
          // One damaged entry must not throw away every other store's prices.
          debugPrint('cache of $n ignored: $e');
        }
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
        .map(tidyListing)
        .nonNulls
        .where(
          (l) =>
              (l.comingSoon || l.price >= 5) &&
              Classifier.trusted(
                l.title,
                l.category,
                l.comingSoon ? double.infinity : l.price,
              ) &&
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
    final names = {for (final s in sources) s.name};
    // Cached offers stay visible while a store is blocked, but a store that was
    // removed from the app must not keep old offers in the catalog forever.
    final merged = _merged = Map<String, List<Listing>>.from(cache)
      ..removeWhere((k, _) => !names.contains(k));
    List<Listing> everything() =>
        merged.values.expand((e) => e).where((l) => l.shown).toList();

    final gate = Pool(
      6,
    ); // at most 6 stores at once: steadier, kinder to the phone and the stores
    await Future.wait(
      sources.map(
        (s) => gate.run<void>(() async {
          final cached = cache[s.name];
          final age = _cacheTimes[s.name];
          if (!force &&
              cached != null &&
              cached.isNotEmpty &&
              age != null &&
              DateTime.now().difference(age) < _freshFor) {
            onStatus(
              SourceStatus(s.name)
                ..state = 'ok'
                ..count = cached.length
                ..updated = age
                ..note = 'Updated a moment ago, skipped.',
            );
            return;
          }
          final got = await _refreshOne(s, cached, onStatus);
          if (got != null && sources.contains(s)) {
            merged[s.name] = got;
            onPartial?.call(everything());
          }
        }),
      ),
    );
    _merged = null;
    try {
      await (await SharedPreferences.getInstance()).remove(
        'listings_v2',
      ); // old single-blob cache
    } catch (_) {}
    return everything();
  }

  /// The running full sync's per-store offers, so a single-store refresh that
  /// lands mid-sync is not overwritten by the sync's older copy.
  Map<String, List<Listing>>? _merged;

  /// Every fetch of a store takes a number when it starts. The newest one to land is kept
  /// here, so a slow older fetch that lands after it can be told apart and dropped.
  int _turn = 0;
  final Map<String, (int, SourceStatus)> _landed = {};

  /// Refreshes one store on demand (the ↻ on its Sources card).
  /// Returns its new offers, or null when it gave none (its cache stays).
  Future<List<Listing>?> refreshStore(
    String name,
    void Function(SourceStatus) onStatus,
  ) async {
    final s = sources.where((s) => s.name == name).firstOrNull;
    if (s == null) return null;
    final got = await _refreshOne(s, (await _cacheMap())[name], onStatus);
    if (got != null) _merged?[name] = got;
    return got;
  }

  /// Fetches one store and saves its cache right away, so a sync that is cut
  /// short (app closed, another store hanging) never loses what already arrived.
  /// Returns null when the store gave nothing and [cached] should stay.
  Future<List<Listing>?> _refreshOne(
    LiveSource s,
    List<Listing>? cached,
    void Function(SourceStatus) onStatus,
  ) async {
    final st = SourceStatus(s.name)..state = 'running';
    onStatus(st);
    final turn = ++_turn;
    // Prices carry the time the fetch began: that is the oldest they can be.
    final began = DateTime.now().millisecondsSinceEpoch;
    final clock = Stopwatch()..start();
    final h = HttpFetcher();
    final c = Ctx(h, WebFetchService.instance);
    List<Listing>? out;
    try {
      var timedOut = false;
      List<Listing> found;
      try {
        found = await s.fetch(c).timeout(_storeCap);
      } on TimeoutException {
        c.stop = true;
        timedOut = true;
        found = List.of(c.got);
      }
      // A fetch that started later has already landed: its prices are newer than these.
      if (_landed[s.name] case (final last, final newer) when last > turn) {
        onStatus(newer);
        return null;
      }
      final unique = [for (final l in _dedupe(found)) l.copyWith(at: began)];
      final shown = unique.where((l) => l.shown).toList();
      int forSale(List<Listing> ls) => ls.where((l) => l.sellable).length;
      st
        ..hidden = unique.length - shown.length
        ..http = h.status;
      if (unique.isEmpty) {
        st
          ..state = 'no data'
          // Nothing readable came back: say what stopped it. Pages that did open but
          // held no products we list are "no match".
          ..why = h.pages > 0 && c.webWhy.isEmpty
              ? 'nomatch'
              : c.webWhy.isNotEmpty
              ? c.webWhy
              : h.why.isNotEmpty
              ? h.why
              : timedOut
              ? 'timeout'
              : 'nomatch'
          ..count = forSale(cached ?? const [])
          ..note =
              'Found 0 items (showing cached prices). HTTP ${h.status}. Last page: ${c.head}';
      } else {
        // The store answered. Even if everything is sold out, its old cache must not come back.
        // A store that timed out or refused some pages was only partly re-read: its other
        // cached offers stay, with their own age, until they expire.
        final partial = timedOut || h.failures > 0;
        final age = _cacheTimes[s.name]?.millisecondsSinceEpoch;
        final seen = {for (final l in unique) _samePage(l)};
        out = [
          ...shown,
          if (partial)
            for (final l in cached ?? const <Listing>[])
              if (!seen.contains(_samePage(l))) l.copyWith(at: l.at ?? age),
        ];
        st
          ..state = 'ok'
          ..count = forSale(out)
          ..updated = DateTime.now();
        _landed[s.name] = (turn, st);
        await _saveStore(s.name, out, turn);
      }
    } catch (e) {
      st
        ..state = 'error'
        ..why = failureReason(e)
        ..error = '$e'
        ..count = (cached ?? []).length;
    }
    st
      ..ms = clock.elapsedMilliseconds
      ..requests = h.requests
      ..retries = h.retries
      ..failures = h.failures;
    // One line per store in `adb logcat | grep sync]`, to see which store broke and why.
    debugPrint(
      '[sync] ${s.name}: ${st.state} ${st.count} items, HTTP ${st.http}, '
      '${st.requests} req, ${st.ms} ms ${st.error ?? st.note}',
    );
    onStatus(st);
    return out;
  }

  Future<void> _saveStore(String name, List<Listing> items, int turn) async {
    try {
      final now = DateTime.now();
      final raw = await compute(_encodeStore, <String, dynamic>{
        'at': now.toIso8601String(),
        'items': [for (final l in items) l.toJson()],
      });
      final p = await SharedPreferences.getInstance();
      // A newer fetch landed while this one was being packed: its copy must win.
      if ((_landed[name]?.$1 ?? 0) > turn) return;
      await p.setString('cache_v3_$name', raw);
      // Read and write the name list with no await between, so parallel stores keep each other's names.
      final names = {...?p.getStringList('cache_stores_v3'), name};
      await p.setStringList('cache_stores_v3', names.toList());
      _cacheTimes[name] = now;
    } catch (_) {}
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
            .._noWeb = fast; // photo lookups: plain HTTP only
          final r = _dedupe(
            await s.search(c, q).timeout(const Duration(seconds: 12)),
          ).where((l) => l.shown).toList();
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
      return raw == null ? {} : await offThread(_numLists, raw, raw.length);
    } catch (_) {
      return {};
    }
  }

  Future<void> saveHistories(Map<String, List<double>> h) async =>
      (await SharedPreferences.getInstance()).setString(
        'history_v1',
        await offThread(jsonEncode, h, h.length * 40),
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

Map<String, List<double>> _numLists(String raw) => {
  for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
    e.key: [for (final v in e.value as List) (v as num).toDouble()],
};

/// Runs [job] on another thread when its data is big ([size] characters, about): a small
/// one is done here faster than it can be sent there.
Future<R> offThread<Q, R>(R Function(Q) job, Q data, int size) async =>
    size < 50000 ? job(data) : await compute(job, data);
