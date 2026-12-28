/// Fill In drawer preview/Apply/Undo parity with the legacy Fill In dialog.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_cache_loader.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_dialog.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_plan_one.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_equipment_slot_label.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockBuild _parityBuild() {
  return MockBuild(
    id: 'parity-fill-1',
    name: 'Parity Fill In Build',
    subclass: 'Prismatic',
    exoticArmor: 'Sunbracers',
    exoticWeapon: 'Sunshot',
    slots: const [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_techsec',
        pieceName: 'Techsec Helmet',
      ),
    ],
    loop: 'loop',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [],
    stats: const [],
    exoticWeaponType: 'Hand Cannon',
    exoticWeaponDamageType: 'Solar',
    exoticWeaponSlot: 'special',
    creator: 'Ace Plays',
  );
}

List<FillInInventoryItem> _parityInventory() {
  return [
    FillInInventoryItem(
      instanceId: 'a-helm',
      itemHash: 111001,
      name: 'Techsec Helmet',
      slot: EquipmentSlot.helmet,
      isExotic: false,
      guardianClass: GuardianClass.warlock,
      armorSetHash: 'set_techsec'.hashCode & 0x7fffffff,
    ),
    FillInInventoryItem(
      instanceId: 'w-alt',
      itemHash: 55,
      name: "Zaouli's Bane",
      slot: EquipmentSlot.special,
      isExotic: false,
      guardianClass: null,
      weaponType: 'Hand Cannon',
      damageType: 'Solar',
    ),
  ];
}

FillInCacheLoader _okLoader() =>
    () async => FillInCacheLoadResult.ok(_parityInventory());

Map<String, dynamic> _planFileComparable(String raw) {
  final map = Map<String, dynamic>.from(
    (const JsonDecoder().convert(raw) as Map).cast<String, dynamic>(),
  );
  final builds = Map<String, dynamic>.from(
    (map['builds'] as Map).cast<String, dynamic>(),
  );
  for (final entry in builds.entries) {
    final plan = Map<String, dynamic>.from(
      (entry.value as Map).cast<String, dynamic>(),
    );
    plan['updatedAt'] = '';
    final applied = List<Map<String, dynamic>>.from(
      ((plan['applied'] as List?) ?? const []).map(
        (e) => Map<String, dynamic>.from((e as Map).cast<String, dynamic>()),
      ),
    );
    applied.sort(
      (a, b) => '${a['slot']}'.compareTo('${b['slot']}'),
    );
    plan['applied'] = applied;
    final rows = List<Map<String, dynamic>>.from(
      ((plan['rows'] as List?) ?? const []).map(
        (e) => Map<String, dynamic>.from((e as Map).cast<String, dynamic>()),
      ),
    );
    rows.sort(
      (a, b) => '${a['slot']}'.compareTo('${b['slot']}'),
    );
    // slotLabel "Exotic Energy" vs "Energy" is presentation; compare names/state.
    for (final row in rows) {
      row.remove('slotLabel');
    }
    plan['rows'] = rows;
    final missing = List<String>.from(
      ((plan['missing'] as List?) ?? const []).map((e) => '$e'),
    )..sort();
    plan['missing'] = missing;
    builds[entry.key] = plan;
  }
  map['builds'] = builds;
  return map;
}

/// Flush FakeAsync so real File I/O from Apply can complete.
Future<String> _waitForPlanFile(WidgetTester tester, String path) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
    final exists = await tester.runAsync(() => File(path).exists());
    if (exists == true) {
      final body = await tester.runAsync(() => File(path).readAsString());
      if (body != null &&
          body.contains('parity-fill-1') &&
          body.contains("Zaouli's Bane")) {
        return body;
      }
    }
  }
  fail('missing_by_build.json not ready at $path');
}

Finder _drawer() => find.byKey(const Key('new_ui_fill_in_drawer'));

Finder _inDrawer(Finder matching) =>
    find.descendant(of: _drawer(), matching: matching);

Future<void> _openFillInDrawer(WidgetTester tester, String buildId) async {
  await tester.tap(find.byKey(const Key('new_ui_detail_tab_armorPool')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(find.byKey(Key('builds_mock_fill_in_$buildId')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  expect(_drawer(), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'drawer live preview lists the same change slots and items as the dialog',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const seed = 0;
      final build = _parityBuild();
      // Dialog current-labels include exoticWeapon on its slot; mirror that for
      // the headless dialog-plan baseline used in this test.
      final dialogBaseline = build.copyWith(
        slots: [
          ...build.slots,
          MockSlotAssignment(
            slot: 'special',
            setId: 'exotic_weapon',
            pieceName: 'Sunshot',
            isExoticSlot: true,
          ),
        ],
      );
      final dialogPlan = await planFillInForBuild(
        build: dialogBaseline,
        loadCaches: _okLoader(),
        random: Random(seed),
      );
      if (dialogPlan == null) {
        fail('dialog planFillInForBuild returned null');
      }
      final changeDiffs = [
        for (final d in dialogPlan.diffs)
          if (d.wouldSubstitute) d,
      ];
      expect(changeDiffs, isNotEmpty);

      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_techsec', name: 'Techsec')],
          builds: [build],
          held: const [],
          swaps: const [],
        ),
      )..openBuildDetail(build.id);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.dark).copyWith(
            extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
          ),
          home: Scaffold(
            body: BuildsMockPage(
              controller: controller,
              fillInCacheLoader: _okLoader(),
              fillInRandomSeed: seed,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await _openFillInDrawer(tester, build.id);
      expect(
        find.byKey(const Key('new_ui_detail_tab_armorPool')),
        findsOneWidget,
      );

      final expectedSlots = <EquipmentSlot>{};
      for (final d in changeDiffs) {
        expectedSlots.add(d.slot);
        final label = newUiEquipmentSlotLabel(d.slot);
        final chosen = (d.substituteLabel ?? '').trim();
        expect(chosen, isNotEmpty);
        expect(
          _inDrawer(find.textContaining(label)),
          findsWidgets,
          reason: 'drawer must list dialog change slot $label',
        );
        expect(
          _inDrawer(find.textContaining(chosen)),
          findsWidgets,
          reason: 'drawer must list chosen item $chosen for $label',
        );
      }

      for (final slot in EquipmentSlot.values) {
        if (expectedSlots.contains(slot)) continue;
        if (!EquipmentSlot.armorSlots.contains(slot) &&
            !EquipmentSlot.weaponSlots.contains(slot)) {
          continue;
        }
        final label = newUiEquipmentSlotLabel(slot);
        expect(
          _inDrawer(find.textContaining('$label:')),
          findsNothing,
          reason: 'drawer must not show change row for untouched $label',
        );
      }
      expect(
        _inDrawer(find.textContaining('Channeling Boots (CODA)')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'drawer Apply writes the same missing_by_build plan as dialog Apply',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const seed = 0;
      final build = _parityBuild();

      late Directory dialogDir;
      late Directory drawerDir;
      late StorageRoot dialogRoot;
      late StorageRoot drawerRoot;
      await tester.runAsync(() async {
        dialogDir = await Directory.systemTemp.createTemp('fill_in_parity_dialog_');
        drawerDir = await Directory.systemTemp.createTemp('fill_in_parity_drawer_');
        dialogRoot = StorageRoot(basePath: dialogDir.path);
        drawerRoot = StorageRoot(basePath: drawerDir.path);
        await dialogRoot.ensureLayout();
        await drawerRoot.ensureLayout();
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await dialogDir.exists()) {
            await dialogDir.delete(recursive: true);
          }
          if (await drawerDir.exists()) {
            await drawerDir.delete(recursive: true);
          }
        });
      });

      final dialogStore = FillInMissingListStore(root: dialogRoot);
      FillInSavedBuildPlan? dialogSavedPlan;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  key: const Key('open_fill_in_dialog'),
                  onPressed: () {
                    showFillInDialog(
                      context: context,
                      build: build,
                      loadCaches: _okLoader(),
                      saveMissingList: (plan) async {
                        dialogSavedPlan = plan;
                        await dialogStore.saveBuildPlan(plan);
                      },
                      onBuildUpdated: (_) {},
                      random: Random(seed),
                    );
                  },
                  child: const Text('Open dialog'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open_fill_in_dialog')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('fill_in_apply_to_build')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fill_in_apply_to_build')));
      await tester.pump();
      final dialogBody = await _waitForPlanFile(
        tester,
        dialogRoot.fillInMissingByBuildPath,
      );
      if (dialogSavedPlan == null) {
        fail('dialog Apply did not call saveMissingList');
      }
      expect(dialogSavedPlan!.hasAppliedSubstitutes, isTrue);

      await tester.tap(find.byKey(const Key('fill_in_close')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_techsec', name: 'Techsec')],
          builds: [build],
          held: const [],
          swaps: const [],
        ),
      )..openBuildDetail(build.id);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.dark).copyWith(
            extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
          ),
          home: Scaffold(
            body: BuildsMockPage(
              controller: controller,
              storageRoot: drawerRoot,
              fillInCacheLoader: _okLoader(),
              fillInRandomSeed: seed,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await _openFillInDrawer(tester, build.id);
      expect(find.byKey(const Key('new_ui_fill_in_apply')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new_ui_fill_in_apply')));
      await tester.pump();
      final drawerBody = await _waitForPlanFile(
        tester,
        drawerRoot.fillInMissingByBuildPath,
      );

      expect(
        _planFileComparable(drawerBody),
        _planFileComparable(dialogBody),
      );
      expect(drawerBody, contains("Zaouli's Bane"));
      expect(drawerBody, isNot(contains('Channeling Boots (CODA)')));
      expect(drawerBody, contains(build.id));
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );

  testWidgets(
    'drawer Undo after Apply restores the pre-apply build and demotes the plan',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const seed = 0;
      final build = _parityBuild();
      late Directory dir;
      late StorageRoot root;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('fill_in_undo_');
        root = StorageRoot(basePath: dir.path);
        await root.ensureLayout();
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
      });

      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_techsec', name: 'Techsec')],
          builds: [build],
          held: const [],
          swaps: const [],
        ),
      )..openBuildDetail(build.id);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.dark).copyWith(
            extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
          ),
          home: Scaffold(
            body: BuildsMockPage(
              controller: controller,
              storageRoot: root,
              fillInCacheLoader: _okLoader(),
              fillInRandomSeed: seed,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await _openFillInDrawer(tester, build.id);
      expect(find.byKey(const Key('new_ui_fill_in_undo')), findsNothing);

      await tester.tap(find.byKey(const Key('new_ui_fill_in_apply')));
      await tester.pump();
      final afterApply = await _waitForPlanFile(
        tester,
        root.fillInMissingByBuildPath,
      );
      expect(afterApply, contains('"applied"'));
      expect(afterApply, contains("Zaouli's Bane"));

      // Allow replaceBuild + store reload to settle after Apply IO.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        final slots = controller.selected?.slots ?? const <MockSlotAssignment>[];
        if (slots.any((s) => s.pieceName.contains("Zaouli's Bane"))) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      final appliedBuild = controller.selected!;
      expect(
        appliedBuild.slots.where((s) => s.pieceName.contains("Zaouli's Bane")),
        isNotEmpty,
        reason: 'Apply must change the draft to include Zaouli\'s Bane',
      );
      expect(
        appliedBuild.slots.map((s) => s.pieceName).toList(),
        isNot(equals(build.slots.map((s) => s.pieceName).toList())),
      );

      await _openFillInDrawer(tester, build.id);
      // Force a parent rebuild so onFillInUndo reflects the Apply baseline.
      await tester.pump();
      expect(find.byKey(const Key('new_ui_fill_in_undo')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new_ui_fill_in_undo')));
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        final slots = controller.selected?.slots ?? const <MockSlotAssignment>[];
        if (!slots.any((s) => s.pieceName.contains("Zaouli's Bane"))) {
          break;
        }
      }

      final restored = controller.selected!;
      expect(restored.exoticWeapon, build.exoticWeapon);
      expect(
        restored.slots.where((s) => s.pieceName.contains("Zaouli's Bane")),
        isEmpty,
      );

      late FillInSavedBuildPlan? plan;
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        await tester.runAsync(() async {
          plan = await FillInMissingListStore(root: root).loadForBuild(build.id);
        });
        if (plan != null && !plan!.hasAppliedSubstitutes) break;
      }
      if (plan == null) {
        fail('plan missing after Undo');
      }
      expect(plan!.applied, isEmpty);
      expect(plan!.hasAppliedSubstitutes, isFalse);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );

  testWidgets(
    'drawer Apply leaves the draft unchanged when missing-list save fails',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const seed = 0;
      final build = _parityBuild();
      late Directory dir;
      late StorageRoot root;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('fill_in_save_fail_');
        root = StorageRoot(basePath: dir.path);
        await root.ensureLayout();
        await Directory(root.fillInCacheDir).create(recursive: true);
        // Corrupt JSON → saveBuildPlan throws FillInMissingListStoreException.
        await File(root.fillInMissingByBuildPath).writeAsString('{not-json');
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
      });

      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_techsec', name: 'Techsec')],
          builds: [build],
          held: const [],
          swaps: const [],
        ),
      )..openBuildDetail(build.id);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.dark).copyWith(
            extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
          ),
          home: Scaffold(
            body: BuildsMockPage(
              controller: controller,
              storageRoot: root,
              fillInCacheLoader: _okLoader(),
              fillInRandomSeed: seed,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final before = controller.selected!;
      final beforeExotic = before.exoticWeapon;
      final beforeSlots = [
        for (final s in before.slots) '${s.slot}:${s.pieceName}:${s.filledIn}',
      ];

      await _openFillInDrawer(tester, build.id);
      expect(
        tester.widgetList(find.byKey(const Key('new_ui_fill_in_undo'))).length,
        0,
        reason: 'Undo must be absent before a failed Apply',
      );
      await tester.tap(find.byKey(const Key('new_ui_fill_in_apply')));
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }

      final after = controller.selected!;
      expect(after.exoticWeapon, beforeExotic);
      expect(
        [
          for (final s in after.slots) '${s.slot}:${s.pieceName}:${s.filledIn}',
        ],
        beforeSlots,
      );
      expect(
        after.slots.where((s) => s.pieceName.contains("Zaouli's Bane")),
        isEmpty,
        reason: 'failed Apply must not put Zaouli on the draft',
      );

      // Corrupt file must stay corrupt (save never overwrote it).
      late String body;
      await tester.runAsync(() async {
        body = await File(root.fillInMissingByBuildPath).readAsString();
      });
      expect(body, '{not-json');
      expect(body, isNot(contains("Zaouli's Bane")));

      await _openFillInDrawer(tester, build.id);
      await tester.pump();
      expect(
        tester.widgetList(find.byKey(const Key('new_ui_fill_in_undo'))),
        isEmpty,
        reason: 'failed Apply must not offer Undo',
      );
      expect(
        tester.widgetList(find.byKey(const Key('new_ui_fill_in_apply'))).length,
        1,
        reason: 'Apply remains available after store failure',
      );
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
