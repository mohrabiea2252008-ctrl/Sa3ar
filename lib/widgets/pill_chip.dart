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
      scale: 0.94,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? p.chip : p.card,
          borderRadius: BorderRadius.circular(30),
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
                style: TextStyle(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: selected
                      ? p.chipText.withValues(alpha: 0.15)
                      : p.sage.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  count!,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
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
