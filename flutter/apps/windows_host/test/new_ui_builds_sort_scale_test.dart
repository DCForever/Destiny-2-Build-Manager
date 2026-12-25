/// FEAT-20261224-039: Builds library sort + >=1700 synthetic scale/perf.
///
/// Synthetic fixtures only (generated in-test). Structure asserts: virtualized
/// grid, bounded built cards, filter count, empty state, sort order.
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_logic.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_builds_browse.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const int kSyntheticCorpusSize = 1745;

const List<String> _kSubclasses = [
  'Solar',
  'Arc',
  'Void',
  'Stasis',
  'Strand',
  'Prismatic',
];

const List<String> _kWarlockNameStems = [
  'Dawn Chorus + Ergo Sum · Orbs',
  'Boots of the Assembler + Lumina · Overshield',
  'Stormdancer\'s Brace + Microcosm · Supers',
  'Cenotaph Mask + Coldheart · Buddies',
  'Nothing Manacles + Truth · Grenades',
  'Rime-coat Raiment + Wicked Implement · Turrets',
  'Swarmers + Barrow-Dyad · Threadlings',
  'Solipsism Apotheosis · Prismatic Supers',
  'Starfire Protocol + Sunshot · Grenades',
  'Getaway Artist + Riskrunner · Arc Soul',
];

MockBuild _syntheticBuild(int index) {
  final subclass = _kSubclasses[index % _kSubclasses.length];
  final stem = _kWarlockNameStems[index % _kWarlockNameStems.length];
  // Zero-pad so name A–Z / Z–A order is deterministic and distinct.
  final name = '$stem · #${index.toString().padLeft(4, '0')}';
  return MockBuild(
    id: 'synth_$index',
    name: name,
    subclass: subclass,
    exoticArmor: 'Synthetic Armor $index',
    exoticWeapon: 'Synthetic Weapon $index',
    slots: const [],
    loop: 'Synthetic loop for scale test only.',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [],
    stats: const [],
    creator: 'Scale Fixture',
  );
}

List<MockBuild> _corpus() => [
      for (var i = 0; i < kSyntheticCorpusSize; i++) _syntheticBuild(i),
    ];

Future<void> _pumpBrowse(
  WidgetTester tester, {
  required List<MockBuild> builds,
  BuildsMockSort initialSort = BuildsMockSort.defaultOrder,
  VoidCallback? onClearFilters,
  Size size = const Size(900, 480),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: base.colorScheme,
        extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
      ),
      home: Scaffold(
        body: NewUiBuildsBrowse(
          builds: builds,
          cardLayout: BuildsMockCardLayout.grid,
          onCardLayoutChanged: (_) {},
          initialSort: initialSort,
          onClearFilters: onClearFilters,
          cardBuilder: (build, {required bool compact}) {
            return Text(
              key: ValueKey<String>('card_${build.id}'),
              build.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Finder _builtCards() => find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('card_synth_'),
    );

List<String> _cardKeysFrom(WidgetTester tester) => [
      for (final t in tester.widgetList<Text>(_builtCards()))
        (t.key! as ValueKey<String>).value,
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sortMockBuilds (pure)', () {
    late List<MockBuild> builds;

    setUp(() {
      // index % 6 → 0 Solar, 1 Arc, 5 Prismatic, 6 Solar.
      builds = [
        _syntheticBuild(5), // Prismatic
        _syntheticBuild(1), // Arc
        _syntheticBuild(6), // Solar #0006
        _syntheticBuild(0), // Solar #0000
      ];
    });

    test('defaultOrder preserves input identity and order', () {
      final sorted = sortMockBuilds(
        builds: builds,
        sort: BuildsMockSort.defaultOrder,
      );
      expect(identical(sorted, builds), isTrue);
      expect(sorted.map((b) => b.id).toList(), [
        'synth_5',
        'synth_1',
        'synth_6',
        'synth_0',
      ]);
    });

    test('nameAsc / nameDesc order by name case-insensitively', () {
      final asc = sortMockBuilds(builds: builds, sort: BuildsMockSort.nameAsc);
      final desc = sortMockBuilds(builds: builds, sort: BuildsMockSort.nameDesc);
      expect(
        asc.map((b) => b.name).toList(),
        [...builds.map((b) => b.name)]..sort(
            (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
          ),
      );
      expect(
        desc.map((b) => b.name).toList(),
        [...builds.map((b) => b.name)]..sort(
            (a, b) => b.toLowerCase().compareTo(a.toLowerCase()),
          ),
      );
    });

    test('subclass groups by chip order then name', () {
      final sorted = sortMockBuilds(
        builds: builds,
        sort: BuildsMockSort.subclass,
      );
      expect(
        sorted.map((b) => b.subclass).toList(),
        ['Solar', 'Solar', 'Arc', 'Prismatic'],
      );
      expect(sorted.map((b) => b.id).toList(), [
        'synth_0',
        'synth_6',
        'synth_1',
        'synth_5',
      ]);
    });
  });

  group('1745 synthetic Builds browse', () {
    test('filter reduces count; sort does not change membership', () {
      final all = _corpus();
      expect(all, hasLength(kSyntheticCorpusSize));

      final filtered = filterMockBuilds(builds: all, query: 'Dawn Chorus');
      expect(filtered.length, lessThan(kSyntheticCorpusSize));
      expect(filtered.length, greaterThan(0));
      expect(
        filtered.every((b) => b.name.toLowerCase().contains('dawn chorus')),
        isTrue,
      );

      final sorted = sortMockBuilds(
        builds: filtered,
        sort: BuildsMockSort.nameDesc,
      );
      expect(sorted, hasLength(filtered.length));
      expect(
        {...sorted.map((b) => b.id)},
        {...filtered.map((b) => b.id)},
      );
    });

    testWidgets(
      'grid stays virtualized: builder delegate + bounded built cards',
      (tester) async {
        final all = _corpus();
        // Width < 900 → 2-col grid; short height so builder cannot mount all.
        await _pumpBrowse(tester, builds: all, size: const Size(880, 480));

        expect(find.byKey(const Key('new_ui_builds_sort')), findsOneWidget);
        final gridFinder = find.byKey(const Key('new_ui_builds_grid_2'));
        expect(gridFinder, findsOneWidget);

        final grid = tester.widget<GridView>(gridFinder);
        expect(
          grid.childrenDelegate,
          isA<SliverChildBuilderDelegate>(),
          reason: 'grid must use GridView.builder, not children:[]',
        );
        final delegate = grid.childrenDelegate as SliverChildBuilderDelegate;
        expect(delegate.estimatedChildCount, kSyntheticCorpusSize);

        final built = _builtCards().evaluate().length;
        expect(
          built,
          lessThan(80),
          reason: 'viewport must build a bounded card count, not all 1745',
        );
        expect(built, greaterThan(0));

        // Far corpus id must not mount until scrolled.
        expect(
          find.byKey(
            const ValueKey<String>('card_synth_1744'),
            skipOffstage: false,
          ),
          findsNothing,
        );

        final scrollable = find.descendant(
          of: gridFinder,
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        expect(position.maxScrollExtent, greaterThan(0));
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.byKey(
            const ValueKey<String>('card_synth_1744'),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        final builtAfter = _builtCards().evaluate().length;
        expect(builtAfter, lessThan(80));
      },
    );

    testWidgets(
      'empty filter result shows empty-state copy; sort still present',
      (tester) async {
        var cleared = false;
        await _pumpBrowse(
          tester,
          builds: const [],
          onClearFilters: () => cleared = true,
        );

        expect(find.byKey(const Key('new_ui_builds_empty')), findsOneWidget);
        expect(
          find.text('No builds match the current filters.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('new_ui_builds_sort')), findsOneWidget);
        expect(find.byKey(const Key('new_ui_builds_grid_2')), findsNothing);
        expect(find.byKey(const Key('new_ui_builds_grid_3')), findsNothing);

        await tester.tap(
          find.byKey(const Key('new_ui_builds_empty_clear_filters')),
        );
        await tester.pump();
        expect(cleared, isTrue);
      },
    );

    testWidgets('each sort option orders visible cards as expected', (
      tester,
    ) async {
      // Compact corpus so all cards mount; order is readable in the tree.
      final builds = [
        _syntheticBuild(6), // Solar #0006
        _syntheticBuild(0), // Solar #0000
        _syntheticBuild(1), // Arc #0001
      ];
      await _pumpBrowse(
        tester,
        builds: builds,
        size: const Size(1200, 900),
      );

      // Default: input order.
      final defaultKeys = _cardKeysFrom(tester);
      expect(
        defaultKeys.join('|'),
        'card_synth_6|card_synth_0|card_synth_1',
        reason: 'Default sort keeps filter/fixture order',
      );

      Future<void> chooseSort(String label) async {
        await tester.tap(find.byKey(const Key('new_ui_builds_sort')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await chooseSort('Name A–Z');
      final ascNames = tester
          .widgetList<Text>(_builtCards())
          .map((t) => t.data!)
          .toList();
      final ascSorted = [...ascNames]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      expect(ascNames, ascSorted, reason: 'Name A–Z');

      await chooseSort('Name Z–A');
      final descNames = tester
          .widgetList<Text>(_builtCards())
          .map((t) => t.data!)
          .toList();
      final descSorted = [...descNames]
        ..sort((a, b) => b.toLowerCase().compareTo(a.toLowerCase()));
      expect(descNames, descSorted, reason: 'Name Z–A');

      await chooseSort('Subclass');
      // Solar (#0000, #0006) then Arc (#0001); names ascending within Solar.
      final subclassKeys = _cardKeysFrom(tester);
      expect(subclassKeys, hasLength(3));
      expect(subclassKeys[0], 'card_synth_0');
      expect(subclassKeys[1], 'card_synth_6');
      expect(subclassKeys[2], 'card_synth_1');

      await chooseSort('Default');
      final restored = _cardKeysFrom(tester);
      expect(
        restored,
        orderedEquals(defaultKeys),
        reason: 'returning to Default restores input order',
      );
    });
  });
}
