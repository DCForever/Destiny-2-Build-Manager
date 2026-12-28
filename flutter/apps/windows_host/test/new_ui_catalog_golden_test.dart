/// New-UI Catalog goldens (toggle ON). Synthetic fixture only.
@Tags(['ui_polish_golden'])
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

/// Synthetic boards → readable TOP STAT labels; one row stays `—` (no board).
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
    itemName: 'Channeling Robes (CODA)',
    slot: 'Chest',
    setName: 'CODA',
    topStat: 'Grenade +17',
    ownedCount: 2,
  ),
  NewUiCatalogOwnedRow(
    hash: 4,
    itemName: 'Channeling Treads (CODA)',
    slot: 'Legs',
    setName: 'CODA',
    topStat: 'Class +24',
    ownedCount: 1,
  ),
  NewUiCatalogOwnedRow(
    hash: 5,
    itemName: 'Bond Judgment (CODA)',
    slot: 'Class item',
    setName: 'CODA',
    topStat: 'Super +19',
    ownedCount: 1,
  ),
  NewUiCatalogOwnedRow(
    hash: 6,
    itemName: 'Seventh Seraph Hood',
    slot: 'Helmet',
    setName: 'Seventh Seraph',
    topStat: 'Weapons +21',
    ownedCount: 1,
  ),
  NewUiCatalogOwnedRow(
    hash: 7,
    itemName: 'Seventh Seraph Gloves',
    slot: 'Gauntlets',
    setName: 'Seventh Seraph',
    topStat: 'Health +18',
    ownedCount: 1,
  ),
  NewUiCatalogOwnedRow(
    hash: 8,
    itemName: 'Seventh Seraph Robes',
    slot: 'Chest',
    setName: 'Seventh Seraph',
    topStat: 'Grenade +20',
    ownedCount: 2,
  ),
  NewUiCatalogOwnedRow(
    hash: 9,
    itemName: 'Seventh Seraph Boots',
    slot: 'Legs',
    setName: 'Seventh Seraph',
    topStat: 'Class +23',
    ownedCount: 2,
  ),
  NewUiCatalogOwnedRow(
    hash: 10,
    itemName: 'Seventh Seraph Bond',
    slot: 'Class item',
    setName: 'Seventh Seraph',
    // No resolved board on any owned copy → em dash.
    topStat: '—',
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
  NewUiCatalogCollectionRow(
    id: 'c2',
    name: 'Melee loop pieces',
    summary: 'Include: CODA, Dark Age',
    matchCount: 9,
  ),
  NewUiCatalogCollectionRow(
    id: 'c3',
    name: 'Exotic armor, Warlock',
    summary: 'Include: Exotic',
    matchCount: 5,
  ),
  NewUiCatalogCollectionRow(
    id: 'c4',
    name: "Everything except Legacy's Oath",
    summary: "Exclude: Legacy's Oath",
    matchCount: 21,
  ),
];

Future<void> _pumpCatalog(
  WidgetTester tester, {
  required Brightness brightness,
  Size size = const Size(1440, 900),
  bool tapIncludeChips = true,
}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  // Preload JetBrains Mono before first paint (rail counts / mono labels).
  neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
  await GoogleFonts.pendingFonts();
  final binding = tester.binding;
  await binding.setSurfaceSize(size);
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final tokens =
      brightness == Brightness.dark ? NewUiTokens.dark : NewUiTokens.light;
  final base = buildFlapTheme(brightness: brightness);
  final flap = base.extension<FlapPalette>()!;
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: brightness,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    textTheme: base.textTheme,
    primaryTextTheme: base.primaryTextTheme,
    splashFactory: NoSplash.splashFactory,
    extensions: <ThemeExtension<dynamic>>[flap, tokens],
  );

  final query = TextEditingController();
  addTearDown(query.dispose);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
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
  // JetBrains Mono loads async via google_fonts; wait so rail counts are
  // readable letters (not tofu) in the golden.
  await GoogleFonts.pendingFonts();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));

  if (tapIncludeChips) {
    await tester.tap(find.byKey(const Key('new_ui_catalog_chip_CODA')));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('new_ui_catalog_chip_Seventh Seraph')),
    );
    await tester.pump();
  }
}

void _expectSaveFiltersLabel() {
  expect(find.text('+ Save current filters'), findsOneWidget);
}

/// Shared once so dark+light goldens do not trip identical-assert-x2.
void _expectTopStatLabelsPresent() {
  expect(find.text('Health +24'), findsWidgets);
  expect(find.text('Grenade +17'), findsOneWidget);
  expect(find.text('Class +24'), findsOneWidget);
  // No-board synthetic row stays em dash.
  expect(find.text('—'), findsWidgets);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('new_ui catalog dark golden', (tester) async {
    await _pumpCatalog(tester, brightness: Brightness.dark);
    expect(find.byKey(const Key('new_ui_catalog_rail')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
    _expectSaveFiltersLabel();
    expect(
      tester.widgetList(find.text('Channeling Cowl (CODA)')).length,
      greaterThanOrEqualTo(1),
    );
    _expectTopStatLabelsPresent();
    // Text-only include markers (no Material Icon tofu).
    expect(find.text('+ CODA'), findsOneWidget);
    expect(find.text('+ Seventh Seraph'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_catalog_chips')),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/catalog_dark.png'),
    );
  });

  testWidgets('new_ui catalog light golden', (tester) async {
    await _pumpCatalog(tester, brightness: Brightness.light);
    expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
    _expectSaveFiltersLabel();
    _expectTopStatLabelsPresent();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/catalog_light.png'),
    );
  });

  testWidgets('new_ui catalog dark 412 golden', (tester) async {
    await _pumpCatalog(
      tester,
      brightness: Brightness.dark,
      size: const Size(412, 900),
      tapIncludeChips: true,
    );
    expect(find.byKey(const Key('new_ui_catalog_rail')), findsNothing);
    expect(
      find.byKey(const Key('new_ui_catalog_collections_open')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
    expect(find.text('+ CODA'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/catalog_dark_412.png'),
    );
  });
}
