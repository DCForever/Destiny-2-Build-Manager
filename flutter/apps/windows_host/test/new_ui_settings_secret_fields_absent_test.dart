/// End-validation #4: new Settings layout never shows secret fields.
library;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/new_ui/settings/new_ui_settings_page.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets(
    'new Settings layout shows no credential/token/password fields (negative)',
    (tester) async {
      final root = StorageRoot(basePath: '/tmp/new-ui-secret-fields-absent');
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

      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final base = buildFlapTheme(brightness: Brightness.dark);
      final flap = base.extension<FlapPalette>()!;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: base.colorScheme,
            extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
          ),
          home: Scaffold(
            body: NewUiSettingsPage(
              session: session,
              inventorySignedIn: false,
              inventoryLastSyncLabel: 'Never',
              inventorySyncing: false,
              onSyncInventory: () {},
              matrixPathLabel: '',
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
              themeMode: ThemeMode.dark,
              onThemeModeChanged: (_) {},
              manifestStatus: null,
              manifestLoading: false,
              manifestRefreshing: false,
              onRefreshManifest: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);

      // Negative: oauth_account_card credential chrome must be absent.
      expect(find.byKey(const Key('oauth_client_credential_field')), findsNothing);
      expect(find.byKey(const Key('oauth_save_client_credential')), findsNothing);
      expect(find.byKey(const Key('oauth_forget_client_credential')), findsNothing);
      expect(find.byKey(const Key('oauth_advanced_toggle')), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is TextField && w.obscureText),
        findsNothing,
      );
      expect(find.textContaining('CLIENT_SECRET'), findsNothing);
      expect(find.textContaining('Forget client secret'), findsNothing);
      expect(find.textContaining('Confidential app credential'), findsNothing);

      expect(find.byKey(const Key('oauth_sign_in')), findsOneWidget);
      expect(find.byKey(const Key('oauth_sign_out')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_secrets_notice')), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
