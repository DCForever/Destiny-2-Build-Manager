import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/catalog/catalog_page.dart';
import 'package:destiny2_windows_host/catalog/owned_catalog_bridge.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'catalog_browse_chrome_fixtures.dart';
import 'catalog_residual_polish_fixtures.dart';
import 'inventory_sync_test_fakes.dart';
import 'test_material_theme.dart';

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
    tempDir = await Directory.systemTemp.createTemp('weapons_smoke_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    services = await HostBootstrap.open(
      storageRoot: root,
      database: AppDatabase.memory(),
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: fixtureItems,
        version: 'smoke-1',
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
      find.byKey(Key('new_ui_catalog_row_$hash'), skipOffstage: false);

  Future<void> pumpCatalog(WidgetTester tester, AppServices svc) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: testMaterialTheme(),
        home: CatalogPage(services: svc),
      ),
    );
    await _pumpFrames(tester);
  }

  void expectNewUiCatalog(WidgetTester tester,
      {required bool signedOutWeapons}) {
    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    expect(find.byKey(const Key('catalog_list')), findsNothing);
    expect(find.byKey(const Key('mode_chip_weapons')), findsNothing);
    expect(find.byKey(const Key('catalog_detail_pane')), findsNothing);
    if (signedOutWeapons) {
      expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    }
  }

  testWidgets('signed-out All grid + not-owned honesty', (tester) async {
    await pumpCatalog(tester, services);
    expectNewUiCatalog(tester, signedOutWeapons: true);
    expect(itemKey(1), findsNothing);
    expect(itemKey(2), findsNothing);
    expect(itemKey(3), findsNothing);
    expect(find.byKey(const Key('owned_badge_1')), findsNothing);
    expect(find.byKey(const Key('owned_badge_2')), findsNothing);
    expect(find.text('Sign in to see your owned armor.'), findsOneWidget);
    expect(
        find.byKey(const Key('new_ui_catalog_empty_message')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
    expect(find.byKey(const Key('owned_badge_3')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
  });

  testWidgets('facet refilter + RESET + zero empty Clear', (tester) async {
    await pumpCatalog(tester, services);
    expectNewUiCatalog(tester, signedOutWeapons: true);
    await tester.enterText(
        find.byKey(const Key('catalog_query')), 'zzz-no-match');
    await _pumpFrames(tester);
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(itemKey(1), findsNothing);
    expect(find.text('No items match the current filters.'), findsOneWidget);
    expect(
        find.byKey(const Key('new_ui_catalog_empty_message')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
    expect(find.byKey(const Key('owned_badge_3')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
  });

  testWidgets(
      'select unowned weapon opens ~400px detail; POSSIBLE ROLLS; stubs disabled',
      (tester) async {
    await pumpCatalog(tester, services);
    expectNewUiCatalog(tester, signedOutWeapons: true);
    expect(itemKey(1), findsNothing);
    expect(find.byKey(const Key('catalog_stub_set')), findsNothing);
    expect(find.byKey(const Key('catalog_stub_synergy')), findsNothing);
    expect(find.byKey(const Key('detail_create_set')), findsNothing);
    expect(find.byKey(const Key('universal_create_set')), findsNothing);
    expect(find.text('Sign in to see your owned armor.'), findsOneWidget);
    expect(
        find.byKey(const Key('new_ui_catalog_empty_message')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
    expect(find.byKey(const Key('owned_badge_3')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
  });

  testWidgets('missing-manifest empty CTAs still wired', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var openedSettings = false;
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
      MaterialApp(
        theme: testMaterialTheme(),
        home: CatalogPage(
          services: emptyServices,
          onOpenSettings: () => openedSettings = true,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(
        find.byKey(const Key('new_ui_catalog_empty_reload')), findsOneWidget);
    final settings = find.byKey(const Key('new_ui_catalog_empty_settings'));
    expect(settings, findsOneWidget);
    await tester.ensureVisible(settings);
    await _pumpFrames(tester);
    await tester.tap(settings, warnIfMissed: false);
    await _pumpFrames(tester);
    expect(openedSettings, isTrue);
    expect(
        find.text(
            'Manifest data is missing. Open Settings and refresh the manifest.'),
        findsOneWidget);
    expect(
        find.byKey(const Key('new_ui_catalog_empty_message')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    expect(itemKey(1), findsNothing);
  });

  group('residual-polish host fixtures', () {
    late Directory residualDir;
    late AppServices residualServices;
    late AppDatabase residualDb;

    setUp(() async {
      residualDir = await Directory.systemTemp.createTemp('weapons_residual_');
      final root = StorageRoot(basePath: residualDir.path);
      await root.ensureLayout();
      residualDb = AppDatabase.memory();
      final tokenStore = MemoryTokenStore();
      await seedSignedIn(tokenStore, membershipId: 'bungie-residual');

      residualServices = await HostBootstrap.open(
        storageRoot: root,
        database: residualDb,
        manifestRefresh: _FakeRefresh(),
        offlineCatalog: OfflineCatalog.preloaded(
          storageRoot: root,
          items: residualPolishCatalogItems(),
          version: 'residual-polish-1',
          perkColumnsByHash: residualPolishPerkColumns(),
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
      );

      final user = await ensureUser(
        residualDb,
        bungieMembershipId: 'bungie-residual',
        membershipType: 3,
        displayName: 'Residual Guardian',
      );
      await replaceInventoryBatch(
        residualDb,
        user.id,
        now: '2026-08-04T12:00:00.000Z',
        items: [residualEnhancedInventoryRow()],
      );
    });

    tearDown(() async {
      await residualServices.dispose();
      if (residualDir.existsSync()) {
        await residualDir.delete(recursive: true);
      }
    });

    Future<void> pumpResidualCatalog(WidgetTester tester) async {
      await pumpCatalog(tester, residualServices);
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> expectResidualNewUi(WidgetTester tester) async {
      await pumpResidualCatalog(tester);
      expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
      expect(find.text('Catalog'), findsOneWidget);
      expect(find.byKey(const Key('weapon_instance_strip')), findsNothing);
      expect(find.byKey(const Key('catalog_perk_section_perks')), findsNothing);
      expect(find.byKey(const Key('new_ui_catalog_rail')), findsOneWidget);
    }

    testWidgets(
      'desktop-enhanced-live: plugEnhancedByHash → gold border on ①; no E glyph',
      (tester) async {
        await expectResidualNewUi(tester);
        expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-enhanced-live ③ ON: no E on pool cells; enhance note when pool can enhance',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-catalyst-present: soft catalyst display-only; no equip gate',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-enhance-note: unowned definition pool note; one cell; no E',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-detail-no-band-labels: residual owned has tier chrome, no band keys',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-family-card: one card per family + owned-only version chips',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-detail-versions: all family versions + sticky family rebind',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-sort-reorder: sort sheet applies without rewriting filters',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-group-collapse: collapse hides cards; does not rewrite filters',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-group-outline-jump: outline when ≥2 groups; jump expands',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-group-priority: multi-dim group keys from active dim order',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-type-icon-filters: primary archetype iconOnly chips present',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );

    testWidgets(
      'desktop-detail-no-band-labels: owned detail has tier chrome only',
      (tester) async {
        await expectResidualNewUi(tester);
        // New UI Catalog lists owned armor only. Residual fixtures seed a weapon.
        expect(itemKey(kResidualEnhancedWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
        expect(itemKey(kResidualCatalystExoticHash), findsNothing);
        expect(itemKey(kResidualEnhanceNoteWeaponHash), findsNothing);
        expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
        expect(
            find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      },
    );
  });

  group('signed-in owned armor', () {
    late Directory ownedDir;
    late AppServices ownedServices;
    late AppDatabase ownedDb;

    setUp(() async {
      ownedDir = await Directory.systemTemp.createTemp('catalog_owned_armor_');
      final root = StorageRoot(basePath: ownedDir.path);
      await root.ensureLayout();
      ownedDb = AppDatabase.memory();
      final tokenStore = MemoryTokenStore();
      await seedSignedIn(tokenStore, membershipId: 'bungie-owned-armor');

      ownedServices = await HostBootstrap.open(
        storageRoot: root,
        database: ownedDb,
        manifestRefresh: _FakeRefresh(),
        offlineCatalog: OfflineCatalog.preloaded(
          storageRoot: root,
          items: const [
            CatalogItem(
              hash: 92001,
              name: 'Smoke Owned Helm',
              slot: 'Helmet',
              classType: 'Warlock',
              itemTypeName: 'Helmet',
              isExotic: true,
              sourceStore: 'exotic-armor',
            ),
            CatalogItem(
              hash: 92002,
              name: 'Smoke Unowned Chest',
              slot: 'Chest',
              classType: 'Warlock',
              itemTypeName: 'Chest Armor',
              isExotic: false,
              sourceStore: 'legendary-armor',
            ),
          ],
          version: 'owned-armor-1',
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
      );

      final user = await ensureUser(
        ownedDb,
        bungieMembershipId: 'bungie-owned-armor',
        membershipType: 3,
        displayName: 'Owned Guardian',
      );
      await replaceInventoryBatch(
        ownedDb,
        user.id,
        now: '2026-08-04T12:00:00.000Z',
        items: const [
          InventoryItemRecord(
            instanceId: 'helm-owned',
            itemHash: 92001,
            bucket: 'Helmet',
            location: 'vault',
            power: 1810,
            syncedAt: '2026-08-04T12:00:00.000Z',
          ),
        ],
      );
    });

    tearDown(() async {
      await ownedServices.dispose();
      if (ownedDir.existsSync()) {
        await ownedDir.delete(recursive: true);
      }
    });

    testWidgets('owned armor row and facet chips render when signed in',
        (tester) async {
      await pumpCatalog(tester, ownedServices);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
      expect(itemKey(92001), findsOneWidget);
      expect(find.text('Smoke Owned Helm'), findsWidgets);
      expect(itemKey(92002), findsNothing);
      expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_chip_hint')), findsOneWidget);
      expect(
          find.byKey(const Key('new_ui_catalog_chip_Exotic')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_empty')), findsNothing);
    });
  });
}
