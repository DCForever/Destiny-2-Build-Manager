import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockBuild _build() {
  return MockBuild(
    id: 'gap-a',
    name: 'Gap synthetic',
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
    ],
    loop: 'Short loop so Armor can tuck under Loop.',
    does: 'Synthetic does',
    armorSetProposal: '2pc CODA',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_a',
        setName: 'CODA',
        pieces: 2,
        tier: '2pc',
        text: 'Between Poles · CODA',
      ),
    ],
    stats: const [
      MockStatTotal(id: MockStatId.health, value: 70),
      MockStatTotal(id: MockStatId.melee, value: 130),
      MockStatTotal(id: MockStatId.grenade, value: 100),
      MockStatTotal(id: MockStatId.superAbility, value: 110),
      MockStatTotal(id: MockStatId.classAbility, value: 60),
      MockStatTotal(id: MockStatId.weapons, value: 90),
    ],
    creator: 'Ace Plays',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('wide overview keeps Armor under Loop (~16px), not under Stats',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 'set_a', name: 'CODA')],
        builds: [_build()],
        held: const [],
        swaps: const [],
      ),
    )..openBuildDetail('gap-a');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.dark).copyWith(
          extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
        ),
        home: Scaffold(
          body: BuildsMockPage(
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final loopBox = tester.getRect(find.byKey(const Key('new_ui_detail_loop')));
    final armorBox =
        tester.getRect(find.byKey(const Key('new_ui_detail_armor')));
    final statsBox =
        tester.getRect(find.byKey(const Key('new_ui_stats_panel')));

    final gap = armorBox.top - loopBox.bottom;
    // Mockup stack gap is 16px (2 × spaceMd); allow small layout tolerance.
    expect(gap, closeTo(NewUiTokens.spaceMd * 2, 4));

    // Negative: Armor must not start near the bottom of the tall Stats column
    // (old row-pair layout pushed Armor to ~stats.bottom).
    expect(
      armorBox.top,
      lessThan(statsBox.bottom - 40),
      reason: 'Armor must not wait for Stats column height',
    );
    expect(gap, lessThan(40), reason: 'reject the old ~62px Loop–Armor gap');
  });
}
