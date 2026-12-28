/// Widget flows for UI polish key tasks (fixture data only).
///
/// Covers: browse/filter builds, open build detail, catalog browse,
/// settings sign-in chrome visibility, sets library empty honesty.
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

  testWidgets('task: browse and filter builds (fixture)', (tester) async {
    final controller = BuildsMockController();
    await pumpBuildsPage(
      tester,
      size: kUiPolishDesktop,
      controller: controller,
    );

    expect(find.text('Showing 15 of 15 builds'), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_search')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('builds_mock_search')),
      'Solipsism',
    );
    await pumpFrames(tester);

    expect(find.text('Showing 2 of 15 builds'), findsOneWidget);
    expect(find.textContaining('Solipsism'), findsWidgets);
    expect(find.text('Starfire Solar battery'), findsNothing);
  });

  testWidgets('task: open build detail shows Fill In + Apply chrome', (
    tester,
  ) async {
    await pumpBuildsPage(tester, size: kUiPolishDesktop);

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
    await pumpFrames(tester);

    expect(find.byKey(const Key('builds_mock_build_detail')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_detail_back')), findsOneWidget);
    expect(find.text('Fill In'), findsOneWidget);
    expect(find.text('Apply to character'), findsOneWidget);
    // Safety: Apply disabled reason visible when not ready / signed out.
    expect(
      find.byKey(const Key('builds_mock_apply_disabled_reason_b01')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('builds_mock_detail_back')));
    await pumpFrames(tester);
    expect(find.byKey(const Key('builds_mock_build_detail')), findsNothing);
  });

  testWidgets('task: catalog browse shows fixture weapons', (tester) async {
    await pumpCatalogPage(
      tester,
      services: services,
      size: kUiPolishDesktop,
    );

    expect(find.byKey(const Key('catalog_page')), findsOneWidget);
    expect(find.textContaining('Fixture'), findsWidgets);
  });

  testWidgets('task: settings keeps Bungie Sign in visible', (tester) async {
    await pumpSettingsPage(
      tester,
      services: services,
      size: kUiPolishDesktop,
    );

    expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
    expect(find.text('Sign in to Bungie'), findsOneWidget);
    expect(find.textContaining('BUNGIE ACCOUNT'), findsOneWidget);
    // Safety: sign-in CTA must remain findable (not buried).
    final signIn = find.widgetWithText(FilledButton, 'Sign in to Bungie');
    expect(signIn, findsOneWidget);
    expect(find.byKey(const Key('oauth_sign_in')), findsOneWidget);
  });

  testWidgets('task: sets library loads empty honesty chrome', (tester) async {
    await pumpSetsPage(
      tester,
      services: services,
      size: kUiPolishDesktop,
    );

    expect(find.byKey(const Key('sets_library_page')), findsOneWidget);
    // New set entry stays available for the Sets key path.
    expect(find.byKey(const Key('sets_library_new')), findsOneWidget);
  });

  testWidgets('narrow builds + catalog: no RenderFlex overflow', (
    tester,
  ) async {
    final overflows = installOverflowSoftFail();
    await pumpShellGolden(
      tester,
      services: services,
      size: kUiPolishNarrow,
      navIndex: 2,
    );
    await pumpFrames(tester);
    await pumpShellGolden(
      tester,
      services: services,
      size: kUiPolishNarrow,
      navIndex: 0,
    );
    await pumpFrames(tester);
    // Negative assert: overflow must stay gone after layout polish.
    expect(overflows, isEmpty);
  });
}
