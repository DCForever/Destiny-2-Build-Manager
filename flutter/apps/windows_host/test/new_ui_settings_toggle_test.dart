/// New UI is always on: Settings must not expose a New UI preview toggle.
library;

import 'dart:io';

import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/ui_polish_golden_harness.dart';
import 'test_material_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late Directory tempDir;
  late AppServices services;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('new_ui_always_on_');
    services = await openOfflineServices(tempDir);
  });

  tearDown(() async {
    await services.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('Settings shows New UI chrome and no New UI preview toggle',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final armor = fakeDimArmor();
    final weapons = fakeDimWeapons();
    final matrix = fakeMatrixPath(services);
    addTearDown(armor.dispose);
    addTearDown(weapons.dispose);
    addTearDown(matrix.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: testMaterialTheme(),
        home: SettingsPage(
          services: services,
          dimArmorImportController: armor,
          dimWeaponsImportController: weapons,
          warlockMatrixPathController: matrix,
          themeMode: ThemeMode.dark,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_settings_page')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
    expect(find.byKey(const Key('oauth_sign_in')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);
    expect(find.byKey(const Key('settings_bulk_fill_in_toggle')), findsOneWidget);
    expect(find.text('Bulk Fill In'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_inventory_card')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_matrix_card')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_manifest_card')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_appearance_card')), findsOneWidget);
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    expect(find.text('New UI (preview)'), findsNothing);
    expect(find.byKey(const Key('oauth_account_card')), findsNothing);
    expect(find.byKey(const Key('inventory_sync_card')), findsNothing);
    expect(find.byKey(const Key('manifest_status_card')), findsNothing);
  });
}
