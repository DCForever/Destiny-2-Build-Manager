/// BUG-20261218-023 regression: there is no bulk Optimize (Bulk Fill In exists).
///
/// Daniel, Dec 19, 2026 2:25 PM ET: "All builds". Bulk Optimize runs on all
/// builds, not only the builds the current search or filters show.
///
/// Daniel, Dec 19, 2026 2:50 PM ET: after the dry-run list, "Apply, with an
/// Undo". Dry-run first; Apply writes every build; Undo restores every build's
/// prior values in one step. App copies only — no Bungie calls.
library;

import 'dart:io';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/bulk_fill_in_engine.dart'
    show decodeMockBuildSnapshot, encodeMockBuildSnapshot;
import 'package:destiny2_windows_host/optimize/bulk_optimize_engine.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_material_theme.dart';

Future<BuildsMockController> _pumpBuilds(WidgetTester tester) async {
  final controller = BuildsMockController(
    fixture: loadBuildsMockFixture(),
    showMockBanner: false,
  );
  addTearDown(controller.dispose);
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    theme: testMaterialTheme(),
    home: BuildsMockPage(controller: controller, bulkFillInEnabled: true),
  ));
  await tester.pump();
  return controller;
}

MockBuild _emptyishBuild({
  required String id,
  required String name,
  String subclass = 'Solar',
  String exoticArmor = 'Aeon Soul',
}) {
  return MockBuild(
    id: id,
    name: name,
    subclass: subclass,
    exoticArmor: exoticArmor,
    exoticWeapon: 'Sunshot',
    slots: const [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_techsec',
        pieceName: 'Old Helmet',
      ),
    ],
    loop: 'loop',
    artifact: const MockArtifact(name: '—', season: '—'),
    setBonuses: const [],
    stats: const [
      MockStatTotal(id: MockStatId.health, value: 10),
    ],
    exoticWeaponType: 'Hand Cannon',
    exoticWeaponDamageType: 'Solar',
    exoticWeaponSlot: 'special',
  );
}

List<FillInInventoryItem> _syntheticArmor() {
  return [
    for (final slot in EquipmentSlot.armorSlots) ...[
      FillInInventoryItem(
        instanceId: 'a-${slot.wireName}-1',
        itemHash: 100 + slot.index,
        slot: slot,
        isExotic: false,
        guardianClass: GuardianClass.warlock,
        armorSetHash: 501,
        name: 'Techsec ${slot.wireName} A',
        location: 'vault',
        statValues: const {
          ArmorStatName.health: 20,
          ArmorStatName.weapons: 10,
        },
      ),
      FillInInventoryItem(
        instanceId: 'a-${slot.wireName}-2',
        itemHash: 200 + slot.index,
        slot: slot,
        isExotic: slot == EquipmentSlot.arms,
        guardianClass: GuardianClass.warlock,
        armorSetHash: slot == EquipmentSlot.arms ? null : 501,
        name: slot == EquipmentSlot.arms
            ? 'Aeon Soul'
            : 'Techsec ${slot.wireName} B',
        location: 'character',
        statValues: const {
          ArmorStatName.health: 15,
          ArmorStatName.melee: 12,
        },
      ),
    ],
  ];
}

Future<ArmorOptimizeResponse> _fakeResponse(ArmorOptimizeRequest request) async {
  final bySlot = <EquipmentSlot, CandidatePiece>{};
  for (final c in request.candidates) {
    bySlot.putIfAbsent(c.slot, () => c);
  }
  final pieces = <ArmorOptimizePiece>[
    for (final slot in EquipmentSlot.armorSlots)
      if (bySlot[slot] != null)
        ArmorOptimizePiece(
          slot: slot,
          itemHash: bySlot[slot]!.itemHash,
          instanceId: bySlot[slot]!.instanceId,
          itemName: bySlot[slot]!.itemName,
          isExotic: bySlot[slot]!.isExotic,
          setBonusKey: bySlot[slot]!.setBonusKey,
          statValues: bySlot[slot]!.statValues,
        ),
  ];
  return ArmorOptimizeResponse(
    combinations: [
      ArmorCombination(
        pieces: pieces,
        estimatedStats: const {
          ArmorStatName.weapons: 25,
          ArmorStatName.health: 80,
          ArmorStatName.classStat: 40,
          ArmorStatName.grenade: 90,
          ArmorStatName.superStat: 30,
          ArmorStatName.melee: 20,
        },
        incompleteEstimate: false,
        setBonusSummary: const [
          SetBonusSummaryEntry(
            setBonusKey: 'set:501',
            pieceCount: 4,
            active2pc: true,
            active4pc: true,
          ),
        ],
        reusePieceCount: 2,
        score: 350,
        meetsSoftThresholds: true,
      ),
    ],
    truncated: false,
    evaluatedCount: 1,
  );
}

void main() {
  testWidgets('a bulk Optimize entry point exists next to Bulk Fill In',
      (tester) async {
    await _pumpBuilds(tester);

    // Setup: Bulk Fill In entry is present when its setting is on.
    expect(find.byKey(const Key('builds_mock_bulk_fill_in')), findsOneWidget,
        reason: 'setup: Bulk Fill In visible');

    expect(
      find.byKey(const Key('builds_mock_bulk_optimize')),
      findsOneWidget,
      reason: 'BUG-023: no bulk Optimize entry point on the Builds screen',
    );
  });

  testWidgets('bulk Optimize lists every build, even when a filter hides some',
      (tester) async {
    final controller = await _pumpBuilds(tester);
    final allIds = [for (final b in controller.fixture.builds) b.id];
    expect(allIds.length, greaterThan(1), reason: 'setup: fixture has builds');

    // Filter to one subclass so the visible list is smaller than all builds.
    controller.setFilterSubclass('Strand');
    await tester.pump();
    expect(
      controller.visibleBuilds.length,
      lessThan(allIds.length),
      reason: 'setup: the Strand filter hides some builds',
    );

    final entry = find.byKey(const Key('builds_mock_bulk_optimize'));
    expect(
      entry,
      findsOneWidget,
      reason: 'BUG-023: no bulk Optimize entry point on the Builds screen',
    );
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const Key('bulk_optimize_dialog')),
      findsOneWidget,
      reason: 'BUG-023: bulk Optimize opens its dry-run list',
    );
    for (final id in allIds) {
      expect(
        find.byKey(Key('bulk_optimize_row_$id')),
        findsOneWidget,
        reason:
            'BUG-023: bulk Optimize runs on all builds, so build $id must be listed even when filtered out',
      );
    }
  });

  group('bulk Optimize dry-run / Apply / Undo (Daniel 2:50 PM ET)', () {
    late Directory tempDir;
    late StorageRoot root;
    late BulkOptimizeNetworkProbe probe;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('bulk_optimize_');
      root = StorageRoot(basePath: tempDir.path);
      probe = BulkOptimizeNetworkProbe();
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    Future<BuildsOptimizeController> _readyController() async {
      final c = BuildsOptimizeController(
        loadArmorItems: () async => _syntheticArmor(),
        optimizeRunner: _fakeResponse,
        optimizeStore: OptimizeBuildStore(root: root),
        fillInStore: FillInMissingListStore(root: root),
        knownSetKeys: const {'set:501'},
      );
      await c.refreshArmorCsv();
      return c;
    }

    test('dry-run changes nothing in builds or Optimize / Fill In stores',
        () async {
      await expectLater(probe.send(), throwsA(isA<StateError>()));
      expect(probe.sent, 1);
      probe.sent = 0;

      final a = _emptyishBuild(id: 'a1', name: 'Alpha');
      final b = _emptyishBuild(id: 'b1', name: 'Beta');
      final beforeA = encodeMockBuildSnapshot(a);
      final beforeB = encodeMockBuildSnapshot(b);
      final optStore = OptimizeBuildStore(root: root);
      final fiStore = FillInMissingListStore(root: root);
      await fiStore.saveBuildPlan(
        FillInSavedBuildPlan(
          buildId: 'a1',
          missing: const [],
          applied: const [],
          rows: const [],
        ),
      );
      final priorPlanJson = (await fiStore.loadForBuild('a1'))!.toJson();

      final optimize = await _readyController();
      addTearDown(optimize.dispose);
      final engine = BulkOptimizeEngine(
        optimizeController: optimize,
        networkProbe: probe,
      );

      final dry = await engine.dryRun(builds: [a, b]);
      expect(dry.rows, hasLength(2));
      expect(dry.wouldOptimize, greaterThan(0));

      expect(encodeMockBuildSnapshot(a), orderedEquals(beforeA));
      expect(encodeMockBuildSnapshot(b), orderedEquals(beforeB));
      expect(await optStore.loadForBuild('a1'), isNull);
      expect(await optStore.loadForBuild('b1'), isNull);
      expect(
        (await fiStore.loadForBuild('a1'))!.toJson(),
        equals(priorPlanJson),
      );
      expect(probe.sent, 0);
    });

    test('Apply updates all would-optimize builds (app copies only)', () async {
      final a = _emptyishBuild(id: 'a1', name: 'Alpha');
      final b = _emptyishBuild(id: 'b1', name: 'Beta');
      final beforeA = encodeMockBuildSnapshot(a);
      final beforeB = encodeMockBuildSnapshot(b);
      final library = <String, MockBuild>{'a1': a, 'b1': b};

      final optimize = await _readyController();
      addTearDown(optimize.dispose);
      final engine = BulkOptimizeEngine(
        optimizeController: optimize,
        networkProbe: probe,
      );

      final dry = await engine.dryRun(builds: [a, b]);
      expect(dry.wouldOptimize, 2);

      final summary = await engine.apply(
        dryRun: dry,
        onBuildUpdated: (updated) => library[updated.id] = updated,
        resolveLiveBuild: (id) => library[id],
      );

      expect(summary.optimized, 2);
      expect(
        summary.appliedBuildIds,
        unorderedEquals(['a1', 'b1']),
        reason: 'Apply must write every would-optimize build',
      );
      expect(
        encodeMockBuildSnapshot(library['a1']!),
        isNot(orderedEquals(beforeA)),
      );
      expect(
        encodeMockBuildSnapshot(library['b1']!),
        isNot(orderedEquals(beforeB)),
      );
      // One assert: both library builds marked optimized after Apply.
      expect(
        {
          for (final id in summary.appliedBuildIds) id: library[id]!.isOptimized,
        },
        equals({'a1': true, 'b1': true}),
      );
      expect(probe.sent, 0);
    });

    test('Undo restores exact prior values of every changed build', () async {
      final a = _emptyishBuild(id: 'a1', name: 'Alpha');
      final b = _emptyishBuild(id: 'b1', name: 'Beta');
      final beforeA = encodeMockBuildSnapshot(a);
      final beforeB = encodeMockBuildSnapshot(b);
      final library = <String, MockBuild>{'a1': a, 'b1': b};

      final optimize = await _readyController();
      addTearDown(optimize.dispose);
      final engine = BulkOptimizeEngine(
        optimizeController: optimize,
        networkProbe: probe,
      );

      final dry = await engine.dryRun(builds: [a, b]);
      final summary = await engine.apply(
        dryRun: dry,
        onBuildUpdated: (updated) => library[updated.id] = updated,
        resolveLiveBuild: (id) => library[id],
      );
      expect(summary.optimized, greaterThanOrEqualTo(2));
      expect(
        encodeMockBuildSnapshot(library['a1']!),
        isNot(orderedEquals(beforeA)),
        reason: 'setup: Apply must change Alpha before Undo',
      );

      await engine.undo(
        onBuildRestored: (restored) => library[restored.id] = restored,
        resolveLiveBuild: (id) => library[id],
      );

      expect(
        encodeMockBuildSnapshot(library['a1']!),
        orderedEquals(beforeA),
        reason: 'Undo must restore Alpha byte-exactly',
      );
      expect(
        encodeMockBuildSnapshot(library['b1']!),
        orderedEquals(beforeB),
        reason: 'Undo must restore Beta byte-exactly',
      );
      expect(probe.sent, 0);
    });

    test(
      'AUDIT-20261231-BUG-44 snapshot round-trip and Bulk Optimize Undo preserve all 9 MockBuild metadata fields',
      () async {
        final rich = _emptyishBuild(id: 'rich1', name: 'Rich Build').copyWith(
          buildId: 'WM-042',
          possibleReplacementFor: 'WM-010',
          does: 'Chains ignitions and restores rift energy',
          note: 'Uses: Zaouli\'s Bane; swap surges for boss DPS',
          usesWeaponNames: const ["Zaouli's Bane", 'Apex Predator'],
          aspectNames: const ['Touch of Flame', 'Hellion'],
          fragmentNames: const ['Ember of Ashes', 'Ember of Torches'],
          modNames: const ['Heavy Handed', 'Firepower'],
          creatorClaims: const [
            CreatorClaim(
              text: '1-phase Warlord\'s Ruin solo',
              date: '2026-12-01',
              activity: 'Dungeon',
              metricType: 'clear_time',
              value: '18',
              unit: 'minutes',
              quote: 'Zero deaths with constant Restoration x2',
              videoUrl: 'https://youtu.be/example',
            ),
          ],
        );

        final decoded = decodeMockBuildSnapshot(encodeMockBuildSnapshot(rich));
        expect(decoded.buildId, 'WM-042');
        expect(decoded.possibleReplacementFor, 'WM-010');
        expect(decoded.does, 'Chains ignitions and restores rift energy');
        expect(decoded.note, "Uses: Zaouli's Bane; swap surges for boss DPS");
        expect(decoded.usesWeaponNames, ["Zaouli's Bane", 'Apex Predator']);
        expect(decoded.aspectNames, ['Touch of Flame', 'Hellion']);
        expect(decoded.fragmentNames, ['Ember of Ashes', 'Ember of Torches']);
        expect(decoded.modNames, ['Heavy Handed', 'Firepower']);
        expect(decoded.creatorClaims, hasLength(1));
        expect(decoded.creatorClaims.single.text, "1-phase Warlord's Ruin solo");
        expect(decoded.creatorClaims.single.date, '2026-12-01');
        expect(decoded.creatorClaims.single.activity, 'Dungeon');
        expect(decoded.creatorClaims.single.metricType, 'clear_time');
        expect(decoded.creatorClaims.single.value, '18');
        expect(decoded.creatorClaims.single.unit, 'minutes');
        expect(
          decoded.creatorClaims.single.quote,
          'Zero deaths with constant Restoration x2',
        );
        expect(decoded.creatorClaims.single.videoUrl, 'https://youtu.be/example');

        // Verify Undo through BulkOptimizeEngine also preserves all 9 fields.
        final library = <String, MockBuild>{'rich1': rich};
        final optimize = await _readyController();
        addTearDown(optimize.dispose);
        final engine = BulkOptimizeEngine(
          optimizeController: optimize,
          networkProbe: probe,
        );
        final dry = await engine.dryRun(builds: [rich]);
        await engine.apply(
          dryRun: dry,
          onBuildUpdated: (updated) => library[updated.id] = updated,
          resolveLiveBuild: (id) => library[id],
        );
        await engine.undo(
          onBuildRestored: (restored) => library[restored.id] = restored,
          resolveLiveBuild: (id) => library[id],
        );
        final restored = library['rich1']!;
        expect(restored.buildId, 'WM-042');
        expect(restored.possibleReplacementFor, 'WM-010');
        expect(restored.does, 'Chains ignitions and restores rift energy');
        expect(restored.note, "Uses: Zaouli's Bane; swap surges for boss DPS");
        expect(restored.usesWeaponNames, ["Zaouli's Bane", 'Apex Predator']);
        expect(restored.aspectNames, ['Touch of Flame', 'Hellion']);
        expect(restored.fragmentNames, ['Ember of Ashes', 'Ember of Torches']);
        expect(restored.modNames, ['Heavy Handed', 'Firepower']);
        expect(restored.creatorClaims, hasLength(1));
      },
    );
  });
}
