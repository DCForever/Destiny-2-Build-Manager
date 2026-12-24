import 'dart:io';

import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/builds_mock/apply_character_picker_dialog.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_apply.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_cache_loader.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/new_ui/apply/character_backup_build_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_item_identity.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout_reader.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inventory_sync_test_fakes.dart';

/// Skeptic YELLOW (BUG-20261224-009): page-level proof that Apply uses the
/// picked character id (not `_applyCandidates.first`) and that cancel writes
/// nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const warlockFirst = CharacterSummary(
    characterId: 'char-warlock-4821',
    classType: 'Warlock',
    light: 2010,
  );
  const warlockSecond = CharacterSummary(
    characterId: 'char-warlock-9999',
    classType: 'Warlock',
    light: 2010,
  );
  const membership = DestinyMembership(
    membershipType: 3,
    membershipId: 'destiny-1',
    displayName: 'Guardian',
  );

  late Directory tempDir;
  late StorageRoot root;
  late MemoryCharacterBackupStore backupStore;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bug009_picker_page_');
    root = StorageRoot(basePath: tempDir.path);
    backupStore = MemoryCharacterBackupStore(idFactory: () => 'mem-bug009');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  MockBuild synthBuild() {
    return const MockBuild(
      id: 'pick-1',
      name: 'Boots of the Assembler + Lumina',
      subclass: 'Solar',
      exoticArmor: 'Boots of the Assembler',
      exoticWeapon: 'Lumina',
      exoticWeaponSlot: 'primary',
      fragmentNames: ['Ember of Ashes'],
      modNames: ['Powerful Friends'],
      slots: [
        MockSlotAssignment(
          slot: 'helmet',
          setId: 'exotic',
          pieceName: 'Boots of the Assembler',
          isExoticSlot: true,
        ),
        MockSlotAssignment(
          slot: 'arms',
          setId: 'set_a',
          pieceName: 'Aion Gauntlets',
        ),
        MockSlotAssignment(
          slot: 'chest',
          setId: 'set_a',
          pieceName: 'Aion Chest',
        ),
        MockSlotAssignment(
          slot: 'legs',
          setId: 'set_a',
          pieceName: 'Aion Legs',
        ),
        MockSlotAssignment(
          slot: 'class_item',
          setId: 'set_a',
          pieceName: 'Aion Bond',
        ),
      ],
      loop: 'Synthetic',
      artifact: MockArtifact(name: '—', season: ''),
      setBonuses: [],
      stats: [],
    );
  }

  WornLoadout wornMatching(MockBuild build) {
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
        for (final m in build.modNames) WornItemIdentity.fromName(m),
      ],
    );
  }

  Future<WindowsOAuthSession> signedInSession() async {
    final tokenStore = MemoryTokenStore();
    await seedSignedIn(tokenStore);
    final session = WindowsOAuthSession(
      clientId: 'test-client',
      redirectUri: kDefaultWindowsRedirectUri,
      tokenStore: tokenStore,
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

  Future<void> pumpPickerPage(
    WidgetTester tester, {
    required BuildsMockController controller,
    required MockBuild build,
    required List<String> equippedCharacterIds,
    required List<String> equippedInstanceIds,
    required void Function() onTransfer,
  }) async {
    final session = await tester.runAsync(signedInSession);
    if (session == null) fail('signedInSession returned null');

    final plan = FillInSavedBuildPlan(
      buildId: build.id,
      missing: const [],
      applied: const [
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

    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: Scaffold(
          body: BuildsMockPage(
            controller: controller,
            storageRoot: root,
            initialFillInPlansForTest: {build.id: plan},
            backupStoreFactoryForTest: (_) => backupStore,
            optimizeController: BuildsOptimizeController(
              loadArmorItems: () async => const [],
              loadWeaponItems: () async => const [],
            ),
            fillInCacheLoader: () async => FillInCacheLoadResult.ok(const []),
            applyPorts: BuildsMockApplyPorts(
              oauthSession: session,
              profileClient: FakeProfileClient(
                characters: const [warlockFirst, warlockSecond],
                memberships: const [membership],
                items: const [
                  RawInventoryItem(
                    instanceId: 'inst-helmet',
                    itemHash: 1001,
                    bucketHash: 3448274439,
                    location: 'character',
                    characterId: 'char-warlock-4821',
                  ),
                ],
              ),
              writeClient: createMockWriteClient(
                transferItem: (ctx, args) async => onTransfer(),
                equipItems: (ctx, args) async {
                  equippedCharacterIds.add(args.characterId);
                  equippedInstanceIds.addAll(args.itemIds);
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
                WornLoadoutReadResult.ok(wornMatching(build)),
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

  testWidgets(
    'BUG-20261224-009: picking second Warlock equips that characterId',
    (tester) async {
      final build = synthBuild();
      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
          builds: [build],
          held: const [],
          swaps: const [],
        ),
      );
      final equippedCharacterIds = <String>[];
      final equippedInstanceIds = <String>[];

      await pumpPickerPage(
        tester,
        controller: controller,
        build: build,
        equippedCharacterIds: equippedCharacterIds,
        equippedInstanceIds: equippedInstanceIds,
        onTransfer: () {},
      );

      expect(find.byKey(const Key('apply_character_picker')), findsNothing);

      await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('apply_character_picker')), findsOneWidget);
      expect(
        find.byKey(Key('apply_character_picker_${warlockSecond.characterId}')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(Key('apply_character_picker_${warlockSecond.characterId}')),
      );
      await tester.pumpAndSettle();
      await flushIo(tester);
      await flushIo(tester);

      // Mutation target=_applyCandidates.first would equip …4821 instead.
      // (Applies-to label is cleared by post-Apply _refreshApplyTarget.)
      expect(equippedCharacterIds, [warlockSecond.characterId]);
      expect(equippedCharacterIds, isNot(contains(warlockFirst.characterId)));
      expect(equippedInstanceIds, ['inst-helmet']);
    },
  );

  testWidgets(
    'BUG-20261224-009: cancel picker makes zero write calls',
    (tester) async {
      final build = synthBuild();
      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_a', name: 'Aion')],
          builds: [build],
          held: const [],
          swaps: const [],
        ),
      );
      final equippedCharacterIds = <String>[];
      final equippedInstanceIds = <String>[];
      var transferCalls = 0;

      await pumpPickerPage(
        tester,
        controller: controller,
        build: build,
        equippedCharacterIds: equippedCharacterIds,
        equippedInstanceIds: equippedInstanceIds,
        onTransfer: () => transferCalls += 1,
      );

      await tester.tap(find.byKey(Key('builds_mock_apply_character_${build.id}')));
      await tester.pumpAndSettle();
      // Restored byKey asserts (1eae839c padding rewrite reverted — Skeptic).
      expect(find.byKey(const Key('apply_character_picker')), findsOneWidget);

      await tester.tap(find.byKey(const Key('apply_character_picker_cancel')));
      await tester.pumpAndSettle();
      await flushIo(tester);

      expect(find.byKey(const Key('apply_character_picker')), findsNothing);
      expect(find.text(kApplyCharacterPickerTitle), findsNothing);
      expect(equippedCharacterIds, isEmpty);
      expect(equippedInstanceIds, hasLength(0));
      expect(transferCalls, 0);
      expect(find.textContaining('Applies to:'), findsNothing);
    },
  );
}
