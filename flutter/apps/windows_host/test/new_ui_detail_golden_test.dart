/// New-UI build detail goldens (toggle ON). Synthetic fixture only.
@Tags(['ui_polish_golden'])
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_set_bonus_descriptions.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/new_ui/widgets/stat_bar_200.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Synthetic catalog descriptions for mockup 02-detail / mockup-sets.png.
const _kCoda2PcDescription =
    'Final blows with Light weapons grants stacks of Light Polarity, which '
    'grants Grenade stat. Final blows with Darkness or Kinetic weapons grants '
    'stacks of Dark Polarity, which grants stacks of Melee stat.';
const _kSeventhSeraph2PcDescription =
    'Final blows with area-of-effect damage, Solar abilities, Seventh Seraph '
    'weapons, or IKELOS weapons grant Warmind Charges. Each stack of Warmind '
    'Charge increases your Weapons and Grenade stats.';

MockBuild _detailSynth() {
  return MockBuild(
    id: 'detail-g1',
    name: 'Highest Damage Ergo Sum Warlock Build',
    subclass: 'Prismatic',
    exoticArmor: 'Dawn Chorus',
    exoticWeapon: 'Ergo Sum',
    slots: const [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_a',
        pieceName: 'Dawn Chorus',
        isExoticSlot: true,
        statTotal: 68,
      ),
      MockSlotAssignment(
        slot: 'arms',
        setId: 'set_a',
        pieceName: 'Channeling Wraps (CODA)',
        statTotal: 64,
      ),
      MockSlotAssignment(
        slot: 'chest',
        setId: 'set_a',
        pieceName: 'Channeling Robes (CODA)',
        statTotal: 66,
      ),
      MockSlotAssignment(
        slot: 'legs',
        setId: 'set_b',
        pieceName: 'Seventh Seraph Boots',
        statTotal: 62,
      ),
      MockSlotAssignment(
        slot: 'class_item',
        setId: 'set_b',
        pieceName: 'Seventh Seraph Bond',
        statTotal: 60,
      ),
    ],
    loop:
        'Slide to get amplified, deal damage, and the set keeps printing orbs '
        'for restoration and radiant.',
    does: 'High single-target Ergo Sum damage with orb generation.',
    armorSetProposal: '2pc CODA + 2pc Seventh Seraph',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_a',
        setName: 'CODA',
        pieces: 2,
        tier: '2pc',
        text: 'Between Poles · CODA',
      ),
      MockSetBonus(
        setId: 'set_b',
        setName: 'Seventh Seraph',
        pieces: 2,
        tier: '2pc',
        text: 'Rasputin\'s Wrath · Seventh Seraph',
      ),
    ],
    // Mockup 02-detail values (Weapons short of target 100).
    stats: const [
      MockStatTotal(id: MockStatId.health, value: 70),
      MockStatTotal(id: MockStatId.melee, value: 30),
      MockStatTotal(id: MockStatId.grenade, value: 100),
      MockStatTotal(id: MockStatId.superAbility, value: 40),
      MockStatTotal(id: MockStatId.classAbility, value: 60),
      MockStatTotal(id: MockStatId.weapons, value: 90),
    ],
    creator: 'Ace Plays',
    creatorClaims: const [
      CreatorClaim(
        text: 'Synthetic claim',
        date: '2026-08-21',
        activity: 'Onslaught',
        metricType: 'kills',
        value: '250',
        unit: 'kills',
        quote: 'Synthetic quote for golden only.',
        videoUrl: 'https://www.youtube.com/watch?v=synth',
      ),
    ],
  );
}

BuildsMockController _controller() {
  return BuildsMockController(
    fixture: BuildsMockFixture(
      sets: const [
        MockArmorSet(id: 'set_a', name: 'CODA'),
        MockArmorSet(id: 'set_b', name: 'Seventh Seraph'),
      ],
      builds: [
        _detailSynth(),
        MockBuild(
          id: 'detail-g2',
          name: 'Alt build',
          subclass: 'Solar',
          exoticArmor: 'Starfire Protocol',
          exoticWeapon: 'Sunshot',
          slots: const [],
          loop: 'Alt loop',
          artifact: const MockArtifact(name: '—', season: ''),
          setBonuses: const [],
          stats: const [
            MockStatTotal(id: MockStatId.grenade, value: 120),
          ],
          creator: 'CoolGuy',
        ),
      ],
      held: const [],
      swaps: const [],
    ),
    showMockBanner: false,
  )..openBuildDetail('detail-g1');
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required Brightness brightness,
}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final binding = tester.binding;
  await binding.setSurfaceSize(const Size(1440, 900));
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

  // Only Weapons has a real soft target (100) — others render N / 200.
  final optimize = BuildsOptimizeController(
    statTargets: const SoftStatTargets({ArmorStatName.weapons: 100}),
  );

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: NewUiShell(
          selectedIndex: 2,
          onDestinationSelected: (_) {},
          child: BuildsMockPage(
            controller: _controller(),
            optimizeController: optimize,
            setBonusDescriptionsBySetAndPieces: {
              setBonusDescriptionKey('CODA', 2): _kCoda2PcDescription,
              setBonusDescriptionKey('Seventh Seraph', 2):
                  _kSeventhSeraph2PcDescription,
            },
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

  testWidgets('new_ui build detail dark golden', (tester) async {
    await _pumpDetail(tester, brightness: Brightness.dark);
    expect(find.byKey(const Key('new_ui_build_detail_detail-g1')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_detail_overview')), findsOneWidget);
    expect(
      tester.widgetList(find.text('Dawn Chorus + Ergo Sum')).length,
      greaterThanOrEqualTo(1),
    );
    expect(
      tester.widgetList(find.textContaining('/ 200')).length,
      greaterThanOrEqualTo(4),
    );
    expect(find.text('short by 10'), findsOneWidget);
    // Readable action + claims labels (not Orbitron tofu).
    expect(find.text('Fill In'), findsOneWidget);
    expect(find.text('Optimize'), findsOneWidget);
    expect(find.text('Apply to character'), findsOneWidget);
    expect(find.text('Watch video'), findsOneWidget);
    // Both set-bonus cards show catalog perk descriptions (mockup-sets).
    expect(find.text(_kCoda2PcDescription), findsOneWidget);
    expect(find.text(_kSeventhSeraph2PcDescription), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_set_bonus_desc_set_a_2pc')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_set_bonus_desc_set_b_2pc')),
      findsOneWidget,
    );
    // Title row: actions share the title's vertical band (not a row below tags).
    final titleTop = tester.getTopLeft(find.byKey(const Key('new_ui_detail_title'))).dy;
    final actionsTop =
        tester.getTopLeft(find.byKey(const Key('new_ui_detail_actions'))).dy;
    expect(
      (actionsTop - titleTop).abs(),
      lessThan(8),
      reason: 'action group must sit on the title row',
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/build_detail_dark.png'),
    );
  });

  testWidgets('new_ui build detail light golden', (tester) async {
    await _pumpDetail(tester, brightness: Brightness.light);
    expect(find.byKey(const Key('new_ui_detail_tabs')), findsOneWidget);
    expect(
      tester.widgetList(find.byKey(const Key('new_ui_creator_claims'))).length,
      1,
    );
    // Varied finders vs dark golden (weakened-test identical-assert).
    expect(
      find.byKey(const Key('builds_mock_fill_in_detail-g1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('builds_mock_apply_character_detail-g1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_creator_claim_video_0')),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/build_detail_light.png'),
    );
  });

  testWidgets('new_ui stat bars 200 crop golden', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final binding = tester.binding;
    await binding.setSurfaceSize(const Size(420, 360));
    binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
    addTearDown(() async {
      await binding.setSurfaceSize(null);
    });

    // Same Flap + NewUiTokens fonts as the detail golden (readable faces).
    final base = buildFlapTheme(brightness: Brightness.dark);
    final flap = base.extension<FlapPalette>()!;
    final theme = ThemeData(
      useMaterial3: base.useMaterial3,
      brightness: Brightness.dark,
      colorScheme: base.colorScheme,
      scaffoldBackgroundColor: const Color(NewUiTokens.kPanelDark),
      textTheme: base.textTheme,
      primaryTextTheme: base.primaryTextTheme,
      splashFactory: NoSplash.splashFactory,
      extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: const Scaffold(
          body: ColoredBox(
            color: Color(NewUiTokens.kPanelDark),
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Zoom mockup: no target → / 200; Melee/Super have targets.
                  StatBar200(
                    label: 'Health',
                    value: 60,
                    statId: MockStatId.health,
                  ),
                  StatBar200(
                    label: 'Melee',
                    value: 130,
                    target: 120,
                    statId: MockStatId.melee,
                  ),
                  StatBar200(
                    label: 'Grenade',
                    value: 90,
                    statId: MockStatId.grenade,
                  ),
                  StatBar200(
                    label: 'Super',
                    value: 110,
                    target: 100,
                    statId: MockStatId.superAbility,
                  ),
                  StatBar200(
                    label: 'Class',
                    value: 40,
                    statId: MockStatId.classAbility,
                  ),
                  StatBar200(
                    label: 'Weapons',
                    value: 30,
                    statId: MockStatId.weapons,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // Named enhanced benefits (Daniel Dec 8, 2026 ~7:41 AM PT) — not "+N secondary".
    expect(find.text('+9% melee ability damage'), findsOneWidget);
    expect(find.text('+5% Super ability damage'), findsOneWidget);
    expect(find.textContaining('secondary'), findsNothing);
    expect(find.textContaining('/ 200'), findsWidgets);
    expect(find.textContaining('/ 120'), findsOneWidget);
    expect(find.textContaining('/ 100'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/stat_bars_200_dark.png'),
    );
  });
}
