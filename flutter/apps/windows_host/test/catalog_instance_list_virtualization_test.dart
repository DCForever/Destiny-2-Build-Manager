import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart'
    hide CatalogItem, CatalogInstanceProjection, ResolvedPlugCard;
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
      slot: 'Kinetic',
      element: 'Kinetic',
      ammo: 'Primary',
      itemTypeName: 'Hand Cannon',
      isExotic: false,
    ),
  ];

  List<InventoryItemRecord> manyCopies({required String syncedAt}) {
    // Power-desc projection: inst-hi (1999) first; inst-00 (1800) last.
    return [
      InventoryItemRecord(
        instanceId: highestId,
        itemHash: itemHash,
        bucket: 'Kinetic',
        location: 'vault',
        power: 1999,
        syncedAt: syncedAt,
      ),
      for (var i = 0; i < instanceCount - 1; i++)
        InventoryItemRecord(
          instanceId: 'inst-${i.toString().padLeft(2, '0')}',
          itemHash: itemHash,
          bucket: 'Kinetic',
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

      await tester.tap(find.byKey(const Key('mode_chip_universal')));
      await _pumpFrames(tester);

      final itemFinder =
          find.byKey(const Key('catalog_item_$itemHash'), skipOffstage: false);
      expect(itemFinder, findsOneWidget);
      final listScrollable = find
          .descendant(
            of: find.byKey(const Key('catalog_list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        itemFinder,
        64,
        scrollable: listScrollable,
      );
      await _pumpFrames(tester);
      await tester.tap(itemFinder);
      await _pumpFrames(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('instance_list')), findsOneWidget);
      expect(find.byKey(const Key('instance_panel_count')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('instance_panel_count'))).data,
        contains('$instanceCount owned'),
      );

      // Virtualization proof: ListView.builder → SliverChildBuilderDelegate.
      // Eager ListView(children: [...]) uses SliverChildListDelegate and fails.
      final listView =
          tester.widget<ListView>(find.byKey(const Key('instance_list')));
      expect(
        listView.childrenDelegate,
        isA<SliverChildBuilderDelegate>(),
        reason: 'instance pane must use ListView.builder, not children:[]',
      );
      final builderDelegate =
          listView.childrenDelegate as SliverChildBuilderDelegate;
      expect(builderDelegate.estimatedChildCount, instanceCount);

      // Power-desc default: highest-power card is first and expanded (hero).
      final hiCard = find.byKey(const Key('instance_$highestId'));
      expect(hiCard, findsOneWidget);
      final hiPanel = tester.widget<ItemRichnessPanel>(
        find.byKey(const Key('item_richness_inst_$highestId')),
      );
      expect(hiPanel.showHero, isTrue);
      expect(hiPanel.instance?.power, 1999);

      final projected = projectInstancesForHash(
        manyCopies(syncedAt: '2026-12-25T12:00:00.000Z'),
        itemHash,
      );
      expect(
        defaultHighestPowerInstanceId(toUiInstances(projected)),
        highestId,
      );
      expect(projected.first.instanceId, highestId);

      // Far row not mounted until scrolled (builder only builds near viewport).
      const farKey = Key('instance_$farthestId');
      expect(
        find.byKey(farKey, skipOffstage: false),
        findsNothing,
        reason: 'far instance must not build until scrolled',
      );

      // Jump to max extent so builder mounts the last (lowest) copy.
      final instanceScrollable = find.descendant(
        of: find.byKey(const Key('instance_list')),
        matching: find.byType(Scrollable),
      );
      final position =
          tester.state<ScrollableState>(instanceScrollable).position;
      expect(position.maxScrollExtent, greaterThan(0));
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      const farPanelKey = Key('item_richness_inst_$farthestId');
      expect(find.byKey(farKey, skipOffstage: false), findsOneWidget);
      final farPanel = tester.widget<ItemRichnessPanel>(
        find.byKey(farPanelKey, skipOffstage: false),
      );
      expect(farPanel.showHero, isFalse);
      expect(farPanel.instance?.power, 1800);
    },
  );
}
