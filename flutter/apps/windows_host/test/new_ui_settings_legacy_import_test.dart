/// Follow-up #3: new Settings shows dry-run plan; Apply only when canApply.
library;

import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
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
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

class _MemBulk implements BulkFillInEnabledSettingStore {
  bool? value = false;
  @override
  String get settingPath => 'memory://bulk';
  @override
  Future<bool> load() async => value ?? false;
  @override
  Future<void> save(bool enabled) async => value = enabled;
}

void _seedLegacy(String path) {
  final db = sqlite3.open(path);
  try {
    db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bungie_membership_id TEXT NOT NULL UNIQUE,
        membership_type INTEGER NOT NULL,
        display_name TEXT NOT NULL DEFAULT '',
        last_sync_at TEXT
      );
    ''');
    db.execute('''
      CREATE TABLE builds (
        id TEXT PRIMARY KEY,
        user_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        class_name TEXT NOT NULL,
        subclass TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
    ''');
    db.execute(
      "INSERT INTO users (bungie_membership_id, membership_type) VALUES ('m1', 3)",
    );
    db.execute(
      "INSERT INTO builds (id, user_id, name, class_name, subclass, created_at, updated_at) "
      "VALUES ('b1', 1, 'B', 'Titan', 'Solar', 't', 't')",
    );
  } finally {
    db.close();
  }
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  required LegacyDbImportController legacy,
  required BulkFillInEnabledController bulk,
  VoidCallback? onApply,
}) async {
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
  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  await tester.binding.setSurfaceSize(const Size(1440, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));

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
          onApplyLegacyDb: onApply ?? () {},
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
}

FilledButton _applyButton(WidgetTester tester) {
  return tester.widget<FilledButton>(
    find.byKey(const Key('legacy_db_import_apply')),
  );
}

void _expectApplyCallbackEnabled(WidgetTester tester) {
  expect(_applyButton(tester).onPressed == null, isFalse);
}

void _expectNotApplied(LegacyDbImportController legacy) {
  expect(legacy.phase, isNot(LegacyDbImportPhase.applied));
}

void _expectCanApply(LegacyDbImportController legacy) {
  expect(legacy.canApply, isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late StorageRoot root;
  late LegacyDbImportController legacy;
  late BulkFillInEnabledController bulk;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('new_ui_legacy_');
    root = StorageRoot(basePath: temp.path);
    await root.ensureLayout();
    legacy = LegacyDbImportController(storageRoot: root);
    bulk = BulkFillInEnabledController(
      storageRoot: root,
      store: _MemBulk(),
    );
  });

  tearDown(() async {
    legacy.dispose();
    bulk.dispose();
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  });

  testWidgets(
    'new Settings dry-run alone does not apply; Apply unavailable until canApply',
    (tester) async {
      final source = p.join(temp.path, 'legacy.db');
      _seedLegacy(source);

      var applyCalls = 0;
      await _pumpSettings(
        tester,
        legacy: legacy,
        bulk: bulk,
        onApply: () {
          applyCalls++;
        },
      );

      // Before dry-run: no plan, no Apply button.
      expect(find.byKey(const Key('legacy_db_import_plan_summary')), findsNothing);
      expect(find.byKey(const Key('legacy_db_import_apply')), findsNothing);
      expect(legacy.phase, LegacyDbImportPhase.idle);
      expect(applyCalls, 0);

      // Dry-run only (same as Import legacy DB after picker) — never auto-apply.
      legacy.setSourcePath(source);
      await tester.runAsync(legacy.dryRun);
      await tester.pump();

      expect(legacy.phase, LegacyDbImportPhase.dryRunReady);
      _expectCanApply(legacy);
      expect(find.byKey(const Key('legacy_db_import_plan_summary')), findsOneWidget);
      expect(find.byKey(const Key('legacy_db_import_apply')), findsOneWidget);
      // Negative: dry-run must not invoke Apply or mark applied.
      expect(applyCalls, 0);
      _expectNotApplied(legacy);
      expect(legacy.result, isNull);
      _expectApplyCallbackEnabled(tester);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );

  testWidgets(
    'new Settings Apply stays disabled until confirm when target exists',
    (tester) async {
      final source = p.join(temp.path, 'legacy_target.db');
      _seedLegacy(source);

      // Existing platform DB (same shape as controller unit test).
      final existing = AppDatabase.file(root.appDbPath);
      await existing.customSelect('SELECT 1').get();
      await existing.close();

      await _pumpSettings(
        tester,
        legacy: legacy,
        bulk: bulk,
      );

      legacy.setSourcePath(source);
      await tester.runAsync(legacy.dryRun);
      await tester.pump();

      expect(legacy.hasSuccessfulDryRun, isTrue);
      expect(legacy.canApply, isFalse);
      expect(find.byKey(const Key('legacy_db_import_confirm')), findsOneWidget);
      // Negative: Apply callback stays null until canApply (confirm).
      expect(_applyButton(tester).onPressed, isNull);
      _expectNotApplied(legacy);

      legacy.setConfirmReplace(true);
      await tester.pump();
      // After confirm, canApply flips and the Apply button enables.
      expect(legacy.confirmReplace, isTrue);
      _expectCanApply(legacy);
      _expectApplyCallbackEnabled(tester);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );

  testWidgets(
    'new Settings shows DIM and matrix status text after imports (negative empty)',
    (tester) async {
      await _pumpSettings(
        tester,
        legacy: legacy,
        bulk: bulk,
      );
      expect(find.byKey(const Key('new_ui_dim_armor_status')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_dim_weapons_status')), findsOneWidget);
      expect(find.byKey(const Key('new_ui_matrix_status')), findsOneWidget);
      expect(find.textContaining('DIM armor:'), findsOneWidget);
      expect(find.textContaining('DIM weapons:'), findsOneWidget);
      // Negative: status lines must not be blank placeholders only.
      expect(find.text('DIM armor: '), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
