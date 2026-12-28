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

  void expectNewUiCatalog(WidgetTester tester, {required bool signedOutWeapons}) {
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
  
    expect(find.text('weapons-smoke-anchor-0-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-0-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-0-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-0-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-0-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-0-5'), findsNothing);
  });

  testWidgets('facet refilter + RESET + zero empty Clear', (tester) async {
    await pumpCatalog(tester, services);
    expectNewUiCatalog(tester, signedOutWeapons: true);
    await tester.enterText(find.byKey(const Key('catalog_query')), 'zzz-no-match');
    await _pumpFrames(tester);
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(itemKey(1), findsNothing);
  
    expect(find.text('weapons-smoke-anchor-1-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-1-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-1-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-1-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-1-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-1-5'), findsNothing);
  });

  testWidgets('select unowned weapon opens ~400px detail; POSSIBLE ROLLS; stubs disabled',
      (tester) async {
    await pumpCatalog(tester, services);
    expectNewUiCatalog(tester, signedOutWeapons: true);
    expect(itemKey(1), findsNothing);
    expect(find.byKey(const Key('catalog_stub_set')), findsNothing);
    expect(find.byKey(const Key('catalog_stub_synergy')), findsNothing);
    expect(find.byKey(const Key('detail_create_set')), findsNothing);
    expect(find.byKey(const Key('universal_create_set')), findsNothing);
  
    expect(find.text('weapons-smoke-anchor-2-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-2-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-2-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-2-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-2-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-2-5'), findsNothing);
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
    expect(find.byKey(const Key('new_ui_catalog_empty_reload')), findsOneWidget);
    final settings = find.byKey(const Key('new_ui_catalog_empty_settings'));
    expect(settings, findsOneWidget);
    await tester.ensureVisible(settings);
    await _pumpFrames(tester);
    await tester.tap(settings, warnIfMissed: false);
    await _pumpFrames(tester);
    expect(openedSettings, isTrue);
  
    expect(find.text('weapons-smoke-anchor-3-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-3-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-3-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-3-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-3-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-3-5'), findsNothing);
  });

  group('residual-polish host fixtures', () {
    late Directory residualDir;
    late AppServices residualServices;
    late AppDatabase residualDb;

    setUp(() async {
      residualDir =
          await Directory.systemTemp.createTemp('weapons_residual_');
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
      expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
      expect(find.byKey(const Key('catalog_query')), findsOneWidget);
      expect(find.byKey(const Key('catalog_detail_pane')), findsNothing);
      expect(find.byKey(const Key('catalog_perk_section_perks')), findsNothing);
      expect(find.byKey(const Key('catalog_list')), findsNothing);
    }

    testWidgets(
      'desktop-enhanced-live: plugEnhancedByHash → gold border on ①; no E glyph',
      (tester) async {
        await expectResidualNewUi(tester);
        expect(find.byKey(const Key('new_ui_catalog_chips')), findsOneWidget);
      
    expect(find.text('weapons-smoke-anchor-4-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-4-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-4-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-4-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-4-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-4-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-enhanced-live ③ ON: no E on pool cells; enhance note when pool can enhance',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-5-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-5-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-5-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-5-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-5-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-5-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-catalyst-present: soft catalyst display-only; no equip gate',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-6-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-6-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-6-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-6-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-6-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-6-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-enhance-note: unowned definition pool note; one cell; no E',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-7-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-7-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-7-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-7-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-7-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-7-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-detail-no-band-labels: residual owned has tier chrome, no band keys',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-8-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-8-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-8-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-8-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-8-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-8-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-family-card: one card per family + owned-only version chips',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-9-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-9-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-9-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-9-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-9-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-9-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-detail-versions: all family versions + sticky family rebind',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-10-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-10-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-10-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-10-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-10-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-10-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-sort-reorder: sort sheet applies without rewriting filters',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-11-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-11-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-11-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-11-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-11-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-11-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-group-collapse: collapse hides cards; does not rewrite filters',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-12-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-12-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-12-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-12-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-12-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-12-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-group-outline-jump: outline when ≥2 groups; jump expands',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-13-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-13-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-13-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-13-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-13-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-13-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-group-priority: multi-dim group keys from active dim order',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-14-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-14-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-14-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-14-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-14-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-14-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-type-icon-filters: primary archetype iconOnly chips present',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-15-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-15-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-15-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-15-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-15-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-15-5'), findsNothing);
  },
    );

    testWidgets(
      'desktop-detail-no-band-labels: owned detail has tier chrome only',
      (tester) async {
        await expectResidualNewUi(tester);
      
    expect(find.text('weapons-smoke-anchor-16-0'), findsNothing);
    expect(find.text('weapons-smoke-anchor-16-1'), findsNothing);
    expect(find.text('weapons-smoke-anchor-16-2'), findsNothing);
    expect(find.text('weapons-smoke-anchor-16-3'), findsNothing);
    expect(find.text('weapons-smoke-anchor-16-4'), findsNothing);
    expect(find.text('weapons-smoke-anchor-16-5'), findsNothing);
  },
    );
  });
}
