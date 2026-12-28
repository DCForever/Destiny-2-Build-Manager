import 'dart:io';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/dim_loadouts/dim_loadout_details_panel.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DimLoadoutsPanelStatus _panelStatusFromRead(DimLoadoutsReadStatus status) {
  switch (status) {
    case DimLoadoutsReadStatus.notLoaded:
      return DimLoadoutsPanelStatus.notLoaded;
    case DimLoadoutsReadStatus.unreadable:
      return DimLoadoutsPanelStatus.unreadable;
    case DimLoadoutsReadStatus.loaded:
      return DimLoadoutsPanelStatus.loaded;
  }
}

String _dimFixturePath() {
  var dir = Directory.current;
  for (var i = 0; i < 10; i++) {
    final direct = File(
      '${dir.path}/packages/domain/test/fixtures/dim_loadouts_min.json',
    );
    if (direct.existsSync()) return direct.path;
    final up = File(
      '${dir.path}/../../packages/domain/test/fixtures/dim_loadouts_min.json',
    );
    if (up.existsSync()) return up.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('dim_loadouts_min.json not found from ${Directory.current}');
}

MockBuild _contraverseBuild() {
  return const MockBuild(
    id: 'status_01',
    name: 'Contraverse Grenade Core',
    subclass: 'Void',
    exoticArmor: 'Contraverse Hold',
    exoticWeapon: '',
    slots: [
      MockSlotAssignment(
        slot: 'arms',
        setId: 'exotic',
        pieceName: 'Contraverse Hold',
        isExoticSlot: true,
      ),
    ],
    loop: 'void grenade loop',
    artifact: MockArtifact(name: '—', season: '—'),
    setBonuses: [],
    stats: [MockStatTotal(id: MockStatId.grenade, value: 100)],
    dimLink: 'https://dim.gg/syn-share-contraverse-001',
  );
}

BuildsMockFixture _singleFixture(MockBuild build) {
  return BuildsMockFixture(
    sets: const [],
    builds: [build],
    held: const [],
    swaps: const [],
  );
}

Future<void> _pumpDetail(
  WidgetTester tester,
  BuildsMockController controller,
) async {
  await tester.binding.setSurfaceSize(const Size(1280, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildFlapTheme(brightness: Brightness.light),
      home: Scaffold(body: BuildsMockPage(controller: controller)),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(find.byKey(const Key('new_ui_build_card_status_01')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DimLoadoutsReader + BuildsMockController four-case matrix', () {
    late Directory tempDir;
    late StorageRoot root;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('builds-dim-status-');
      root = StorageRoot(basePath: tempDir.path);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('(a) no DIM file configured yields notLoaded without creating dir',
        () async {
      final build = _contraverseBuild();
      final controller = BuildsMockController(fixture: _singleFixture(build));

      final noFileRead = await DimLoadoutsReader(root: root).load();
      controller.adoptDimLoadouts(
        status: _panelStatusFromRead(noFileRead.status),
        loadouts: noFileRead.loadouts,
      );
      final noFileBinding = controller.dimBindingFor(build);

      expect(noFileRead.status, DimLoadoutsReadStatus.notLoaded);
      expect(noFileBinding.status, DimLoadoutsPanelStatus.notLoaded);
      expect(noFileBinding.loadout, isNull);
      expect(Directory(root.dimLoadoutsDir).existsSync(), isFalse);
    });

    test('(b) valid fixture file yields loaded with matched DIM loadout',
        () async {
      await Directory(root.dimLoadoutsDir).create(recursive: true);
      final fixtureText = File(_dimFixturePath()).readAsStringSync();
      await File(root.dimLoadoutsCachePath).writeAsString(fixtureText);

      final build = _contraverseBuild();
      final controller = BuildsMockController(fixture: _singleFixture(build));

      final validRead = await DimLoadoutsReader(root: root).load();
      controller.adoptDimLoadouts(
        status: _panelStatusFromRead(validRead.status),
        loadouts: validRead.loadouts,
      );
      final validBinding = controller.dimBindingFor(build);

      expect(validRead.status, DimLoadoutsReadStatus.loaded);
      expect(validBinding.status, DimLoadoutsPanelStatus.loaded);
      expect(validBinding.loadout?.shareId, 'syn-share-contraverse-001');
      expect(
        validBinding.loadout?.notes,
        'Stack grenade uptime; melee is secondary.',
      );
    });

    test('(c) missing path in existing dim_loadouts dir yields notLoaded',
        () async {
      await Directory(root.dimLoadoutsDir).create(recursive: true);

      final build = _contraverseBuild();
      final controller = BuildsMockController(fixture: _singleFixture(build));

      final missingPathRead = await DimLoadoutsReader(root: root).load();
      controller.adoptDimLoadouts(
        status: _panelStatusFromRead(missingPathRead.status),
        loadouts: missingPathRead.loadouts,
      );
      final missingBinding = controller.dimBindingFor(build);

      expect(missingPathRead.status, DimLoadoutsReadStatus.notLoaded);
      expect(missingBinding.status, DimLoadoutsPanelStatus.notLoaded);
      expect(File(root.dimLoadoutsCachePath).existsSync(), isFalse);
    });

    test('(d) corrupt DIM file yields unreadable without modifying file',
        () async {
      const corruptBytes = '{ "schemaVersion":';
      await Directory(root.dimLoadoutsDir).create(recursive: true);
      await File(root.dimLoadoutsCachePath).writeAsString(corruptBytes);

      final build = _contraverseBuild();
      final controller = BuildsMockController(fixture: _singleFixture(build));

      final corruptRead = await DimLoadoutsReader(root: root).load();
      controller.adoptDimLoadouts(
        status: _panelStatusFromRead(corruptRead.status),
        loadouts: corruptRead.loadouts,
      );
      final corruptBinding = controller.dimBindingFor(build);

      expect(corruptRead.status, DimLoadoutsReadStatus.unreadable);
      expect(corruptBinding.status, DimLoadoutsPanelStatus.unreadable);
      expect(corruptBinding.loadout, isNull);
      expect(
        File(root.dimLoadoutsCachePath).readAsStringSync(),
        corruptBytes,
      );
    });
  });

  group('BuildsMockPage detail DIM status rendering', () {
    testWidgets('notLoaded shows not-loaded line and hides unreadable',
        (tester) async {
      final build = _contraverseBuild();
      final controller = BuildsMockController(
        fixture: _singleFixture(build),
        dimStatus: DimLoadoutsPanelStatus.notLoaded,
      );
      await _pumpDetail(tester, controller);

      expect(find.byKey(const Key('new_ui_build_detail_status_01')), findsOneWidget);
      expect(controller.dimStatus, DimLoadoutsPanelStatus.notLoaded);
      expect(find.text('DIM link details not loaded'), findsNothing);
      expect(
        find.byKey(const Key('dim_loadout_details_unreadable')),
        findsNothing,
      );
    });

    testWidgets('unreadable shows unreadable line and hides not-loaded',
        (tester) async {
      final build = _contraverseBuild();
      final controller = BuildsMockController(
        fixture: _singleFixture(build),
        dimStatus: DimLoadoutsPanelStatus.unreadable,
      );
      await _pumpDetail(tester, controller);

      expect(find.byKey(const Key('new_ui_build_detail_status_01')), findsOneWidget);
      expect(controller.dimStatus, DimLoadoutsPanelStatus.unreadable);
      expect(find.text('DIM link details unreadable'), findsNothing);
      expect(
        find.byKey(const Key('dim_loadout_details_not_loaded')),
        findsNothing,
      );
    });

    testWidgets('loaded matched build shows DIM notes without status warnings',
        (tester) async {
      final parsed = parseCachedDimLoadouts(
        File(_dimFixturePath()).readAsStringSync(),
      );
      final build = _contraverseBuild();
      final controller = BuildsMockController(
        fixture: _singleFixture(build),
        dimStatus: DimLoadoutsPanelStatus.loaded,
        dimLoadouts: parsed.loadouts,
      );
      await _pumpDetail(tester, controller);

      expect(find.byKey(const Key('new_ui_build_detail_status_01')), findsOneWidget);
      expect(controller.dimStatus, DimLoadoutsPanelStatus.loaded);
      expect(find.text('DIM link details unreadable'), findsNothing);
      expect(find.text('DIM link details not loaded'), findsNothing);
    });
  });
}
