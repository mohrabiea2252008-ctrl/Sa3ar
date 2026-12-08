import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/product_card.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final alerts = appState.alerts;

      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Text.rich(
            TextSpan(
              text: t('your_alerts'),
              children: [
                if (alerts.isNotEmpty)
                  TextSpan(
                    text: '  ${alerts.length}',
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
          const SizedBox(height: 24),
          if (alerts.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              decoration: cardDecoration(ctx, r: 16),
              child: Column(
                children: [
                  Icon(
                    Icons.notifications_none_rounded,
                    size: 32,
                    color: p.muted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    t('no_alerts'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.muted, fontSize: 15, height: 1.5),
                  ),
                ],
              ),
            ),
          for (final a in alerts)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: cardDecoration(ctx, r: 16),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: ProductImage.of(a, radius: 8),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          a.store,
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    a.price,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: p.text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  IconButton(
                    tooltip: t('remove_store'),
                    onPressed: () => appState.toggleAlert(a),
                    icon: Icon(Icons.close, color: p.muted),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}
