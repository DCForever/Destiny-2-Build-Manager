/// FEAT-20261224-040: New UI Catalog shows empty state on zero-match filters.
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_models.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_page.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _row = NewUiCatalogOwnedRow(
  hash: 1,
  itemName: 'Channeling Cowl (CODA)',
  slot: 'Helmet',
  setName: 'CODA',
  topStat: 'Health +24',
  ownedCount: 1,
);

Future<void> _pump(
  WidgetTester tester, {
  required TextEditingController query,
  String initialQuery = '',
  VoidCallback? onClearFilters,
}) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  query.text = initialQuery;

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: base.colorScheme,
        extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
      ),
      home: Scaffold(
        body: NewUiCatalogPage(
          rows: const [_row],
          collections: const [],
          savedFilterCollectionsEnabled: false,
          queryController: query,
          onQueryChanged: (_) {},
          emptyKind: CatalogEmptyKind.generic,
          emptyMessage: 'Nothing to show in Catalog.',
          onClearFilters: onClearFilters,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'New UI Catalog zero-match query shows empty state, not the owned table',
    (tester) async {
      final query = TextEditingController();
      addTearDown(query.dispose);
      var cleared = false;

      await _pump(
        tester,
        query: query,
        initialQuery: 'zzznomatch',
        onClearFilters: () => cleared = true,
      );

      expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
      expect(
        find.byKey(const Key('new_ui_catalog_empty_message')),
        findsOneWidget,
      );
      expect(
        find.text('No items match the current filters.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
      expect(
        find.byKey(const Key('new_ui_catalog_empty_clear_filters')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('new_ui_catalog_empty_clear_filters')),
      );
      await tester.pump();
      expect(cleared, isTrue);
    },
  );

  testWidgets(
    'New UI Catalog with matches still shows the owned table (negative)',
    (tester) async {
      final query = TextEditingController();
      addTearDown(query.dispose);

      await _pump(tester, query: query);

      expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_empty')), findsNothing);
      expect(find.text('Channeling Cowl (CODA)'), findsOneWidget);
    },
  );
}
