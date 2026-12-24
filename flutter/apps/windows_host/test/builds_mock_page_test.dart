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

    expect(find.byKey(const Key('builds_mock_banner')), findsOneWidget);
    expect(find.text('MOCK-UP — example data'), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_detail')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_card_grid_3')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_card_list')), findsNothing);
    expect(find.byKey(const Key('builds_mock_optimize_tabs')), findsOneWidget);
    expect(find.text('Armor pool'), findsWidgets);
    expect(find.text('Re-optimize'), findsNothing);
    expect(find.textContaining('Re-optimize is not available yet'), findsNothing);
    expect(find.text('New build'), findsNothing);
    expect(
      find.byKey(const Key('builds_mock_count')),
      findsOneWidget,
    );
    expect(find.text('Showing 15 of 15 builds'), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_card_b01')), findsWidgets);
  });

  testWidgets('grid/list toggle switches layout', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    expect(find.byKey(const Key('builds_mock_card_grid_3')), findsOneWidget);

    await tester.tap(find.text('List'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('builds_mock_card_list')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_card_grid_3')), findsNothing);
    expect(controller.cardLayout, BuildsMockCardLayout.list);

    await tester.tap(find.text('Grid'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('builds_mock_card_grid_3')), findsOneWidget);
    expect(controller.cardLayout, BuildsMockCardLayout.grid);
  });

  testWidgets('card tap opens detail and Back returns', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_build_detail')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_detail_back')), findsOneWidget);
    expect(find.byKey(const Key('dim_loadout_details_panel')), findsNothing);
    expect(find.text('Armor pool'), findsWidgets);
    final detailTabs = tester.widget<SegmentedButton<String>>(
      find.byKey(const Key('builds_mock_optimize_tabs')),
    );
    expect(detailTabs.segments.any((s) => s.value == 'reopt'), isFalse);
    expect(
      find.textContaining('Re-optimize is not available yet'),
      findsNothing,
    );
    expect(find.text('Proposed swaps (dry-run — local UI only)'), findsNothing);
    expect(find.text('Fill In'), findsOneWidget);
    expect(find.text('Optimize'), findsWidgets);
    expect(find.text('Apply to character'), findsOneWidget);

    final fillIn = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_fill_in_b01')),
    );
    final optimize = tester.widget<OutlinedButton>(
      find.byKey(const Key('builds_mock_optimize_b01')),
    );
    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    // Fill In enabled (legacy dialog without CSV); Optimize disabled until CSV.
    expect(fillIn.onPressed, isNotNull);
    expect(optimize.onPressed, isNull);
    expect(apply.onPressed, isNull);
    expect(find.byKey(const Key('builds_optimize_disabled_reason')), findsOneWidget);
    expect(
      find.byKey(const Key('builds_mock_apply_disabled_reason_b01')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('builds_mock_fill_in_b01')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('fill_in_dialog_b01')), findsOneWidget);
    expect(find.byKey(const Key('fill_in_cache_error')), findsOneWidget);
    await tester.tap(find.byKey(const Key('fill_in_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fill_in_dialog_b01')), findsNothing);

    await tester.tap(find.byKey(const Key('builds_mock_detail_back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_build_detail')), findsNothing);
    expect(find.byKey(const Key('builds_mock_card_grid_3')), findsOneWidget);
    expect(controller.showingBuildDetail, isFalse);
  });

  testWidgets('count text updates on search filter', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    expect(find.text('Showing 15 of 15 builds'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('builds_mock_search')),
      'Solipsism',
    );
    await tester.pump();

    expect(find.text('Showing 2 of 15 builds'), findsOneWidget);
    expect(find.text('Solipsism Strand mismatch'), findsWidgets);
    expect(find.text('Starfire Solar battery'), findsNothing);
  });

  testWidgets('grid uses 3 columns wide and 2 when narrow', (tester) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller, size: const Size(1440, 900));
    expect(find.byKey(const Key('builds_mock_card_grid_3')), findsOneWidget);

    await pumpMock(tester, controller: controller, size: const Size(900, 900));
    // Pane width after library chrome is under ~900 → 2 columns.
    expect(find.byKey(const Key('builds_mock_card_grid_2')), findsOneWidget);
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

    expect(find.byKey(const Key('builds_mock_filter_row_0')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_filter_row_1')), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_filter_row_2')), findsOneWidget);

    final row0 = tester.getSize(
      find.byKey(const Key('builds_mock_filter_row_0')),
    );
    // Two Expanded children + 6px gap must fit inside the ~296px rail content.
    expect(row0.width, lessThanOrEqualTo(320));
    expect(errors, isEmpty);
  });

  testWidgets('detail no longer shows Armor pool / Re-optimize sections', (
    tester,
  ) async {
    final controller = BuildsMockController();
    await pumpMock(tester, controller: controller);

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_pool')), findsNothing);
    expect(find.byKey(const Key('builds_mock_reoptimize')), findsNothing);
    expect(find.text('More than 2 held'), findsNothing);
    expect(find.text('Proposed swaps (dry-run — local UI only)'), findsNothing);
    expect(find.byKey(const Key('builds_mock_optimize_tabs')), findsOneWidget);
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

    expect(
      find.text('Solipsism only works with Prismatic'),
      findsWidgets,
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
      expect(find.byKey(const Key('builds_mock_card_grid_3')), findsOneWidget);
      controller.setCardLayout(BuildsMockCardLayout.list);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('builds_mock_card_list')), findsOneWidget);
      await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('builds_mock_build_detail')), findsOneWidget);
      expect(find.byKey(const Key('builds_mock_pool')), findsNothing);
      expect(find.byKey(const Key('builds_mock_reoptimize')), findsNothing);
      expect(find.byKey(const Key('builds_mock_optimize_tabs')), findsOneWidget);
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

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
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

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('builds_mock_apply_character_b01')), findsOneWidget);
    expect(
      find.byKey(const Key('builds_mock_apply_target_b01')),
      findsOneWidget,
    );
    expect(find.text('Applies to: Warlock 2010 · …4821'), findsOneWidget);

    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    expect(apply.onPressed, isNotNull);
    expect(
      find.byKey(const Key('builds_mock_apply_disabled_reason_b01')),
      findsNothing,
    );

    // Caption is below the fold; scroll to confirm Apply has no undo.
    await tester.scrollUntilVisible(
      find.textContaining('has no undo'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('builds_mock_build_detail')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump();
    expect(find.textContaining('has no undo'), findsOneWidget);
    expect(find.textContaining('never Mario files'), findsOneWidget);
    expect(find.textContaining('Undo fill in restores it'), findsOneWidget);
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

      await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // No auto-picked Applies-to label when choice is required.
      expect(find.textContaining('Applies to:'), findsNothing);
      expect(
        find.byKey(const Key('builds_mock_apply_target_b01')),
        findsNothing,
      );

      final apply = tester.widget<FilledButton>(
        find.byKey(const Key('builds_mock_apply_character_b01')),
      );
      expect(apply.onPressed, isNotNull);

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

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final apply = tester.widget<FilledButton>(
      find.byKey(const Key('builds_mock_apply_character_b01')),
    );
    expect(apply.onPressed, isNotNull);
    expect(
      find.byKey(const Key('builds_mock_apply_disabled_reason_b01')),
      findsNothing,
    );
    expect(find.byKey(const Key('builds_mock_apply_target_b01')), findsNothing);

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

    await tester.tap(find.byKey(const Key('builds_mock_card_b01')).first);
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
}
