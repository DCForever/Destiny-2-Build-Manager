/// BUG-20261218-022 regression: the Optimize armor pool should come from the
/// live inventory sync (local Drift copy) when a sync exists.
///
/// FEAT-20261224-033: pool reuses the host [AppDatabase] (no second open).
///
/// Daniel, Dec 19, 2026 2:25 PM ET: "Live inventory replaces the CSV".
/// Local database only; no Bungie calls.
library;

import 'dart:io';

import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_inventory_pool.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _buckets = <String, String>{
  'helmet': 'Helmet',
  'arms': 'Gauntlets',
  'chest': 'Chest',
  'legs': 'Legs',
  'classItem': 'ClassItem',
};

const _csvTypes = <String>[
  'Helmet',
  'Gauntlets',
  'Chest Armor',
  'Leg Armor',
  'Warlock Bond',
];

const _csvHeader =
    'Name,Hash,Id,Tag,Rarity,Tier,Type,Source,Equippable,Power,Energy Capacity,'
    'Archetype,Tertiary Stat,Tuning Stat,Masterwork Tier,Owner,Locked,Equipped,'
    'Holofoil,Year,Season,Event,Weapons,Health,Class,Grenade,Super,Melee,Total,'
    'Weapons (Base),Health (Base),Class (Base),Grenade (Base),Super (Base),'
    'Melee (Base),Total (Base)';

/// A DIM Armor CSV snapshot with one Warlock piece per slot, ids csv-*.
String _csvSnapshot() {
  final rows = <String>[];
  for (var i = 0; i < _csvTypes.length; i++) {
    rows.add(
      'CSV ${_csvTypes[i]},${40000 + i},"""csv-$i""",,Legendary,5,'
      '${_csvTypes[i]},legendaryengram,Warlock,2000,11,,,,,Vault,false,false,,,,,30,25,20,10,8,6,99,25,20,15,10,6,6,82',
    );
  }
  return [_csvHeader, ...rows].join('\n');
}

Future<Directory> _tempRoot(WidgetTester tester) async {
  late Directory tempDir;
  await tester.runAsync(() async {
    tempDir = await Directory.systemTemp.createTemp('bug022-');
  });
  addTearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });
  return tempDir;
}

/// Seed the local synced inventory: one Warlock armor per slot, ids synced-*.
///
/// Returns the open host [AppDatabase] (caller owns lifetime / close).
Future<AppDatabase> _seedSyncedInventory(
  WidgetTester tester,
  StorageRoot root,
) async {
  late AppDatabase db;
  await tester.runAsync(() async {
    db = await openAppDatabaseGuarded(root.appDbPath);
    final user = await ensureUser(
      db,
      bungieMembershipId: 'synthetic-local-user',
      membershipType: 0,
    );
    var i = 0;
    await replaceInventoryBatch(
      db,
      user.id,
      items: [
        for (final e in _buckets.entries)
          InventoryItemRecord(
            instanceId: 'synced-${e.key}',
            itemHash: 30000 + (i++),
            bucket: e.value,
            location: 'vault',
            statValues: const {'Weapons': 20, 'Health': 15},
            syncedAt: '2026-12-18T00:00:00Z',
          ),
      ],
      now: '2026-12-18T00:00:00Z',
    );
  });
  addTearDown(() async {
    await db.close();
  });
  return db;
}

Future<void> _writeCsvCache(WidgetTester tester, StorageRoot root) async {
  await tester.runAsync(() async {
    final file = File(root.dimArmorInventoryCachePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(_csvSnapshot());
  });
}

BuildsMockController _buildsController() => BuildsMockController(
      fixture: const BuildsMockFixture(
        sets: [],
        builds: [
          MockBuild(
            id: 'bug022',
            name: 'Synthetic pool build',
            subclass: 'Strand',
            exoticArmor: '',
            exoticWeapon: '',
            slots: [],
            loop: '',
            artifact: MockArtifact(name: '—', season: '—'),
            setBonuses: [],
            stats: [],
          ),
        ],
        held: [],
        swaps: [],
      ),
      showMockBanner: false,
    );

Future<void> _openArmorPoolTab(
  WidgetTester tester,
  BuildsMockController controller,
  BuildsOptimizeController optimize,
  StorageRoot root,
) async {
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    theme: buildFlapTheme(brightness: Brightness.light),
    home: Scaffold(
      body: BuildsMockPage(
        controller: controller,
        optimizeController: optimize,
        storageRoot: root,
      ),
    ),
  ));
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.runAsync(() => optimize.refreshArmorCsv());
  await tester.pump();
  await tester.tap(find.byKey(const Key('builds_mock_card_bug022')).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  final tabs = find.byKey(const Key('builds_mock_optimize_tabs'));
  expect(tabs, findsOneWidget, reason: 'setup: detail tabs visible');
  await tester.tap(find.descendant(of: tabs, matching: find.text('Armor pool')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'FEAT-033 loadSyncedArmorPoolItems uses injected AppDatabase, '
      'opens no new connection, and leaves the host DB open', () async {
    // On main the pool called openAppDatabaseGuarded + close itself. After
    // FEAT-033 it takes the host [AppDatabase] and must not open or close.
    // Source guard below fails on main; this case proves armor still loads.
    final hostDb = AppDatabase.memory();
    addTearDown(hostDb.close);

    final user = await ensureUser(
      hostDb,
      bungieMembershipId: 'synthetic-local-user',
      membershipType: 0,
    );
    var i = 0;
    await replaceInventoryBatch(
      hostDb,
      user.id,
      items: [
        for (final e in _buckets.entries)
          InventoryItemRecord(
            instanceId: 'synced-${e.key}',
            itemHash: 30000 + (i++),
            bucket: e.value,
            location: 'vault',
            statValues: const {'Weapons': 20, 'Health': 15},
            syncedAt: '2026-12-18T00:00:00Z',
          ),
      ],
      now: '2026-12-18T00:00:00Z',
    );

    final items = await loadSyncedArmorPoolItems(db: hostDb);

    expect(
      items?.map((e) => e.instanceId).toSet(),
      {for (final k in _buckets.keys) 'synced-$k'},
      reason: 'FEAT-033: pool still loads seeded synced armor from the host DB',
    );

    // Lifetime stays with the host — pool must not close.
    final stillThere = await findLastSyncedBungieUser(hostDb);
    expect(
      stillThere?.bungieMembershipId,
      'synthetic-local-user',
      reason: 'FEAT-033: host AppDatabase remains open after pool load',
    );
  });

  test('FEAT-033 pool source must not open or close a database', () {
    // Fails on main: builds_optimize_inventory_pool.dart:38-41 opened via
    // openAppDatabaseGuarded and closed in finally.
    final src = File(
      'lib/optimize/builds_optimize_inventory_pool.dart',
    ).readAsStringSync();
    expect(
      src.contains('openAppDatabaseGuarded'),
      isFalse,
      reason: 'FEAT-033: pool must reuse the host DB, not openAppDatabaseGuarded',
    );
    expect(
      RegExp(r'\.close\s*\(').hasMatch(src),
      isFalse,
      reason: 'FEAT-033: pool must not close the host AppDatabase',
    );
  });

  testWidgets(
      'Optimize pool comes from synced inventory when a sync exists and no CSV is imported',
      (tester) async {
    final root = StorageRoot(basePath: (await _tempRoot(tester)).path);
    final hostDb = await _seedSyncedInventory(tester, root);
    final controller = _buildsController();
    addTearDown(controller.dispose);
    final optimize = BuildsOptimizeController()..appDatabase = hostDb;
    addTearDown(optimize.dispose);
    await _openArmorPoolTab(tester, controller, optimize, root);

    expect(
      find.byKey(const Key('builds_armor_pool_no_csv')),
      findsNothing,
      reason:
          'BUG-022: Armor pool says no DIM Armor CSV although synced inventory has Warlock armor',
    );
    expect(
      find.byKey(const Key('builds_armor_pool_panel')),
      findsOneWidget,
      reason: 'BUG-022: Armor pool panel should show the synced inventory armor',
    );
    expect(
      optimize.armorItems.map((i) => i.instanceId).toSet(),
      {for (final k in _buckets.keys) 'synced-$k'},
      reason: 'BUG-022: the Optimize pool should be the synced inventory armor',
    );
  });

  testWidgets(
      'synced inventory replaces an imported DIM Armor CSV in the Optimize pool',
      (tester) async {
    final root = StorageRoot(basePath: (await _tempRoot(tester)).path);
    final hostDb = await _seedSyncedInventory(tester, root);
    await _writeCsvCache(tester, root);
    final controller = _buildsController();
    addTearDown(controller.dispose);
    // Same loader shape as the page default: the cached DIM Armor CSV.
    final optimize = BuildsOptimizeController(
      loadArmorItems: () async {
        final result = await DimArmorCsvImporter(root: root).loadCache();
        return result.isOk ? result.items : null;
      },
    )..appDatabase = hostDb;
    addTearDown(optimize.dispose);
    await _openArmorPoolTab(tester, controller, optimize, root);

    final ids = optimize.armorItems.map((i) => i.instanceId).toSet();
    expect(
      ids.where((id) => id.startsWith('csv-')),
      isEmpty,
      reason:
          'BUG-022: live inventory replaces the CSV, so CSV-only pieces must not be in the Optimize pool',
    );
    expect(
      ids,
      {for (final k in _buckets.keys) 'synced-$k'},
      reason:
          'BUG-022: with a sync and a CSV, the Optimize pool is exactly the synced inventory armor',
    );
  });

  testWidgets(
      'no sync keeps an imported DIM Armor CSV as the Optimize pool',
      (tester) async {
    final root = StorageRoot(basePath: (await _tempRoot(tester)).path);
    await _writeCsvCache(tester, root);
    final controller = _buildsController();
    addTearDown(controller.dispose);
    final optimize = BuildsOptimizeController(
      loadArmorItems: () async {
        final result = await DimArmorCsvImporter(root: root).loadCache();
        return result.isOk ? result.items : null;
      },
    );
    addTearDown(optimize.dispose);
    await _openArmorPoolTab(tester, controller, optimize, root);

    expect(
      optimize.armorItems.map((i) => i.instanceId).toSet(),
      {for (var i = 0; i < _csvTypes.length; i++) 'csv-$i'},
      reason: 'BUG-022: without a sync, the Optimize pool stays the DIM Armor CSV',
    );
    expect(
      optimize.armorPoolFromLiveInventory,
      isFalse,
      reason: 'BUG-022: CSV fallback must not claim live-inventory source',
    );
  });

  testWidgets(
      'no sync and no CSV still shows builds_armor_pool_no_csv',
      (tester) async {
    final root = StorageRoot(basePath: (await _tempRoot(tester)).path);
    final controller = _buildsController();
    addTearDown(controller.dispose);
    final optimize = BuildsOptimizeController();
    addTearDown(optimize.dispose);
    await _openArmorPoolTab(tester, controller, optimize, root);

    expect(
      find.byKey(const Key('builds_armor_pool_no_csv')),
      findsOneWidget,
      reason: 'BUG-022: no sync and no CSV keeps the existing empty-state message',
    );
  });

  testWidgets(
      'loading the Optimize pool from a sync does not write inventory rows',
      (tester) async {
    final root = StorageRoot(basePath: (await _tempRoot(tester)).path);
    final hostDb = await _seedSyncedInventory(tester, root);

    late int itemCountBefore;
    late int syncVersionBefore;
    await tester.runAsync(() async {
      final user = await findLastSyncedBungieUser(hostDb);
      expect(
        user?.bungieMembershipId,
        'synthetic-local-user',
        reason: 'setup: synced synthetic user present',
      );
      final status = await getInventoryStatus(hostDb, user!.id);
      itemCountBefore = status!.itemCount;
      syncVersionBefore = status.syncVersion;
    });

    final controller = _buildsController();
    addTearDown(controller.dispose);
    final optimize = BuildsOptimizeController()..appDatabase = hostDb;
    addTearDown(optimize.dispose);
    await _openArmorPoolTab(tester, controller, optimize, root);

    expect(
      optimize.armorItems,
      isNotEmpty,
      reason: 'setup: pool loaded from sync',
    );

    await tester.runAsync(() async {
      final user = await findLastSyncedBungieUser(hostDb);
      final status = await getInventoryStatus(hostDb, user!.id);
      expect(
        status!.itemCount,
        itemCountBefore,
        reason: 'BUG-022: pool load must not rewrite inventory_items',
      );
      expect(
        status.syncVersion,
        syncVersionBefore,
        reason: 'BUG-022: pool load must not bump inventory_sync_meta',
      );
    });
  });
}
