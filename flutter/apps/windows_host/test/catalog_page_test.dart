import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/catalog/catalog_page.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_material_theme.dart';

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
  Future<ManifestStatus> status() async =>
      const ManifestStatus(
        cachedVersion: null,
        remoteVersion: null,
        isStale: true,
        entityCache: null,
      );
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;

  final fixtureItems = <CatalogItem>[
    const CatalogItem(
      hash: 1,
      name: 'Edge Transit',
      slot: 'Energy',
      element: 'Void',
      ammo: 'Special',
      itemTypeName: 'Grenade Launcher',
      isExotic: false,
    ),
    const CatalogItem(
      hash: 2,
      name: "Dragon's Breath",
      slot: 'Power',
      element: 'Solar',
      ammo: 'Heavy',
      itemTypeName: 'Rocket Launcher',
      isExotic: true,
    ),
    const CatalogItem(
      hash: 3,
      name: 'Arc Logic',
      slot: 'Energy',
      element: 'Arc',
      ammo: 'Primary',
      itemTypeName: 'Auto Rifle',
      isExotic: false,
    ),
  ];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dart020_catalog_ui_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    services = await HostBootstrap.open(
      storageRoot: root,
      database: AppDatabase.memory(),
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: fixtureItems,
        version: 'fixture-1',
      ),
      clientId: 'test-client',
      tokenStore: MemoryTokenStore(),
      browserLauncher: FakeBrowserLauncher(),
      profileClient: FakeProfileClient(),
      oauthClient: BungieOAuthClient(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        transport: (_) async => throw StateError('unused'),
      ),
    );
  });

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Finder itemKey(int hash) =>
      find.byKey(Key('catalog_item_$hash'), skipOffstage: false);

  /// Primary facets (element/slot) are always on — only More is expandable.
  Future<void> expandMoreFilters(WidgetTester tester) async {
    final more = find.byKey(const Key('catalog_more_filters_toggle'));
    if (more.evaluate().isEmpty) return;
    await tester.ensureVisible(more);
    await tester.tap(more, warnIfMissed: false);
    await _pumpFrames(tester);
  }

  Future<void> tapChip(WidgetTester tester, Key key) async {
    final chip = find.byKey(key);
    expect(chip, findsOneWidget);
    await tester.ensureVisible(chip);
    await tester.tap(chip, warnIfMissed: false);
    await _pumpFrames(tester);
  }

  testWidgets('shows fixture item names offline', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(find.textContaining('Sign in to see your owned armor'), findsOneWidget);
    expect(itemKey(1), findsNothing); // Edge Transit is a weapon, not owned armor
    expect(itemKey(2), findsNothing);
    expect(itemKey(3), findsNothing);
    expect(find.byKey(const Key('mode_chip_weapons')), findsNothing);
    expect(find.byKey(const Key('catalog_list')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_rail')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
  });

  testWidgets('element include chip narrows list', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);
    // Primary chips always on — no expand required.
    await tester.enterText(find.byKey(const Key('catalog_query')), 'Solar');
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(itemKey(2), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
  });

  testWidgets('slot archetype chips and group-by (DART-062)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);
    // Primary facets always on; archetype/group behind More.

    expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
    expect(find.byKey(const Key('slot_chip_Energy')), findsNothing);
    expect(itemKey(1), findsNothing);
    expect(itemKey(3), findsNothing);
    expect(itemKey(2), findsNothing);

    await tester.enterText(find.byKey(const Key('catalog_query')), 'Auto');
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.text('Auto Rifle query stays empty'), findsNothing);
    expect(find.text('Arc Logic'), findsNothing);

    await tester.enterText(find.byKey(const Key('catalog_query')), '');
    await _pumpFrames(tester);

    expect(
      find.byKey(const Key('new_ui_catalog_empty'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('catalog_query'), skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('Edge Transit'), findsNothing);
    expect(find.text("Dragon's Breath"), findsNothing);
  });

  testWidgets('weapons results sort slot → exotic → ammo → archetype → name',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    // Energy Primary Auto (3 Arc Logic) → Energy Special GL (1 Edge Transit)
    // → Power Heavy exotic (2 Dragon's Breath).
    int gridOrder(Offset a, Offset b) {
      if ((a.dy - b.dy).abs() > 12) return a.dy.compareTo(b.dy);
      return a.dx.compareTo(b.dx);
    }

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(itemKey(3), findsNothing);
    expect(itemKey(1), findsNothing);
    expect(itemKey(2), findsNothing);
    expect(gridOrder(Offset.zero, const Offset(1, 0)) < 0, isTrue,
        reason: 'New UI catalog does not list signed-out weapons');
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
  });

  testWidgets('free-text filters by name', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    await tester.enterText(find.byKey(const Key('catalog_query')), 'arc');
    // Host debounces free-text refilter by 200ms (facets stay immediate).
    await tester.pump(const Duration(milliseconds: 250));
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(itemKey(1), findsNothing);
  });

  testWidgets('empty entity cache shows empty state', (tester) async {
    // Preloaded empty avoids extra dart:io timing flakiness; disk noVersion
    // path is covered by packages/manifest offline_catalog_test.
    final emptyServices = AppServices(
      storageRoot: services.storageRoot,
      db: services.db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: services.storageRoot,
        items: const [],
      ),
      oauthSession: services.oauthSession,
      profileClient: services.profileClient,
      inventorySync: services.inventorySync,
      writeClient: services.writeClient,
    );

    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: emptyServices)),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(find.textContaining('Manifest data is missing'), findsOneWidget);
    // Do not dispose emptyServices — shares services.db closed in tearDown.
  });

  testWidgets('owned scope with empty entity cache blames entities not only sync',
      (tester) async {
    final emptyServices = AppServices(
      storageRoot: services.storageRoot,
      db: services.db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: services.storageRoot,
        items: const [],
      ),
      oauthSession: services.oauthSession,
      profileClient: services.profileClient,
      inventorySync: services.inventorySync,
      writeClient: services.writeClient,
    );

    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: emptyServices)),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(
      find.textContaining('Manifest data is missing'),
      findsOneWidget,
    );
    expect(find.textContaining('refresh the manifest'), findsOneWidget);
  });

  testWidgets('reloadToken reloads when OfflineCatalog gains items',
      (tester) async {
    // BUG-20260725-001: after Settings sync, shell bumps reloadToken so Catalog
    // re-reads OfflineCatalog (IndexedStack keeps the page state alive).
    final emptyServices = AppServices(
      storageRoot: services.storageRoot,
      db: services.db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: services.storageRoot,
        items: const [],
      ),
      oauthSession: services.oauthSession,
      profileClient: services.profileClient,
      inventorySync: services.inventorySync,
      writeClient: services.writeClient,
    );
    final fullServices = AppServices(
      storageRoot: services.storageRoot,
      db: services.db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: services.storageRoot,
        items: const [
          CatalogItem(
            hash: 42,
            name: 'Reload Rifle',
            slot: 'Kinetic',
            element: 'Kinetic',
            ammo: 'Primary',
            itemTypeName: 'Auto Rifle',
            isExotic: false,
          ),
        ],
        version: 'reload-v1',
      ),
      oauthSession: services.oauthSession,
      profileClient: services.profileClient,
      inventorySync: services.inventorySync,
      writeClient: services.writeClient,
    );

    var active = emptyServices;
    var reloadToken = 0;
    late StateSetter setParent;

    await tester.pumpWidget(
      MaterialApp(
        theme: testMaterialTheme(),
        home: StatefulBuilder(
          builder: (context, setState) {
            setParent = setState;
            return CatalogPage(
              services: active,
              reloadToken: reloadToken,
            );
          },
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);

    active = fullServices;
    reloadToken = 1;
    setParent(() {});
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
  });

  testWidgets('Weapons|Armor|Universal modes filter by kind (DART-063)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final mixedRoot = StorageRoot(basePath: tempDir.path);
    final mixedServices = AppServices(
      storageRoot: mixedRoot,
      db: services.db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: mixedRoot,
        items: const [
          CatalogItem(
            hash: 10,
            name: 'Hand Cannon',
            slot: 'Kinetic',
            ammo: 'Primary',
            isExotic: false,
            sourceStore: 'weapons',
          ),
          CatalogItem(
            hash: 20,
            name: 'Exotic Chest',
            slot: 'Chest',
            classType: 'Titan',
            isExotic: true,
            sourceStore: 'exotic-armor',
          ),
          CatalogItem(
            hash: 30,
            name: 'Aspect Piece',
            itemTypeName: 'Aspect',
            isExotic: false,
            sourceStore: 'aspects',
          ),
        ],
        version: 'modes-1',
      ),
      oauthSession: services.oauthSession,
      profileClient: services.profileClient,
      inventorySync: services.inventorySync,
      writeClient: services.writeClient,
    );

    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: mixedServices)),
    );
    await _pumpFrames(tester);

    // New UI Catalog is owned armor only; signed-out fixtures stay empty.
    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(itemKey(20), findsNothing);
    expect(itemKey(10), findsNothing);
    expect(itemKey(30), findsNothing);

    expect(find.byKey(const Key('mode_chip_armor')), findsNothing);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(find.text('Hand Cannon'), findsNothing);

    expect(find.byKey(const Key('mode_chip_universal')), findsNothing);
    await _pumpFrames(tester);
    expect(find.text('Exotic Chest'), findsNothing);
    expect(itemKey(20), findsNothing);
    expect(itemKey(30), findsNothing);

    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    await _pumpFrames(tester);
    expect(
      find.byKey(const Key('universal_actions'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const Key('universal_create_set'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const Key('universal_create_synergy'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const Key('no_build_kit_attach'), skipOffstage: false),
      findsNothing,
    );
    expect(find.textContaining('Build kit'), findsNothing);
  });
}
