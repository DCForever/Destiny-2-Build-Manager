/// BUG-20261218-021 regression: Optimize must FLAG a Solipsism build that is
/// not on Prismatic (visible in the Optimize results/UI) and must still run.
/// Daniel, Dec 19, 2026 2:25 PM ET: "Flag the build".
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/optimizer_request_capture.dart';
import 'support/optimizer_test_pool.dart';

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

MockBuild solipsismBuild(String subclass) => MockBuild(
      id: 'bug021',
      name: 'Solipsism synthetic',
      subclass: subclass,
      exoticArmor: 'Solipsism',
      exoticWeapon: '',
      slots: const [
        MockSlotAssignment(
          slot: 'classItem',
          setId: 'exotic',
          pieceName: 'Solipsism',
          isExoticSlot: true,
        ),
      ],
      loop: '',
      artifact: const MockArtifact(name: '—', season: '—'),
      setBonuses: const [],
      stats: const [],
    );

List<FillInInventoryItem> pool() => [
      for (final slot in EquipmentSlot.armorSlots)
        armorItem(
          slot: slot,
          itemHash: 5000 + slot.index,
          name: 'Techsec ${slot.wireName}',
          stats: const {ArmorStatName.weapons: 20, ArmorStatName.health: 15},
        ),
      armorItem(
        slot: EquipmentSlot.classItem,
        itemHash: 7200,
        name: 'Solipsism',
        stats: const {ArmorStatName.health: 12},
        isExotic: true,
      ),
    ];

const flagKey = Key('builds_optimize_solipsism_flag');

Finder flagInResults() => find.descendant(
      of: find.byKey(const Key('builds_optimize_results_panel')),
      matching: find.byKey(flagKey),
    );

Finder flagAnywhere() => find.byKey(flagKey);

Future<(BuildsOptimizeController, OptimizerRequestCapture)> _openAndOptimize(
  WidgetTester tester,
  MockBuild build,
) async {
  final controller = BuildsMockController(
    fixture: BuildsMockFixture(
      sets: const [],
      builds: [build],
      held: const [],
      swaps: const [],
    ),
    showMockBanner: false,
  );
  addTearDown(controller.dispose);
  final capture = OptimizerRequestCapture();
  final optimize = BuildsOptimizeController(
    loadArmorItems: () async => pool(),
    optimizeRunner: capture.runner,
  );
  addTearDown(optimize.dispose);
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    theme: buildFlapTheme(brightness: Brightness.light),
    home: Scaffold(
      body: BuildsMockPage(controller: controller, optimizeController: optimize),
    ),
  ));
  await tester.pump();
  await tester.runAsync(() => optimize.refreshArmorCsv());
  await tester.pump();
  await tester.tap(find.byKey(const Key('builds_mock_card_bug021')).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  final button = find.byKey(const Key('builds_mock_optimize_bug021'));
  expect(button, findsOneWidget, reason: 'setup: Optimize button visible');
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  return (optimize, capture);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Solipsism build on a non-Prismatic subclass is flagged when Optimize runs',
      (tester) async {
    final build = solipsismBuild('Strand');
    expect(build.solipsismNotPrismatic, isTrue, reason: 'setup');
    final (optimize, capture) = await _openAndOptimize(tester, build);

    // Daniel: flag the build; do not block the optimize.
    expect(
      capture.requests,
      isNotEmpty,
      reason: 'BUG-021: Optimize must still run for a flagged Solipsism build',
    );
    expect(
      optimize.combinations,
      isNotEmpty,
      reason: 'BUG-021: a flagged Solipsism build still gets Optimize results',
    );
    expect(
      flagInResults(),
      findsOneWidget,
      reason:
          'BUG-021: Solipsism + Strand must show the Solipsism/Prismatic flag in the Optimize results panel',
    );
    expect(
      find.descendant(
        of: flagInResults(),
        matching: find.textContaining('Solipsism'),
      ),
      findsOneWidget,
      reason: 'BUG-021: the flag text names Solipsism',
    );
  });

  testWidgets('Solipsism build on Prismatic is not flagged by Optimize',
      (tester) async {
    final build = solipsismBuild('Prismatic');
    final (optimize, capture) = await _openAndOptimize(tester, build);
    expect(capture.requests, isNotEmpty);
    expect((optimize.error ?? '').toLowerCase().contains('solipsism'), isFalse);
    expect(
      flagAnywhere(),
      findsNothing,
      reason: 'BUG-021: Solipsism + Prismatic must not be flagged',
    );
  });

  testWidgets(
      'Solipsism build with empty subclass is flagged by Optimize (save still OK)',
      (tester) async {
    final build = solipsismBuild('');
    expect(build.solipsismNotPrismatic, isTrue, reason: 'setup: flagged');
    final (optimize, capture) = await _openAndOptimize(tester, build);
    expect(
      capture.requests,
      isNotEmpty,
      reason: 'Optimize still runs for Solipsism + unknown subclass',
    );
    expect(
      flagInResults(),
      findsOneWidget,
      reason:
          'Daniel Dec 21: Solipsism + empty subclass must be flagged in Optimize',
    );
  });
}
