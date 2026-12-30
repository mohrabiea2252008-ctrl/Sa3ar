// Part: #jo-only
import 'package:flutter_application_1/core/ai_tools.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  test('category keeps a GPU search to graphics cards', () {
    final gpus = aiSearch('rtx 4060', category: 'gpu');
    expect(gpus, isNotEmpty);
    expect(gpus.every((p) => p.category == ProductCategory.gpu), isTrue);
    expect(aiSearch('rtx 4060', category: 'laptop'), isEmpty);
  });

  test('a wordy store-style query falls back to the model number', () {
    final r = aiSearch('asus rtx 4060 dual oc white edition');
    expect(r.map((p) => p.name), contains('RTX 4060 Graphics Card'));
  });

  test('cheapest sort and price caps', () {
    final all = aiSearch('card', sort: 'cheapest');
    for (var i = 1; i < all.length; i++) {
      expect(all[i].total!, greaterThanOrEqualTo(all[i - 1].total!));
    }
    if (all.isNotEmpty) {
      final cap = all.first.total!;
      expect(
        aiSearch('card', maxPrice: cap).every((p) => p.total! <= cap),
        isTrue,
      );
    }
  });
}
