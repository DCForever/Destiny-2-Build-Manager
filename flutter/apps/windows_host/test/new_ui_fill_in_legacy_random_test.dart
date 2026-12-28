/// Toggle-off legacy Fill In must keep main's fresh Random; drawer stays fixed.
library;

import 'dart:math';

import 'package:destiny2_domain/destiny2_domain.dart';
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

MockBuild _build() {
  return MockBuild(
    id: 'legacy-random-1',
    name: 'Legacy Random Build',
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

List<FillInInventoryItem> _inventory() {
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
    () async => FillInCacheLoadResult.ok(_inventory());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Fill In opens the New UI drawer and does not open the legacy dialog',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final build = _build();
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
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await tester.tap(find.byKey(Key('builds_mock_fill_in_${build.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(FillInDialog), findsNothing);
      expect(find.byKey(const Key('new_ui_fill_in_drawer')), findsOneWidget);
      expect(
        find.byKey(Key('fill_in_dialog_${build.id}')),
        findsNothing,
      );
      // Negative: legacy dialog chrome stays absent on the always-on path.
      expect(find.byKey(const Key('fill_in_close')), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'drawer with null seed still plans with Random(0)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final build = _build();
      final labeled = build.copyWith(
        slots: [
          ...build.slots,
          MockSlotAssignment(
            slot: 'special',
            setId: 'exotic_weapon',
            pieceName: build.exoticWeapon,
            isExoticSlot: true,
          ),
        ],
      );
      final expected = await planFillInForBuild(
        build: labeled,
        loadCaches: _okLoader(),
        random: Random(0),
      );
      if (expected == null) {
        fail('Random(0) planFillInForBuild returned null');
      }
      final changeDiffs = [
        for (final d in expected.diffs)
          if (d.wouldSubstitute) d,
      ];
      expect(changeDiffs, isNotEmpty);
      expect(
        changeDiffs.where(
          (d) => (d.substituteLabel ?? '').contains("Zaouli's Bane"),
        ),
        isNotEmpty,
      );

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
              // No fillInRandomSeed — drawer must still use Random(0).
              fillInCacheLoader: _okLoader(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await tester.tap(find.byKey(const Key('new_ui_detail_tab_armorPool')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(Key('builds_mock_fill_in_${build.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final drawer = find.byKey(const Key('new_ui_fill_in_drawer'));
      expect(drawer, findsOneWidget);
      for (final d in changeDiffs) {
        final chosen = (d.substituteLabel ?? '').trim();
        expect(chosen, isNotEmpty);
        expect(
          find.descendant(
            of: drawer,
            matching: find.textContaining(newUiEquipmentSlotLabel(d.slot)),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: drawer,
            matching: find.textContaining(chosen),
          ),
          findsWidgets,
          reason: 'drawer null-seed preview must match Random(0) pick $chosen',
        );
      }
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
