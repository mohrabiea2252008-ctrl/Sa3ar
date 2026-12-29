// Part: #ahmed-only
// The way from a price in the app to the page that sells it.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/core.dart' as eng;
import '../engine/live.dart' show kStores;
import '../widgets/toast.dart';
import 'strings.dart';

/// Stores read by their own code, so they are not in [kStores]: home page and search.
const _own = {
  'Amazon EG': ('https://www.amazon.eg', '/s?k='),
  'Noon EG': ('https://www.noon.com/egypt-en', '/search/?q='),
  'Games2Egypt': ('https://www.games2egypt.com', ''),
  'Egypt Game Store': ('https://egyptgamestore.com', ''),
  'Carry1st': ('https://shop.carry1st.com/ar/EG', ''),
};

/// The web address in [url], or null when it is not a real http(s) link.
Uri? _page(String? url) {
  final u = Uri.tryParse((url ?? '').trim());
  return u != null &&
          u.host.isNotEmpty &&
          (u.isScheme('https') || u.isScheme('http'))
      ? u
      : null;
}

/// A product read from a list without a link of its own is kept as "list page#its name".
/// Opening that shows the top of the list, not the product.
bool _isList(Uri u) => u.fragment.isNotEmpty && !u.fragment.startsWith('/');

/// The page [o] was read from. Without one, [name] searched in that store: with the
/// store's own search when the app knows its address, else limited to its website.
Uri productLink(eng.Offer o, String name) => linkFor(o.store, o.url, name);

/// [productLink] for a store, an address and a name.
Uri linkFor(String store, String? url, String name) {
  final direct = _page(url);
  if (direct != null && !_isList(direct)) return direct;
  final q = Uri.encodeQueryComponent(name);
  if (_own[store] case (final home, final find) when find.isNotEmpty) {
    return Uri.parse('$home$find$q');
  }
  final cfg = kStores.where((s) => s.name == store).firstOrNull;
  if (cfg?.search != null) return Uri.parse(cfg!.searchUrl(name));
  final home = storeHome(store);
  return Uri.https('www.google.com', '/search', {
    'q': home == null ? '$name $store' : 'site:${home.host} $name',
  });
}

/// The front page of [store], or null for a store the app does not know.
Uri? storeHome(String store) => _page(
  _own[store]?.$1 ?? kStores.where((s) => s.name == store).firstOrNull?.home,
);

/// Where the name of a store leads: the product itself when only one thing is bought
/// there, else its front page.
Uri storeLink(String store, List<(eng.Offer, String)> items) =>
    items.length == 1
    ? productLink(items.single.$1, items.single.$2)
    : storeHome(store) ??
          _page(items.map((x) => x.$1.url).nonNulls.firstOrNull)
              ?.resolve('/') ??
          productLink(items.first.$1, items.first.$2);

/// Opens [link] in the browser or the store's own app. If nothing can open it, the link
/// is copied, and the user is told.
Future<void> openLink(BuildContext context, Uri link) async {
  HapticFeedback.selectionClick();
  var opened = false;
  try {
    opened = await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (_) {} // no browser
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: '$link'));
  if (context.mounted) toast(context, t('link_copied'), icon: Icons.link);
}
