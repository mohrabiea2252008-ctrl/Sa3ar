// Part: #ahmed-only
// Share the current PC build as a clean EGP message, straight into WhatsApp.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import 'build_state.dart';
import 'locale_notifier.dart';
import 'store_link.dart';
import 'strings.dart';

/// The last line of a shared build, in English.
const kShareTagline = 'Built with Sa3ar — Live Egyptian Price Intelligence';
/// The last line of a shared build, in Arabic.
const kShareTaglineAr = 'اتعملت بتطبيق سعر — أسعار مصر لحظة بلحظة';

/// Arabic names of the PC parts.
const _arCat = {
  Slot.cpu: 'المعالج',
  Slot.motherboard: 'اللوحة',
  Slot.gpu: 'كارت الشاشة',
  Slot.ram: 'الرامات',
  Slot.storage: 'التخزين',
  Slot.psu: 'الباور',
  Slot.pcCase: 'الكيس',
  Slot.cooler: 'التبريد',
};

/// Each part with its cheapest store, price and link, then delivery & fees and
/// the grand total, all in EGP. Uses the cheapest way to buy the build.
/// [ar] writes it in Arabic; [name] is the build's own name.
String buildShareText(
  Map<Slot, eng.Product> parts,
  CartPlan? plan, {
  bool ar = false,
  String name = '',
}) {
  // Arabic lines start with a right-to-left mark, so "RTX 4060" at the start of a line
  // does not turn the whole line around in WhatsApp.
  final m = ar ? '\u200f' : '';
  final title = name.isEmpty
      ? (ar ? 'تجميعتي (سعر)' : 'My PC build (Sa3ar)')
      : '$name (${ar ? 'سعر' : 'Sa3ar'})';
  // A price in the language of the message.
  String money(double v) =>
      ar ? '${eng.egp(v).replaceAll('EGP', '').trim()} جنيه' : eng.egp(v);
  final b = StringBuffer('$m$title\n\n');
  var shelf = 0.0;
  for (final s in Slot.values) {
    final p = parts[s];
    if (p == null) continue;
    final o = plan?.pick[p];
    final from = o ?? cheapestOffer(p) ?? p.offers.firstOrNull;
    final store = from?.store ?? '';
    final price = o?.base ?? cheapest(p) ?? 0;
    shelf += price;
    b
      ..writeln('$m${ar ? _arCat[s] : slotCategory[s]}: ${p.name}')
      ..writeln('$m   $store · ${money(price)}');
    // On its own line and without the right-to-left mark, so chats make it a link.
    if (from != null) b.writeln('${productLink(from, p.name)}');
  }
  final total = plan?.total ?? shelf;
  final extra = total - shelf;
  b.writeln();
  if (extra > 0.5) {
    b.writeln(
      '$m${ar ? 'التوصيل والمصاريف' : 'Delivery & fees'}: ${money(extra)}',
    );
  }
  b
    ..writeln('$m${ar ? 'الإجمالي' : 'Total'}: ${money(total)}')
    ..writeln()
    ..write('$m${ar ? kShareTaglineAr : kShareTagline}');
  return b.toString();
}

/// Opens WhatsApp with [text]. Without WhatsApp, the text is copied so it can be
/// pasted into any chat, and the user is told so.
Future<void> shareToWhatsApp(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var opened = false;
  try {
    if (await canLaunchUrl(Uri.parse('whatsapp://send'))) {
      opened = await launchUrl(
        Uri.https('wa.me', '/', {'text': text}),
        mode: LaunchMode.externalApplication,
      );
    }
  } catch (_) {} // no WhatsApp / no handler: fall through to the clipboard
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: text));
  messenger?.showSnackBar(SnackBar(content: Text(t('share_copied'))));
}

/// Shares whatever is in the build right now.
Future<void> shareCurrentBuild(BuildContext context) =>
    shareToWhatsApp(context, currentBuildText());

/// The open build as a message, in the app's language.
String currentBuildText() => buildShareText(
  buildState.parts,
  buildState.cart.split,
  ar: isAr,
  name: buildState.builds[buildState.active].name,
);
