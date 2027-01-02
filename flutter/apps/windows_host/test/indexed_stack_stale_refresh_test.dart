import 'dart:convert';
import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/app.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_auto_backup_cleanup_page.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/sets/sets_library_page.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

  group('AUDIT-20261231-BUG-46', () {
    late Directory tempDir;
    late StorageRoot root;
    late AppDatabase db;
    late AppServices services;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('indexed_stack_bug46_');
      root = StorageRoot(basePath: tempDir.path);
      await root.ensureLayout();
      db = AppDatabase.memory();
      final tokenStore = MemoryTokenStore();
      await seedSignedIn(tokenStore, membershipId: 'bungie-bug46');

      services = await HostBootstrap.open(
        storageRoot: root,
        database: db,
        manifestRefresh: _FakeRefresh(),
        offlineCatalog: OfflineCatalog.preloaded(
          storageRoot: root,
          items: const [],
          version: 'bug46-v1',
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
    });

    tearDown(() async {
      await services.dispose();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'BuildsMockPage refreshes CSV/inventory on IndexedStack reactivation and inventorySync updates',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var armorLoads = 0;
        var weaponLoads = 0;
        final controller = BuildsMockController(
          fixture: loadBuildsMockFixture(),
        );
        final optimize = BuildsOptimizeController(
          loadArmorItems: () async {
            armorLoads += 1;
            return const <FillInInventoryItem>[];
          },
          loadWeaponItems: () async {
            weaponLoads += 1;
            return const <FillInInventoryItem>[];
          },
        );
        addTearDown(controller.dispose);
        addTearDown(optimize.dispose);

        final active = ValueNotifier<bool>(true);
        addTearDown(active.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildFlapTheme(brightness: Brightness.light),
            home: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, isActive, __) => BuildsMockPage(
                controller: controller,
                optimizeController: optimize,
                services: services,
                isActive: isActive,
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        final loadsAfterMount = armorLoads;
        final weaponLoadsAfterMount = weaponLoads;
        expect(loadsAfterMount, greaterThanOrEqualTo(1));
        expect(weaponLoadsAfterMount, greaterThanOrEqualTo(1));

        // Leave Builds tab (Settings) and return (IndexedStack reactivation).
        active.value = false;
        await _pumpFrames(tester);
        active.value = true;
        await _pumpFrames(tester);

        expect(
          armorLoads,
          greaterThan(loadsAfterMount),
          reason: 'Returning to Builds tab must refresh armor CSV/inventory',
        );
        expect(
          weaponLoads,
          greaterThan(weaponLoadsAfterMount),
          reason: 'Returning to Builds tab must refresh weapons CSV/inventory',
        );

        final loadsBeforeSync = armorLoads;
        // Inventory sync notification from Settings must also trigger refresh.
        await tester.runAsync(() async {
          await services.inventorySync.syncNow();
        });
        await _pumpFrames(tester);

        expect(
          armorLoads,
          greaterThan(loadsBeforeSync),
          reason: 'inventorySync completion must refresh BuildsMockPage',
        );
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    testWidgets(
      'SettingsPage wires onDeleted into NewUiAutoBackupCleanupPage inside Destiny2WindowsApp',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final buildsCtrl = BuildsMockController(
          fixture: loadBuildsMockFixture(),
        );
        addTearDown(buildsCtrl.dispose);

        await tester.pumpWidget(
          Destiny2WindowsApp(
            services: services,
            buildsController: buildsCtrl,
          ),
        );
        await _pumpFrames(tester);

        // Navigate to Settings via rail.
        final rail = tester.widget<NavigationRail>(
          find.descendant(
            of: find.byKey(const Key('new_ui_nav_rail')),
            matching: find.byType(NavigationRail),
          ),
        );
        rail.onDestinationSelected!(Destiny2WindowsApp.settingsNavIndex);
        await _pumpFrames(tester);

        final btn = find.byKey(const Key('settings_open_auto_backup_cleanup'));
        await tester.scrollUntilVisible(
          btn,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(btn);
        await _pumpFrames(tester);

        final cleanupFinder = find.byType(NewUiAutoBackupCleanupPage);
        expect(cleanupFinder, findsOneWidget);
        final cleanupWidget =
            tester.widget<NewUiAutoBackupCleanupPage>(cleanupFinder);
        expect(
          cleanupWidget.onDeleted,
          isNotNull,
          reason:
              'SettingsPage._openAutoBackupCleanup must wire onDeleted so Builds reloads after cleanup',
        );
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    testWidgets(
      'SetsLibraryPage retries loading set-bonus families after manifest arrives instead of latching empty',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final manifestDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('sets_manifest_bug46_'),
        ))!;
        addTearDown(() async {
          if (manifestDir.existsSync()) {
            await manifestDir.delete(recursive: true);
          }
        });
        final manifestRoot = StorageRoot(basePath: manifestDir.path);
        await tester.runAsync(() => manifestRoot.ensureLayout());

        final manifestRefresh = WindowsManifestRefresh(
          storageRoot: manifestRoot,
          apiKey: 'test-key',
          httpGet: (_, {headers}) async => throw StateError('unused'),
        );
        final manifestServices = await tester.runAsync(() async {
          return HostBootstrap.open(
            storageRoot: manifestRoot,
            database: AppDatabase.memory(),
            manifestRefresh: manifestRefresh,
            offlineCatalog: OfflineCatalog.preloaded(
              storageRoot: manifestRoot,
              items: const [],
              version: 'bug46-empty',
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
        addTearDown(() async => manifestServices!.dispose());

        final active = ValueNotifier<bool>(true);
        addTearDown(active.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildFlapTheme(brightness: Brightness.light),
            home: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, isActive, __) => SetsLibraryPage(
                services: manifestServices!,
                isActive: isActive,
              ),
            ),
          ),
        );
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }

        // Now simulate a manifest download completing while user was on Settings.
        active.value = false;
        await _pumpFrames(tester);

        await tester.runAsync(() async {
          await File(manifestRoot.currentVersionPath)
              .writeAsString(jsonEncode({'version': 'v46'}));
          final storeFile = File(
            manifestRoot.entityStorePath('v46', MvpStoreName.setBonuses.fileStem),
          );
          await storeFile.parent.create(recursive: true);
          await storeFile.writeAsString(
            jsonEncode([
              const SetBonusCatalogRecord(
                hash: 99001,
                name: 'AuditBonusSet',
                searchName: 'auditbonusset',
                perks: [
                  SetBonusCatalogPerk(
                    requiredCount: 2,
                    name: 'Audit 2pc',
                    description: 'Test two-piece perk',
                  ),
                ],
                itemHashes: [50001],
              ).toJson(),
            ]),
          );
        });

        // Return to Sets tab and drain async manifest/entity file reads.
        active.value = true;
        await tester.pump();
        for (var i = 0; i < 25; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }

        await tester.tap(find.byKey(const Key('sets_library_new')));
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (find.byKey(const Key('sets_create_continue')).evaluate().isNotEmpty) {
            break;
          }
        }
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('sets_create_continue')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('sets_create_class_Titan')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('sets_create_continue')));
        await _pumpFrames(tester);

        expect(find.text('AuditBonusSet'), findsWidgets);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  });
}
