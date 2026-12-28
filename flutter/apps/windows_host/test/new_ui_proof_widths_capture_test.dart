/// Local proof capture: New UI screens at 1280 / 860 / 412 (Inter via neonBody).
/// Writes PNGs via --update-goldens under test/goldens/proof_pr1/
/// (tagged proof_capture; not CI). Copy those files to the proof branch.
@Tags(['proof_capture'])
library;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_models.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_page.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_settings_page.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/settings/bulk_fill_in_enabled_controller.dart';
import 'package:destiny2_windows_host/settings/legacy_db_import_controller.dart';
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

class _MemBulk implements BulkFillInEnabledSettingStore {
  bool? value = false;
  @override
  String get settingPath => 'memory://bulk';
  @override
  Future<bool> load() async => value ?? false;
  @override
  Future<void> save(bool enabled) async => value = enabled;
}

MockBuild _synth({
  required String id,
  required String subclass,
  required String armor,
  required String weapon,
  required String sourceName,
  required List<MockStatTotal> stats,
}) {
  return MockBuild(
    id: id,
    name: sourceName,
    subclass: subclass,
    exoticArmor: armor,
    exoticWeapon: weapon,
    slots: [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_a',
        pieceName: armor,
        isExoticSlot: true,
        statTotal: 68,
      ),
    ],
    loop: 'Synthetic loop for proof capture only.',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_a',
        setName: 'CODA',
        pieces: 2,
        tier: '2pc',
        text: '2pc CODA',
      ),
    ],
    stats: stats,
    creator: 'Proof Capture',
  );
}

BuildsMockController _synthController() {
  final fixture = BuildsMockFixture(
    sets: const [MockArmorSet(id: 'set_a', name: 'CODA')],
    builds: [
      _synth(
        id: 'g1',
        subclass: 'Prismatic',
        armor: 'Dawn Chorus',
        weapon: 'Ergo Sum',
        sourceName: 'Highest Damage Ergo Sum Warlock Build',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 70),
          MockStatTotal(id: MockStatId.melee, value: 110),
          MockStatTotal(id: MockStatId.grenade, value: 95),
          MockStatTotal(id: MockStatId.superAbility, value: 130),
          MockStatTotal(id: MockStatId.classAbility, value: 60),
          MockStatTotal(id: MockStatId.weapons, value: 88),
        ],
      ),
      _synth(
        id: 'g2',
        subclass: 'Solar',
        armor: 'Starfire Protocol',
        weapon: 'Sunshot',
        sourceName: 'Starfire Grenade Loop',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 60),
          MockStatTotal(id: MockStatId.melee, value: 30),
          MockStatTotal(id: MockStatId.grenade, value: 120),
          MockStatTotal(id: MockStatId.superAbility, value: 70),
          MockStatTotal(id: MockStatId.classAbility, value: 85),
          MockStatTotal(id: MockStatId.weapons, value: 50),
        ],
      ),
    ],
    held: const [],
    swaps: const [],
  );
  return BuildsMockController(fixture: fixture, showMockBanner: false);
}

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

WindowsOAuthSession _session() {
  return WindowsOAuthSession(
    clientId: 'test-client',
    redirectUri: 'https://127.0.0.1:8765/callback',
    tokenStore: MemoryTokenStore(),
    oauthClient: BungieOAuthClient(
      clientId: 'test-client',
      redirectUri: 'https://127.0.0.1:8765/callback',
      transport: (_) async => throw StateError('unused'),
    ),
    browserLauncher: FakeBrowserLauncher(),
  );
}

Future<void> _prep(WidgetTester tester, double width) async {
  final binding = tester.binding;
  await binding.setSurfaceSize(Size(width, 900));
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
}

Widget _app({required int index, required Widget child}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _theme(),
    darkTheme: _theme(),
    themeMode: ThemeMode.dark,
    home: Scaffold(
      body: NewUiShell(
        selectedIndex: index,
        onDestinationSelected: (_) {},
        child: child,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Real Inter (neonBody) + mono for rail/settings labels.
    neonBody(color: const Color(0xFFFFFFFF), fontSize: 12);
    neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
    await GoogleFonts.pendingFonts();
  });

  testWidgets('proof builds_list widths', (tester) async {
    installOverflowSoftFail();
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    for (final width in _widths) {
      await _prep(tester, width);
      final controller = _synthController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          index: 2,
          child: BuildsMockPage(
            controller: controller,
            newUiEnabled: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/proof_pr1/builds_list_w${width.toInt()}.png'),
      );
    }
  });

  testWidgets('proof build_detail widths', (tester) async {
    installOverflowSoftFail();
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    for (final width in _widths) {
      await _prep(tester, width);
      final controller = _synthController()..openBuildDetail('g1');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          index: 2,
          child: BuildsMockPage(
            controller: controller,
            newUiEnabled: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/proof_pr1/build_detail_w${width.toInt()}.png'),
      );
    }
  });

  testWidgets('proof catalog widths', (tester) async {
    installOverflowSoftFail();
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    final query = TextEditingController();
    addTearDown(query.dispose);
    for (final width in _widths) {
      await _prep(tester, width);
      await tester.pumpWidget(
        _app(
          index: 0,
          child: NewUiCatalogPage(
            rows: _synthRows,
            collections: _synthCollections,
            savedFilterCollectionsEnabled: true,
            queryController: query,
            onQueryChanged: (_) {},
            activeCollectionId: 'c1',
          ),
        ),
      );
      await tester.pump();
      await GoogleFonts.pendingFonts();
      await tester.pump(const Duration(milliseconds: 50));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/proof_pr1/catalog_w${width.toInt()}.png'),
      );
    }
  });

  testWidgets('proof settings widths', (tester) async {
    installOverflowSoftFail();
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    final root = StorageRoot(basePath: '/tmp/new-ui-proof-pr1-data');
    final bulk = BulkFillInEnabledController(
      storageRoot: root,
      store: _MemBulk(),
    );
    final legacy = LegacyDbImportController(storageRoot: root);
    addTearDown(bulk.dispose);
    addTearDown(legacy.dispose);
    for (final width in _widths) {
      await _prep(tester, width);
      await tester.pumpWidget(
        _app(
          index: 3,
          child: NewUiSettingsPage(
            session: _session(),
            inventorySignedIn: false,
            inventoryLastSyncLabel: 'Never',
            inventorySyncing: false,
            onSyncInventory: () {},
            matrixPathLabel: r'...\warlock-matrix.json',
            matrixStatus: 'Loaded',
            onChangeMatrixFile: () {},
            dimArmorStatus: 'not imported yet',
            dimWeaponsStatus: 'not imported yet',
            onImportDimArmorCsv: () {},
            onImportDimWeaponsCsv: () {},
            onImportLegacyDb: () {},
            legacyImport: legacy,
            onApplyLegacyDb: () {},
            bulkFillIn: bulk,
            onBulkFillInChanged: (_) {},
            themeMode: ThemeMode.dark,
            onThemeModeChanged: (_) {},
            manifestStatus: const ManifestStatus(
              cachedVersion: '245114.26.10.13.2000-1-bnet.66137',
              remoteVersion: '245114.26.10.13.2000-1-bnet.66137',
              isStale: false,
              entityCache: EntityCacheMeta(
                manifestVersion: '245114.26.10.13.2000-1-bnet.66137',
                builtAt: '2026-10-24T00:00:00Z',
                counts: {'weapons': 10, 'exotic-weapons': 5},
              ),
            ),
            manifestLoading: false,
            manifestRefreshing: false,
            onRefreshManifest: () {},
          ),
        ),
      );
      await tester.pump();
      await GoogleFonts.pendingFonts();
      await tester.pump(const Duration(milliseconds: 50));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/proof_pr1/settings_w${width.toInt()}.png'),
      );
    }
  });
}
