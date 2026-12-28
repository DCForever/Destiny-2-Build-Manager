/// BUG-20261228-006: Catalog at phone width (412) must not overflow or
/// stack row text one letter per line when the collections rail is enabled.
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_models.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_page.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/ui_polish_golden_harness.dart';

const _rows = <NewUiCatalogOwnedRow>[
  NewUiCatalogOwnedRow(
    hash: 1,
    itemName: 'Channeling Cowl (CODA)',
    slot: 'Helmet',
    setName: 'CODA',
    topStat: 'Health +24',
    ownedCount: 3,
  ),
  NewUiCatalogOwnedRow(
    hash: 2,
    itemName: 'Seventh Seraph Hood',
    slot: 'Helmet',
    setName: 'Seventh Seraph',
    topStat: 'Weapons +21',
    ownedCount: 1,
  ),
];

const _collections = <NewUiCatalogCollectionRow>[
  NewUiCatalogCollectionRow(
    id: 'c1',
    name: 'CODA + Seventh Seraph kit',
    summary: 'Include: CODA, Seventh Seraph',
    matchCount: 2,
  ),
];

Future<void> _pumpCatalogAt(
  WidgetTester tester, {
  required Size size,
}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  neonBody(color: const Color(0xFFFFFFFF), fontSize: 12);
  neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
  await GoogleFonts.pendingFonts();

  final binding = tester.binding;
  await binding.setSurfaceSize(size);
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: Brightness.dark,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    textTheme: base.textTheme,
    primaryTextTheme: base.primaryTextTheme,
    splashFactory: NoSplash.splashFactory,
    extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
  );

  final query = TextEditingController();
  addTearDown(query.dispose);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      home: Scaffold(
        body: NewUiShell(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          child: NewUiCatalogPage(
            rows: _rows,
            collections: _collections,
            savedFilterCollectionsEnabled: true,
            queryController: query,
            onQueryChanged: (_) {},
            activeCollectionId: 'c1',
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await GoogleFonts.pendingFonts();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'catalog at 412x900: no overflow and row text lays out horizontally',
    (tester) async {
      final overflows = installOverflowSoftFail();

      await _pumpCatalogAt(tester, size: const Size(412, 900));

      expect(
        find.byKey(const Key('new_ui_catalog_page')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new_ui_catalog_table')),
        findsOneWidget,
      );

      // Side collections rail must not stay as a fixed dual-pane at phone
      // width (drawerReplace / 600 pattern) — content needs the usable width.
      expect(
        find.byKey(const Key('new_ui_catalog_rail')),
        findsNothing,
        reason: 'collections side rail must collapse below drawerReplace (600)',
      );
      expect(
        find.byKey(const Key('new_ui_catalog_collections_open')),
        findsOneWidget,
        reason: 'narrow Catalog must offer a Saved filters sheet trigger',
      );

      final item = find.text('Channeling Cowl (CODA)');
      expect(item, findsWidgets);
      final itemSize = tester.getSize(item.first);
      expect(
        itemSize.width,
        greaterThan(itemSize.height),
        reason: 'item name must lay out horizontally, not one letter per line',
      );
      expect(
        itemSize.width,
        greaterThan(80),
        reason: 'item name needs usable horizontal room at 412',
      );

      expect(
        overflows,
        isEmpty,
        reason: 'RenderFlex overflow must stay gone at 412x900',
      );

      await tester.tap(find.byKey(const Key('new_ui_catalog_collections_open')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const Key('new_ui_catalog_collections_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('new_ui_catalog_rail')), findsOneWidget);
    },
  );

  testWidgets(
    'catalog at 860 keeps collections side rail (regression)',
    (tester) async {
      await _pumpCatalogAt(tester, size: const Size(860, 900));
      expect(find.byKey(const Key('new_ui_catalog_rail')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
      final itemSize = tester.getSize(find.text('Channeling Cowl (CODA)').first);
      expect(itemSize.width, greaterThan(itemSize.height));
    },
  );
}
