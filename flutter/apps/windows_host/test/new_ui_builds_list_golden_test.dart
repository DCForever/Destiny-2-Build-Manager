/// New-UI builds list goldens (toggle ON). Synthetic fixture only.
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
  String loop = 'Synthetic loop for golden capture only.',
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
    loop: loop,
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

BuildsMockController _synthController() {
  final fixture = BuildsMockFixture(
    sets: const [MockArmorSet(id: 'set_a', name: 'CODA')],
    builds: [
      _synth(
        id: 'g1',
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
        id: 'g2',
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
        id: 'g3',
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
        id: 'g4',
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
      _synth(
        id: 'g5',
        subclass: 'Arc',
        armor: 'Getaway Artist',
        weapon: 'Riskrunner',
        sourceName: 'Arc Soul Companion',
        creator: 'CoolGuy',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 75),
          MockStatTotal(id: MockStatId.melee, value: 45),
          MockStatTotal(id: MockStatId.grenade, value: 105),
          MockStatTotal(id: MockStatId.superAbility, value: 80),
          MockStatTotal(id: MockStatId.classAbility, value: 100),
          MockStatTotal(id: MockStatId.weapons, value: 92),
        ],
      ),
      _synth(
        id: 'g6',
        subclass: 'Stasis',
        armor: 'Osmiomancy Gloves',
        weapon: 'Ager\'s Scepter',
        sourceName: 'Stasis Turret Control',
        creator: 'CoolGuy',
        stats: const [
          MockStatTotal(id: MockStatId.health, value: 65),
          MockStatTotal(id: MockStatId.melee, value: 35),
          MockStatTotal(id: MockStatId.grenade, value: 125),
          MockStatTotal(id: MockStatId.superAbility, value: 85),
          MockStatTotal(id: MockStatId.classAbility, value: 55),
          MockStatTotal(id: MockStatId.weapons, value: 70),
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

Future<void> _pumpNewUiBuilds(
  WidgetTester tester, {
  required Brightness brightness,
  Size size = const Size(1440, 900),
}) async {
  final binding = tester.binding;
  await binding.setSurfaceSize(size);
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final tokens =
      brightness == Brightness.dark ? NewUiTokens.dark : NewUiTokens.light;
  final base = buildFlapTheme(brightness: brightness);
  final flap = base.extension<FlapPalette>()!;
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: brightness,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    textTheme: base.textTheme,
    primaryTextTheme: base.primaryTextTheme,
    splashFactory: NoSplash.splashFactory,
    extensions: <ThemeExtension<dynamic>>[flap, tokens],
  );

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      home: Scaffold(
        body: NewUiShell(
          selectedIndex: 2,
          onDestinationSelected: (_) {},
          child: BuildsMockPage(
            controller: _synthController(),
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

  testWidgets('new_ui builds list dark golden', (tester) async {
    await _pumpNewUiBuilds(tester, brightness: Brightness.dark);
    expect(find.byKey(const Key('new_ui_builds_workspace')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_builds_browse')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_builds_rail')), findsOneWidget);
    // Left build-list sidebar removed — grid is the picker (#6).
    expect(find.byKey(const Key('builds_mock_sidebar_list')), findsNothing);
    // Avoid findsWidgets next to findsOneWidget (size-risk coarse scan).
    expect(
      tester.widgetList(find.text('Dawn Chorus + Ergo Sum')).length,
      greaterThanOrEqualTo(1),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/builds_list_dark.png'),
    );
  });

  testWidgets('new_ui builds list light golden', (tester) async {
    await _pumpNewUiBuilds(tester, brightness: Brightness.light);
    expect(find.byKey(const Key('new_ui_card_layout')), findsOneWidget);
    expect(
      tester.widgetList(find.text('100+')).length,
      greaterThanOrEqualTo(1),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/builds_list_light.png'),
    );
  });

  testWidgets('new_ui builds list dark 412 golden', (tester) async {
    await _pumpNewUiBuilds(
      tester,
      brightness: Brightness.dark,
      size: const Size(412, 900),
    );
    expect(find.byKey(const Key('new_ui_builds_rail')), findsNothing);
    expect(
      find.byKey(const Key('new_ui_builds_filters_open')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('new_ui_builds_browse')), findsOneWidget);
    expect(
      tester.widgetList(find.text('Dawn Chorus + Ergo Sum')).length,
      greaterThanOrEqualTo(1),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/builds_list_dark_412.png'),
    );
  });
}
