/// Widget coverage for Daniel Builds markup #5, #6, #10, #11, #13.
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_build_mapper.dart';
import 'package:destiny2_windows_host/new_ui/detail/overview_source_and_armor.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/new_ui/widgets/stat_bar_200.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

MockBuild _baseBuild({
  required String id,
  String loop = 'Grenade recharge via Soft Touch · keep orbs flowing.',
  String? does,
  String? creator = 'Ace Plays',
  String? buildId,
  String? possibleReplacementFor,
  String name = 'Synthetic Source Title',
  List<MockSlotAssignment> slots = const [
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
      pieceName: 'Channeling Wraps',
      statTotal: 64,
    ),
    MockSlotAssignment(
      slot: 'chest',
      setId: 'set_a',
      pieceName: 'Binary Phoenix',
      statTotal: 62,
    ),
    MockSlotAssignment(
      slot: 'legs',
      setId: 'set_a',
      pieceName: 'Boots of the Assembler',
      statTotal: 61,
    ),
  ],
  List<MockStatTotal> stats = const [
    MockStatTotal(id: MockStatId.health, value: 70),
    MockStatTotal(id: MockStatId.melee, value: 100),
    MockStatTotal(id: MockStatId.grenade, value: 100),
    MockStatTotal(id: MockStatId.superAbility, value: 110),
    MockStatTotal(id: MockStatId.classAbility, value: 60),
    MockStatTotal(id: MockStatId.weapons, value: 90),
  ],
}) {
  return MockBuild(
    id: id,
    buildId: buildId,
    possibleReplacementFor: possibleReplacementFor,
    name: name,
    subclass: 'Prismatic',
    exoticArmor: 'Dawn Chorus',
    exoticWeapon: 'Ergo Sum',
    slots: slots,
    loop: loop,
    does: does,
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

BuildsMockController _controller(List<MockBuild> builds) {
  return BuildsMockController(
    fixture: BuildsMockFixture(
      sets: const [MockArmorSet(id: 'set_a', name: 'CODA')],
      builds: builds,
      held: const [],
      swaps: const [],
    ),
    showMockBanner: false,
  );
}

Future<void> _pumpBuilds(
  WidgetTester tester, {
  required BuildsMockController controller,
}) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('matrix build IDs and replacement links', () {
    testWidgets('card and detail show ID; chips navigate and reverse link',
        (tester) async {
      final controller = _controller([
        _baseBuild(
          id: 'matrix_0',
          buildId: 'wlk-1622',
          possibleReplacementFor: 'wlk-0068',
          name: 'Synthetic replacement',
        ),
        _baseBuild(
          id: 'matrix_1',
          buildId: 'wlk-0068',
          name: 'Synthetic target',
        ),
      ]);
      await _pumpBuilds(tester, controller: controller);

      expect(find.byKey(const Key('new_ui_build_id_matrix_0')), findsOneWidget);
      expect(
        tester
            .widget<Tooltip>(
              find.descendant(
                of: find.byKey(const Key('new_ui_builds_rail')),
                matching: find.byType(Tooltip),
              ),
            )
            .message,
        contains('ID'),
      );
      controller.setCardLayout(BuildsMockCardLayout.list);
      await tester.pump();
      expect(controller.cardLayout, BuildsMockCardLayout.list);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('new_ui_build_id_matrix_0')),
            )
            .data,
        'wlk-1622',
      );
      await tester.tap(find.byKey(const Key('new_ui_build_card_matrix_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('new_ui_detail_build_id')), findsOneWidget);
      expect(
        find.text('Possible replacement for wlk-0068'),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('new_ui_replacement_for_wlk-0068')),
      );
      await tester.pump();

      expect(controller.selectedId, 'matrix_1');
      expect(controller.showingBuildDetail, isTrue);
      expect(
        find.text('Possible replacement: wlk-1622'),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('new_ui_possible_replacement_wlk-1622')),
      );
      await tester.pump();
      expect(controller.selected?.buildId, 'wlk-1622');
    });

    testWidgets('dangling replacement is plain text and does not navigate',
        (tester) async {
      final controller = _controller([
        _baseBuild(
          id: 'matrix_0',
          buildId: 'wlk-1622',
          possibleReplacementFor: 'wlk-9999',
        ),
      ]);
      await _pumpBuilds(tester, controller: controller);
      await tester.tap(find.byKey(const Key('new_ui_build_card_matrix_0')));
      await tester.pump();

      final chip = find.byKey(
        const Key('new_ui_replacement_for_wlk-9999'),
      );
      expect(
        find.text('Possible replacement for wlk-9999 (not found)'),
        findsOneWidget,
      );
      await tester.tap(chip);
      await tester.pump();
      expect(controller.selectedId, 'matrix_0', reason: 'dangling chip');
      expect(tester.takeException(), isNull);
    });
  });

  group('#6 grid without left build list', () {
    testWidgets('Builds screen renders grid with no sidebar list',
        (tester) async {
      final controller = _controller([_baseBuild(id: 'g1')]);
      await _pumpBuilds(tester, controller: controller);

      expect(find.byKey(const Key('new_ui_builds_browse')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_builds_rail')), findsOneWidget);
      expect(find.byKey(const Key('builds_mock_sidebar_list')), findsNothing);
      expect(find.byKey(const Key('builds_mock_sidebar_g1')), findsNothing);
      expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_build_card_g1')), findsOneWidget);
    });
  });

  group('#13 close detail back to grid', () {
    Future<BuildsMockController> openDetail(WidgetTester tester) async {
      final controller = _controller([_baseBuild(id: 'd1')]);
      await _pumpBuilds(tester, controller: controller);
      await tester.tap(find.byKey(const Key('new_ui_build_card_d1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.showingBuildDetail, isTrue);
      expect(
        tester.widgetList(find.byKey(const Key('new_ui_build_detail_d1'))).length,
        1,
      );
      return controller;
    }

    testWidgets('back button returns to grid', (tester) async {
      final controller = await openDetail(tester);
      await tester.tap(find.byKey(const Key('new_ui_detail_back')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.showingBuildDetail, equals(false));
      expect(find.byKey(const Key('new_ui_build_card_d1')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_detail_back')), findsNothing);
    });

    testWidgets('Escape returns to grid', (tester) async {
      final controller = await openDetail(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.showingBuildDetail, isNot(true));
      expect(
        tester.widgetList(find.byKey(const Key('new_ui_builds_grid_3'))).length,
        1,
      );
    });

    testWidgets('Builds breadcrumb returns to grid', (tester) async {
      final controller = await openDetail(tester);
      await tester.tap(find.byKey(const Key('new_ui_detail_breadcrumb_builds')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.showingBuildDetail, isNot(isTrue));
      expect(
        tester.widgetList(find.byKey(const Key('new_ui_builds_browse'))).length,
        1,
      );
    });

    testWidgets('filters survive open/close', (tester) async {
      final controller = _controller([
        _baseBuild(id: 'f1', name: 'Keep Filters'),
        _baseBuild(
          id: 'f2',
          name: 'Other',
          loop: 'Other loop text for second card.',
        ),
      ]);
      await _pumpBuilds(tester, controller: controller);
      controller.setQuery('Keep');
      await tester.pump();
      expect(controller.visibleBuildCount, equals(1));

      await tester.tap(find.byKey(const Key('new_ui_build_card_f1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('new_ui_detail_back')));
      await tester.pump();

      expect(controller.query, equals('Keep'));
      expect(find.byKey(const Key('new_ui_build_card_f1')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_build_card_f2')), findsNothing);
    });
  });

  group('#11 Class Item armor row', () {
    test('always emits Class Item; Not in DIM link when absent', () {
      final rows = overviewArmorRows(build: _baseBuild(id: 'a1'));
      expect(
        rows.map((r) => r.slotLabel).toList(),
        ['Helmet', 'Gauntlets', 'Chest', 'Legs', 'Class Item'],
      );
      expect(
        rows.singleWhere((r) => r.slotLabel == 'Class Item').itemName,
        'Not in DIM link',
      );
    });

    test('fills Class Item from shared DIM-link reader fixture', () {
      const loadout = CachedDimLoadout(
        shareId: 'synci01',
        name: 'Synthetic Class Item Loadout',
        classType: 2,
        items: [
          CachedDimItem(
            hash: 11,
            name: 'Syn Helmet',
            itemType: 'Helmet',
            tier: 'Legendary',
          ),
          CachedDimItem(
            hash: 12,
            name: 'Syn Gauntlets',
            itemType: 'Gauntlets',
            tier: 'Legendary',
          ),
          CachedDimItem(
            hash: 13,
            name: 'Syn Chest',
            itemType: 'Chest Armor',
            tier: 'Legendary',
          ),
          CachedDimItem(
            hash: 14,
            name: 'Syn Legs',
            itemType: 'Leg Armor',
            tier: 'Legendary',
          ),
          CachedDimItem(
            hash: 15,
            name: 'Syn Bond',
            itemType: 'Class Item',
            tier: 'Legendary',
          ),
        ],
        subclassPlugs: [],
        mods: [],
        artifactPerks: [],
      );
      final shell = MockBuild(
        id: 'dim_ci',
        name: 'DIM shell',
        subclass: 'Solar',
        exoticArmor: '',
        exoticWeapon: '',
        slots: const [],
        loop: 'DIM shell · synthetic',
        artifact: const MockArtifact(name: '—', season: '—'),
        setBonuses: const [],
        stats: const [],
      );
      final enriched = enrichMockBuildFromDimLoadout(shell, loadout: loadout);
      final rows = overviewArmorRows(build: enriched);
      expect(rows.length, 5);
      expect(
        rows.singleWhere((r) => r.slotLabel == 'Class Item').itemName,
        'Syn Bond',
      );
      expect(
        rows.map((r) => r.itemName),
        isNot(contains('Not in DIM link')),
      );
    });

    testWidgets('Overview Armor table shows five rows incl Class Item',
        (tester) async {
      final controller = _controller([_baseBuild(id: 'ov1')])
        ..openBuildDetail('ov1');
      await _pumpBuilds(tester, controller: controller);

      expect(find.byKey(const Key('new_ui_detail_armor_table')), findsOneWidget);
      expect(find.text('CLASS ITEM'), findsOneWidget);
      expect(find.text('Not in DIM link'), findsWidgets);
    });
  });

  group('#5 plain stat sub-line', () {
    test('formatStatBar200Subline uses Target and current tier', () {
      final withTarget = formatStatBar200Subline(value: 100, target: 100);
      expect(withTarget, 'Target 100 · current tier 10');
      expect(withTarget.contains('batch'), isFalse);
      expect(withTarget.contains('start of secondary'), isFalse);
      expect(formatStatBar200Subline(value: 70), 'Current tier 7');
    });

    testWidgets('stat bars render plain sub-line without jargon', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: Brightness.dark,
            extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
          ),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(8),
              child: StatBar200(
                label: 'Grenade',
                value: 100,
                target: 100,
                statId: MockStatId.grenade,
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const Key('stat_bar_200_subline_grenade')),
        findsOneWidget,
      );
      expect(find.text('Target 100 · current tier 10'), findsOneWidget);
      expect(tester.widgetList(find.textContaining('batch')).length, 0);
      expect(
        tester.widgetList(find.textContaining('start of secondary')).length,
        0,
      );
    });
  });

  group('#10 Loop vs Source', () {
    test('mockBuildHasGameplayLoop rejects name · creator source pattern', () {
      final sourceOnly = _baseBuild(
        id: 's1',
        name: 'Video Title Here',
        creator: 'CoolGuy',
        loop: 'Video Title Here · CoolGuy',
      );
      expect(mockBuildHasGameplayLoop(sourceOnly), isFalse);

      final real = _baseBuild(
        id: 's2',
        loop: 'Proc Soft Touch → grenade → orbs.',
      );
      expect(mockBuildHasGameplayLoop(real), isTrue);
    });

    testWidgets('no gameplay loop shows SOURCE not LOOP', (tester) async {
      final build = _baseBuild(
        id: 'src1',
        name: 'Highest Damage Ergo Sum',
        creator: 'Ace Plays',
        loop: 'Highest Damage Ergo Sum · Ace Plays',
        does: 'Grenade spam with Starfire Protocol.',
      );
      final controller = _controller([build])..openBuildDetail('src1');
      await _pumpBuilds(tester, controller: controller);

      expect(find.byKey(const Key('new_ui_detail_source_panel')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_detail_loop')), findsNothing);
      expect(find.text('SOURCE'), findsOneWidget);
      expect(find.text('LOOP'), findsNothing);
      expect(
        find.byKey(const Key('new_ui_detail_source_title')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new_ui_detail_source_description')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('new_ui_detail_source_description')),
            )
            .data,
        'Grenade spam with Starfire Protocol.',
      );
    });

    testWidgets('gameplay loop field shows LOOP heading', (tester) async {
      final build = _baseBuild(
        id: 'lp1',
        loop: 'Soft Touch grenades refill via orbs.',
        does: 'Keep Soft Touch uptime.',
      );
      final controller = _controller([build])..openBuildDetail('lp1');
      await _pumpBuilds(tester, controller: controller);

      expect(find.byKey(const Key('new_ui_detail_loop')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_detail_source_panel')), findsNothing);
      expect(find.text('LOOP'), findsOneWidget);
      expect(
        find.text('Soft Touch grenades refill via orbs.'),
        findsOneWidget,
      );
    });
  });
}
