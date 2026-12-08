import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../widgets/pill_chip.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail.dart' show kScroll;

class DealsScreen extends StatelessWidget {
  const DealsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Reactive((ctx) {
      final p = palette(ctx);
      final items = appState.filteredProducts;

      return RefreshIndicator(
        onRefresh: () => appState.refresh(force: true),
        child: Scrollbar(
          child: CustomScrollView(
            physics: kScroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                sliver: SliverList.list(
                  children: [
                    Text(
                      t('deals'),
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(t('pay_with'), style: TextStyle(color: p.muted)),
                    const SizedBox(height: 8),
                    const PayWithRow(),
                    if (appState.busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(
                          minHeight: 3,
                          color: p.green,
                        ),
                      ),
                    if (items.isEmpty && !appState.isLoading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          t('no_results'),
                          style: TextStyle(color: p.muted),
                        ),
                      ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                sliver: SliverList.builder(
                  // No prices yet: skeletons until the first store answers (never sample data).
                  itemCount: items.isEmpty && appState.isLoading
                      ? 6
                      : items.length,
                  itemBuilder: (_, i) => items.isEmpty
                      ? const SkeletonTile()
                      : ProductTile(p: items[i]),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
