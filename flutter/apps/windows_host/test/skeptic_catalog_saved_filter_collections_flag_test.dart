import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart' hide CatalogItem;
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
  ];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dbd41_flag_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    services = await HostBootstrap.open(
      storageRoot: root,
      database: AppDatabase.memory(),
      manifestRefresh: _FakeRefresh(),
      offlineCatalog: OfflineCatalog.preloaded(
        storageRoot: root,
        items: fixtureItems,
        version: 'fixture-dbd41',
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

  test('DBD-41 compile-time kill-switch defaults ON', () {
    expect(kCatalogShowSavedFilterCollections, isTrue);
  });

  testWidgets(
    'flag off hides Saved filter collections; flag on shows it (negative)',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testMaterialTheme(),
          home: CatalogPage(
            services: services,
            savedFilterCollectionsEnabled: false,
          ),
        ),
      );
      await _pumpFrames(tester);

      expect(
        find.byKey(const Key('catalog_filter_collections_control')),
        findsNothing,
        reason: 'kill-switch OFF must hide Saved chrome',
      );
      expect(
        find.byKey(const Key('catalog_filter_collections_saved')),
        findsNothing,
      );
      // Negative: core Catalog chrome must still render when flag is off.
      expect(find.byKey(const Key('catalog_list')), findsOneWidget);
      expect(find.byKey(const Key('catalog_scope_control')), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: testMaterialTheme(),
          home: CatalogPage(
            services: services,
            savedFilterCollectionsEnabled: true,
          ),
        ),
      );
      await _pumpFrames(tester);

      expect(
        find.byKey(const Key('catalog_filter_collections_control')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('catalog_filter_collections_saved')),
        findsOneWidget,
      );
      // Negative: Settings gate chrome must not exist (compile-time flag only).
      expect(
        find.byKey(const Key('settings_catalog_saved_filter_collections_toggle')),
        findsNothing,
      );
    },
  );
}
