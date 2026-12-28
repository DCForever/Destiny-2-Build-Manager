import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/app.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/new_ui/apply/apply_log_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/character_backup_build_store.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'inventory_sync_test_fakes.dart';

class _FakeRefresh implements ManifestRefreshApi {
  @override
  Future<bool> isStale() async => false;

  @override
  Future<ManifestStatus> refresh({
    bool forceFullDownload = false,
    bool rebuildInIsolate = true,
  }) async =>
      const ManifestStatus(
        cachedVersion: null,
        remoteVersion: null,
        isStale: true,
        entityCache: null,
      );

  @override
  Future<ManifestStatus> status() async => const ManifestStatus(
        cachedVersion: null,
        remoteVersion: null,
        isStale: true,
        entityCache: null,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late Directory tempDir;
  late AppServices services;
  late AppDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dart_shell_catalog_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    db = AppDatabase.memory();
    final tokenStore = MemoryTokenStore();

    services = await HostBootstrap.open(
      storageRoot: root,
      database: db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: const [],
        version: 'fixture-nav-1',
      ),
      clientId: 'test-client',
      tokenStore: tokenStore,
      browserLauncher: FakeBrowserLauncher(),
      profileClient: FakeProfileClient(),
      oauthClient: BungieOAuthClient(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        transport: (_) async => throw StateError('unused'),
      ),
      writeClient: MockBungieWriteClient(),
    );
  });

  tearDown(() async {
    await services.dispose();
    await tempDir.delete(recursive: true);
  });

  test('navLabels are Catalog, Sets, Builds, and Settings', () {
    expect(Destiny2WindowsApp.navLabels, [
      'Catalog',
      'Sets',
      'Builds',
      'Settings',
    ]);
    expect(Destiny2WindowsApp.catalogNavIndex, 0);
    expect(Destiny2WindowsApp.setsNavIndex, 1);
    expect(Destiny2WindowsApp.buildsMockNavIndex, 2);
    expect(Destiny2WindowsApp.settingsNavIndex, 3);
  });

  testWidgets('NavigationRail shows Catalog, Sets, Builds, Settings', (
    tester,
  ) async {
    // Wide surface avoids Catalog filter-bar overflow when Catalog is on stage.
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Destiny2WindowsApp(services: services));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_nav_rail')), findsOneWidget);
    expect(find.byKey(const Key('host_nav_rail')), findsNothing);
    expect(find.text('Catalog'), findsWidgets);
    expect(find.text('Sets'), findsWidgets);
    expect(find.text('Builds'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Warlocks'), findsNothing);
    expect(
      find.byKey(const Key('catalog_page'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('sets_library_page'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('builds_mock_page_host'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('warlock_builds_page'), skipOffstage: false),
      findsNothing,
    );

    expect(find.text('Loadouts'), findsNothing);
    expect(find.text('Build'), findsNothing);
    expect(find.text('Synergy'), findsNothing);
  });

  testWidgets('New UI rail is default and keeps IndexedStack page states',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Destiny2WindowsApp(services: services));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_nav_rail')), findsOneWidget);

    final pageKeys = <Key>[
      const Key('catalog_page'),
      const Key('sets_library_page'),
      const Key('builds_mock_page_host'),
      const Key('settings_page'),
    ];
    final before = {
      for (final key in pageKeys)
        key: tester.state(
          find.byKey(key, skipOffstage: false),
        ),
    };

    final rail = tester.widget<NavigationRail>(
      find.descendant(
        of: find.byKey(const Key('new_ui_nav_rail')),
        matching: find.byType(NavigationRail),
      ),
    );
    rail.onDestinationSelected!(Destiny2WindowsApp.settingsNavIndex);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_settings_page')), findsOneWidget);
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    expect(find.text('New UI (preview)'), findsNothing);
    expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);

    for (final key in pageKeys) {
      expect(
        identical(
          before[key],
          tester.state(find.byKey(key, skipOffstage: false)),
        ),
        isTrue,
        reason: '$key state was remounted after Settings nav',
      );
    }
  });

  testWidgets(
      'BuildsMockPage loads New UI backups and apply log on post-activation toggle',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final controller = BuildsMockController();
    addTearDown(controller.dispose);
    var backupLoads = 0;
    var applyLogLoads = 0;

    Widget buildHost({required bool isActive, required bool newUiEnabled}) {
      return MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: BuildsMockPage(
          controller: controller,
          storageRoot: services.storageRoot,
          isActive: isActive,
          newUiEnabled: newUiEnabled,
          backupStoreFactoryForTest: (_) {
            backupLoads++;
            return MemoryCharacterBackupStore();
          },
          applyLogStoreFactoryForTest: (_) {
            applyLogLoads++;
            return MemoryApplyLogStore();
          },
        ),
      );
    }

    await tester.pumpWidget(buildHost(isActive: false, newUiEnabled: false));
    await tester.pump();
    final counts = <List<int>>[
      [backupLoads, applyLogLoads],
    ];

    // First activation in Legacy mode does not load New UI backups/apply log.
    await tester.pumpWidget(buildHost(isActive: true, newUiEnabled: false));
    await tester.pump();
    counts.add([backupLoads, applyLogLoads]);

    // Deactivate then re-activate in the same rebuild that enables New UI.
    await tester.pumpWidget(buildHost(isActive: false, newUiEnabled: false));
    await tester.pump();
    await tester.pumpWidget(buildHost(isActive: true, newUiEnabled: true));
    await tester.pump();
    counts.add([backupLoads, applyLogLoads]);

    expect(counts, [
      [0, 0],
      [0, 0],
      [1, 1],
    ]);
  });
}
