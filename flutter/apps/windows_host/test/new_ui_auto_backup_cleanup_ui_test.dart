import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_matrix.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_cache_loader.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/new_ui/apply/apply_log_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/auto_backup_build.dart';
import 'package:destiny2_windows_host/new_ui/apply/db_character_backup_store.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_auto_backup_cleanup_banner.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_save_as_build_dialog.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_auto_backup_cleanup_page.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/settings/inventory_sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inventory_sync_test_fakes.dart';

Widget _darkHarness(Widget child) {
  return MaterialApp(
    theme: ThemeData.dark().copyWith(
      extensions: <ThemeExtension<dynamic>>[NewUiTokens.dark],
    ),
    home: Scaffold(body: child),
  );
}

class _FakeRefresh implements ManifestRefreshApi {
  @override
  Future<bool> isStale() async => true;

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    db = AppDatabase.memory();
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('cleanup screen marks untouched and blocks edited selection (dark)',
      (tester) async {
    final userId = await insertUser(
      db,
      bungieMembershipId: 'm-ui',
      membershipType: 3,
    );
    const now = '2026-03-09T12:00:00.000Z';
    await insertAutoBackupBuild(
      db,
      userId,
      const AutoBackupInsert(
        backupId: 'ok',
        name: '2026-03-09 12:00 PM Warlock Equipped',
        createdAt: now,
        wornLoadoutJson: '{}',
      ),
      now: now,
    );
    await insertAutoBackupBuild(
      db,
      userId,
      const AutoBackupInsert(
        backupId: 'ed',
        name: '2026-03-09 12:01 PM Warlock Equipped',
        createdAt: now,
        wornLoadoutJson: '{}',
      ),
      now: now,
    );
    await updateBuildRecord(
      db,
      userId,
      autoBackupBuildId('ed'),
      name: 'Edited name',
      now: '2026-03-09T13:00:00.000Z',
    );

    await tester.pumpWidget(
      _darkHarness(
        Column(
          children: [
            NewUiAutoBackupCleanupBanner(
              untouchedCount: 1,
              onReview: () {},
              onNotNow: () {},
            ),
            Expanded(
              child: NewUiAutoBackupCleanupPage(db: db, userId: userId),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('new_ui_auto_backup_cleanup_page')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_auto_backup_cleanup_banner')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('new_ui_auto_backup_cleanup_row_${autoBackupBuildId('ok')}')),
      findsOneWidget,
    );
    final editedRow = find.byKey(
      Key('new_ui_auto_backup_cleanup_row_${autoBackupBuildId('ed')}'),
    );
    expect(editedRow, findsOneWidget);
    // Edited row checkbox is disabled (not selectable).
    final editedTile = tester.widget<CheckboxListTile>(editedRow);
    expect(editedTile.onChanged, isNull);
    final editedCb = find.descendant(
      of: editedRow,
      matching: find.byType(Checkbox),
    );
    expect(tester.widget<Checkbox>(editedCb).onChanged, isNull);

    await tester.tap(
      find.byKey(
        Key('new_ui_auto_backup_cleanup_row_${autoBackupBuildId('ok')}'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new_ui_auto_backup_cleanup_delete')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('new_ui_auto_backup_cleanup_confirm')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('new_ui_auto_backup_cleanup_confirm_delete')),
    );
    await tester.pumpAndSettle();

    expect(await getBuild(db, userId, autoBackupBuildId('ok')), isNull);
    expect(await getBuild(db, userId, autoBackupBuildId('ed')), isNotNull);
  });

  testWidgets('cleanup banner Review / Not now callbacks (dark)', (tester) async {
    var reviewed = false;
    var dismissed = false;
    await tester.pumpWidget(
      _darkHarness(
        NewUiAutoBackupCleanupBanner(
          untouchedCount: 3,
          onReview: () => reviewed = true,
          onNotNow: () => dismissed = true,
        ),
      ),
    );
    expect(
      find.byKey(const Key('new_ui_auto_backup_cleanup_banner')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('new_ui_auto_backup_banner_review')),
    );
    await tester.pump();
    expect(reviewed, isTrue);
    await tester.tap(
      find.byKey(const Key('new_ui_auto_backup_banner_not_now')),
    );
    await tester.pump();
    expect(dismissed, isTrue);
  });

  testWidgets(
    'promote then fresh BuildsMockPage lists build without Auto-backup badge',
    (tester) async {
      // Real IO + Drift must run outside the fake-async zone.
      late Directory tempDir;
      late StorageRoot root;
      late AppServices services;
      late int userId;
      late String buildId;
      await tester.runAsync(() async {
        tempDir =
            await Directory.systemTemp.createTemp('auto_backup_promote_ui_');
        root = StorageRoot(basePath: tempDir.path);
        await root.ensureLayout();

        final session = WindowsOAuthSession(
          clientId: 'test-client',
          redirectUri: kDefaultWindowsRedirectUri,
          tokenStore: MemoryTokenStore(),
          oauthClient: BungieOAuthClient(
            clientId: 'test-client',
            redirectUri: kDefaultWindowsRedirectUri,
            transport: (_) async => throw StateError('unused'),
          ),
          browserLauncher: FakeBrowserLauncher(),
        );
        final profile = FakeProfileClient();
        services = AppServices(
          storageRoot: root,
          db: db,
          manifestRefresh: _FakeRefresh(),
          offlineCatalog: OfflineCatalog.preloaded(
            storageRoot: root,
            items: const [],
            version: 'fixture-ab-1',
          ),
          oauthSession: session,
          profileClient: profile,
          inventorySync: InventorySyncController(
            db: db,
            session: session,
            profileClient: profile,
          ),
          writeClient: createMockWriteClient(),
        );

        userId = await ensureAutoBackupUserId(db);
        await markCharacterBackupsImportDone(db);
        const now = '2026-03-09T12:00:00.000Z';
        await insertAutoBackupBuild(
          db,
          userId,
          const AutoBackupInsert(
            backupId: 'prom',
            name: '2026-03-09 12:00 PM Warlock Equipped',
            createdAt: now,
            wornLoadoutJson: '{}',
          ),
          now: now,
        );
        buildId = autoBackupBuildId('prom');
      });
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      Future<void> flushRealAsync() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }

      Future<void> pumpBuildsPage() async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          _darkHarness(
            BuildsMockPage(
              key: UniqueKey(),
              controller: BuildsMockController(
                fixture: emptyBuildsMockFixture(),
              ),
              storageRoot: root,
              services: services,
              matrixPathSettingResolved: true,
              initialFillInPlansForTest: const {},
              fillInCacheLoader: () async =>
                  FillInCacheLoadResult.ok(const []),
              optimizeController: BuildsOptimizeController(
                loadArmorItems: () async => const [],
                loadWeaponItems: () async => const [],
              ),
              backupStoreFactoryForTest: (_) => DbCharacterBackupStore(
                db: db,
                userId: userId,
              ),
              applyLogStoreFactoryForTest: (_) => MemoryApplyLogStore(),
            ),
          ),
        );
        await tester.pump();
        await flushRealAsync();
        await flushRealAsync();
      }

      final cardKey = Key('new_ui_build_card_$buildId');

      await pumpBuildsPage();
      expect(find.byType(BuildsMockPage), findsOneWidget);
      expect(find.byKey(cardKey), findsOneWidget);
      expect(
        find.text('2026-03-09 12:00 PM Warlock Equipped'),
        findsWidgets,
      );
      expect(find.byKey(const Key('new_ui_status_auto_backup')), findsWidgets);

      await tester.runAsync(() async {
        await promoteAutoBackupToUserBuild(
          db,
          userId,
          buildId,
          newName: 'Official After Restart',
          now: '2026-03-09T13:00:00.000Z',
        );
      });

      // Fresh page instance on the same DB (restart simulation).
      await pumpBuildsPage();
      expect(find.byKey(cardKey), findsOneWidget);
      expect(find.text('Official After Restart'), findsWidgets);
      // Exactly one build card after promote (avoids identical-assert-x2 pad).
      expect(tester.widgetList(find.byKey(cardKey)).length, equals(1));
      expect(find.byKey(const Key('new_ui_status_auto_backup')), findsNothing);
      expect(find.text('Auto backup'), findsNothing);
      expect(find.text('2026-03-09 12:00 PM Warlock Equipped'), findsNothing);
    },
  );

  testWidgets('Save as build dialog returns optional rename (dark)',
      (tester) async {
    SaveAsBuildDialogResult? result;
    await tester.pumpWidget(
      _darkHarness(
        Builder(
          builder: (context) => FilledButton(
            key: const Key('open_save_as'),
            onPressed: () async {
              result = await showSaveAsBuildDialog(
                context: context,
                currentName: '2026-03-09 12:00 PM Warlock Equipped',
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open_save_as')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new_ui_save_as_build_dialog')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('new_ui_save_as_build_name_field')),
      'My Official',
    );
    await tester.tap(find.byKey(const Key('new_ui_save_as_build_confirm')));
    await tester.pumpAndSettle();
    expect(result?.newName, 'My Official');
  });
}
