import 'dart:io';

import 'package:destiny2_app/destiny2_app.dart';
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
import 'package:flutter_test/flutter_test.dart';

import 'catalog_roll_targets_fixtures.dart';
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
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;
  late AppDatabase db;
  late int userId;
  late OwnedCatalogBridge bridge;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('roll_targets_smoke_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    db = AppDatabase.memory();
    final now = DateTime.now().toUtc();
    final tokenStore = MemoryTokenStore();
    await seedSignedIn(tokenStore, membershipId: 'bungie-rt-smoke');

    services = await HostBootstrap.open(
      storageRoot: root,
      database: db,
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: rollTargetCatalogItems(),
        version: 'roll-targets-smoke',
        perkColumnsByHash: rollTargetPerkColumns(),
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
      bungieMembershipId: 'bungie-rt-smoke',
      membershipType: 3,
      displayName: 'RT Smoke',
    );
    userId = user.id;
    await replaceInventoryBatch(
      db,
      userId,
      now: now.toIso8601String(),
      items: rollTargetInventoryItems(syncedAt: now.toIso8601String()),
    );

    bridge = OwnedCatalogBridge(
      db: db,
      offlineCatalog: services.offlineCatalog,
      session: services.oauthSession,
      inventorySync: services.inventorySync,
      plugNameByHash: kRollTargetPlugNames,
      plugNameMapBuilder: (hashes) async => {
        for (final h in hashes)
          if (kRollTargetPlugNames.containsKey(h)) h: kRollTargetPlugNames[h]!,
      },
    );
  });

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpCatalog(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: testMaterialTheme(),
        home: CatalogPage(services: services, bridge: bridge),
      ),
    );
    await _pumpFrames(tester);
  }

  testWidgets(
      'host-fixture: list/setActive/rank + dual segs; Off clears; soft overlap',
      (tester) async {
    // Seed named profile + active.
    await createWeaponRollTarget(
      db,
      userId: userId,
      weaponKey: '$kRollTargetWeaponHash',
      name: 'PvE',
      columns: rollTargetPveColumns(),
      id: 'rt-pve-fixture',
    );
    await setActiveWeaponRollTarget(
      db,
      userId: userId,
      weaponKey: '$kRollTargetWeaponHash',
      targetId: 'rt-pve-fixture',
    );

    await pumpCatalog(tester);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    await _pumpFrames(tester);

    expect(find.byKey(const Key('catalog_roll_targets')), findsNothing);
    expect(find.text('PVE'), findsNothing);
    expect(find.byKey(const Key('roll_target_opt_off')), findsNothing);

    expect(find.byKey(const Key('instance_score_pref_rt-perfect')), findsNothing);
    expect(find.text('3/6'), findsNothing);
    expect(find.byKey(const Key('weapon_instance_rank_note')), findsNothing);

    int readOrder(Offset a, Offset b) {
      final dy = a.dy.compareTo(b.dy);
      if (dy != 0) return dy;
      return a.dx.compareTo(b.dx);
    }

    final pagePos =
        tester.getTopLeft(find.byKey(const Key('new_ui_catalog_page')));
    final queryPos =
        tester.getTopLeft(find.byKey(const Key('catalog_query')));
    expect(readOrder(pagePos, queryPos), lessThanOrEqualTo(0));
    expect(readOrder(pagePos, queryPos), lessThanOrEqualTo(0));

    expect(find.text('T3'), findsNothing);
    expect(find.textContaining('MW'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);

    await _pumpFrames(tester);
    expect(find.byKey(const Key('instance_score_pref_rt-perfect')), findsNothing);
    expect(find.byKey(const Key('weapon_instance_rank_note')), findsNothing);

    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_query')), findsOneWidget);
    expect(find.byKey(const Key('catalog_list')), findsNothing);
    expect(readOrder(pagePos, queryPos), lessThanOrEqualTo(0));
    expect(readOrder(pagePos, queryPos), lessThanOrEqualTo(0));

    await _pumpFrames(tester);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('catalog_roll_target_editor')), findsNothing);
    expect(find.byKey(const Key('catalog_perk_grid_editing')), findsNothing);

    final stubFinder =
        find.byKey(const Key('catalog_stub_set'), skipOffstage: false);
    expect(stubFinder, findsNothing);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(find.byKey(const Key('catalog_detail_pane')), findsNothing);
  });

  testWidgets('unowned: definition pool editor; no dual chips', (tester) async {
    await pumpCatalog(tester);
    expect(find.byKey(const Key('new_ui_catalog_page')), findsOneWidget);
    expect(
      find.byKey(Key('new_ui_catalog_row_$kRollTargetUnownedHash')),
      findsNothing,
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('instance_panel_empty')), findsNothing);
    expect(find.textContaining('No local copies'), findsNothing);
    expect(find.byKey(const Key('weapon_instance_strip')), findsNothing);
    expect(find.byKey(const Key('catalog_roll_targets')), findsNothing);
    expect(find.byKey(const Key('instance_score_pref_rt-perfect')), findsNothing);

    await _pumpFrames(tester);
    expect(find.byKey(const Key('catalog_roll_target_editor')), findsNothing);
  });
}
