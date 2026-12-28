/// FEAT-20261224-029 / AUDIT-TASK-028: DestinyInventoryItemDefinition (~190MB)
/// must not load on Builds list open; load on build-detail (option a) / Optimize
/// via the shared in-flight Future so detail stats match main.
library;

import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_synced_stats.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inventory_sync_test_fakes.dart';
import 'support/optimizer_test_pool.dart';

// Bungie Armor 3.0 investment stat type hashes (same as synced_stats_test).
const _grenadeHash = 1735777505;
const _superHash = 144602215;
const _healthHash = 392767087;
const _meleeHash = 4244567218;
const _classHash = 1943323491;
const _weaponsHash = 2996146975;

const _helmHash = 1001;
const _helmInstance = 'synced-helm';
const _buildId = 'lazy029';

/// Live ItemStats = base + mod + MW + tuning (before plug strip).
const _currentStats = <String, Object?>{
  'Weapons': 30, // 20 base + 10 mod
  'Health': 15,
  'Class': 10,
  'Grenade': 5,
  'Super': -5,
  'Melee': 5, // MW
};

const _plugHashes = <int>[1, 2, 3, 4, 5, 6];

/// Tiny DestinyInventoryItemDefinition table that adjusts [_currentStats].
RawTable _plugItemDefTable() => <String, dynamic>{
      '1': {
        'hash': 1,
        'plug': {'plugCategoryIdentifier': 'armor_stats'},
        'investmentStats': [
          {'statTypeHash': _weaponsHash, 'value': 20},
        ],
      },
      '2': {
        'hash': 2,
        'plug': {'plugCategoryIdentifier': 'armor_stats'},
        'investmentStats': [
          {'statTypeHash': _healthHash, 'value': 15},
        ],
      },
      '3': {
        'hash': 3,
        'plug': {'plugCategoryIdentifier': 'armor_stats'},
        'investmentStats': [
          {'statTypeHash': _classHash, 'value': 10},
        ],
      },
      '4': {
        'hash': 4,
        'plug': {'plugCategoryIdentifier': 'enhancements.v2_general'},
        'investmentStats': [
          {'statTypeHash': _weaponsHash, 'value': 10},
        ],
      },
      '5': {
        'hash': 5,
        'plug': {'plugCategoryIdentifier': 'v460.plugs.armor.masterworks'},
        'investmentStats': [
          {
            'statTypeHash': _meleeHash,
            'value': 5,
            'isConditionallyActive': true,
          },
        ],
      },
      '6': {
        'hash': 6,
        'plug': {
          'plugCategoryIdentifier':
              'core.gear_systems.armor_tiering.plugs.tuning.mods',
        },
        'investmentStats': [
          {'statTypeHash': _grenadeHash, 'value': 5},
          {'statTypeHash': _superHash, 'value': -5},
        ],
      },
    };

/// Counts DestinyInventoryItemDefinition loads; optional first-call failure.
class _TrackingManifestService extends BungieManifestService {
  _TrackingManifestService({
    required super.storageRoot,
    this.failFirstLoad = false,
  }) : super(apiKey: null, cacheRawTables: true);

  int destinyInventoryItemDefinitionLoads = 0;
  bool failFirstLoad;

  @override
  Future<String?> readCurrentVersion() async => 'fixture-lazy-029';

  @override
  Future<RawTable> loadRawTable(String version, String table) async {
    if (table == 'DestinyInventoryItemDefinition') {
      destinyInventoryItemDefinitionLoads++;
      if (failFirstLoad && destinyInventoryItemDefinitionLoads == 1) {
        throw StateError('synthetic first-load failure');
      }
      return _plugItemDefTable();
    }
    return super.loadRawTable(version, table);
  }
}

BuildsMockController _controller() => BuildsMockController(
      fixture: const BuildsMockFixture(
        sets: [],
        builds: [
          MockBuild(
            id: _buildId,
            name: 'Synthetic lazy-load build',
            subclass: 'Strand',
            exoticArmor: '',
            exoticWeapon: '',
            slots: [
              MockSlotAssignment(
                slot: 'helmet',
                setId: 'a',
                pieceName: 'Synthetic Helmet',
              ),
            ],
            loop: '',
            artifact: MockArtifact(name: '—', season: '—'),
            setBonuses: [],
            // Empty so resolveBuildsMockStats sums from armor pool items.
            stats: [],
          ),
        ],
        held: [],
        swaps: [],
      ),
      showMockBanner: false,
    );

Map<String, FillInSavedBuildPlan> _fillInPlan() => {
      _buildId: const FillInSavedBuildPlan(
        buildId: _buildId,
        missing: [],
        applied: [
          FillInAppliedSlot(
            slotWire: 'helmet',
            label: 'Synthetic Helmet',
            originalLabel: 'Synthetic Helmet',
            instanceId: _helmInstance,
            itemHash: _helmHash,
          ),
        ],
      ),
    };

Map<ArmorStatName, int> _adjustedPoolStats() => syncedArmorPoolStatValues(
      currentStatValues: _currentStats,
      plugHashes: _plugHashes,
      isMasterwork: true,
      resolvePlug: (hash) =>
          resolvePlugStatFromItemDefs(_plugItemDefTable(), hash),
    );

Future<void> _pumpSettle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Builds list open alone does not load DestinyInventoryItemDefinition',
    (tester) async {
      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('feat029_list_');
      });
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      late AppServices services;
      late _TrackingManifestService tracking;
      await tester.runAsync(() async {
        final root = StorageRoot(basePath: tempDir.path);
        await root.ensureLayout();
        tracking = _TrackingManifestService(storageRoot: root);
        services = await HostBootstrap.open(
          storageRoot: root,
          database: AppDatabase.memory(),
          manifestRefresh: WindowsManifestRefresh(
            storageRoot: root,
            apiKey: null,
            service: tracking,
          ),
          offlineCatalog: OfflineCatalog.preloaded(
            storageRoot: root,
            items: const [],
            version: 'fixture-lazy-029',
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
      addTearDown(() async => services.dispose());

      final optimize = BuildsOptimizeController(
        loadArmorItems: () async => [
          optimizerPoolPiece(
            name: 'Synthetic Helmet',
            slot: EquipmentSlot.helmet,
            itemHash: _helmHash,
            instanceId: 'csv-helm',
            armorSetHash: 501,
            statValues: const {ArmorStatName.weapons: 20},
          ),
        ],
      );
      addTearDown(optimize.dispose);

      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.light),
          home: Scaffold(
            body: BuildsMockPage(
              controller: _controller(),
              optimizeController: optimize,
              services: services,
              storageRoot: services.storageRoot,
            ),
          ),
        ),
      );
      await _pumpSettle(tester);

      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        0,
        reason: 'Opening Builds list must not load DestinyInventoryItemDefinition',
      );
      expect(find.byKey(const Key('new_ui_build_card_lazy029')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_detail_back')), findsNothing);
    },
  );

  testWidgets(
    'build-detail loads item defs once and shows main-adjusted stats before Optimize',
    (tester) async {
      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('feat029_detail_');
      });
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      late AppServices services;
      late AppDatabase db;
      late _TrackingManifestService tracking;
      final root = StorageRoot(basePath: tempDir.path);

      await tester.runAsync(() async {
        await root.ensureLayout();
        db = await openAppDatabaseGuarded(root.appDbPath);
        tracking = _TrackingManifestService(storageRoot: root);
        services = await HostBootstrap.open(
          storageRoot: root,
          database: db,
          manifestRefresh: WindowsManifestRefresh(
            storageRoot: root,
            apiKey: null,
            service: tracking,
          ),
          offlineCatalog: OfflineCatalog.preloaded(
            storageRoot: root,
            items: const [
              CatalogItem(
                hash: _helmHash,
                name: 'Synthetic Helmet',
                slot: 'Helmet',
                itemTypeName: 'Helmet',
                classType: 'Warlock',
                isExotic: false,
                sourceStore: 'legendary-armor',
              ),
            ],
            version: 'fixture-lazy-029',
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
        final user = await ensureUser(
          db,
          bungieMembershipId: 'synthetic-lazy-029',
          membershipType: 0,
          displayName: 'Guardian',
        );
        await replaceInventoryBatch(
          db,
          user.id,
          now: '2026-12-25T12:00:00.000Z',
          items: const [
            InventoryItemRecord(
              instanceId: _helmInstance,
              itemHash: _helmHash,
              bucket: 'Helmet',
              location: 'vault',
              power: 2000,
              isMasterwork: true,
              plugHashes: _plugHashes,
              statValues: _currentStats,
              syncedAt: '2026-12-25T12:00:00.000Z',
            ),
          ],
        );
      });
      addTearDown(() async {
        await services.dispose();
      });

      final optimize = BuildsOptimizeController();
      addTearDown(optimize.dispose);
      final expected = _adjustedPoolStats();

      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.light),
          home: Scaffold(
            body: BuildsMockPage(
              controller: _controller(),
              optimizeController: optimize,
              services: services,
              storageRoot: root,
              initialFillInPlansForTest: _fillInPlan(),
            ),
          ),
        ),
      );
      await _pumpSettle(tester);
      await tester.runAsync(() => optimize.refreshArmorCsv());
      await tester.pump();

      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        0,
        reason: 'list open alone still must not load',
      );
      // Without resolver, pool keeps live current Weapons=30.
      expect(
        optimize.armorItems.first.statValues[ArmorStatName.weapons],
        30,
        reason: 'setup: list path has no plug strip yet',
      );

      await tester.tap(find.byKey(const Key('new_ui_build_card_lazy029')).first);
      await _pumpSettle(tester);

      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        1,
        reason: 'build-detail option (a) loads item defs once via shared Future',
      );
      expect(find.byKey(const Key('new_ui_detail_back')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_stats_panel')), findsOneWidget);

      expect(
        optimize.armorItems.first.statValues[ArmorStatName.weapons],
        expected[ArmorStatName.weapons],
        reason: 'Weapons must be base 20, not live current 30',
      );
      expect(
        optimize.armorItems.first.statValues[ArmorStatName.melee],
        expected[ArmorStatName.melee],
      );

      final statsRow = find.byKey(const Key('new_ui_stats_panel'));
      expect(
        find.descendant(of: statsRow, matching: find.textContaining('20 /')),
        findsWidgets,
        reason: 'displayed Weapons must be adjusted 20 (main parity)',
      );
      expect(
        find.descendant(of: statsRow, matching: find.textContaining('30 /')),
        findsNothing,
        reason: 'unadjusted live Weapons 30 must not remain on detail',
      );

      // Optimize must not load a second time (tightened from greaterThan(0)).
      await tester.runAsync(() => optimize.refreshArmorCsv());
      await tester.pump();
      expect(find.text('Optimize'), findsWidgets);
      await tester.tap(find.text('Optimize').first);
      await _pumpSettle(tester);
      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        1,
        reason: 'Optimize reuses the shared load — equals(1), not a double load',
      );
    },
  );

  testWidgets(
    'failed item-def load is retried on the next Optimize',
    (tester) async {
      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('feat029_retry_');
      });
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      late AppServices services;
      late AppDatabase db;
      late _TrackingManifestService tracking;
      final root = StorageRoot(basePath: tempDir.path);

      await tester.runAsync(() async {
        await root.ensureLayout();
        db = await openAppDatabaseGuarded(root.appDbPath);
        tracking = _TrackingManifestService(
          storageRoot: root,
          failFirstLoad: true,
        );
        services = await HostBootstrap.open(
          storageRoot: root,
          database: db,
          manifestRefresh: WindowsManifestRefresh(
            storageRoot: root,
            apiKey: null,
            service: tracking,
          ),
          offlineCatalog: OfflineCatalog.preloaded(
            storageRoot: root,
            items: const [
              CatalogItem(
                hash: _helmHash,
                name: 'Synthetic Helmet',
                slot: 'Helmet',
                itemTypeName: 'Helmet',
                classType: 'Warlock',
                isExotic: false,
                sourceStore: 'legendary-armor',
              ),
            ],
            version: 'fixture-lazy-029',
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
        final user = await ensureUser(
          db,
          bungieMembershipId: 'synthetic-lazy-029-retry',
          membershipType: 0,
          displayName: 'Guardian',
        );
        await replaceInventoryBatch(
          db,
          user.id,
          now: '2026-12-25T12:00:00.000Z',
          items: const [
            InventoryItemRecord(
              instanceId: _helmInstance,
              itemHash: _helmHash,
              bucket: 'Helmet',
              location: 'vault',
              power: 2000,
              isMasterwork: true,
              plugHashes: _plugHashes,
              statValues: _currentStats,
              syncedAt: '2026-12-25T12:00:00.000Z',
            ),
          ],
        );
      });
      addTearDown(() async {
        await services.dispose();
      });

      final optimize = BuildsOptimizeController();
      addTearDown(optimize.dispose);

      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.light),
          home: Scaffold(
            body: BuildsMockPage(
              controller: _controller(),
              optimizeController: optimize,
              services: services,
              storageRoot: root,
              initialFillInPlansForTest: _fillInPlan(),
            ),
          ),
        ),
      );
      await _pumpSettle(tester);
      await tester.runAsync(() => optimize.refreshArmorCsv());
      await tester.pump();

      // First detail open: load fails; resolver stays unset.
      await tester.tap(find.byKey(const Key('new_ui_build_card_lazy029')).first);
      await _pumpSettle(tester);
      expect(tracking.destinyInventoryItemDefinitionLoads, 1);
      expect(optimize.armorPoolPlugResolver, isNull);

      // Next Optimize retries the shared ensure path.
      await tester.runAsync(() => optimize.refreshArmorCsv());
      await tester.pump();
      await tester.tap(find.text('Optimize').first);
      await _pumpSettle(tester);

      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        2,
        reason: 'failed load must be retried on the next Optimize',
      );
      expect(
        optimize.armorItems.first.statValues[ArmorStatName.weapons],
        20,
        reason: 'retry must install resolver and re-sync adjusted stats',
      );
      // Behavioral proof (replaces padding isNotNull): known plug hash resolves.
      final retryPlug = optimize.armorPoolPlugResolver?.call(1);
      expect(
        retryPlug?.investmentStats
            .where((s) => s.statTypeHash == _weaponsHash)
            .map((s) => s.value)
            .firstOrNull,
        20,
        reason: 'retry resolver must resolve armor_stats plug 1 → Weapons 20',
      );
    },
  );
}
