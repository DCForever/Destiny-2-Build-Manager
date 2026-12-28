import 'dart:convert';
import 'dart:io';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_matrix.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_matrix_loader.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('maps matrix rows to MockBuild name/exotic/subclass/creator/dim', () {
    final rows = parseWarlockMatrix(
      jsonDecode(File(_fixturePath()).readAsStringSync()),
    );
    final fixture = buildsMockFixtureFromMatrix(rows);
    expect(fixture.builds, isNotEmpty);
    expect(fixture.sets, isEmpty);

    final sol = fixture.builds.firstWhere(
      (b) => b.name == 'Solipsism solar mismatch',
    );
    expect(sol.exoticArmor, 'Solipsism');
    expect(sol.exoticWeapon, isEmpty);
    expect(sol.subclass, 'Solar');
    expect(sol.creator, 'Fixture');
    expect(sol.dimLink, contains('dim.gg/syn-sol-solar'));
    expect(sol.solipsismNotPrismatic, isTrue);

    final prism = fixture.builds.firstWhere(
      (b) => b.name == 'Solipsism prismatic sample',
    );
    expect(prism.solipsismNotPrismatic, isFalse);

    final weapon = fixture.builds.firstWhere(
      (b) => b.name == 'Sunshot solar sample',
    );
    expect(weapon.exoticWeapon, 'Sunshot');
    expect(weapon.exoticArmor, isEmpty);
  });

  test(
    'display loop stays name · creator; Mario loop only feeds Uses (DBD-43)',
    () {
      const row = WarlockMatrixBuild(
        exoticName: 'Osmiomancy Gloves',
        subclassKey: 'stasis',
        name: 'easy pvp warlock',
        buildId: 'wlk-1622',
        possibleReplacementFor: 'wlk-0068',
        creator: 'Fixture',
        loop: 'coldsnap grenade loop with Bleak Watcher',
        note: 'Uses: Funnelweb, Battle Scar',
        does: 'pvp coldsnap',
      );
      final build = mockBuildFromWarlockMatrix(row, index: 0);
      // OFF-path card subtitle must not become Mario gameplay loop prose.
      expect(build.loop, 'easy pvp warlock · Fixture');
      expect(build.loop, isNot(contains('coldsnap grenade loop')));
      // Uses still parse from Mario note/loop/does.
      expect(build.usesWeaponNames, contains('Funnelweb'));
      expect(build.usesWeaponNames, contains('Battle Scar'));
      expect(build.does, 'pvp coldsnap');
      expect(build.note, 'Uses: Funnelweb, Battle Scar');
      expect(build.id, 'matrix_0');
      expect(build.buildId, 'wlk-1622');
      expect(build.possibleReplacementFor, 'wlk-0068');
      expect(build.copyWith(isOptimized: true).buildId, 'wlk-1622');
      expect(
        build.copyWith(isOptimized: true).possibleReplacementFor,
        'wlk-0068',
      );
    },
  );

  test('carries creator_claims onto MockBuild; empty when absent', () {
    const withClaims = WarlockMatrixBuild(
      exoticName: 'Geomag Stabilizers',
      subclassKey: 'arc',
      name: 'Claimed build',
      creator: 'Fixture',
      creatorClaims: [
        CreatorClaim(
          text: 'claim text',
          date: '2026-07-01',
          activity: '',
          metricType: 'kills',
          value: '100',
          unit: 'kills',
          quote: 'quoted line',
          videoUrl: 'https://www.youtube.com/watch?v=exampleCarry',
        ),
      ],
    );
    const withoutClaims = WarlockMatrixBuild(
      exoticName: 'Aeon Soul',
      subclassKey: 'solar',
      name: 'No claims',
      creator: 'Fixture',
    );
    final claimed = mockBuildFromWarlockMatrix(withClaims, index: 0);
    final plain = mockBuildFromWarlockMatrix(withoutClaims, index: 1);
    expect(claimed.creatorClaims, hasLength(1));
    expect(claimed.creatorClaims.single.quote, 'quoted line');
    expect(claimed.creatorClaims.single.activity, isEmpty);
    expect(plain.creatorClaims, isEmpty);
    expect(plain.creatorClaims, isNot(hasLength(1)));
  });

  test('carries armor_set_proposal; no-strong-fit sets unresolved note', () {
    final rows = parseWarlockMatrix(
      jsonDecode(File(_fixturePath()).readAsStringSync()),
    );
    final fixture = buildsMockFixtureFromMatrix(rows);

    final aeon = fixture.builds.firstWhere((b) => b.name == 'Aeon solar sample');
    expect(aeon.armorSetProposal, '4pc Seventh Seraph');
    expect(aeon.setBonuses, isEmpty);
    expect(aeon.setBonusUnresolvedNote, isNull);

    final prism = fixture.builds.firstWhere(
      (b) => b.name == 'Solipsism prismatic sample',
    );
    expect(prism.armorSetProposal, 'no strong fit');
    expect(prism.setBonusUnresolvedNote, contains('no strong fit'));
  });

  testWidgets('missing matrix path shows error, not sample builds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: const Scaffold(
          body: BuildsMockPage(
            // No controller → production path; null path → clear empty/error.
            warlockMatrixPath: null,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_matrix_error')), findsOneWidget);
    expect(find.textContaining('WARLOCK_MATRIX_PATH'), findsOneWidget);
    expect(find.textContaining('Settings'), findsOneWidget);
    expect(find.text('MOCK-UP — example data'), findsNothing);
    expect(find.text('Techsec Prismatic core'), findsNothing);
    expect(find.byKey(const Key('builds_mock_list')), findsNothing);
  });

  testWidgets(
      'unresolved setting shows loading, not No matrix file path flash',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: const Scaffold(
          body: BuildsMockPage(
            warlockMatrixPath: null,
            matrixPathSettingResolved: false,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('builds_mock_matrix_loading')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_matrix_error')), findsNothing);
    expect(find.textContaining('No matrix file path'), findsNothing);
  });

  testWidgets(
      'didUpdateWidget reloads when warlockMatrixPath arrives after startup',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final harnessKey = GlobalKey<_MatrixPathHarnessState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: Scaffold(
          body: _MatrixPathHarness(
            key: harnessKey,
            fixturePath: _fixturePath(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('builds_mock_matrix_loading')), findsOneWidget);
    expect(find.textContaining('No matrix file path'), findsNothing);

    harnessKey.currentState!.resolveWithFixture();
    await tester.pump();
    // Real file IO completes outside fake async — poll until list or error.
    var sawList = false;
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
      if (find.byKey(const Key('new_ui_builds_grid_3')).evaluate().isNotEmpty ||
          find.byKey(const Key('builds_mock_matrix_error')).evaluate().isNotEmpty) {
        sawList = find
            .byKey(const Key('new_ui_builds_grid_3'))
            .evaluate()
            .isNotEmpty;
        break;
      }
    }

    expect(
      find.byKey(const Key('builds_mock_matrix_error')),
      findsNothing,
      reason: 'matrix error: ${find.byKey(const Key('builds_mock_matrix_error')).evaluate().isEmpty ? '(none)' : tester.widget<Text>(find.byKey(const Key('builds_mock_matrix_error'))).data}',
    );
    expect(find.textContaining('No matrix file path'), findsNothing);
    expect(sawList, isTrue, reason: 'timed out waiting for matrix grid');
    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
    expect(find.text('Aeon solar sample'), findsWidgets);
  });

  testWidgets('matrix-backed controller fills the lazy build list', (
    tester,
  ) async {
    final rows = parseWarlockMatrix(
      jsonDecode(File(_fixturePath()).readAsStringSync()),
    );
    final controller = BuildsMockController.forMatrixLoad()
      ..adoptFixture(buildsMockFixtureFromMatrix(rows));

    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: Scaffold(
          body: BuildsMockPage(controller: controller),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_matrix_error')), findsNothing);
    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
    expect(find.text('Aeon solar sample'), findsWidgets);
    expect(find.text('Solipsism only works with Prismatic'), findsNothing);
    expect(find.text('MOCK-UP — example data'), findsNothing);
    expect(find.byKey(const Key('new_ui_builds_count')), findsOneWidget);
  });

  testWidgets('matrix read failure shows error, not sample builds', (
    tester,
  ) async {
    final controller = BuildsMockController.forMatrixLoad()
      ..failMatrixLoad('File not found.');

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: Scaffold(
          body: BuildsMockPage(controller: controller),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('builds_mock_matrix_error')), findsOneWidget);
    expect(find.textContaining('File not found'), findsOneWidget);
    expect(find.text('Techsec Prismatic core'), findsNothing);
    expect(find.text('MOCK-UP — example data'), findsNothing);
  });

  testWidgets('matrix over-cap error copy is shown (no sample builds)', (
    tester,
  ) async {
    // Injected-message path (no dart:io). Real Builds loader over-cap IO is
    // covered by the sibling non-widget test below (matrix loader).
    final controller = BuildsMockController.forMatrixLoad()
      ..failMatrixLoad('file exceeds size limit (64 > 8 bytes)');

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: Scaffold(body: BuildsMockPage(controller: controller)),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('builds_mock_matrix_error')), findsOneWidget);
    expect(find.textContaining('file exceeds size limit'), findsOneWidget);
    expect(find.textContaining('64 > 8'), findsOneWidget);
    expect(find.text('Techsec Prismatic core'), findsNothing);
  });

  test('Builds matrix load over maxBytes surfaces a clear size-limit error',
      () async {
    final dir = await Directory.systemTemp.createTemp('builds_matrix_cap_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/huge.json')
      ..writeAsBytesSync(List<int>.filled(64, 0x20));

    final controller = BuildsMockController.forMatrixLoad();
    await loadBuildsMatrixIntoController(
      controller: controller,
      path: file.path,
      maxBytes: 8,
    );

    expect(controller.fixture.builds, isEmpty);
    expect(controller.matrixError, contains('file exceeds size limit'));
    expect(controller.matrixError, contains('64 > 8'));
    expect(controller.showMockBanner, isFalse);
  });

  test('shouldApply false after await skips adopt and failMatrixLoad', () async {
    final controller = BuildsMockController.forMatrixLoad();
    var gates = 0;
    await loadBuildsMatrixIntoController(
      controller: controller,
      path: _fixturePath(),
      // Allow beginMatrixLoad, then refuse adopt/fail after the async read.
      shouldApply: () {
        gates += 1;
        return gates == 1;
      },
    );
    expect(gates, greaterThanOrEqualTo(2));
    expect(controller.matrixLoading, isTrue);
    expect(controller.matrixError, isNull);
    expect(controller.fixture.builds, isEmpty);
  });
}

String _fixturePath() {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final candidate = File(
      '${dir.path}/packages/domain/test/fixtures/warlock_matrix_min.json',
    );
    if (candidate.existsSync()) return candidate.path;
    final nested = File(
      '${dir.path}/../../packages/domain/test/fixtures/warlock_matrix_min.json',
    );
    if (nested.existsSync()) return nested.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'warlock_matrix_min.json not found from ${Directory.current.path}',
  );
}

/// Drives [BuildsMockPage] props in place so [State.didUpdateWidget] runs.
class _MatrixPathHarness extends StatefulWidget {
  const _MatrixPathHarness({super.key, required this.fixturePath});

  final String fixturePath;

  @override
  State<_MatrixPathHarness> createState() => _MatrixPathHarnessState();
}

class _MatrixPathHarnessState extends State<_MatrixPathHarness> {
  String? _path;
  bool _resolved = false;

  void resolveWithFixture() {
    setState(() {
      _path = widget.fixturePath;
      _resolved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BuildsMockPage(
      warlockMatrixPath: _path,
      matrixPathSettingResolved: _resolved,
    );
  }
}
