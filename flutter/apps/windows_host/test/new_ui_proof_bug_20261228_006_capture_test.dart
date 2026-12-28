/// Proof capture for BUG-20261228-006 — Catalog at 1280 / 860 / 412.
/// Local only: `flutter test test/new_ui_proof_bug_20261228_006_capture_test.dart
/// --tags proof_capture --update-goldens`
@Tags(['proof_capture'])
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

const _widths = <double>[1280, 860, 412];

const _synthRows = <NewUiCatalogOwnedRow>[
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
    itemName: 'Channeling Wraps (CODA)',
    slot: 'Gauntlets',
    setName: 'CODA',
    topStat: 'Melee +22',
    ownedCount: 2,
  ),
  NewUiCatalogOwnedRow(
    hash: 3,
    itemName: 'Seventh Seraph Hood',
    slot: 'Helmet',
    setName: 'Seventh Seraph',
    topStat: 'Weapons +21',
    ownedCount: 1,
  ),
];

const _synthCollections = <NewUiCatalogCollectionRow>[
  NewUiCatalogCollectionRow(
    id: 'c1',
    name: 'CODA + Seventh Seraph kit',
    summary: 'Include: CODA, Seventh Seraph',
    matchCount: 10,
  ),
];

ThemeData _theme() {
  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  return ThemeData(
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    neonBody(color: const Color(0xFFFFFFFF), fontSize: 12);
    neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
    await GoogleFonts.pendingFonts();
  });

  testWidgets('proof catalog widths BUG-20261228-006', (tester) async {
    installOverflowSoftFail();
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    final query = TextEditingController();
    addTearDown(query.dispose);
    for (final width in _widths) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      tester.binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _theme(),
          darkTheme: _theme(),
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: NewUiShell(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
              child: NewUiCatalogPage(
                rows: _synthRows,
                collections: _synthCollections,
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
      await tester.pump(const Duration(milliseconds: 50));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'goldens/proof_bug_20261228_006/catalog_w${width.toInt()}.png',
        ),
      );
    }
  });
}
