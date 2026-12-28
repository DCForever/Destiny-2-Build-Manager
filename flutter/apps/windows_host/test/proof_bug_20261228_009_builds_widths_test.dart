/// Proof captures for BUG-20261228-009 — Builds list at 1280 / 860 / 412.
/// Lives on proof/bug-20261228-009 only (not the fix PR).
///
/// Uses the Inter FontLoader harness (#217 / #221) so flutter_tester renders
/// readable glyphs instead of Ahem blocks.
@Tags(['ui_polish_golden'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Load Inter / mono / icons the way #221 proof and a11y tests do.
Future<void> _loadInterFontLoader(WidgetTester tester) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final gf = '${Directory.current.path}/assets/google_fonts';
  Future<void> load(String family, String path) async {
    final loader = FontLoader(family);
    final bytes = await tester.runAsync(() => File(path).readAsBytes());
    loader.addFont(Future.value(ByteData.view(bytes!.buffer)));
    await loader.load();
  }

  await load('Inter_regular', '$gf/Inter-Regular.ttf');
  await load('Inter_500', '$gf/Inter-Medium.ttf');
  // Also register as plain Inter / Roboto so bare TextStyle inherits readable
  // glyphs (card chrome often omits fontFamily and would otherwise paint Ahem).
  await load('Inter', '$gf/Inter-Regular.ttf');
  await load('Roboto', '$gf/Inter-Regular.ttf');
  await load('monospace', '$gf/JetBrainsMono-Regular.ttf');
  await load('JetBrains Mono', '$gf/JetBrainsMono-Regular.ttf');
  final iconsPath =
      '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(iconsPath).existsSync()) {
    await load('MaterialIcons', iconsPath);
  }
  // Warm neonBody / neonMono family resolution.
  neonBody(color: const Color(0xFFFFFFFF), fontSize: 12);
  neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
  await GoogleFonts.pendingFonts();
}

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
  await _loadInterFontLoader(tester);

  final binding = tester.binding;
  await binding.setSurfaceSize(size);
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  final interTheme = base.textTheme.apply(fontFamily: 'Inter_regular');
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: Brightness.dark,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    fontFamily: 'Inter_regular',
    textTheme: interTheme,
    primaryTextTheme: interTheme,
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
  await GoogleFonts.pendingFonts();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final width in [1280.0, 860.0, 412.0]) {
    testWidgets('proof builds list w$width', (tester) async {
      await _pump(tester, Size(width, 900));
      expect(find.byKey(const Key('new_ui_builds_workspace')), findsOneWidget);
      // Sanity: Inter metrics, not Ahem tofu (Inter "Any"/"Builds" is narrower).
      final buildsLabel = find.text('Builds');
      expect(buildsLabel, findsWidgets);
      final labelWidth = tester.getSize(buildsLabel.first).width;
      expect(
        labelWidth,
        lessThan(80),
        reason: 'Inter "Builds" should be narrower than Ahem blocks',
      );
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
