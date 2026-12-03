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
          Text(
            t('your_alerts'),
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 16),
          if (alerts.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: cardDecoration(ctx),
              child: Text(
                t('no_alerts'),
                style: TextStyle(color: p.muted, fontSize: 16),
              ),
            ),
          for (final a in alerts)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: cardDecoration(ctx),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: ProductImage.of(a, radius: 12),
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
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        Text(
                          a.store,
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    a.price,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: p.text,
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
