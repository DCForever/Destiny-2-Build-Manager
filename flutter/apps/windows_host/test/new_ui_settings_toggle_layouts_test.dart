/// End-validation: New UI Settings is the only layout; no preview toggle.
library;

import 'dart:io';

import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/ui_polish_golden_harness.dart';
import 'test_material_theme.dart';

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late Directory tempDir;
  late AppServices services;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('new_ui_layouts_');
    services = await openOfflineServices(tempDir);
  });

  tearDown(() async {
    await services.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'Settings always shows New UI layout; New UI toggle absent at desktop and narrow',
    (tester) async {
      final armor = fakeDimArmor();
      final weapons = fakeDimWeapons();
      final matrix = fakeMatrixPath(services);
      addTearDown(armor.dispose);
      addTearDown(weapons.dispose);
      addTearDown(matrix.dispose);

      for (final size in const [
        Size(1200, 2200),
        Size(412, 900),
      ]) {
        await tester.binding.setSurfaceSize(size);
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
        await _pumpFrames(tester);

        expect(
          find.byKey(const Key('new_ui_settings_page')),
          findsOneWidget,
          reason: 'New UI Settings required at $size',
        );
        expect(
          find.byKey(const Key('new_ui_account_panel')),
          findsOneWidget,
          reason: 'account panel required at $size',
        );
        expect(
          find.byKey(const Key('new_ui_features_card')),
          findsOneWidget,
          reason: 'features card required at $size',
        );
        expect(
          find.byKey(const Key('settings_bulk_fill_in_toggle')),
          findsOneWidget,
          reason: 'Bulk Fill In remains at $size',
        );
        expect(
          find.byKey(const Key('new_ui_inventory_card')),
          findsOneWidget,
          reason: 'inventory card required at $size',
        );
        expect(
          find.byKey(const Key('new_ui_manifest_card')),
          findsOneWidget,
          reason: 'manifest card required at $size',
        );
        expect(
          find.byKey(const Key('settings_oauth_card')),
          findsNothing,
          reason: 'legacy Settings oauth card must stay gone at $size',
        );
        expect(
          find.byKey(const Key('oauth_account_card')),
          findsNothing,
          reason: 'legacy oauth_account_card must stay gone at $size',
        );
        expect(
          find.byKey(const Key('inventory_sync_card')),
          findsNothing,
          reason: 'legacy inventory_sync_card must stay gone at $size',
        );
        expect(
          find.byKey(const Key('settings_new_ui_toggle')),
          findsNothing,
          reason: 'New UI preview toggle must stay gone at $size',
        );
        expect(find.text('New UI (preview)'), findsNothing);
      }

      await tester.binding.setSurfaceSize(null);
    },
  );
}
