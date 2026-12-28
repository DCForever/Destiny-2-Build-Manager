/// BUG-20261210-003: New UI Builds list exposes Bulk Fill In and opens the
/// existing dry-run dialog flow.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_cache_loader.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

MockBuild _emptyishBuild({required String id, required String name}) {
  return MockBuild(
    id: id,
    name: name,
    subclass: 'Solar',
    exoticArmor: 'Aeon Soul',
    exoticWeapon: 'Sunshot',
    slots: const [],
    loop: 'loop',
    artifact: const MockArtifact(name: '—', season: '—'),
    setBonuses: const [],
    stats: const [],
    exoticWeaponType: 'Hand Cannon',
    exoticWeaponDamageType: 'Solar',
    exoticWeaponSlot: 'special',
  );
}

FillInInventoryItem _armor({
  required String id,
  required int hash,
  required String name,
  required EquipmentSlot slot,
}) {
  return FillInInventoryItem(
    instanceId: id,
    itemHash: hash,
    name: name,
    slot: slot,
    isExotic: false,
    guardianClass: GuardianClass.warlock,
  );
}

List<FillInInventoryItem> _richInventory() {
  return [
    for (var i = 0; i < EquipmentSlot.armorSlots.length; i++)
      _armor(
        id: 'a$i',
        hash: 1000 + i,
        name: 'Synth ${EquipmentSlot.armorSlots[i].wireName}',
        slot: EquipmentSlot.armorSlots[i],
      ),
    FillInInventoryItem(
      instanceId: 'exo',
      itemHash: 9001,
      name: 'Aeon Soul',
      slot: EquipmentSlot.classItem,
      isExotic: true,
      guardianClass: GuardianClass.warlock,
    ),
    FillInInventoryItem(
      instanceId: 'w1',
      itemHash: 2001,
      name: 'Sunshot',
      slot: EquipmentSlot.special,
      isExotic: true,
      guardianClass: null,
      weaponType: 'Hand Cannon',
      damageType: 'Solar',
    ),
  ];
}

Directory? _shotDir;

Future<void> _captureApp(WidgetTester tester, String name) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('bulk_fill_new_ui_shot_boundary')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    expect(bytes!.lengthInBytes, greaterThan(1024));
    _shotDir ??= Directory.systemTemp.createTempSync('bulk_fill_new_ui_shots_');
    File('${_shotDir!.path}/$name.png')
        .writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

ThemeData _newUiTheme() {
  GoogleFonts.config.allowRuntimeFetching = false;
  return buildFlapTheme(brightness: Brightness.dark).copyWith(
    splashFactory: NoSplash.splashFactory,
    extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late StorageRoot root;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('bulk_fill_new_ui_');
    root = StorageRoot(basePath: tempDir.path);
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets('new UI shows Bulk Fill In and opens existing dialog',
      (tester) async {
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 's1', name: 'Set')],
        builds: [_emptyishBuild(id: 'b1', name: 'One')],
        held: const [],
        swaps: const [],
      ),
      showMockBanner: false,
    );
    addTearDown(controller.dispose);

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('bulk_fill_new_ui_shot_boundary'),
        child: MaterialApp(
          theme: _newUiTheme(),
          home: BuildsMockPage(
            controller: controller,
            storageRoot: root,
            bulkFillInEnabled: true,
            // On-open recheck reads settings file (default OFF); keep ON for
            // this New UI entry proof.
            bulkFillInEnabledRecheck: () async => true,
            fillInCacheLoader: () async =>
                FillInCacheLoadResult.ok(_richInventory()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      tester.widgetList(find.byKey(const Key('new_ui_builds_browse'))).length,
      equals(1),
    );
    final entry = find.byKey(const Key('builds_mock_bulk_fill_in'));
    expect(entry.evaluate().length, equals(1));
    expect(find.text('Fill In all builds'), findsOneWidget);
    await _captureApp(tester, 'before_bulk_fill_entry');

    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('bulk_fill_in_dialog')), findsOneWidget);
    expect(find.byKey(const Key('bulk_fill_in_confirm')), findsOneWidget);
    await _captureApp(tester, 'after_bulk_fill_dialog');
  });

  testWidgets('new UI hides Bulk Fill In when Settings gate is off',
      (tester) async {
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: const [MockArmorSet(id: 's1', name: 'Set')],
        builds: [_emptyishBuild(id: 'b1', name: 'One')],
        held: const [],
        swaps: const [],
      ),
      showMockBanner: false,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: _newUiTheme(),
        home: BuildsMockPage(
          controller: controller,
          bulkFillInEnabled: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('new_ui_card_layout')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_bulk_fill_in')), findsNothing);
  });
}
