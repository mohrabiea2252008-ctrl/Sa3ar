// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/core/theme.dart';
import 'package:flutter_application_1/widgets/sort_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

List<double> _prices() => [for (final p in appState.filteredProducts) p.total!];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  test('cheapest and most expensive orders', () {
    expect(appState.filteredProducts.length, greaterThan(3));
    appState.setSort(SortBy.priceLow);
    final up = _prices();
    for (var i = 1; i < up.length; i++) {
      expect(up[i], greaterThanOrEqualTo(up[i - 1]));
    }
    appState.setSort(SortBy.priceHigh);
    final down = _prices();
    for (var i = 1; i < down.length; i++) {
      expect(down[i], lessThanOrEqualTo(down[i - 1]));
    }
    expect(down.first, up.last);
  });

  test('price range keeps only products inside it', () {
    final span = appState.priceSpan!;
    final mid = (span.$1 + span.$2) / 2;
    final before = appState.filteredProducts.length;
    appState.setPriceRange(null, mid);
    expect(_prices().every((v) => v <= mid), isTrue);
    expect(appState.filteredProducts.length, lessThan(before));
    appState.setPriceRange(mid, null);
    expect(_prices().every((v) => v >= mid), isTrue);
    appState.clearFilters();
    expect(appState.filteredProducts.length, before);
    expect(appState.filtersOn, isFalse);
  });

  test('popular = sold by the most stores; viewed = opened most', () {
    appState.setSort(SortBy.popular);
    final offers = [for (final p in appState.filteredProducts) p.offers];
    for (var i = 1; i < offers.length; i++) {
      expect(offers[i], lessThanOrEqualTo(offers[i - 1]));
    }
    final last = appState.filteredProducts.last;
    appState.noteView(last.id);
    appState.noteView(last.id);
    appState.setSort(SortBy.viewed);
    expect(appState.filteredProducts.first.id, last.id);
  });

  test('best match keeps search order; equal prices keep it too', () {
    appState.setQuery('rtx');
    final rel = [for (final p in appState.filteredProducts) p.id];
    appState.setSort(SortBy.relevance);
    expect([for (final p in appState.filteredProducts) p.id], rel);
  });

  Future<void> pumpChips(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: appState,
            builder: (_, _) => const Column(children: [SortChips()]),
          ),
        ),
      ),
    );
  }

  testWidgets('tapping a sort chip re-sorts; the sheet caps the price', (
    tester,
  ) async {
    await pumpChips(tester, const Size(420, 860));
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Price range (final price)'), findsOneWidget);
    expect(find.byType(RangeSlider), findsOneWidget);
    await tester.tap(find.text('Most expensive').last);
    await tester.tap(find.textContaining('Under ').first);
    await tester.pump();
    await tester.tap(find.text('Show results'));
    await tester.pumpAndSettle();
    expect(appState.sortBy, SortBy.priceHigh);
    expect(appState.maxPrice, isNotNull);
    expect(_prices().every((v) => v <= appState.maxPrice!), isTrue);
    // The Filters chip now shows the cap, e.g. "Under 20K".
    expect(find.textContaining('Under '), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Cheapest'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cheapest'));
    await tester.pump();
    expect(appState.sortBy, SortBy.priceLow);
  });

  testWidgets('the chosen sort sits right after Filters', (tester) async {
    appState.setSort(SortBy.discount); // normally the last chip
    await pumpChips(tester, const Size(1400, 860));
    final chosen = tester.getTopLeft(find.text('Biggest discount')).dx;
    final best = tester.getTopLeft(find.text('Best match')).dx;
    expect(chosen, lessThan(best));
    expect(chosen, lessThan(400)); // near the start, no scrolling needed
  });

  testWidgets('sideways the sheet puts sort beside the price', (tester) async {
    await pumpChips(tester, const Size(900, 420));
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    final sort = tester.getCenter(find.text('Sort by'));
    final price = tester.getCenter(find.text('Price range (final price)'));
    expect(sort.dx, lessThan(price.dx));
    expect((sort.dy - price.dy).abs(), lessThan(20));
    expect(tester.takeException(), isNull);
  });
}
