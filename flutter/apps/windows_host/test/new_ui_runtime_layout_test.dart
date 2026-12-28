import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_build_card.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_builds_rail.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_gap_report_tab.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_auto_backup_cleanup_page.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_settings_page.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/settings/bulk_fill_in_enabled_controller.dart';
import 'package:destiny2_windows_host/settings/legacy_db_import_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

ThemeData _theme() {
  return ThemeData.dark().copyWith(
    extensions: <ThemeExtension<dynamic>>[NewUiTokens.dark],
  );
}

Widget _harness(Widget child) {
  return MaterialApp(
    theme: _theme(),
    home: Scaffold(body: child),
  );
}

void _expectNoFlutterException(WidgetTester tester) {
  expect(tester.takeException(), isNull);
}

class _RejectingBulkStore implements BulkFillInEnabledSettingStore {
  @override
  String get settingPath => 'memory://reject-bulk';

  @override
  Future<bool> load() async => false;

  @override
  Future<void> save(bool enabled) async => throw StateError('save failed');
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

const _derived = BuildsMockDerivedName(
  classLabel: 'Warlock',
  elementLabel: 'Prismatic',
  superLabel: null,
  exoticArmor: 'Dawn Chorus',
  exoticWeapon: 'Ergo Sum',
  synergy: null,
  duplicateSuffix: null,
  sourceName: 'Synthetic source',
);

MockBuild _overflowBuild() {
  return const MockBuild(
    id: 'overflow-card',
    buildId: 'synthetic-long-build-id',
    name: 'Synthetic long build name',
    subclass: 'Unknown long subclass',
    exoticArmor: 'Dawn Chorus with a deliberately long name',
    exoticWeapon: 'Ergo Sum with a deliberately long name',
    slots: [],
    loop: 'A long gameplay loop that wraps enough to exceed a short card.',
    artifact: MockArtifact(name: '', season: ''),
    setBonuses: [
      MockSetBonus(
        setId: 'one',
        setName: 'First Set',
        pieces: 2,
        tier: '2pc',
        text: '',
      ),
      MockSetBonus(
        setId: 'two',
        setName: 'Second Set',
        pieces: 4,
        tier: '4pc',
        text: '',
      ),
      MockSetBonus(
        setId: 'three',
        setName: 'Third Set',
        pieces: 2,
        tier: '2pc',
        text: '',
      ),
    ],
    stats: [
      MockStatTotal(id: MockStatId.health, value: 200),
      MockStatTotal(id: MockStatId.melee, value: 190),
      MockStatTotal(id: MockStatId.grenade, value: 180),
    ],
    creator: 'A deliberately long creator name',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('cleanup page owns Material and contains load failures',
      (tester) async {
    final db = AppDatabase.memory();
    await db.close();

    await tester.pumpWidget(
      MaterialApp(
        theme: _theme(),
        home: NewUiAutoBackupCleanupPage(db: db, userId: 1),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final page = find.byKey(const Key('new_ui_auto_backup_cleanup_page'));
    expect(tester.widget(page), isA<Material>());
    expect(find.byKey(const Key('new_ui_auto_backup_cleanup_empty')),
        findsOneWidget);
    _expectNoFlutterException(tester);
  });

  testWidgets('settings gate write failures do not escape callbacks',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = StorageRoot(basePath: 'memory://runtime-layout');
    final bulk = BulkFillInEnabledController(
      storageRoot: root,
      store: _RejectingBulkStore(),
    );
    final legacy = LegacyDbImportController(storageRoot: root);
    addTearDown(bulk.dispose);
    addTearDown(legacy.dispose);
    var changed = 0;

    await tester.pumpWidget(
      _harness(
        NewUiSettingsPage(
          session: _session(),
          inventorySignedIn: false,
          inventoryLastSyncLabel: 'Never',
          inventorySyncing: false,
          onSyncInventory: () {},
          matrixPathLabel: '',
          matrixStatus: 'No path set',
          onChangeMatrixFile: () {},
          dimArmorStatus: 'not imported',
          dimWeaponsStatus: 'not imported',
          onImportDimArmorCsv: () {},
          onImportDimWeaponsCsv: () {},
          onImportLegacyDb: () {},
          legacyImport: legacy,
          onApplyLegacyDb: () {},
          bulkFillIn: bulk,
          onBulkFillInChanged: (_) => changed++,
          themeMode: ThemeMode.dark,
          onThemeModeChanged: (_) {},
          manifestStatus: null,
          manifestLoading: false,
          manifestRefreshing: false,
          onRefreshManifest: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final toggle = find.descendant(
      of: find.byKey(const Key('settings_bulk_fill_in_toggle')),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(changed, 0);
    expect(
      bulk.error,
      contains('save failed'),
      reason: 'Bulk Fill In write failure must surface the store error text',
    );
    expect(bulk.enabled, isFalse);
    _expectNoFlutterException(tester);
  });

  testWidgets('gap report scrolls in a short viewport', (tester) async {
    const report = BuildGapReport(
      ideal: BuildGapIdealRequirements(
        lockedExoticName: 'Dawn Chorus',
        setBonusGoals: [
          SetBonusCoverageGoal(setBonusKey: 'Techsec', minPieces: 4),
        ],
        statTargets: {ArmorStatName.grenade: 200},
      ),
      gaps: [
        BuildGap(
          kind: BuildGapKind.missingExotic,
          summary: 'Missing Dawn Chorus',
          exoticName: 'Dawn Chorus',
        ),
        BuildGap(
          kind: BuildGapKind.missingSetPieces,
          summary: 'Missing Techsec',
          setBonusKey: 'Techsec',
          minPieces: 4,
          missingSlots: [EquipmentSlot.chest, EquipmentSlot.legs],
        ),
        BuildGap(
          kind: BuildGapKind.statShortfall,
          summary: 'Grenade shortfall',
          stat: ArmorStatName.grenade,
          targetValue: 200,
          bestReachable: 140,
        ),
      ],
    );

    await tester.pumpWidget(
      _harness(
        const SizedBox(
          width: 320,
          height: 140,
          child: NewUiGapReportTab(report: report),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(SingleChildScrollView), findsOneWidget);
    _expectNoFlutterException(tester);
  });

  testWidgets('build card scrolls instead of overflowing narrow short bounds',
      (tester) async {
    await tester.pumpWidget(
      _harness(
        SizedBox(
          width: 120,
          height: 90,
          child: NewUiBuildCard(
            loadout: _overflowBuild(),
            derivedName: _derived,
          ),
        ),
      ),
    );
    await tester.pump();

    _expectNoFlutterException(tester);
  });

  testWidgets('builds rail scrolls instead of overflowing narrow short bounds',
      (tester) async {
    final controller = BuildsMockController();
    final search = TextEditingController();
    addTearDown(controller.dispose);
    addTearDown(search.dispose);
    await tester.pumpWidget(
      _harness(
        SizedBox(
          width: 140,
          height: 120,
          child: NewUiBuildsRail(
            controller: controller,
            searchController: search,
          ),
        ),
      ),
    );
    await tester.pump();

    _expectNoFlutterException(tester);
  });
}
