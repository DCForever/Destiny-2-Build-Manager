/// New-UI Builds browse with Recent applies panel. Synthetic only.
@Tags(['ui_polish_golden'])
library;

import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/apply/apply_log_store.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpBrowse(WidgetTester tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
    await GoogleFonts.pendingFonts();

    final binding = tester.binding;
    await binding.setSurfaceSize(const Size(1440, 900));
    binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
    addTearDown(() async {
      await binding.setSurfaceSize(null);
    });

    // Path unused — MemoryApplyLogStore never touches disk.
    final root = StorageRoot(basePath: '/tmp/apply_log_golden_unused');

    final memoryLog = MemoryApplyLogStore();
    // Append oldest first so newest (18:05) ends up at the top of the panel.
    await memoryLog.append(
      const ApplyLogEntry(
        timestamp: '2026-12-09T17:55:00.000',
        buildId: 'golden-build-2',
        buildName: 'Boots of the Assembler + Lumina',
        characterLabel: 'Warlock 2010 · …4821',
        result: kApplyLogResultPartlySucceeded,
        equips: 2,
        moves: 0,
        backupOutcome: 'already saved as Boots of the Assembler + Lumina',
      ),
    );
    await memoryLog.append(
      const ApplyLogEntry(
        timestamp: '2026-12-09T18:05:00.000',
        buildId: 'golden-build-1',
        buildName: 'Dawn Chorus + Ergo Sum',
        characterLabel: 'Warlock 2010 · …4821',
        result: kApplyLogResultSucceeded,
        equips: 3,
        moves: 1,
        backupOutcome: 'no backup',
      ),
    );

    final fixture = loadBuildsMockFixture();
    final controller = BuildsMockController(
      fixture: fixture,
      showMockBanner: false,
    );

    final base = buildFlapTheme(brightness: Brightness.dark);
    final flap = base.extension<FlapPalette>()!;
    final theme = ThemeData(
      useMaterial3: base.useMaterial3,
      brightness: Brightness.dark,
      colorScheme: base.colorScheme,
      scaffoldBackgroundColor: base.scaffoldBackgroundColor,
      splashFactory: NoSplash.splashFactory,
      extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
      textTheme: base.textTheme,
      primaryTextTheme: base.primaryTextTheme,
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          body: BuildsMockPage(
            controller: controller,
            storageRoot: root,
            applyLogStoreFactoryForTest: (_) => memoryLog,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
  }

  testWidgets('recent applies panel dark golden (collapsed default)',
      (tester) async {
    await pumpBrowse(tester);

    expect(find.byKey(const Key('new_ui_recent_applies')), findsOneWidget);
    expect(find.text('Recent applies (2)'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_recent_applies_list')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_recent_applies')),
        matching: find.text('Dawn Chorus + Ergo Sum'),
      ),
      findsNothing,
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/apply_log_recent_dark.png'),
    );
  });

  testWidgets('recent applies panel expanded dark golden', (tester) async {
    await pumpBrowse(tester);

    await tester.tap(find.byKey(const Key('new_ui_recent_applies_header')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(find.byKey(const Key('new_ui_recent_applies_list')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_recent_applies')),
        matching: find.text('Dawn Chorus + Ergo Sum'),
      ),
      findsOneWidget,
    );
    expect(find.text('No applies yet'), findsNothing);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/apply_log_recent_expanded_dark.png'),
    );
  });
}
