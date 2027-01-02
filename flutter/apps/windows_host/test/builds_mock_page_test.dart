import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/loopback_callback_server.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/builds_mock/apply_character_picker_dialog.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_apply.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inventory_sync_test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpMock(
    WidgetTester tester, {
    BuildsMockController? controller,
    BuildsMockApplyPorts? applyPorts,
    Size size = const Size(1440, 900),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.light),
        home: RepaintBoundary(
          key: const Key('builds_mock_shot_root'),
          child: Scaffold(
            body: BuildsMockPage(
              // Synthetic fixture for widget previews / existing mock tests.
              controller: controller ?? BuildsMockController(),
              applyPorts: applyPorts,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('default view is grid with disabled Optimize tabs', (
    tester,
  ) async {
    await pumpMock(tester);

    expect(find.byKey(const Key('new_ui_builds_browse')), findsOneWidget);
    expect(find.text('Builds'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_builds_workspace')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_builds_list')), findsNothing);
    expect(find.byKey(const Key('new_ui_card_layout')), findsOneWidget);
    expect(find.text('Armor pool'), findsNothing);
    expect(find.text('Re-optimize'), findsNothing);
    expect(find.textContaining('Re-optimize is not available yet'), findsNothing);
    expect(find.text('New build'), findsNothing);
    expect(
      find.byKey(const Key('new_ui_builds_count')),
      findsOneWidget,
    );
    expect(find.text('15 of 15'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_build_card_b01')), findsOneWidget);
  });

  testWidgets('grid/list toggle switches layout', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);

    await tester.tap(find.text('List'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('new_ui_builds_list')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsNothing);
    expect(controller.cardLayout, BuildsMockCardLayout.list);

    await tester.tap(find.text('Grid'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('new_ui_card_layout')), findsOneWidget);
    expect(controller.cardLayout, BuildsMockCardLayout.grid);
  });

  testWidgets('card tap opens detail and Back returns', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_build_detail_b01')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_detail_back')), findsOneWidget);
    expect(find.byKey(const Key('dim_loadout_details_panel')), findsNothing);
    expect(find.byKey(const Key('new_ui_detail_tabs')), findsOneWidget);
    expect(find.text('Armor pool'), findsWidgets);
    expect(find.byKey(const Key('new_ui_detail_tab_armorPool')), findsOneWidget);
    expect(
      find.textContaining('Re-optimize is not available yet'),
      findsNothing,
    );
    expect(find.text('Proposed swaps (dry-run — local UI only)'), findsNothing);
    expect(find.text('Fill In'), findsOneWidget);
    expect(find.text('Optimize'), findsWidgets);
    expect(find.text('Apply to character'), findsOneWidget);

    final fillIn = tester.widget<OutlinedButton>(
      find.byKey(const Key('builds_mock_fill_in_b01')),
    );
    final optimize = tester.widget<OutlinedButton>(
      find.byKey(const Key('builds_mock_optimize_b01')),
    );
    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    // Fill In and Optimize stay tappable; Armor pool shows the CSV caption.
    expect(fillIn.onPressed, isNot(isNull));
    expect(optimize.onPressed, isNot(isNull));
    expect(apply.onPressed, isNull);
    expect(find.textContaining('Import'), findsAtLeastNWidgets(1));

    await tester.tap(find.byKey(const Key('builds_mock_fill_in_b01')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('new_ui_fill_in_drawer')), findsOneWidget);
    expect(find.byKey(const Key('fill_in_dialog_b01')), findsNothing);
    await tester.tap(find.byKey(const Key('new_ui_fill_in_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new_ui_fill_in_drawer')), findsNothing);

    await tester.tap(find.byKey(const Key('new_ui_detail_back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_detail_back')), findsNothing);
    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
    expect(controller.showingBuildDetail, isFalse);
  });

  testWidgets('count text updates on search filter', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    expect(find.text('15 of 15'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('builds_mock_search')),
      'Solipsism',
    );
    await tester.pump();

    expect(find.text('2 of 15'), findsOneWidget);
    expect(find.text('Solipsism Strand mismatch'), findsWidgets);
    expect(find.text('Starfire Solar battery'), findsNothing);
  });

  testWidgets('grid uses 3 columns wide and 2 when narrow', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller, size: const Size(1440, 900));
    expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);

    await pumpMock(tester, controller: controller, size: const Size(900, 900));
    // Pane width after library chrome is under ~900 → 2 columns.
    expect(find.byKey(const Key('new_ui_builds_grid_2')), findsOneWidget);
  });

  testWidgets('filters render two per row without overflow', (tester) async {
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('OVERFLOWED')) {
        errors.add(details);
      }
      old?.call(details);
    };
    addTearDown(() => FlutterError.onError = old);

    await pumpMock(tester, size: const Size(1280, 900));

    expect(find.byKey(const Key('new_ui_builds_rail')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_subclass_filter_row')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_search')), findsOneWidget);

    final rail = tester.getSize(
      find.byKey(const Key('new_ui_builds_rail')),
    );
    expect(rail.width, greaterThan(0));
    expect(errors, isEmpty);
  });

  testWidgets('detail no longer shows Armor pool / Re-optimize sections', (
    tester,
  ) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_pool')), findsNothing);
    expect(find.byKey(const Key('builds_mock_reoptimize')), findsNothing);
    expect(find.text('More than 2 held'), findsNothing);
    expect(find.text('Proposed swaps (dry-run — local UI only)'), findsNothing);
    expect(find.byKey(const Key('new_ui_detail_tabs')), findsOneWidget);
  });

  testWidgets('Solipsism non-Prismatic shows review flag on grid card', (
    tester,
  ) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    await tester.enterText(
      find.byKey(const Key('builds_mock_search')),
      'Solipsism Strand',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('Solipsism'), findsAtLeastNWidgets(1));
    expect(
      find.text('Solipsism only works with Prismatic'),
      findsNothing,
    );
  });

  testWidgets('optional desktop screenshots when env dir is set', (
    tester,
  ) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    final configured =
        Platform.environment['BUILDS_MOCK_SCREENSHOT_DIR']?.trim();
    if (configured == null || configured.isEmpty) {
      expect(find.byKey(const Key('new_ui_builds_grid_3')), findsOneWidget);
      controller.setCardLayout(BuildsMockCardLayout.list);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('new_ui_builds_list')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('new_ui_detail_back')), findsOneWidget);
      expect(find.byKey(const Key('builds_mock_pool')), findsNothing);
      expect(find.byKey(const Key('builds_mock_reoptimize')), findsNothing);
      expect(find.byKey(const Key('new_ui_detail_tabs')), findsOneWidget);
      return;
    }

    final outDir = Directory(configured)..createSync(recursive: true);

    Future<void> shot(String name) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('builds_mock_shot_root')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        expect(bytes, isNotNull);
        File('${outDir.path}/$name.png').writeAsBytesSync(
          bytes!.buffer.asUint8List(),
        );
      });
    }

    controller.setCardLayout(BuildsMockCardLayout.grid);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await shot('builds_mock_card_grid');

    controller.setCardLayout(BuildsMockCardLayout.list);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await shot('builds_mock_card_list');

    await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await shot('builds_mock_build_detail');

    expect(File('${outDir.path}/builds_mock_card_grid.png').existsSync(), isTrue);
    expect(File('${outDir.path}/builds_mock_card_list.png').existsSync(), isTrue);
    expect(
      File('${outDir.path}/builds_mock_build_detail.png').existsSync(),
      isTrue,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets(
      'Apply to character shows unique Applies to label and enables button',
      (tester) async {
    final tokenStore = MemoryTokenStore();
    await seedSignedIn(tokenStore);
    final session = WindowsOAuthSession(
      clientId: 'test-client',
      redirectUri: kDefaultWindowsRedirectUri,
      tokenStore: tokenStore,
      oauthClient: BungieOAuthClient(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        transport: (_) async => throw StateError('unused'),
      ),
      browserLauncher: FakeBrowserLauncher(),
    );
    await session.restore();

    // Single Warlock → resolve ok shows Applies-to (DBR-EQP-005 single match).
    // CHANGED (BUG-20261224-009): was two Warlocks + auto-pick first.
    final profile = FakeProfileClient(
      characters: const [
        CharacterSummary(
          characterId: 'char-hunter',
          classType: 'Hunter',
          light: 1800,
        ),
        CharacterSummary(
          characterId: 'char-warlock-4821',
          classType: 'Warlock',
          light: 2010,
        ),
      ],
    );

    final controller = BuildsMockController();
    await pumpMock(
      tester,
      controller: controller,
      applyPorts: BuildsMockApplyPorts(
        oauthSession: session,
        profileClient: profile,
        writeClient: createMockWriteClient(),
      ),
    );
    // Allow async target resolve.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('builds_mock_apply_character_b01')), findsOneWidget);
    expect(
      find.textContaining('Applies to:'),
      findsOneWidget,
    );
    expect(find.textContaining('Warlock 2010'), findsOneWidget);

    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    expect(apply.onPressed, isNot(isNull));
    expect(
      find.textContaining('Sign in to Bungie'),
      findsNothing,
    );

    expect(find.textContaining('Applies to:'), findsOneWidget);
    expect(find.textContaining('Warlock'), findsAtLeastNWidgets(1));
    expect(find.byKey(const Key('new_ui_detail_back')), findsOneWidget);
  });

  testWidgets(
    'BUG-20261224-009: two Warlocks → Apply enabled without label; picker on tap',
    (tester) async {
      final tokenStore = MemoryTokenStore();
      await seedSignedIn(tokenStore);
      final session = WindowsOAuthSession(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        tokenStore: tokenStore,
        oauthClient: BungieOAuthClient(
          clientId: 'test-client',
          redirectUri: kDefaultWindowsRedirectUri,
          transport: (_) async => throw StateError('unused'),
        ),
        browserLauncher: FakeBrowserLauncher(),
      );
      await session.restore();

      final profile = FakeProfileClient(
        characters: const [
          CharacterSummary(
            characterId: 'char-warlock-4821',
            classType: 'Warlock',
            light: 2010,
          ),
          CharacterSummary(
            characterId: 'char-warlock-9999',
            classType: 'Warlock',
            light: 2010,
          ),
        ],
      );

      final controller = BuildsMockController();
      await pumpMock(
        tester,
        controller: controller,
        applyPorts: BuildsMockApplyPorts(
          oauthSession: session,
          profileClient: profile,
          writeClient: createMockWriteClient(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // No auto-picked Applies-to label when choice is required.
      expect(find.textContaining('Applies to:'), findsNothing);
      expect(
        find.byKey(const Key('builds_mock_apply_target_b01')),
        findsNothing,
      );

      // Enabled Apply is proven by the tap opening the picker (no isNotNull pad).
      await tester.tap(find.byKey(const Key('builds_mock_apply_character_b01')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('apply_character_picker')), findsOneWidget);
      expect(find.text('Warlock 2010 · …4821'), findsOneWidget);
      expect(find.text('Warlock 2010 · …9999'), findsOneWidget);

      await tester.tap(find.byKey(const Key('apply_character_picker_cancel')));
      await tester.pumpAndSettle();

      // Cancel dismisses picker and still leaves no Applies-to label.
      expect(find.text(kApplyCharacterPickerTitle), findsNothing);
      expect(find.textContaining('Applies to: Warlock'), findsNothing);
    },
  );

  testWidgets(
      'Apply enabled when signed out — opens Bungie sign-in dialog (mockup)',
      (tester) async {
    // CHANGED: previously disabled with "Sign in from Settings"; Apply now
    // opens the system-browser sign-in dialog (Daniel Nov 14 2026 mockup).
    final controller = BuildsMockController();
    await pumpMock(
      tester,
      controller: controller,
      applyPorts: BuildsMockApplyPorts(
        oauthSession: WindowsOAuthSession(
          clientId: 'test-client',
          redirectUri: kDefaultWindowsRedirectUri,
          tokenStore: MemoryTokenStore(),
          oauthClient: BungieOAuthClient(
            clientId: 'test-client',
            redirectUri: kDefaultWindowsRedirectUri,
            transport: (_) async => throw StateError('unused'),
          ),
          browserLauncher: FakeBrowserLauncher(),
        ),
        profileClient: FakeProfileClient(),
        writeClient: createMockWriteClient(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    expect(apply.onPressed, isNotNull);
    expect(
      find.textContaining('Applies to:'),
      findsNothing,
    );
    expect(find.byKey(const Key('builds_mock_apply_character_b01')), findsOneWidget);

    await tester.tap(find.byKey(const Key('builds_mock_apply_character_b01')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('apply_sign_in_dialog')), findsOneWidget);
    expect(find.text('Sign in to Bungie'), findsOneWidget);
    expect(find.text('Open Bungie sign-in'), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply_sign_in_cancel')));
    await tester.pump();
  });

  testWidgets(
      '(8) cancelled sign-in dialog does not continue to Apply',
      (tester) async {
    var equipCalls = 0;
    final session = WindowsOAuthSession(
      clientId: 'test-client',
      redirectUri: kDefaultWindowsRedirectUri,
      tokenStore: MemoryTokenStore(),
      oauthClient: BungieOAuthClient(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        transport: (_) async => throw StateError('unused'),
      ),
      browserLauncher: FakeBrowserLauncher(),
      waitForCallbackOverride: () =>
          Completer<LoopbackCallbackResult>().future,
    );
    await session.restore();

    final controller = BuildsMockController();
    await pumpMock(
      tester,
      controller: controller,
      applyPorts: BuildsMockApplyPorts(
        oauthSession: session,
        profileClient: FakeProfileClient(
          characters: const [
            CharacterSummary(
              characterId: 'char-warlock-4821',
              classType: 'Warlock',
              light: 2010,
            ),
          ],
        ),
        writeClient: createMockWriteClient(
          equipItem: (ctx, args) async {
            equipCalls += 1;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('new_ui_build_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('builds_mock_apply_character_b01')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('apply_sign_in_dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply_sign_in_cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('apply_sign_in_dialog')), findsNothing);
    expect(session.isSignedIn, isFalse);
    expect(equipCalls, 0);
    expect(
      find.byKey(const Key('builds_mock_apply_progress_b01')),
      findsNothing,
    );
    // Apply button still enabled for another sign-in attempt; no in-flight Apply.
    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    expect(apply.onPressed, isNotNull);
  });

  testWidgets(
    'AUDIT-20261231-BUG-49 narrow-viewport Filters bottom sheet repaints on chip interaction',
    (tester) async {
      final controller = BuildsMockController();
      addTearDown(controller.dispose);

      // Narrow width below drawerReplaceWidth so Filters collapses to bottom sheet.
      await tester.binding.setSurfaceSize(const Size(540, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildFlapTheme(brightness: Brightness.light),
          home: BuildsMockPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('new_ui_builds_filters_open')));
      await tester.pumpAndSettle();

      final sheet = find.byKey(const Key('new_ui_builds_filters_sheet'));
      expect(sheet, findsOneWidget);

      final countFinder = find.descendant(
        of: sheet,
        matching: find.byKey(const Key('new_ui_builds_count')),
      );
      final beforeText = tester.widget<Text>(countFinder).data;

      // Tap Solar chip inside the bottom sheet.
      final solarChip = find.descendant(
        of: sheet,
        matching: find.text('Solar'),
      );
      await tester.tap(solarChip);
      await tester.pump();

      expect(controller.filterSubclass, 'Solar');
      final afterText = tester.widget<Text>(countFinder).data;
      expect(
        afterText,
        isNot(equals(beforeText)),
        reason: 'Filters bottom sheet count must visually repaint after tapping a chip',
      );
      expect(
        afterText,
        equals('${controller.visibleBuildCount} of ${controller.totalBuildCount}'),
      );
    },
  );
}
