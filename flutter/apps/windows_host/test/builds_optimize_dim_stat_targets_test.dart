/// BUG-20261218-018 regression: a matrix build with empty stats should use the
/// matched DIM loadout's stat constraints as Optimize targets, with both
/// minimum and maximum. Daniel, Dec 19, 2026 2:25 PM ET: "Minimum and maximum".
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/dim_loadouts/dim_loadout_details_panel.dart' show DimLoadoutsPanelStatus;
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/optimizer_request_capture.dart';
import 'support/optimizer_test_pool.dart';

// Synthetic catalog: one Warlock loadout with Melee + Weapons minimums and a
// Health maximum. Synthetic ids only.
const _dimCatalog = r'''{"schemaVersion": 1, "generatedAtPt": "2026-11-12T14:41:00-08:00", "manifestVersion": "test-manifest-1", "loadouts": [{"shareId": "syn-share-bug018-001", "name": "Synthetic Melee Build", "classType": 2, "subclass": {"hash": 900002, "name": "Solar"}, "exotic": {"hash": 800002, "name": "Synthoceps", "description": "Improved melee damage when surrounded."}, "items": [], "subclassPlugs": [{"hash": 910002, "name": "Hammer Strike", "description": "A heavy melee attack."}], "mods": [{"hash": 920002, "name": "Grenade Kickstart", "description": "Grants grenade energy."}], "artifactSeason": null, "artifactPerks": [], "statConstraints": [{"statHash": 4244567218, "name": "Melee", "minStat": 20}, {"statHash": 2996146975, "name": "Weapons", "minStat": 100}, {"statHash": 392767087, "name": "Health", "maxStat": 30}], "notes": "Ignore keyword grenade noise when link priorities exist."}]}''';

/// Thin alias over [optimizerPoolPiece] (same shape as the BUG-017 test).
FillInInventoryItem armorItem({
  required EquipmentSlot slot,
  required int itemHash,
  required String name,
  Map<ArmorStatName, int> stats = const {},
  bool isExotic = false,
  int? armorSetHash = 501,
}) {
  return optimizerPoolPiece(
    name: name,
    slot: slot,
    itemHash: itemHash,
    instanceId: 'i-$itemHash',
    isExotic: isExotic,
    armorSetHash: isExotic ? null : armorSetHash,
    statValues: stats,
  );
}

List<FillInInventoryItem> oneLegendaryPerSlot() => [
      for (final slot in EquipmentSlot.armorSlots)
        armorItem(
          slot: slot,
          itemHash: 5000 + slot.index,
          name: 'Leg ${slot.wireName}',
          stats: const {ArmorStatName.health: 15, ArmorStatName.weapons: 15},
        ),
    ];

MockBuild matrixBuild() => const MockBuild(
      id: 'bug018',
      name: 'Synthetic Melee Build',
      subclass: 'Strand',
      exoticArmor: '',
      exoticWeapon: '',
      slots: [],
      loop: '',
      artifact: MockArtifact(name: '—', season: '—'),
      setBonuses: [],
      stats: [], // matrix rows start with stats empty
      dimLink: 'https://dim.gg/syn-share-bug018-001',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'matrix build with empty stats uses matched DIM loadout stat constraints as targets',
      (tester) async {
    final build = matrixBuild();
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [],
        builds: [build],
        held: const [],
        swaps: const [],
      ),
      showMockBanner: false,
      dimStatus: DimLoadoutsPanelStatus.loaded,
      dimLoadouts: parseCachedDimLoadouts(_dimCatalog).loadouts ?? const [],
    );
    addTearDown(controller.dispose);

    final capture = OptimizerRequestCapture();
    final optimize = BuildsOptimizeController(
      loadArmorItems: () async => [
        ...oneLegendaryPerSlot(),
        // Alt pieces: Melee 6 and Weapons 25 each, so a full Alt kit is
        // Melee 30 / Weapons 125 / Health 0: meets both minimums.
        for (final slot in EquipmentSlot.armorSlots)
          armorItem(
            slot: slot,
            itemHash: 6100 + slot.index,
            name: 'Alt ${slot.wireName}',
            stats: const {ArmorStatName.melee: 6, ArmorStatName.weapons: 25},
          ),
        // Bulky pieces: highest total stats, but Health 8 each, so a full
        // Bulky kit is Health 40, over the DIM Health maximum of 30.
        for (final slot in EquipmentSlot.armorSlots)
          armorItem(
            slot: slot,
            itemHash: 6200 + slot.index,
            name: 'Bulky ${slot.wireName}',
            stats: const {
              ArmorStatName.melee: 6,
              ArmorStatName.weapons: 25,
              ArmorStatName.health: 8,
              ArmorStatName.grenade: 10,
              ArmorStatName.superStat: 10,
              ArmorStatName.classStat: 10,
            },
          ),
      ],
      optimizeRunner: capture.runner,
    );
    addTearDown(optimize.dispose);

    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildFlapTheme(brightness: Brightness.light),
      home: Scaffold(
        body: BuildsMockPage(
          controller: controller,
          optimizeController: optimize,
        ),
      ),
    ));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => optimize.refreshArmorCsv());
    await tester.pump();
    // Precondition: the DIM catalog loaded and matched this build.
    expect(controller.dimStatus, DimLoadoutsPanelStatus.loaded);
    expect(controller.dimLoadoutFor(build)?.statConstraints, isNotNull);
    await tester.tap(find.byKey(const Key('new_ui_build_card_bug018')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final button = find.byKey(const Key('builds_mock_optimize_bug018'));
    expect(button, findsOneWidget, reason: 'setup: Optimize button visible');
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(capture.requests, isNotEmpty, reason: 'setup: Optimize ran');
    final thresholds =
        capture.lastRequest?.statThresholds ?? const <ArmorStatName, int>{};
    expect(
      thresholds[ArmorStatName.melee],
      20,
      reason: 'BUG-018: DIM Melee minStat 20 must become an Optimize target',
    );
    expect(thresholds[ArmorStatName.weapons], 100,
        reason: 'BUG-018: DIM Weapons minStat 100 must become an Optimize target');

    // Maximum: the top result must respect the DIM Health maximum of 30.
    expect(optimize.combinations, isNotEmpty, reason: 'setup: results exist');
    final top = optimize.combinations.first.estimatedStats;
    expect(
      top[ArmorStatName.health] ?? 0,
      lessThanOrEqualTo(30),
      reason:
          'BUG-018: DIM Health maxStat 30 must count; the top kit must not exceed it when a kit within it meets the minimums',
    );
    expect(
      top[ArmorStatName.melee] ?? 0,
      greaterThanOrEqualTo(20),
      reason: 'BUG-018: the top kit still meets the DIM Melee minimum',
    );
    expect(
      top[ArmorStatName.weapons] ?? 0,
      greaterThanOrEqualTo(100),
      reason: 'BUG-018: the top kit still meets the DIM Weapons minimum',
    );
  });

  test('build with its own stats ignores matched DIM constraints', () async {
    final capture = OptimizerRequestCapture();
    final optimize = BuildsOptimizeController(
      loadArmorItems: () async => [
        ...oneLegendaryPerSlot(),
        for (final slot in EquipmentSlot.armorSlots)
          armorItem(
            slot: slot,
            itemHash: 6100 + slot.index,
            name: 'Alt ${slot.wireName}',
            stats: const {ArmorStatName.melee: 6, ArmorStatName.weapons: 25},
          ),
      ],
      optimizeRunner: capture.runner,
    );
    addTearDown(optimize.dispose);
    await optimize.refreshArmorCsv();

    final build = MockBuild(
      id: 'bug018-own',
      name: 'Has Own Stats',
      subclass: 'Strand',
      exoticArmor: '',
      exoticWeapon: '',
      slots: const [],
      loop: '',
      artifact: const MockArtifact(name: '—', season: '—'),
      setBonuses: const [],
      stats: const [
        MockStatTotal(id: MockStatId.health, value: 40),
      ],
      dimLink: 'https://dim.gg/syn-share-bug018-001',
    );
    await optimize.runOptimize(
      build: build,
      mode: BuildsOptimizeMode.panel,
      dimStatConstraints: const [
        CachedDimStatConstraint(
          statHash: DimStatHashes.melee,
          name: 'Melee',
          minStat: 20,
        ),
        CachedDimStatConstraint(
          statHash: DimStatHashes.weapons,
          name: 'Weapons',
          minStat: 100,
        ),
      ],
    );
    final thresholds =
        capture.lastRequest?.statThresholds ?? const <ArmorStatName, int>{};
    expect(
      thresholds[ArmorStatName.health],
      40,
      reason: 'BUG-018: build preferred stats win over DIM',
    );
    expect(
      thresholds.containsKey(ArmorStatName.melee),
      isFalse,
      reason: 'BUG-018: DIM mins must not override build preferred stats',
    );
  });

  test('no stats and no DIM constraints keep total-stats ordering', () async {
    final capture = OptimizerRequestCapture();
    final optimize = BuildsOptimizeController(
      loadArmorItems: () async => [
        for (final slot in EquipmentSlot.armorSlots)
          armorItem(
            slot: slot,
            itemHash: 6100 + slot.index,
            name: 'Alt ${slot.wireName}',
            stats: const {ArmorStatName.melee: 6, ArmorStatName.weapons: 25},
          ),
        for (final slot in EquipmentSlot.armorSlots)
          armorItem(
            slot: slot,
            itemHash: 6200 + slot.index,
            name: 'Bulky ${slot.wireName}',
            stats: const {
              ArmorStatName.melee: 6,
              ArmorStatName.weapons: 25,
              ArmorStatName.health: 8,
              ArmorStatName.grenade: 10,
              ArmorStatName.superStat: 10,
              ArmorStatName.classStat: 10,
            },
          ),
      ],
      optimizeRunner: capture.runner,
    );
    addTearDown(optimize.dispose);
    await optimize.refreshArmorCsv();

    await optimize.runOptimize(
      build: matrixBuild(),
      mode: BuildsOptimizeMode.panel,
      dimStatConstraints: null,
    );
    expect(capture.lastRequest?.statThresholds, isNull);
    expect(optimize.combinations, isNotEmpty);
    final top = optimize.combinations.first.estimatedStats;
    final topTotal = ArmorStatName.all
        .fold<int>(0, (sum, s) => sum + (top[s] ?? 0));
    expect(
      topTotal,
      greaterThanOrEqualTo(5 * (6 + 25 + 8 + 10 + 10 + 10)),
      reason: 'BUG-018: without targets, high-total Bulky kit stays on top',
    );
  });
}
