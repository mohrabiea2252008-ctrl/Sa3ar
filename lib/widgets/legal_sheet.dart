// Part: #ahmed-only
// "Last used" badge and the Privacy / Terms links on the welcome screen.
import 'package:flutter/material.dart';

import '../core/strings.dart';
import '../core/theme.dart';

/// Wraps a sign-in button; when [show] is true a small "Last used" tag sits on its
/// top edge. It pops in once (or just appears with animations off).
class LastUsedBadge extends StatelessWidget {
  const LastUsedBadge({
    super.key,
    required this.show,
    required this.child,
    this.inline = false,
  });

  final bool show;
  final Widget child;

  /// Beside the child instead of on its top edge (for borderless text buttons).
  final bool inline;

  @override
  Widget build(BuildContext context) {
    if (!show) return child;
    final p = palette(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.text.withValues(alpha: 0.18)),
      ),
      child: Text(
        t('last_used'),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: p.text,
        ),
      ),
    );
    final pop = TweenAnimationBuilder<double>(
      tween: Tween(begin: still ? 1 : 0, end: 1),
      duration: still ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (_, v, w) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.7 + 0.3 * v, child: w),
      ),
      child: tag,
    );
    if (inline) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [child, const SizedBox(width: 4), pop],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        PositionedDirectional(top: -9, end: 14, child: pop),
      ],
    );
  }
}

/// "Privacy · Terms" at the bottom of the welcome screen.
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final style = TextButton.styleFrom(
      foregroundColor: p.muted,
      textStyle: const TextStyle(fontSize: 12),
      minimumSize: const Size(48, 36),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          style: style,
          onPressed: () => showLegal(context, privacy: true),
          child: Text(t('privacy')),
        ),
        Text('·', style: TextStyle(color: p.muted)),
        TextButton(
          style: style,
          onPressed: () => showLegal(context, privacy: false),
          child: Text(t('terms')),
        ),
      ],
    );
  }
}

/// Opens Privacy or Terms.
Future<void> showLegal(BuildContext context, {required bool privacy}) {
  final p = palette(context);
  final body = t(privacy ? 'privacy_body' : 'terms_body');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: p.card,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t(privacy ? 'privacy_title' : 'terms_title'),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 12),
              for (final para in body.split('\n\n'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    para,
                    style: TextStyle(fontSize: 14, height: 1.5, color: p.text),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
