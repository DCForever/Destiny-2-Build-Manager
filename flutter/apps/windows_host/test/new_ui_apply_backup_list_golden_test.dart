/// New-UI Builds list with Auto backup card (mockup 09c). Synthetic only.
@Tags(['ui_polish_golden'])
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/apply/auto_backup_build.dart';
import 'package:destiny2_windows_host/new_ui/apply/character_backup_build_store.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_item_identity.dart';
import 'package:destiny2_windows_host/new_ui/apply/worn_loadout.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('auto backup list dark golden', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
    await GoogleFonts.pendingFonts();

    final binding = tester.binding;
    await binding.setSurfaceSize(const Size(1440, 900));
    binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
    addTearDown(() async {
      await binding.setSurfaceSize(null);
    });

    final backup = mockBuildFromCharacterBackup(
      CharacterBackupBuildRecord(
        id: 'golden-backup-1',
        name: '2026-12-07 1:57 PM Warlock Equipped',
        createdAt: '2026-12-07T21:57:00Z',
        exoticArmorName: 'Boots of the Assembler',
        exoticWeaponName: 'Lumina',
        worn: const WornLoadout(
          armor: {
            // Exotic legs (not helmet) — tile uses exoticArmorName, not first slot.
            'helmet': WornItemIdentity(name: 'Seventh Seraph Hood'),
            'arms': WornItemIdentity(name: 'Seventh Seraph Gloves'),
            'chest': WornItemIdentity(name: 'Seventh Seraph Plate'),
            'legs': WornItemIdentity(name: 'Boots of the Assembler'),
            'class_item': WornItemIdentity(name: 'Seventh Seraph Bond'),
          },
          weapons: {
            'kinetic': WornItemIdentity(name: 'Lumina'),
          },
          subclass: WornItemIdentity(name: 'Solar'),
        ),
      ),
    );
    final fixture = loadBuildsMockFixture();
    final controller = BuildsMockController(
      fixture: BuildsMockFixture(
        sets: fixture.sets,
        builds: [backup, fixture.builds.first],
        held: fixture.held,
        swaps: const [],
      ),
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
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('Auto backup'), findsWidgets);
    expect(find.text(kAutoBackupSourceLine), findsWidgets);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/apply_backup_list_dark.png'),
    );
  });
}
