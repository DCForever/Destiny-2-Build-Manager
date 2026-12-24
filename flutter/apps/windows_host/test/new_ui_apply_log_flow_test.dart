import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_apply.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_cache_loader.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/new_ui/apply/apply_log_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/character_backup_build_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_item_identity.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout_reader.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'inventory_sync_test_fakes.dart';

const _warlock = CharacterSummary(
  characterId: '2305843009264904821',
  classType: 'Warlock',
  light: 2010,
);

const _membership = DestinyMembership(
  membershipType: 3,
  membershipId: 'destiny-1',
  displayName: 'Guardian',
);

MockBuild _synthBuild({
  required String id,
  required String subclass,
  required String armor,
  required String weapon,
}) {
  return MockBuild(
    id: id,
    name: '$armor + $weapon',
    subclass: subclass,
    exoticArmor: armor,
    exoticWeapon: weapon,
    exoticWeaponSlot: 'primary',
    fragmentNames: const [],
    modNames: const [],
    slots: [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'exotic',
        pieceName: armor,
        isExoticSlot: true,
      ),
      const MockSlotAssignment(
        slot: 'arms',
        setId: 'set_a',
        pieceName: 'Aion Gauntlets',
      ),
      const MockSlotAssignment(
        slot: 'chest',
        setId: 'set_a',
        pieceName: 'Aion Chest',
      ),
      const MockSlotAssignment(
        slot: 'legs',
        setId: 'set_a',
        pieceName: 'Aion Legs',
      ),
      const MockSlotAssignment(
        slot: 'class_item',
        setId: 'set_a',
        pieceName: 'Aion Bond',
      ),
    ],
    loop: 'Synthetic loop',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [],
    stats: const [],
  );
}

WornLoadout _wornUnsaved() {
  return const WornLoadout(
    armor: {
      'helmet': WornItemIdentity(name: 'Starfire Protocol'),
      'arms': WornItemIdentity(name: 'Random Arms'),
      'chest': WornItemIdentity(name: 'Random Chest'),
      'legs': WornItemIdentity(name: 'Random Legs'),
      'class_item': WornItemIdentity(name: 'Random Bond'),
    },
    weapons: {
      'kinetic': WornItemIdentity(name: 'Sunshot'),
    },
    subclass: WornItemIdentity(name: 'Solar'),
    fragments: [WornItemIdentity(name: 'Ember of Ashes')],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late StorageRoot root;
  late MemoryCharacterBackupStore memoryBackupStore;
  late MemoryApplyLogStore memoryApplyLog;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('apply_log_flow_');
    root = StorageRoot(basePath: tempDir.path);
    memoryBackupStore = MemoryCharacterBackupStore(idFactory: () => 'mem-1');
    memoryApplyLog = MemoryApplyLogStore();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<WindowsOAuthSession> signedIn() async {
    final store = MemoryTokenStore();
    await seedSignedIn(store);
    final session = WindowsOAuthSession(
      clientId: 'test-client',
      redirectUri: kDefaultWindowsRedirectUri,
      tokenStore: store,
      oauthClient: BungieOAuthClient(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        transport: (_) async => throw StateError('unused'),
      ),
      browserLauncher: FakeBrowserLauncher(),
    );
    await session.restore();
    return session;
  }

  Future<void> flushIo(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    required BuildsMockController controller,
    required bool newUiEnabled,
    required WornLoadout worn,
    required List<String> equipCalls,
    ApplyLogStoreApi Function(StorageRoot root)? applyLogFactory,
    StorageRoot? storageRootOverride,
  }) async {
    final session = await tester.runAsync(signedIn);
    if (session == null) fail('signedIn returned null');
    final build = controller.fixture.builds.first;
    final savedPlan = FillInSavedBuildPlan(
      buildId: build.id,
      missing: const [],
      applied: [
        FillInAppliedSlot(
          slotWire: 'helmet',
          label: 'Helmet',
          originalLabel: 'Old',
          instanceId: 'inst-helmet',
          itemHash: 1001,
        ),
      ],
    );

    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final theme = buildFlapTheme(brightness: Brightness.dark).copyWith(
      extensions: const [NewUiTokens.dark],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: BuildsMockPage(
            controller: controller,
            storageRoot: storageRootOverride ?? root,
            newUiEnabled: newUiEnabled,
            initialFillInPlansForTest: {build.id: savedPlan},
            backupStoreFactoryForTest: (_) => memoryBackupStore,
            applyLogStoreFactoryForTest:
                applyLogFactory ?? ((_) => memoryApplyLog),
            optimizeController: BuildsOptimizeController(
              loadArmorItems: () async => const [],
              loadWeaponItems: () async => const [],
            ),
            fillInCacheLoader: () async => FillInCacheLoadResult.ok(const []),
            applyPorts: BuildsMockApplyPorts(
              oauthSession: session,
              profileClient: FakeProfileClient(
                characters: const [_warlock],
                memberships: const [_membership],
                items: [
                  const RawInventoryItem(
                    instanceId: 'inst-helmet',
                    itemHash: 1001,
                    bucketHash: 3448274439,
                    location: 'character',
                    characterId: '2305843009264904821',
                  ),
                ],
              ),
              writeClient: createMockWriteClient(
                equipItems: (ctx, args) async {
                  equipCalls.addAll(args.itemIds);
                  return [
                    for (final id in args.itemIds)
                      EquipItemResultEntry(
                        instanceId: id,
                        equipStatus: kPlatformErrorSuccess,
                      ),
                  ];
                },
              ),
            ),
            wornLoadoutReaderForTest: ({
              required ports,
              required target,
              required nameByHash,
            }) async =>
                WornLoadoutReadResult.ok(worn),
          ),
        ),
      ),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);
    controller.openBuildDetail(build.id);
    await tester.pump();
    await flushIo(tester);
  }

  Future<void> applyWithoutBackup(WidgetTester tester, String buildId) async {
    await tester.tap(find.byKey(Key('builds_mock_apply_character_$buildId')));
    await tester.pump();
    await flushIo(tester);
    expect(find.byKey(const Key('new_ui_apply_backup_prompt')), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('new_ui_apply_backup_prompt_without')),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);
  }

  Future<void> expandRecentApplies(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('new_ui_recent_applies_header')));
    await tester.pump();
  }

  testWidgets(
      'after one Apply, exactly one entry with the build name, result and '
      'counts, and it shows in the Builds page panel', (tester) async {
    final build = _synthBuild(
      id: 'log-one',
      subclass: 'Prismatic',
      armor: 'Dawn Chorus',
      weapon: 'Ergo Sum',
    );
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
    );
    final equips = <String>[];
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: true,
      worn: _wornUnsaved(),
      equipCalls: equips,
    );

    await applyWithoutBackup(tester, build.id);
    expect(
      equips,
      ['inst-helmet'],
      reason: 'single Apply equips the Fill In helmet pin once',
    );

    final entries = await memoryApplyLog.loadAll();
    expect(entries, hasLength(1));
    expect(entries.single.buildName, 'Dawn Chorus + Ergo Sum');
    expect(entries.single.result, kApplyLogResultSucceeded);
    expect(entries.single.equips, 1);
    expect(entries.single.moves, 0);
    expect(entries.single.backupOutcome, kApplyLogNoBackupOutcome);
    expect(entries.single.buildId, 'log-one');

    controller.closeBuildDetail();
    await tester.pump();
    expect(
      find.byKey(const Key('new_ui_recent_applies')),
      findsOneWidget,
      reason: 'after Apply the browse pane hosts Recent applies',
    );
    expect(
      find.text('Recent applies (1)'),
      findsOneWidget,
      reason: 'header count reflects the single logged Apply',
    );
    expect(
      find.byKey(const Key('new_ui_recent_applies_list')),
      findsNothing,
      reason: 'after Apply the panel stays collapsed until expanded',
    );
    await expandRecentApplies(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_recent_applies')),
        matching: find.text('Dawn Chorus + Ergo Sum'),
      ),
      findsOneWidget,
    );
    expect(find.text('Succeeded'), findsOneWidget);
    expect(find.textContaining('1 equips'), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_recent_applies_empty')),
      findsNothing,
      reason: 'panel lists the one Apply entry, not the empty copy',
    );
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets(
      '21 Applies leave exactly 20 entries and the oldest is gone',
      (tester) async {
    final build = _synthBuild(
      id: 'log-cap',
      subclass: 'Prismatic',
      armor: 'Dawn Chorus',
      weapon: 'Ergo Sum',
    );
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
    );
    final equips = <String>[];
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: true,
      worn: _wornUnsaved(),
      equipCalls: equips,
    );

    for (var i = 0; i < 21; i++) {
      await applyWithoutBackup(tester, build.id);
      await tester.pump(const Duration(milliseconds: 20));
    }

    final entries = await memoryApplyLog.loadAll();
    expect(entries, hasLength(20));
    expect(entries.length, isNot(21));
    expect(equips, hasLength(21));
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('Cancel at the backup prompt writes no entry', (tester) async {
    final build = _synthBuild(
      id: 'log-cancel',
      subclass: 'Prismatic',
      armor: 'Dawn Chorus',
      weapon: 'Ergo Sum',
    );
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
    );
    final equips = <String>[];
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: true,
      worn: _wornUnsaved(),
      equipCalls: equips,
    );

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    await tester.tap(
      find.byKey(const Key('new_ui_apply_backup_prompt_cancel')),
    );
    await tester.pump();

    expect(equips, isEmpty, reason: 'Cancel at backup prompt never equips');
    final cancelLog = await memoryApplyLog.loadAll();
    expect(
      cancelLog,
      isEmpty,
      reason: 'Cancel before writes leaves the apply log empty',
    );
    controller.closeBuildDetail();
    await tester.pump();
    expect(find.text('Recent applies (0)'), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_recent_applies_empty')),
      findsNothing,
      reason: 'empty copy stays behind collapsed header',
    );
    await expandRecentApplies(tester);
    expect(
      find.byKey(const Key('new_ui_recent_applies_empty')),
      findsOneWidget,
      reason: 'empty panel copy after Cancel once expanded',
    );
  });

  testWidgets('toggle off writes no log file', (tester) async {
    final build = _synthBuild(
      id: 'log-off',
      subclass: 'Prismatic',
      armor: 'Dawn Chorus',
      weapon: 'Ergo Sum',
    );
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
    );
    final equips = <String>[];
    var applyLogFactoryCalls = 0;
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: false,
      worn: _wornUnsaved(),
      equipCalls: equips,
      applyLogFactory: (r) {
        applyLogFactoryCalls += 1;
        return ApplyLogStore(root: r);
      },
    );

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);
    await tester.pump(const Duration(milliseconds: 50));

    // BUG-20261224-013: OFF path now shows the worn-gear backup gate.
    expect(find.byKey(const Key('new_ui_apply_backup_prompt')), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('new_ui_apply_backup_prompt_without')),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);

    expect(
      equips,
      isNotEmpty,
      reason: 'toggle OFF still runs legacy Apply equips after backup dismiss',
    );
    expect(applyLogFactoryCalls, 0);
    final offLog = await memoryApplyLog.loadAll();
    expect(
      offLog.length,
      0,
      reason: 'toggle OFF never appends to the apply log store',
    );
    expect(find.byKey(const Key('new_ui_recent_applies')), findsNothing);
    expect(
      File(root.applyLogPath).existsSync(),
      isFalse,
      reason: 'toggle OFF must not create apply_log.json on disk',
    );
    final buildsListing = Directory(root.buildsDir).existsSync()
        ? Directory(root.buildsDir)
            .listSync()
            .map((e) => p.basename(e.path))
            .toList()
        : <String>[];
    expect(
      buildsListing.contains('apply_log.json'),
      isFalse,
      reason: 'builds dir listing must not include apply_log.json when toggle OFF',
    );
  });

  testWidgets(
      'a corrupt log file is not overwritten (bytes unchanged) and Apply '
      'still runs with the same equips', (tester) async {
    final file = File(root.applyLogPath);
    const corrupt = '{corrupt-apply-log-bytes}';
    late List<int> before;
    await tester.runAsync(() async {
      await Directory(root.buildsDir).create(recursive: true);
      await file.writeAsString(corrupt);
      before = await file.readAsBytes();
      final diskStore = ApplyLogStore(root: root);
      await expectLater(
        diskStore.append(
          ApplyLogEntry(
            timestamp: '2026-12-09T18:00:00.000',
            buildId: 'should-not-write',
            buildName: 'x',
            characterLabel: 'Warlock 2010 · …4821',
            result: kApplyLogResultSucceeded,
            equips: 1,
            moves: 0,
            backupOutcome: kApplyLogNoBackupOutcome,
          ),
        ),
        throwsA(isA<ApplyLogStoreException>()),
      );
      expect(await file.readAsBytes(), before);
      expect(await file.readAsString(), corrupt);
    });

    final build = _synthBuild(
      id: 'log-corrupt',
      subclass: 'Prismatic',
      armor: 'Dawn Chorus',
      weapon: 'Ergo Sum',
    );
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
    );
    final equips = <String>[];
    final throwingLog = _ThrowingApplyLogStore();
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: true,
      worn: _wornUnsaved(),
      equipCalls: equips,
      applyLogFactory: (_) => throwingLog,
    );

    await applyWithoutBackup(tester, build.id);
    expect(
      equips.single,
      'inst-helmet',
      reason: 'corrupt log still equips the same helmet pin',
    );
    expect(throwingLog.appendCalls, 1);
    final after = await tester.runAsync(() => file.readAsBytes());
    expect(after, before);

    controller.closeBuildDetail();
    await tester.pump();
    expect(
      find.byKey(const Key('new_ui_recent_applies_error')),
      findsNothing,
      reason: 'error copy stays behind collapsed header',
    );
    await expandRecentApplies(tester);
    expect(find.byKey(const Key('new_ui_recent_applies_error')), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_recent_applies_empty')),
      findsNothing,
      reason: 'corrupt log shows error state, not empty copy',
    );
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets(
      'Recent applies panel is collapsed by default and toggles on tap',
      (tester) async {
    final build = _synthBuild(
      id: 'log-collapse',
      subclass: 'Prismatic',
      armor: 'Dawn Chorus',
      weapon: 'Ergo Sum',
    );
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
    );
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: true,
      worn: _wornUnsaved(),
      equipCalls: <String>[],
    );
    await applyWithoutBackup(tester, build.id);
    controller.closeBuildDetail();
    await tester.pump();

    expect(
      find.byKey(const Key('new_ui_recent_applies_header')),
      findsOneWidget,
      reason: 'collapse toggle widget mounts the header control',
    );
    expect(
      find.textContaining('Recent applies ('),
      findsOneWidget,
      reason: 'collapsed header shows the count badge text',
    );
    expect(
      find.byKey(const Key('new_ui_recent_applies_chevron_collapsed')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_recent_applies_list')),
      findsNothing,
      reason: 'first paint keeps the entry list unmounted',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_recent_applies')),
        matching: find.text('Dawn Chorus + Ergo Sum'),
      ),
      findsNothing,
      reason: 'entry rows absent while collapsed',
    );

    await expandRecentApplies(tester);
    expect(
      find.byKey(const Key('new_ui_recent_applies_chevron_expanded')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_recent_applies_list')),
      findsOneWidget,
      reason: 'tap expands and mounts the entry list',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_recent_applies')),
        matching: find.text('Dawn Chorus + Ergo Sum'),
      ),
      findsOneWidget,
    );

    await expandRecentApplies(tester);
    expect(
      find.byKey(const Key('new_ui_recent_applies_chevron_collapsed')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_recent_applies_list')),
      findsNothing,
      reason: 'second tap unmounts the entry list again',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_recent_applies')),
        matching: find.text('Dawn Chorus + Ergo Sum'),
      ),
      findsNothing,
      reason: 'second tap collapses and hides entry rows again',
    );
    await tester.pump(const Duration(seconds: 9));
  });

  test('the logged JSON contains no instance ids or tokens', () async {
    final store = ApplyLogStore(root: root);
    await store.append(
      ApplyLogEntry(
        timestamp: DateTime.now().toIso8601String(),
        buildId: 'json-safe',
        buildName: 'Dawn Chorus + Ergo Sum',
        characterLabel: 'Warlock 2010 · …4821',
        result: kApplyLogResultSucceeded,
        equips: 1,
        moves: 0,
        backupOutcome: kApplyLogNoBackupOutcome,
      ),
    );
    final text = await File(root.applyLogPath).readAsString();
    expect(text.contains('inst-helmet'), isFalse);
    expect(text.contains('accessToken'), isFalse);
    expect(text.contains('refresh_token'), isFalse);
    expect(text.contains('destiny-1'), isFalse);
  });
}

/// Append fails like a corrupt on-disk apply log (load stays empty).
class _ThrowingApplyLogStore implements ApplyLogStoreApi {
  int appendCalls = 0;

  @override
  Future<List<ApplyLogEntry>> loadAll() async => const [];

  @override
  Future<ApplyLogEntry> append(ApplyLogEntry entry) async {
    appendCalls += 1;
    throw ApplyLogStoreException('corrupt apply log');
  }
}
