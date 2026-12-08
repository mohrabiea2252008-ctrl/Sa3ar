// Share the current PC build as a clean EGP message, straight into WhatsApp.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/builder.dart';
import '../engine/core.dart' as eng;
import 'build_state.dart';
import 'strings.dart';

const kShareTagline = 'Built with Sa3ar — Live Egyptian Price Intelligence';

/// One line per part (cheapest store and its price), then delivery & fees and
/// the grand total, all in EGP. Uses the cheapest way to buy the build.
String buildShareText(Map<Slot, eng.Product> parts, CartPlan? plan) {
  final b = StringBuffer('My PC build (Sa3ar)\n\n');
  var shelf = 0.0;
  for (final s in Slot.values) {
    final p = parts[s];
    if (p == null) continue;
    final o = plan?.pick[p];
    final store = o?.store ?? p.offers.firstOrNull?.store ?? '';
    final price = o?.base ?? cheapest(p) ?? 0;
    shelf += price;
    b
      ..writeln('${slotCategory[s]}: ${p.name}')
      ..writeln('   $store · ${eng.egp(price)}');
  }
  final total = plan?.total ?? shelf;
  final extra = total - shelf;
  b.writeln();
  if (extra > 0.5) b.writeln('Delivery & fees: ${eng.egp(extra)}');
  b
    ..writeln('Total: ${eng.egp(total)}')
    ..writeln()
    ..write(kShareTagline);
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
Future<void> shareCurrentBuild(BuildContext context) => shareToWhatsApp(
  context,
  buildShareText(buildState.parts, buildState.cart.split),
);
