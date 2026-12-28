/// BUG-20261228-009: Builds list at phone width (412) must not overflow or
/// stack card text one letter per line when the filter rail is present.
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

import 'support/ui_polish_golden_harness.dart';

/// Inter metrics match the proof harness so 860 dual-pane height clipping
/// (stacked badge + wrapped chips) is caught here, not only in screenshots.
Future<void> _loadInterFonts(WidgetTester tester) async {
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
  await load('Inter', '$gf/Inter-Regular.ttf');
  await load('Roboto', '$gf/Inter-Regular.ttf');
  await load('monospace', '$gf/JetBrainsMono-Regular.ttf');
  await load('JetBrains Mono', '$gf/JetBrainsMono-Regular.ttf');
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
    // Match proof copy length — shorter loops hide the 860 height clip.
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

BuildsMockController _synthController() {
  final fixture = BuildsMockFixture(
    sets: const [MockArmorSet(id: 'set_a', name: 'CODA')],
    builds: [
      _synth(
        id: 'n1',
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
        id: 'n2',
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
        id: 'n3',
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
    ],
    held: const [],
    swaps: const [],
  );
  return BuildsMockController(
    fixture: fixture,
    showMockBanner: false,
  );
}

Future<void> _pumpBuildsAt(
  WidgetTester tester, {
  required Size size,
}) async {
  await _loadInterFonts(tester);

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
            controller: _synthController(),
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

bool _rectFullyInside(Rect outer, Rect inner, {double epsilon = 0.5}) {
  return inner.left >= outer.left - epsilon &&
      inner.top >= outer.top - epsilon &&
      inner.right <= outer.right + epsilon &&
      inner.bottom <= outer.bottom + epsilon;
}

/// Assert status badge, focus chips, footer, and subclass pill stay inside
/// [card] (no horizontal or vertical clip at the cell edge).
void _expectCardChipsAndBadgeUnclipped(
  WidgetTester tester, {
  required Finder card,
  required String cardId,
  required String subclass,
  required List<String> focusStatLabels,
  required String reasonPrefix,
}) {
  final cardRect = tester.getRect(card);

  final badge = find.descendant(
    of: card,
    matching: find.byKey(const Key('new_ui_status_not_filled_in_yet')),
  );
  expect(badge, findsOneWidget, reason: '$reasonPrefix: status badge present');
  expect(
    _rectFullyInside(cardRect, tester.getRect(badge)),
    isTrue,
    reason: '$reasonPrefix: status badge must not clip at the card edge',
  );
  // Full label visible — not truncated to "Not filled i".
  expect(
    find.descendant(of: badge, matching: find.textContaining('Not filled in')),
    findsOneWidget,
    reason: '$reasonPrefix: status badge label must remain readable',
  );
  final badgeText = find.descendant(
    of: badge,
    matching: find.textContaining('Not filled in yet'),
  );
  expect(
    badgeText,
    findsOneWidget,
    reason: '$reasonPrefix: full "Not filled in yet" badge text must show',
  );

  final focus = find.byKey(Key('new_ui_focus_row_$cardId'));
  expect(focus, findsOneWidget);
  expect(
    _rectFullyInside(cardRect, tester.getRect(focus)),
    isTrue,
    reason: '$reasonPrefix: focus chip wrap must stay inside the card',
  );

  for (final label in focusStatLabels) {
    final chip = find.descendant(
      of: card,
      matching: find.byKey(Key('new_ui_focus_stat_${label.toLowerCase()}')),
    );
    expect(
      chip,
      findsOneWidget,
      reason: '$reasonPrefix: focus chip "$label" must be present',
    );
    expect(
      _rectFullyInside(cardRect, tester.getRect(chip)),
      isTrue,
      reason:
          '$reasonPrefix: focus chip "$label" must not clip (wrap, not Row)',
    );
    // Chip label text must not be mid-word truncated by a parent clip.
    expect(
      find.descendant(of: chip, matching: find.text(label)),
      findsOneWidget,
      reason: '$reasonPrefix: focus chip "$label" text must be complete',
    );
  }

  final footer = find.byKey(Key('new_ui_build_card_footer_$cardId'));
  expect(footer, findsOneWidget);
  expect(
    _rectFullyInside(cardRect, tester.getRect(footer)),
    isTrue,
    reason: '$reasonPrefix: footer must stay fully inside the card',
  );

  final subclassPill = find.descendant(
    of: card,
    matching: find.byKey(
      Key('new_ui_subclass_chip_${subclass.toLowerCase()}'),
    ),
  );
  expect(
    subclassPill,
    findsOneWidget,
    reason: '$reasonPrefix: subclass pill "$subclass" must be present',
  );
  expect(
    _rectFullyInside(cardRect, tester.getRect(subclassPill)),
    isTrue,
    reason:
        '$reasonPrefix: subclass pill must not clip at the card bottom edge',
  );
  expect(
    find.descendant(of: subclassPill, matching: find.text(subclass)),
    findsOneWidget,
    reason: '$reasonPrefix: subclass pill label "$subclass" must be complete',
  );

  // A non-zero vertical scroll extent means the subclass pill only fits by
  // scrolling inside the cell — proof shows that as a clipped sliver.
  var maxScrollExtent = 0.0;
  for (final element in find.descendant(
    of: card,
    matching: find.byType(Scrollable),
  ).evaluate()) {
    final state = (element as StatefulElement).state as ScrollableState;
    final position = state.position;
    if (position.hasContentDimensions &&
        position.maxScrollExtent > maxScrollExtent) {
      maxScrollExtent = position.maxScrollExtent;
    }
  }
  expect(
    maxScrollExtent,
    0.0,
    reason:
        '$reasonPrefix: card content must fit without vertical scroll '
        '(subclass pill was clipped when extent was $maxScrollExtent)',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'builds list at 412x900: no overflow and card title lays out horizontally',
    (tester) async {
      final overflows = installOverflowSoftFail();

      await _pumpBuildsAt(tester, size: const Size(412, 900));

      expect(
        find.byKey(const Key('new_ui_builds_workspace')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new_ui_builds_browse')),
        findsOneWidget,
      );

      // Side filter rail must not stay as a fixed dual-pane at phone
      // width (drawerReplace / 600 pattern) — content needs the usable width.
      expect(
        find.byKey(const Key('new_ui_builds_rail')),
        findsNothing,
        reason: 'filter side rail must collapse below drawerReplace (600)',
      );
      expect(
        find.byKey(const Key('new_ui_builds_filters_open')),
        findsOneWidget,
        reason: 'narrow Builds must offer a Filters sheet trigger',
      );

      // Two-column grid at ~150px/card clips exotic tiles and focus chips.
      expect(
        find.byKey(const Key('new_ui_builds_grid_1')),
        findsOneWidget,
        reason: '412 content width must use a single card column',
      );
      expect(
        find.byKey(const Key('new_ui_builds_grid_2')),
        findsNothing,
        reason: '2-col grid clips card innards below min card width',
      );

      final card = find.byKey(const Key('new_ui_build_card_n1'));
      expect(card, findsOneWidget);
      final cardRect = tester.getRect(card);
      expect(
        cardRect.width,
        greaterThanOrEqualTo(240),
        reason: 'single-column card must be at least min usable width',
      );

      final title = find.descendant(
        of: card,
        matching: find.text('Dawn Chorus + Ergo Sum'),
      );
      expect(title, findsOneWidget);
      final titleSize = tester.getSize(title);
      expect(
        titleSize.width,
        greaterThan(titleSize.height),
        reason: 'card title must lay out horizontally, not one letter per line',
      );
      expect(
        titleSize.width,
        greaterThan(80),
        reason: 'card title needs usable horizontal room at 412',
      );

      // Exotic armor name must be fully inside the card (not clipped to "E").
      final armorName = find.descendant(
        of: card,
        matching: find.text('Dawn Chorus'),
      );
      expect(armorName, findsOneWidget);
      expect(
        _rectFullyInside(cardRect, tester.getRect(armorName)),
        isTrue,
        reason: 'exotic armor name must not clip outside the card',
      );
      expect(
        tester.getSize(armorName).width,
        greaterThan(40),
        reason: 'exotic armor name needs more than a single glyph of width',
      );

      _expectCardChipsAndBadgeUnclipped(
        tester,
        card: card,
        cardId: 'n1',
        subclass: 'Prismatic',
        // Super 130, Melee 110, Grenade 95
        focusStatLabels: const ['Super', 'Melee', 'Grenade'],
        reasonPrefix: '412',
      );

      expect(
        overflows,
        isEmpty,
        reason: 'RenderFlex overflow must stay gone at 412x900',
      );

      await tester.tap(find.byKey(const Key('new_ui_builds_filters_open')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const Key('new_ui_builds_filters_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('new_ui_builds_rail')), findsOneWidget);
    },
  );

  testWidgets(
    'builds list at 860: dual-pane 2-col without clipped badge, chips, or subclass pill',
    (tester) async {
      final overflows = installOverflowSoftFail();

      await _pumpBuildsAt(tester, size: const Size(860, 900));
      expect(find.byKey(const Key('new_ui_builds_rail')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_builds_browse')), findsOneWidget);
      expect(
        find.byKey(const Key('new_ui_builds_filters_open')),
        findsNothing,
      );
      // Dual-pane browse at 860 must still fit two columns (not collapse to 1).
      expect(find.byKey(const Key('new_ui_builds_grid_2')), findsOneWidget);
      final titleSize =
          tester.getSize(find.text('Dawn Chorus + Ergo Sum').first);
      expect(titleSize.width, greaterThan(titleSize.height));

      // Starfire card: Grenade 100+ / Class / Super — used to clip as "Supe";
      // stacked badge + wrap must not push the Solar subclass pill off-card.
      final starfire = find.byKey(const Key('new_ui_build_card_n3'));
      expect(starfire, findsOneWidget);
      _expectCardChipsAndBadgeUnclipped(
        tester,
        card: starfire,
        cardId: 'n3',
        subclass: 'Solar',
        focusStatLabels: const ['Grenade', 'Class', 'Super'],
        reasonPrefix: '860/Starfire',
      );

      // Dawn Chorus card: Super / Melee / Grenade — badge + Prismatic pill.
      final dawn = find.byKey(const Key('new_ui_build_card_n1'));
      expect(dawn, findsOneWidget);
      _expectCardChipsAndBadgeUnclipped(
        tester,
        card: dawn,
        cardId: 'n1',
        subclass: 'Prismatic',
        focusStatLabels: const ['Super', 'Melee', 'Grenade'],
        reasonPrefix: '860/Dawn',
      );

      expect(
        overflows,
        isEmpty,
        reason: 'RenderFlex overflow must stay gone at 860x900',
      );
    },
  );

  testWidgets(
    'builds list at 1280: 3-col cards keep subclass pill inside the cell',
    (tester) async {
      final overflows = installOverflowSoftFail();
      await _pumpBuildsAt(tester, size: const Size(1280, 900));
      expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
      final dawn = find.byKey(const Key('new_ui_build_card_n1'));
      expect(dawn, findsOneWidget);
      _expectCardChipsAndBadgeUnclipped(
        tester,
        card: dawn,
        cardId: 'n1',
        subclass: 'Prismatic',
        focusStatLabels: const ['Super', 'Melee', 'Grenade'],
        reasonPrefix: '1280/Dawn',
      );
      expect(overflows, isEmpty);
    },
  );
}
