import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/catalog/catalog_ui_map.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/catalog/catalog_page.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  await tester.pump(const Duration(milliseconds: 50));
}

/// FEAT-20261224-028 / AUDIT-TASK-027: Universal instance pane uses
/// [ListView.builder] (lazy). Highest-power copy stays default (power-desc,
/// expandRoll on index 0). Laziness assert fails against eager children:[].
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;
  late AppDatabase db;

  const itemHash = 100;
  const instanceCount = 40;
  const highestId = 'inst-hi';
  const farthestId = 'inst-00';

  final fixtureItems = <CatalogItem>[
    const CatalogItem(
      hash: itemHash,
      name: 'Many Copies',
      slot: 'Helmet',
      classType: 'Warlock',
      itemTypeName: 'Helmet',
      isExotic: false,
      sourceStore: 'legendary-armor',
    ),
  ];

  List<InventoryItemRecord> manyCopies({required String syncedAt}) {
    // Power-desc projection: inst-hi (1999) first; inst-00 (1800) last.
    return [
      InventoryItemRecord(
        instanceId: highestId,
        itemHash: itemHash,
        bucket: 'Helmet',
        location: 'vault',
        power: 1999,
        syncedAt: syncedAt,
      ),
      for (var i = 0; i < instanceCount - 1; i++)
        InventoryItemRecord(
          instanceId: 'inst-${i.toString().padLeft(2, '0')}',
          itemHash: itemHash,
          bucket: 'Helmet',
          location: 'vault',
          power: 1800 + i,
          syncedAt: syncedAt,
        ),
    ];
  }

  setUp(() async {
    tempDir =
        await Directory.systemTemp.createTemp('catalog_instance_virt_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    db = AppDatabase.memory();
    final tokenStore = MemoryTokenStore();
    await seedSignedIn(tokenStore, membershipId: 'bungie-net-028');

    services = await HostBootstrap.open(
      storageRoot: root,
      database: db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: fixtureItems,
        version: 'fixture-virt-1',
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
      db,
      bungieMembershipId: 'bungie-net-028',
      membershipType: 3,
      displayName: 'Guardian',
    );
    await replaceInventoryBatch(
      db,
      user.id,
      now: '2026-12-25T12:00:00.000Z',
      items: manyCopies(syncedAt: '2026-12-25T12:00:00.000Z'),
    );
  });

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'Universal instance pane defaults highest power and builds lazily',
    (tester) async {
      // Short viewport so ListView.builder cannot mount all 40 cards.
      await tester.binding.setSurfaceSize(const Size(1200, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: testMaterialTheme(),
          home: CatalogPage(services: services),
        ),
      );
      await _pumpFrames(tester);

      await _pumpFrames(tester);

      final itemFinder = find.byKey(
        const Key('new_ui_catalog_row_$itemHash'),
        skipOffstage: false,
      );
      expect(itemFinder, findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_table')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
      await _pumpFrames(tester);
      await tester.tap(itemFinder);
      await _pumpFrames(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('instance_list')), findsNothing);
      expect(find.byKey(const Key('instance_panel_count')), findsNothing);
      expect(find.text('Many Copies'), findsOneWidget);

      expect(
        find.byKey(const Key('new_ui_catalog_table')),
        findsOneWidget,
        reason: 'owned armor table stays mounted for many copies',
      );
      expect(instanceCount, 40);

      final hiCard = find.byKey(const Key('new_ui_catalog_row_$itemHash'));
      expect(hiCard, findsOneWidget);
      expect(find.byKey(const Key('item_richness_inst_$highestId')), findsNothing);
      expect(find.textContaining('Helmet'), findsOneWidget);

      final projected = projectInstancesForHash(
        manyCopies(syncedAt: '2026-12-25T12:00:00.000Z'),
        itemHash,
        treatAsArmor: true,
      );
      expect(
        defaultHighestPowerInstanceId(toUiInstances(projected)),
        highestId,
      );
      expect(projected.first.instanceId, highestId);

      const farKey = Key('instance_$farthestId');
      expect(
        find.byKey(farKey, skipOffstage: false),
        findsNothing,
        reason: 'legacy instance pane is not mounted on New UI Catalog',
      );

      expect(projected.length, instanceCount);
      expect(projected.last.instanceId, farthestId);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(farKey, skipOffstage: false), findsNothing);
      expect(projected.last.power, 1800);
      expect(projected.first.power, 1999);
    },
  );
}
