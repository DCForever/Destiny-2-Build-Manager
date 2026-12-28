/// New-UI Settings goldens. Synthetic / memory stores only.
@Tags(['ui_polish_golden'])
library;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_settings_page.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/settings/bulk_fill_in_enabled_controller.dart';
import 'package:destiny2_windows_host/settings/legacy_db_import_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _MemBulk implements BulkFillInEnabledSettingStore {
  bool? value = false;
  @override
  String get settingPath => 'memory://bulk';
  @override
  Future<bool> load() async => value ?? false;
  @override
  Future<void> save(bool enabled) async => value = enabled;
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  required Brightness brightness,
  Size size = const Size(1440, 900),
}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  // Preload JetBrains Mono before first paint (matrix path mono label).
  neonMono(color: const Color(0xFFFFFFFF), fontSize: 12);
  await GoogleFonts.pendingFonts();
  final binding = tester.binding;
  await binding.setSurfaceSize(size);
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final tokens =
      brightness == Brightness.dark ? NewUiTokens.dark : NewUiTokens.light;
  final base = buildFlapTheme(brightness: brightness);
  final flap = base.extension<FlapPalette>()!;
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: brightness,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    textTheme: base.textTheme,
    primaryTextTheme: base.primaryTextTheme,
    splashFactory: NoSplash.splashFactory,
    extensions: <ThemeExtension<dynamic>>[flap, tokens],
  );

  final root = StorageRoot(basePath: '/tmp/new-ui-settings-golden');
  final bulk = BulkFillInEnabledController(
    storageRoot: root,
    store: _MemBulk(),
  );
  final legacy = LegacyDbImportController(storageRoot: root);
  addTearDown(bulk.dispose);
  addTearDown(legacy.dispose);

  final session = WindowsOAuthSession(
    clientId: 'test-client',
    redirectUri: 'https://127.0.0.1:8765/callback',
    tokenStore: MemoryTokenStore(),
    oauthClient: BungieOAuthClient(
      clientId: 'test-client',
      redirectUri: 'https://127.0.0.1:8765/callback',
      transport: (_) async => throw StateError('unused'),
    ),
    browserLauncher: FakeBrowserLauncher(),
  );

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: NewUiShell(
          selectedIndex: 3,
          onDestinationSelected: (_) {},
          child: NewUiSettingsPage(
            session: session,
            inventorySignedIn: false,
            inventoryLastSyncLabel: 'Never',
            inventorySyncing: false,
            onSyncInventory: () {},
            matrixPathLabel: r'...\warlock-matrix.json',
            matrixStatus: 'No path set',
            onChangeMatrixFile: () {},
            dimArmorStatus: 'not imported yet',
            dimWeaponsStatus: 'not imported yet',
            onImportDimArmorCsv: () {},
            onImportDimWeaponsCsv: () {},
            onImportLegacyDb: () {},
            legacyImport: legacy,
            onApplyLegacyDb: () {},
            bulkFillIn: bulk,
            onBulkFillInChanged: (_) {},
            themeMode: brightness == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light,
            onThemeModeChanged: (_) {},
            manifestStatus: const ManifestStatus(
              cachedVersion: '245114.26.10.13.2000-1-bnet.66137',
              remoteVersion: '245114.26.10.13.2000-1-bnet.66137',
              isStale: false,
              entityCache: EntityCacheMeta(
                manifestVersion: '245114.26.10.13.2000-1-bnet.66137',
                builtAt: '2026-10-24T00:00:00Z',
                counts: {
                  'legendary-armor': 40,
                  'exotic-armor': 16,
                  'weapons': 10,
                  'exotic-weapons': 5,
                },
              ),
            ),
            manifestLoading: false,
            manifestRefreshing: false,
            onRefreshManifest: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  // JetBrains Mono (matrix path) loads async; wait so path glyphs are letters.
  await GoogleFonts.pendingFonts();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void _expectSignInLabel() {
  expect(find.text('Sign in to Bungie'), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('new_ui settings dark golden', (tester) async {
    await _pumpSettings(tester, brightness: Brightness.dark);
    expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);
    _expectSignInLabel();
    expect(find.text('Sync Inventory'), findsOneWidget);
    expect(find.text('Import DIM CSV'), findsOneWidget);
    expect(find.text('Change file'), findsOneWidget);
    expect(find.text('Refresh manifest'), findsOneWidget);
    expect(
        find.byKey(const Key('settings_bulk_fill_in_toggle')), findsOneWidget);
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    expect(
      find.byKey(const Key('oauth_client_credential_field')),
      findsNothing,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/settings_dark.png'),
    );
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('new_ui settings light golden', (tester) async {
    await _pumpSettings(tester, brightness: Brightness.light);
    expect(find.byKey(const Key('new_ui_appearance_card')), findsOneWidget);
    _expectSignInLabel();
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/settings_light.png'),
    );
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('new_ui settings dark narrow 720 golden', (tester) async {
    await _pumpSettings(
      tester,
      brightness: Brightness.dark,
      size: const Size(720, 900),
    );
    expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);
    _expectSignInLabel();
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/settings_dark_narrow.png'),
    );
  }, timeout: const Timeout(Duration(seconds: 60)));
}
