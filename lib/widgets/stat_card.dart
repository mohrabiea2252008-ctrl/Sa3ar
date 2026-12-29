// Part: #ahmed-only
// A small box with one number and its label.
import 'package:flutter/material.dart';

import '../core/theme.dart';

/// A small box with one number.
class StatCard extends StatelessWidget {
  final IconData? icon;
  final String value;
  final String label;
  final String? badge;

  const StatCard({
    super.key,
    this.icon,
    required this.value,
    required this.label,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette(context);
    final hasHeader = icon != null || badge != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasHeader)
            Row(
              children: [
                if (icon != null)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: p.bg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 18, color: p.green),
                  ),
                const Spacer(),
                if (badge != null)
                  Flexible(
                    flex: 100, // badge takes the free space, ellipsis when "1,234 offers" is too wide
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.bg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        badge!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.green,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (hasHeader) const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: p.text,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
