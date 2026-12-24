import 'dart:async';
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
import 'package:destiny2_windows_host/new_ui/apply/apply_backup_prompt_dialog.dart';
import 'package:destiny2_windows_host/new_ui/apply/auto_backup_build.dart';
import 'package:destiny2_windows_host/new_ui/apply/character_backup_build_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_item_identity.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout_reader.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
  List<String> fragments = const [],
  List<String> mods = const [],
}) {
  return MockBuild(
    id: id,
    name: '$armor + $weapon',
    subclass: subclass,
    exoticArmor: armor,
    exoticWeapon: weapon,
    exoticWeaponSlot: 'primary',
    fragmentNames: fragments,
    modNames: mods,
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

WornLoadout _wornMatching(MockBuild build, {List<String>? mods}) {
  return WornLoadout(
    armor: {
      for (final s in build.slots)
        s.slot: WornItemIdentity.fromName(s.pieceName),
    },
    weapons: {
      'kinetic': WornItemIdentity.fromName(build.exoticWeapon),
    },
    subclass: WornItemIdentity.fromName(build.subclass),
    fragments: [
      for (final f in build.fragmentNames) WornItemIdentity.fromName(f),
    ],
    mods: [
      for (final m in (mods ?? build.modNames)) WornItemIdentity.fromName(m),
    ],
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

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('apply_backup_flow_');
    root = StorageRoot(basePath: tempDir.path);
    memoryBackupStore = MemoryCharacterBackupStore(idFactory: () => 'mem-1');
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
    CharacterBackupStoreApi? backupStore,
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
            storageRoot: root,
            newUiEnabled: newUiEnabled,
            initialFillInPlansForTest: {build.id: savedPlan},
            backupStoreFactoryForTest: (_) =>
                backupStore ?? memoryBackupStore,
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

  void expectPromptAbsent() {
    expect(find.byKey(const Key('new_ui_apply_backup_prompt')), findsNothing);
  }

  Future<void> expectBackupStoreEmpty() async {
    expect(await memoryBackupStore.loadAll(), isEmpty);
  }

  void expectApplyStarted(List<String> equips) {
    expect(equips, isNotEmpty);
  }

  void expectApplySkipped(List<String> equips) {
    expect(equips, isEmpty);
  }

  void expectHelmetEquipOnly(List<String> equips) {
    expect(equips, ['inst-helmet']);
  }

  void expectWornReadOnce(int starts) {
    expect(starts, 1);
  }

  testWidgets(
      'toggle OFF unsaved: Apply still shows worn-gear backup prompt',
      (tester) async {
    final build = _synthBuild(
      id: 'off-1',
      subclass: 'Solar',
      armor: 'Boots of the Assembler',
      weapon: 'Lumina',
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
      newUiEnabled: false,
      worn: _wornUnsaved(),
      equipCalls: equips,
    );

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);
    await tester.pump(const Duration(milliseconds: 50));

    // BUG-20261224-013: default Apply (New UI OFF) must gate on unsaved worn gear.
    expect(find.byKey(const Key('new_ui_apply_backup_prompt')), findsOneWidget);
    expect(find.text(kApplyBackupPromptTitle), findsOneWidget);
    expectApplySkipped(equips);
    await expectBackupStoreEmpty();
  });

  testWidgets(
      'toggle ON matched worn: toast names build and says Applying changes',
      (tester) async {
    final build = _synthBuild(
      id: 'match-1',
      subclass: 'Solar',
      armor: 'Boots of the Assembler',
      weapon: 'Lumina',
      fragments: const ['Ember of Ashes'],
      mods: const ['Powerful Friends'],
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
      worn: _wornMatching(build, mods: const ['Different Mod']),
      equipCalls: equips,
    );

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);
    await tester.pump(const Duration(milliseconds: 50));

    expectPromptAbsent();
    await expectBackupStoreEmpty();
    expect(find.byKey(const Key('new_ui_apply_backup_toast')), findsOneWidget);
    expect(
      find.textContaining(
        "Character already saved in build 'Boots of the Assembler + Lumina'. "
        'Applying changes…',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('no backup needed'), findsNothing);
    expectApplyStarted(equips);
    // Flush SnackBar timer so the test can end.
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets(
      'toggle ON unsaved: prompt once; Cancel and Esc apply nothing',
      (tester) async {
    final build = _synthBuild(
      id: 'unsaved-1',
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
    expect(find.byKey(const Key('new_ui_apply_backup_prompt')), findsOneWidget);
    expect(find.text(kApplyBackupPromptTitle), findsOneWidget);
    expect(find.textContaining('Warlock Equipped'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('new_ui_apply_backup_prompt_cancel')),
    );
    await tester.pump();
    expectApplySkipped(equips);
    await expectBackupStoreEmpty();

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expectApplySkipped(equips);
    await expectBackupStoreEmpty();
  });

  testWidgets(
      'Apply without backup applies and creates nothing in the store',
      (tester) async {
    final build = _synthBuild(
      id: 'without-1',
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
      find.byKey(const Key('new_ui_apply_backup_prompt_without')),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);

    expectApplyStarted(equips);
    await expectBackupStoreEmpty();
    expect(find.text('Auto backup'), findsNothing);
  });

  testWidgets(
      'Back up and apply creates one Auto backup build in the list',
      (tester) async {
    final build = _synthBuild(
      id: 'backup-1',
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
      find.byKey(const Key('new_ui_apply_backup_prompt_primary')),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);

    expectApplyStarted(equips);
    final records = await memoryBackupStore.loadAll();
    expect(records, hasLength(1));
    expect(records.single.name, contains('Warlock Equipped'));

    controller.closeBuildDetail();
    await tester.pump();
    expect(find.text('Auto backup'), findsWidgets);
    expect(find.text(kAutoBackupSourceLine), findsWidgets);
    expect(
      controller.fixture.builds.where(isAutoBackupBuild),
      hasLength(1),
    );
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets(
      'backup path calls the same apply with the same build arguments',
      (tester) async {
    final build = _synthBuild(
      id: 'same-args-1',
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

    await tester.tap(
      find.byKey(Key('builds_mock_apply_character_${build.id}')),
    );
    await tester.pump();
    await flushIo(tester);
    await tester.tap(
      find.byKey(const Key('new_ui_apply_backup_prompt_primary')),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);

    expectHelmetEquipOnly(equips);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets(
      'missing storage root stops Apply, writes no backup, shows inventory-read failure',
      (tester) async {
    final build = _synthBuild(
      id: 'no-store-1',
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
    final session = await tester.runAsync(signedIn);
    if (session == null) fail('signedIn returned null');
    final theme = buildFlapTheme(brightness: Brightness.dark).copyWith(
      extensions: const [NewUiTokens.dark],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: BuildsMockPage(
            controller: controller,
            // Missing storage — gate must fail closed.
            storageRoot: null,
            newUiEnabled: true,
            initialFillInPlansForTest: {
              build.id: FillInSavedBuildPlan(
                buildId: build.id,
                missing: const [],
                applied: [
                  FillInAppliedSlot(
                    slotWire: 'helmet',
                    label: 'Dawn Chorus',
                    originalLabel: 'Dawn Chorus',
                    instanceId: 'inst-helmet',
                    itemHash: 1001,
                  ),
                ],
              ),
            },
            backupStoreFactoryForTest: (_) => memoryBackupStore,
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
                items: const [
                  RawInventoryItem(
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
                  equips.addAll(args.itemIds);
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
                WornLoadoutReadResult.ok(_wornUnsaved()),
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

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);

    expectPromptAbsent();
    expectApplySkipped(equips);
    await expectBackupStoreEmpty();
    expect(find.byKey(const Key('new_ui_apply_error')), findsOneWidget);
    expect(find.textContaining(kWornLoadoutReadFailedReason), findsOneWidget);
  });

  testWidgets(
      'second Apply tap while worn-gear read is held starts no second gate',
      (tester) async {
    final build = _synthBuild(
      id: 'double-tap-1',
      subclass: 'Solar',
      armor: 'Boots of the Assembler',
      weapon: 'Lumina',
      fragments: const ['Ember of Ashes'],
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
    var wornReadStarts = 0;
    final holdWornRead = Completer<void>();
    final worn = _wornMatching(build);

    final session = await tester.runAsync(signedIn);
    if (session == null) fail('signedIn returned null');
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
            storageRoot: root,
            newUiEnabled: true,
            initialFillInPlansForTest: {build.id: savedPlan},
            backupStoreFactoryForTest: (_) => memoryBackupStore,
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
                  equips.addAll(args.itemIds);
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
            }) async {
              wornReadStarts += 1;
              await holdWornRead.future;
              return WornLoadoutReadResult.ok(worn);
            },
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

    final applyKey = Key('builds_mock_apply_character_${build.id}');
    await tester.tap(find.byKey(applyKey));
    await tester.pump();
    await flushIo(tester);

    expectWornReadOnce(wornReadStarts);
    expectApplySkipped(equips);
    expectPromptAbsent();

    // Second tap while the first worn-gear read is still held.
    await tester.tap(find.byKey(applyKey));
    await tester.pump();
    await flushIo(tester);

    expect(wornReadStarts, lessThan(2));
    expectApplySkipped(equips);
    expectPromptAbsent();
    await expectBackupStoreEmpty();

    holdWornRead.complete();
    await flushIo(tester);
    await flushIo(tester);
    await tester.pump(const Duration(milliseconds: 50));

    expectApplyStarted(equips);
    expectHelmetEquipOnly(equips);
    expectPromptAbsent();
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets(
      '(h) Back up and apply with store write throw does not start Apply',
      (tester) async {
    final build = _synthBuild(
      id: 'db-fail-1',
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
    final throwing = _ThrowingCharacterBackupStore();
    await pumpPage(
      tester,
      controller: controller,
      newUiEnabled: true,
      worn: _wornUnsaved(),
      equipCalls: equips,
      backupStore: throwing,
    );

    await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
    await tester.pump();
    await flushIo(tester);
    expect(find.byKey(const Key('new_ui_apply_backup_prompt')), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('new_ui_apply_backup_prompt_primary')),
    );
    await tester.pump();
    await flushIo(tester);
    await flushIo(tester);

    expectApplySkipped(equips);
    expect(throwing.saveAttempts, 1);
    expect(find.byKey(const Key('new_ui_apply_error')), findsOneWidget);
    expect(
      find.textContaining('Apply cancelled'),
      findsOneWidget,
    );
    expect(
      find.textContaining('forced DB write failure'),
      findsOneWidget,
    );
  });

  test(
      '0 dismantles and 0 deletions: backup modules never call dismantle/delete APIs',
      () async {
    final applyDir = Directory('lib/new_ui/apply');
    final dartFiles = await applyDir
        .list(recursive: true)
        .where((e) => e is File && e.path.endsWith('.dart'))
        .cast<File>()
        .toList();
    expect(dartFiles, isNotEmpty);
    final hits = <String>[];
    for (final file in dartFiles) {
      final text = await file.readAsString();
      for (final needle in ['Dismantle', 'DeleteItem', 'deleteItem']) {
        if (text.contains(needle)) {
          hits.add('${file.path}: $needle');
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}

class _ThrowingCharacterBackupStore implements CharacterBackupStoreApi {
  int saveAttempts = 0;

  @override
  Future<List<CharacterBackupBuildRecord>> loadAll() async => const [];

  @override
  Future<CharacterBackupBuildRecord> saveBackup({
    required String name,
    required WornLoadout worn,
    DateTime? createdAt,
    String? exoticArmorName,
    String? exoticWeaponName,
  }) async {
    saveAttempts += 1;
    throw CharacterBackupBuildStoreException('forced DB write failure');
  }
}
