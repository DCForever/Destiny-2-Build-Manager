/// FEAT-20261224-029 / AUDIT-TASK-028: Builds open must not load the full
/// DestinyInventoryItemDefinition table (~190MB) until Optimize / plug lookup.
///
/// Fails on main (eager `_ensureArmorPoolPlugResolver` in `_activate`).
/// Passes when that load is deferred to the Optimize entry path.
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
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inventory_sync_test_fakes.dart';
import 'support/optimizer_test_pool.dart';

/// Counts DestinyInventoryItemDefinition loads; returns a tiny table.
class _TrackingManifestService extends BungieManifestService {
  _TrackingManifestService({required super.storageRoot})
      : super(apiKey: null, cacheRawTables: true);

  int destinyInventoryItemDefinitionLoads = 0;

  @override
  Future<String?> readCurrentVersion() async => 'fixture-lazy-029';

  @override
  Future<RawTable> loadRawTable(String version, String table) async {
    if (table == 'DestinyInventoryItemDefinition') {
      destinyInventoryItemDefinitionLoads++;
      return <String, dynamic>{
        '1': {
          'hash': 1,
          'displayProperties': {'name': 'Synthetic Plug'},
          'investmentStats': <Object>[],
        },
      };
    }
    return super.loadRawTable(version, table);
  }
}

BuildsMockController _controller() => BuildsMockController(
      fixture: const BuildsMockFixture(
        sets: [],
        builds: [
          MockBuild(
            id: 'lazy029',
            name: 'Synthetic lazy-load build',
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;
  late AppDatabase db;
  late _TrackingManifestService tracking;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('feat029_lazy_item_def_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    db = AppDatabase.memory();
    tracking = _TrackingManifestService(storageRoot: root);
    final refresh = WindowsManifestRefresh(
      storageRoot: root,
      apiKey: null,
      service: tracking,
    );
    services = await HostBootstrap.open(
      storageRoot: root,
      database: db,
      manifestRefresh: refresh,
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

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'Builds open does not load DestinyInventoryItemDefinition until Optimize',
    (tester) async {
      final optimize = BuildsOptimizeController(
        loadArmorItems: () async => [
          optimizerPoolPiece(
            name: 'Synthetic Helmet',
            slot: EquipmentSlot.helmet,
            itemHash: 1001,
            instanceId: 'armor-1',
            armorSetHash: 501,
            statValues: const {
              ArmorStatName.weapons: 20,
              ArmorStatName.health: 15,
            },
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
      await tester.pump();
      // Let `_activate` → `_ensureArmorPoolPlugResolver` finish (eager on main).
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        0,
        reason: 'Opening Builds must not load DestinyInventoryItemDefinition',
      );

      // Open detail and run Optimize — that path needs the plug resolver.
      await tester.tap(find.byKey(const Key('builds_mock_card_lazy029')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => optimize.refreshArmorCsv());
      await tester.pump();

      final optimizeButton = find.text('Optimize');
      expect(optimizeButton, findsWidgets);
      await tester.tap(optimizeButton.first);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump();

      expect(
        tracking.destinyInventoryItemDefinitionLoads,
        greaterThan(0),
        reason: 'Optimize / plug path must still load the item-definition table',
      );
    },
  );
}
