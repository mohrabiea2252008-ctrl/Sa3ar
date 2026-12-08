import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/locale_notifier.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'bouncy_tap.dart';

class PillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final String? count;
  final VoidCallback? onTap;

  const PillChip({
    super.key,
    required this.label,
    this.selected = false,
    this.icon,
    this.count,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final fg = selected ? p.chipText : p.text;

    return BouncyTap(
      scale: 0.97,
      onTap: onTap,
      child: AnimatedContainer(
        duration: vibe(context).ms(180),
        curve: vibe(context).curve,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? p.chip : p.card.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(vibe(context).radius(12)),
          border: Border.all(
            color: selected
                ? p.chip
                : vibe(context).gaming
                ? p.green.withValues(alpha: 0.3)
                : p.text.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 8),
            ],
            // Flexible: inside a Wrap a chip is capped at the screen width, so a long
            // label ellipsizes instead of overflowing.
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontWeight: FontWeight.w500),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 8),
              Text(
                count!,
                style: TextStyle(
                  color: selected ? fg.withValues(alpha: 0.75) : p.muted,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _payOrder = [
  PayMethod.vodafoneCash,
  PayMethod.instaPay,
  PayMethod.fawry,
  PayMethod.card,
  PayMethod.installments,
];

String payLabel(PayMethod m) => switch (m) {
  PayMethod.vodafoneCash => t('pay_vodafone'),
  PayMethod.instaPay => t('pay_instapay'),
  PayMethod.fawry => t('pay_fawry'),
  PayMethod.card => t('pay_card'),
  PayMethod.installments => t('pay_installments'),
};

/// Payment method chips, bound to [appState.payMethod]. Wraps onto new lines
/// so no chip is ever cut off at the screen edge.
class PayWithRow extends StatelessWidget {
  const PayWithRow({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([appState, appLocale]),
      builder: (context, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final m in _payOrder)
            PillChip(
              label: payLabel(m),
              selected: appState.payMethod == m,
              onTap: () {
                HapticFeedback.selectionClick();
                appState.togglePay(m);
              },
            ),
        ],
      ),
    );
  }
}
