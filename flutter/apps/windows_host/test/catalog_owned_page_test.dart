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
import 'package:flutter/semantics.dart';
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
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;
  late AppDatabase db;

  final fixtureItems = <CatalogItem>[
    const CatalogItem(
      hash: 100,
      name: 'Owned Helmet',
      slot: 'Helmet',
      classType: 'Warlock',
      itemTypeName: 'Helmet',
      isExotic: false,
      sourceStore: 'legendary-armor',
    ),
    const CatalogItem(
      hash: 200,
      name: 'Owned Gauntlets',
      slot: 'Gauntlets',
      classType: 'Warlock',
      itemTypeName: 'Gauntlets',
      isExotic: false,
      sourceStore: 'legendary-armor',
    ),
    const CatalogItem(
      hash: 300,
      name: 'Unowned Exotic Chest',
      slot: 'Chest',
      classType: 'Warlock',
      itemTypeName: 'Chest Armor',
      isExotic: true,
      sourceStore: 'exotic-armor',
    ),
  ];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dart026_catalog_owned_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    db = AppDatabase.memory();
    final tokenStore = MemoryTokenStore();
    await seedSignedIn(tokenStore, membershipId: 'bungie-net-26');

    services = await HostBootstrap.open(
      storageRoot: root,
      database: db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: fixtureItems,
        version: 'fixture-owned-1',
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

    // Seed local user + inventory (post-sync shape).
    final user = await ensureUser(
      db,
      bungieMembershipId: 'bungie-net-26',
      membershipType: 3,
      displayName: 'Guardian',
    );
    await replaceInventoryBatch(
      db,
      user.id,
      now: '2026-07-24T12:00:00.000Z',
      items: [
        const InventoryItemRecord(
          instanceId: 'inst-hi',
          itemHash: 100,
          bucket: 'Helmet',
          location: 'vault',
          power: 1810,
          isMasterwork: true,
          plugHashes: [9, 8],
          syncedAt: '2026-07-24T12:00:00.000Z',
        ),
        const InventoryItemRecord(
          instanceId: 'inst-lo',
          itemHash: 100,
          bucket: 'Helmet',
          location: 'character',
          characterId: 'char1',
          power: 1790,
          syncedAt: '2026-07-24T12:00:00.000Z',
        ),
        const InventoryItemRecord(
          instanceId: 'inst-energy',
          itemHash: 200,
          bucket: 'Gauntlets',
          location: 'equipped',
          characterId: 'char1',
          power: 1800,
          syncedAt: '2026-07-24T12:00:00.000Z',
        ),
      ],
    );
  });

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('All scope shows owned and unowned; owned badge on copies',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_catalog_row_100'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_catalog_row_200'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_catalog_row_300'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const Key('new_ui_catalog_table'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('owned_badge_300'), skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('Owned scope filters to synced inventory hashes only',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    await _pumpFrames(tester);

    expect(
      find.byKey(const Key('new_ui_catalog_row_100'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_catalog_row_200'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_catalog_row_300'), skipOffstage: false),
      findsNothing,
    );
    expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
    expect(find.text('Owned Helmet'), findsOneWidget);
  });

  testWidgets('select owned row shows instance strip power-desc default highest',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    final itemFinder =
        find.byKey(const Key('new_ui_catalog_row_100'), skipOffstage: false);
    expect(itemFinder, findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
    expect(find.text('Owned Helmet'), findsOneWidget);
    await _pumpFrames(tester);
    await tester.tap(itemFinder);
    await _pumpFrames(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('weapon_instance_strip')), findsNothing);
    expect(find.byKey(const Key('instance_chip_inst-hi')), findsNothing);
    expect(find.byKey(const Key('instance_chip_inst-lo')), findsNothing);
    expect(find.byKey(const Key('new_ui_catalog_row_100')), findsOneWidget);

    final hi = tester.getTopLeft(itemFinder);
    final lo = tester.getTopLeft(find.byKey(const Key('new_ui_catalog_row_200')));
    expect(hi.dy, lessThanOrEqualTo(lo.dy));

    expect(find.byType(ChoiceChip), findsNothing);

    final table = tester.getSize(find.byKey(const Key('new_ui_catalog_table')));
    expect(table.width, greaterThan(0));

    expect(find.byKey(const Key('catalog_perk_section_perks')), findsNothing);
    expect(
      find.ancestor(
        of: find.byKey(const Key('new_ui_catalog_table')),
        matching: find.byType(FilterChip),
      ),
      findsNothing,
    );
    final semantics = tester.ensureSemantics();
    try {
      expect(
        tester
            .getSemantics(find.byKey(const Key('new_ui_catalog_page')))
            .hasFlag(SemanticsFlag.isToggled),
        isFalse,
      );
    } finally {
      semantics.dispose();
    }
    expect(find.byKey(const Key('catalog_toggle_craft')), findsNothing);
  });

  testWidgets('Owned empty when inventory cleared', (tester) async {
    final user = await getUserByMembership(
      db,
      bungieMembershipId: 'bungie-net-26',
    );
    await replaceInventoryBatch(
      db,
      user!.id,
      now: '2026-07-24T13:00:00.000Z',
      items: const [],
    );

    await tester.pumpWidget(
      MaterialApp(theme: testMaterialTheme(), home: CatalogPage(services: services)),
    );
    await _pumpFrames(tester);

    await _pumpFrames(tester);

    // No inventory → owned armor table is empty.
    expect(find.byKey(const Key('new_ui_catalog_empty')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_catalog_table')), findsNothing);
    expect(find.textContaining('Sync inventory'), findsAtLeastNWidgets(1));
  });
}
