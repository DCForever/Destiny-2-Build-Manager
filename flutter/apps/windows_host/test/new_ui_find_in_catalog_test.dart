/// Gap "Find in Catalog" through Destiny2WindowsApp + Catalog seed clear rules.
library;

import 'dart:io';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/app.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ui_polish_golden_harness.dart';

MockBuild _gapBuild() {
  return MockBuild(
    id: 'find-cat-1',
    name: 'Find Catalog Build',
    subclass: 'Prismatic',
    exoticArmor: 'Dawn Chorus',
    exoticWeapon: 'Ergo Sum',
    slots: const [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_a',
        pieceName: 'Dawn Chorus',
        isExoticSlot: true,
      ),
    ],
    loop: 'loop',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_b',
        setName: 'Seventh Seraph',
        pieces: 1,
        tier: '2pc',
        text: "Rasputin's Wrath",
      ),
    ],
    stats: const [],
    creator: 'Ace Plays',
  );
}

BuildGapReport _gapReport() {
  return const BuildGapReport(
    ideal: BuildGapIdealRequirements(
      lockedExoticName: 'Dawn Chorus',
      setBonusGoals: [
        SetBonusCoverageGoal(setBonusKey: 'Seventh Seraph', minPieces: 2),
      ],
      statTargets: {},
    ),
    gaps: [
      BuildGap(
        kind: BuildGapKind.missingSetPieces,
        setBonusKey: 'Seventh Seraph',
        minPieces: 2,
        ownedSlots: [EquipmentSlot.legs],
        missingSlots: [EquipmentSlot.classItem],
        summary: 'need 1 more Seventh Seraph',
      ),
    ],
  );
}

Future<void> _pumpUntilNewUiRail(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    if (find.byKey(const Key('new_ui_nav_rail')).evaluate().isNotEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
  fail('new_ui_nav_rail never appeared');
}

Future<void> _selectNav(WidgetTester tester, int index) async {
  await _pumpUntilNewUiRail(tester);
  final rail = find.byKey(const Key('new_ui_nav_rail'));
  expect(rail, findsOneWidget);
  await tester.tap(
    find
        .descendant(
          of: rail,
          matching: find.text(Destiny2WindowsApp.navLabels[index]),
        )
        .first,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('find_in_catalog_shell_');
    services = await openOfflineServices(tempDir);
  });

  tearDown(() async {
    await services.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'Destiny2WindowsApp Find in Catalog seeds Catalog search with the set name',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_b', name: 'Seventh Seraph')],
          builds: [_gapBuild()],
          held: const [],
          swaps: const [],
        ),
      )..openBuildDetail('find-cat-1');

      await tester.pumpWidget(
        Destiny2WindowsApp(
          services: services,
          buildsController: controller,
          gapReportsByBuildId: {'find-cat-1': _gapReport()},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await _selectNav(tester, Destiny2WindowsApp.buildsMockNavIndex);
      expect(find.byKey(const Key('new_ui_detail_tab_gapReport')), findsOneWidget);

      await tester.tap(find.byKey(const Key('new_ui_detail_tab_gapReport')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final findKey = find.byKey(const Key('new_ui_gap_find_catalog_Seventh Seraph'));
      expect(findKey, findsOneWidget);
      await tester.tap(findKey);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final queryField = tester.widget<TextField>(
        find.byKey(const Key('catalog_query')),
      );
      expect(queryField.controller?.text, 'Seventh Seraph');
      expect(queryField.controller?.text, isNot('CODA'));
      expect(queryField.controller?.text, isNotEmpty);
    },
  );

  testWidgets(
    'Catalog nav clears a Gap seed but keeps a user-typed query',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = BuildsMockController(
        fixture: BuildsMockFixture(
          sets: const [MockArmorSet(id: 'set_b', name: 'Seventh Seraph')],
          builds: [_gapBuild()],
          held: const [],
          swaps: const [],
        ),
      )..openBuildDetail('find-cat-1');

      await tester.pumpWidget(
        Destiny2WindowsApp(
          services: services,
          buildsController: controller,
          gapReportsByBuildId: {'find-cat-1': _gapReport()},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      await _selectNav(tester, Destiny2WindowsApp.buildsMockNavIndex);
      await tester.tap(find.byKey(const Key('new_ui_detail_tab_gapReport')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(
        find.byKey(const Key('new_ui_gap_find_catalog_Seventh Seraph')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final seeded = tester.widget<TextField>(
        find.byKey(const Key('catalog_query')),
      );
      expect(seeded.controller?.text, 'Seventh Seraph');

      // User edits Catalog search away from the Gap seed.
      seeded.controller!.text = 'Techsec';
      await tester.pump();

      await _selectNav(tester, Destiny2WindowsApp.buildsMockNavIndex);
      await _selectNav(tester, Destiny2WindowsApp.catalogNavIndex);

      final kept = tester.widget<TextField>(
        find.byKey(const Key('catalog_query')),
      );
      expect(kept.controller?.text, 'Techsec');
      expect(kept.controller?.text, isNot('Seventh Seraph'));

      // Re-seed, leave unedited, then Catalog nav clears the Gap seed.
      await _selectNav(tester, Destiny2WindowsApp.buildsMockNavIndex);
      await tester.tap(find.byKey(const Key('new_ui_detail_tab_gapReport')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(
        find.byKey(const Key('new_ui_gap_find_catalog_Seventh Seraph')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(
        tester.widget<TextField>(find.byKey(const Key('catalog_query'))).controller?.text,
        'Seventh Seraph',
      );

      await _selectNav(tester, Destiny2WindowsApp.buildsMockNavIndex);
      await _selectNav(tester, Destiny2WindowsApp.catalogNavIndex);
      expect(
        tester.widget<TextField>(find.byKey(const Key('catalog_query'))).controller?.text,
        isEmpty,
      );
    },
  );
}
