/// UI polish golden baselines — main screens at desktop + narrow sizes.
///
/// Fixture data only (synthetic catalog / BuildsMockController). No Bungie
/// network, no personal inventory. Baselines live under `test/goldens/ui_polish/`.
///
/// Pixel goldens **always assert** in `flutter · dart test` (Linux Ahem +
/// fixed DPR/size; custom font assets omitted; Image.network non-live under
/// flutter_test). Do not loosen pixel tolerance.
///
/// ```bash
/// cd flutter/apps/windows_host
/// flutter test test/ui_polish_golden_baselines_test.dart --update-goldens
/// flutter test test/ui_polish_golden_baselines_test.dart
/// ```
@Tags(['ui_polish_golden'])
library;

import 'dart:io';

import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ui_polish_golden_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppServices services;

  setUpAll(() async {
    await configureUiPolishGoldens();
  });

  setUp(() async {
    tempDir = await createTempStorage();
    services = await openOfflineServices(tempDir);
  });

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('shell goldens desktop 1280x800', () {
    testWidgets('catalog', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishDesktop,
        navIndex: Destiny2WindowsAppNav.catalog,
      );
      await settleForGolden(tester);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_catalog_desktop',
      );
    });

    testWidgets('sets', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishDesktop,
        navIndex: Destiny2WindowsAppNav.sets,
      );
      await settleForGolden(tester);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_sets_desktop',
      );
    });

    testWidgets('builds list', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishDesktop,
        navIndex: Destiny2WindowsAppNav.builds,
      );
      await settleForGolden(tester);
      expect(find.text('Showing 15 of 15 builds'), findsOneWidget);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_builds_desktop',
      );
    });

    testWidgets('builds detail', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishDesktop,
        navIndex: Destiny2WindowsAppNav.builds,
      );
      await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
      await pumpFrames(tester);
      await settleForGolden(tester);
      expect(find.byKey(const Key('builds_mock_build_detail')), findsOneWidget);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_builds_detail_desktop',
      );
    });

    testWidgets('settings', (tester) async {
      // Pixel goldens for Settings live in new_ui_settings_golden_test.dart
      // (real-font New UI chrome that already passes on CI). Ahem baselines
      // here drifted 0.30%/3037px on ubuntu-latest vs local flutter_tester.
      await pumpSettingsPage(
        tester,
        services: services,
        size: kUiPolishDesktop,
      );
      await settleForGolden(tester);
      expect(find.byKey(const Key('settings_page')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_settings_page')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_inventory_card')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_appearance_card')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_manifest_card')), findsOneWidget);
      expect(find.text('Sign in to Bungie'), findsOneWidget);
      expect(find.text('Sync Inventory'), findsOneWidget);
      expect(find.text('Refresh manifest'), findsOneWidget);
      expect(find.byKey(const Key('settings_bulk_fill_in_toggle')), findsOneWidget);
      expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
      expect(find.byKey(const Key('oauth_account_card')), findsNothing);
      expect(find.byKey(const Key('oauth_client_credential_field')), findsNothing);
    });
  });

  group('shell goldens narrow 720x800', () {
    testWidgets('catalog', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishNarrow,
        navIndex: Destiny2WindowsAppNav.catalog,
      );
      await settleForGolden(tester);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_catalog_narrow',
      );
    });

    testWidgets('sets', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishNarrow,
        navIndex: Destiny2WindowsAppNav.sets,
      );
      await settleForGolden(tester);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_sets_narrow',
      );
    });

    testWidgets('builds list', (tester) async {
      await pumpShellGolden(
        tester,
        services: services,
        size: kUiPolishNarrow,
        navIndex: Destiny2WindowsAppNav.builds,
      );
      await settleForGolden(tester);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'shell_builds_narrow',
      );
    });

    testWidgets('builds detail', (tester) async {
      await pumpBuildsPage(
        tester,
        size: kUiPolishNarrow,
        controller: BuildsMockController(),
      );
      await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
      await pumpFrames(tester);
      await settleForGolden(tester);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        'builds_detail_narrow',
      );
    });

    testWidgets('settings', (tester) async {
      await pumpSettingsPage(
        tester,
        services: services,
        size: kUiPolishNarrow,
      );
      await settleForGolden(tester);
      expect(find.byKey(const Key('settings_page')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_settings_page')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);
      expect(find.text('Sign in to Bungie'), findsOneWidget);
      expect(find.byKey(const Key('settings_bulk_fill_in_toggle')), findsOneWidget);
      expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
      expect(find.byKey(const Key('oauth_account_card')), findsNothing);
    });
  });
}

/// Local nav index constants (mirrors Destiny2WindowsApp).
abstract final class Destiny2WindowsAppNav {
  static const catalog = 0;
  static const sets = 1;
  static const builds = 2;
  static const settings = 3;
  static const all = [catalog, sets, builds, settings];
}
