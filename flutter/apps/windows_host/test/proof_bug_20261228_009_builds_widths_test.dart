/// Proof captures for BUG-20261228-009 — Builds list at 1280 / 860 / 412.
/// Lives on proof/bug-20261228-009 only (not the fix PR).
@Tags(['ui_polish_golden'])
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockBuild _synth({
  required String id,
  required String subclass,
  required String armor,
  required String weapon,
  required List<MockStatTotal> stats,
  required String sourceName,
  String creator = 'Ace Plays',
}) {
  return MockBuild(
    id: id,
    name: sourceName,
    subclass: subclass,
    exoticArmor: armor,
    exoticWeapon: weapon,
    slots: [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_a',
        pieceName: armor,
        isExoticSlot: true,
        statTotal: 68,
      ),
    ],
    loop: 'Synthetic Warlock loop for proof capture.',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_a',
        setName: 'CODA',
        pieces: 2,
        tier: '2pc',
        text: '2pc CODA',
      ),
    ],
    stats: stats,
    creator: creator,
  );
}

BuildsMockController _warlockController() {
  final fixture = BuildsMockFixture(
    sets: const [MockArmorSet(id: 'set_a', name: 'CODA')],
    builds: [
      _synth(
        id: 'p1',
        subclass: 'Prismatic',
        armor: 'Dawn Chorus',
        weapon: 'Ergo Sum',
        sourceName: 'Highest Damage Ergo Sum Warlock Build',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 70),
          MockStatTotal(id: MockStatId.melee, value: 110),
          MockStatTotal(id: MockStatId.grenade, value: 95),
          MockStatTotal(id: MockStatId.superAbility, value: 130),
          MockStatTotal(id: MockStatId.classAbility, value: 60),
          MockStatTotal(id: MockStatId.weapons, value: 88),
        ],
      ),
      _synth(
        id: 'p2',
        subclass: 'Strand',
        armor: 'Swarmers',
        weapon: 'Barrow-Dyad',
        sourceName: 'Strand Threadling Swarm Warlock',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 55),
          MockStatTotal(id: MockStatId.melee, value: 40),
          MockStatTotal(id: MockStatId.grenade, value: 100),
          MockStatTotal(id: MockStatId.superAbility, value: 70),
          MockStatTotal(id: MockStatId.classAbility, value: 85),
          MockStatTotal(id: MockStatId.weapons, value: 99),
        ],
      ),
      _synth(
        id: 'p3',
        subclass: 'Solar',
        armor: 'Starfire Protocol',
        weapon: 'Sunshot',
        sourceName: 'Starfire Grenade Loop',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 60),
          MockStatTotal(id: MockStatId.melee, value: 30),
          MockStatTotal(id: MockStatId.grenade, value: 120),
          MockStatTotal(id: MockStatId.superAbility, value: 70),
          MockStatTotal(id: MockStatId.classAbility, value: 85),
          MockStatTotal(id: MockStatId.weapons, value: 50),
        ],
      ),
      _synth(
        id: 'p4',
        subclass: 'Void',
        armor: 'Contraverse Hold',
        weapon: 'Graviton Lance',
        sourceName: 'Void Overcharge Grenades',
        creator: 'CoolGuy',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 80),
          MockStatTotal(id: MockStatId.melee, value: 50),
          MockStatTotal(id: MockStatId.grenade, value: 115),
          MockStatTotal(id: MockStatId.superAbility, value: 90),
          MockStatTotal(id: MockStatId.classAbility, value: 70),
          MockStatTotal(id: MockStatId.weapons, value: 65),
        ],
      ),
    ],
    held: const [],
    swaps: const [],
  );
  return BuildsMockController(
    fixture: fixture,
    showMockBanner: false,
  );
}

Future<void> _pump(WidgetTester tester, Size size) async {
  final binding = tester.binding;
  await binding.setSurfaceSize(size);
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: Brightness.dark,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    textTheme: base.textTheme,
    primaryTextTheme: base.primaryTextTheme,
    splashFactory: NoSplash.splashFactory,
    extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
  );

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      home: Scaffold(
        body: NewUiShell(
          selectedIndex: 2,
          onDestinationSelected: (_) {},
          child: BuildsMockPage(
            controller: _warlockController(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final width in [1280.0, 860.0, 412.0]) {
    testWidgets('proof builds list w$width', (tester) async {
      await _pump(tester, Size(width, 900));
      expect(find.byKey(const Key('new_ui_builds_workspace')), findsOneWidget);
      final name = width == 412
          ? 'builds_w412'
          : width == 860
              ? 'builds_w860'
              : 'builds_w1280';
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/proof_bug_20261228_009/$name.png'),
      );
    });
  }
}
