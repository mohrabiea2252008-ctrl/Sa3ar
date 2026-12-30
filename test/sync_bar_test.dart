// Part: #jo-only
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/app_state.dart';
import 'package:flutter_application_1/widgets/sync_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/catalog.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appState = AppState(live: false, seed: buildCatalog());
    await appState.start();
  });

  testWidgets('hidden when idle; shows store progress, not an endless slide', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SyncBar())));
    expect(find.byType(LinearProgressIndicator), findsNothing);

    appState.refreshing = true;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    appState.notifyListeners();
    await tester.pumpAndSettle(); // settles: nothing loops
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, isNotNull);

    appState.refreshing = false;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    appState.notifyListeners();
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
