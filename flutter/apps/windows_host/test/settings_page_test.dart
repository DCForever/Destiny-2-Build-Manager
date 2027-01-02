import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:destiny2_windows_host/host_bootstrap.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/settings/dim_csv_import_controller.dart';
import 'package:destiny2_windows_host/settings/inventory_sync_controller.dart';
import 'package:destiny2_windows_host/settings/settings_page.dart';
import 'package:destiny2_windows_host/settings/warlock_matrix_path_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'test_material_theme.dart';

import 'inventory_sync_test_fakes.dart';

class _FakeRefresh implements ManifestRefreshApi {
  _FakeRefresh(
    this._status, {
    this.throwOnStatus = false,
    this.throwOnRefresh = false,
    this.refreshDelay = Duration.zero,
  });

  ManifestStatus _status;
  final bool throwOnStatus;
  final bool throwOnRefresh;
  final Duration refreshDelay;
  int refreshCalls = 0;

  void setStatus(ManifestStatus status) => _status = status;

  @override
  Future<bool> isStale() async => _status.isStale;

  @override
  Future<ManifestStatus> refresh({
    bool forceFullDownload = false,
    bool rebuildInIsolate = true,
  }) async {
    refreshCalls += 1;
    if (refreshDelay > Duration.zero) {
      await Future<void>.delayed(refreshDelay);
    }
    if (throwOnRefresh) {
      throw StateError('refresh failed');
    }
    return _status;
  }

  @override
  Future<ManifestStatus> status() async {
    if (throwOnStatus) {
      throw StateError('status failed');
    }
    return _status;
  }
}

/// Drain microtasks + frames without waiting on infinite animations.
Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _drainFontCallbacks(WidgetTester tester) async {
  await GoogleFonts.pendingFonts();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

ThemeData _settingsTheme({Brightness brightness = Brightness.light}) {
  final base = brightness == Brightness.light
      ? testMaterialTheme()
      : buildFlapTheme(brightness: Brightness.dark)
          .copyWith(splashFactory: NoSplash.splashFactory);
  final flap = base.extension<FlapPalette>();
  final tokens =
      brightness == Brightness.dark ? NewUiTokens.dark : NewUiTokens.light;
  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[
      if (flap != null) flap,
      tokens,
    ],
  );
}

WindowsOAuthSession _emptySession() {
  return WindowsOAuthSession(
    clientId: 'test-client',
    redirectUri: kDefaultWindowsRedirectUri,
    tokenStore: MemoryTokenStore(),
    oauthClient: BungieOAuthClient(
      clientId: 'test-client',
      redirectUri: kDefaultWindowsRedirectUri,
      transport: (_) async => throw StateError('unused'),
    ),
    browserLauncher: FakeBrowserLauncher(),
  );
}

/// Fake DIM CSV controllers so Settings widget tests avoid dart:io on mount.
DimCsvImportController _fakeDimArmor() {
  return DimCsvImportController.forTest(
    kind: DimCsvImportKind.armor,
    cachePath: 'fill_in/dim_armor_inventory.csv',
    loadCache: () async => (count: null, error: 'no cached'),
    importFromPath: (_) async => (count: null, error: 'unused'),
  );
}

DimCsvImportController _fakeDimWeapons() {
  return DimCsvImportController.forTest(
    kind: DimCsvImportKind.weapons,
    cachePath: 'fill_in/dim_weapons_inventory.csv',
    loadCache: () async => (count: null, error: 'no cached'),
    importFromPath: (_) async => (count: null, error: 'unused'),
  );
}

WarlockMatrixPathController _fakeMatrixPath(AppServices services) {
  return WarlockMatrixPathController(
    storageRoot: services.storageRoot,
    environment: const {},
    setting: _MemoryMatrixPathSetting(),
  );
}

class _MemoryMatrixPathSetting implements WarlockMatrixPathSettingStore {
  String? _value;

  @override
  String get settingPath => 'memory://warlock_matrix_path.txt';

  @override
  Future<String?> load() async => _value;

  @override
  Future<void> save(String path) async {
    final trimmed = path.trim();
    _value = trimmed.isEmpty ? null : trimmed;
  }
}

Widget _settingsUnderTest(AppServices services) {
  final armor = _fakeDimArmor();
  final weapons = _fakeDimWeapons();
  final matrix = _fakeMatrixPath(services);
  addTearDown(armor.dispose);
  addTearDown(weapons.dispose);
  addTearDown(matrix.dispose);
  return SettingsPage(
    services: services,
    dimArmorImportController: armor,
    dimWeaponsImportController: weapons,
    warlockMatrixPathController: matrix,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late Directory tempDir;
  late AppServices services;
  late _FakeRefresh refresh;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dart023_settings_');
    final root = StorageRoot(basePath: tempDir.path);
    await root.ensureLayout();
    refresh = _FakeRefresh(
      const ManifestStatus(
        cachedVersion: 'v1',
        remoteVersion: 'v2',
        isStale: true,
        entityCache: EntityCacheMeta(
          manifestVersion: 'v1',
          builtAt: '2026-01-01T00:00:00.000Z',
          counts: {'weapons': 3, 'mods': 2},
        ),
      ),
    );
    final session = _emptySession();
    await session.restore();
    services = await HostBootstrap.open(
      storageRoot: root,
      database: AppDatabase.memory(),
      manifestRefresh: refresh,
      clientId: 'test-client',
      tokenStore: MemoryTokenStore(),
      browserLauncher: FakeBrowserLauncher(),
      oauthClient: BungieOAuthClient(
        clientId: 'test-client',
        redirectUri: kDefaultWindowsRedirectUri,
        transport: (_) async => throw StateError('unused'),
      ),
      profileClient: FakeProfileClient(),
    );
  });

  tearDown(() async {
    await services.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('shows New UI Settings chrome (account, features, manifest)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: _settingsUnderTest(services),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_settings_page')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_account_panel')), findsOneWidget);
    expect(find.byKey(const Key('oauth_sign_in')), findsOneWidget);
    expect(find.byKey(const Key('oauth_sign_out')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_secrets_notice')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_features_card')), findsOneWidget);
    expect(find.byKey(const Key('settings_bulk_fill_in_toggle')), findsOneWidget);
    expect(find.text('Bulk Fill In'), findsOneWidget);
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    expect(find.text('New UI (preview)'), findsNothing);
    expect(find.byKey(const Key('new_ui_inventory_card')), findsOneWidget);
    expect(find.byKey(const Key('inventory_last_sync')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_dim_armor_status')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_dim_weapons_status')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_matrix_card')), findsOneWidget);
    expect(find.byKey(const Key('warlock_matrix_path_field')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_matrix_status')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_appearance_card')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_appearance_System')), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_appearance_Neutral charcoal')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('new_ui_appearance_Neutral stage')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('new_ui_manifest_card')), findsOneWidget);
    expect(find.byKey(const Key('manifest_cached_version')), findsOneWidget);
    expect(find.textContaining('Version: v1'), findsOneWidget);
    expect(find.textContaining('Entity cache: Built'), findsOneWidget);
    expect(find.textContaining('armor sets'), findsOneWidget);
    expect(find.byKey(const Key('refresh_manifest')), findsOneWidget);
    // Legacy Settings keys stay gone.
    expect(find.byKey(const Key('oauth_account_card')), findsNothing);
    expect(find.byKey(const Key('inventory_sync_card')), findsNothing);
    expect(find.byKey(const Key('inventory_sync_signed_out')), findsNothing);
    expect(find.byKey(const Key('settings_warlock_matrix_path_card')), findsNothing);
    expect(find.byKey(const Key('settings_dim_armor_csv_import_card')), findsNothing);
    expect(find.byKey(const Key('settings_dim_weapons_csv_import_card')), findsNothing);
    expect(find.byKey(const Key('manifest_status_card')), findsNothing);
    expect(find.byKey(const Key('cached_version')), findsNothing);
    expect(find.byKey(const Key('manifest_readiness_badge')), findsNothing);
    expect(find.byKey(const Key('entity_cache')), findsNothing);
    expect(find.byKey(const Key('entity_cache_empty_warning')), findsNothing);
    expect(find.byKey(const Key('reload_status')), findsNothing);
    await _drainFontCallbacks(tester);
  });

  testWidgets('missing cached version shows em dash without crash',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    refresh.setStatus(
      const ManifestStatus(
        cachedVersion: null,
        remoteVersion: null,
        isStale: true,
        entityCache: null,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: _settingsUnderTest(services),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('new_ui_settings_page')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_manifest_card')), findsOneWidget);
    expect(find.byKey(const Key('manifest_cached_version')), findsOneWidget);
    expect(find.textContaining('Version: —'), findsOneWidget);
    expect(find.textContaining('Entity cache: Missing'), findsOneWidget);
    expect(find.byKey(const Key('settings_new_ui_toggle')), findsNothing);
    expect(find.byKey(const Key('manifest_status_card')), findsNothing);
    expect(find.byKey(const Key('entity_cache_empty_warning')), findsNothing);
    expect(find.byKey(const Key('manifest_readiness_badge')), findsNothing);
    expect(find.text('NOT DOWNLOADED'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('refresh_manifest')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('refresh_manifest')), findsOneWidget);
    await _drainFontCallbacks(tester);
  });

  testWidgets('Refresh manifest calls API and shows success message',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    refresh.setStatus(
      const ManifestStatus(
        cachedVersion: 'v2',
        remoteVersion: 'v2',
        isStale: false,
        entityCache: EntityCacheMeta(
          manifestVersion: 'v2',
          builtAt: '2026-01-02T00:00:00.000Z',
          counts: {'weapons': 10, 'mods': 4},
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: _settingsUnderTest(services),
      ),
    );
    await _pumpFrames(tester);

    await tester.scrollUntilVisible(
      find.byKey(const Key('refresh_manifest')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('refresh_manifest')));
    await _pumpFrames(tester);

    expect(refresh.refreshCalls, 1);
    await tester.scrollUntilVisible(
      find.byKey(const Key('manifest_refresh_message')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('manifest_refresh_message')), findsOneWidget);
    expect(find.textContaining('Manifest refreshed'), findsOneWidget);
    await _drainFontCallbacks(tester);
  });

  testWidgets('Refresh manifest surfaces refresh errors', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _emptySession();
    await session.restore();
    final profile = FakeProfileClient();
    final failRefresh = _FakeRefresh(
      const ManifestStatus(
        cachedVersion: null,
        remoteVersion: null,
        isStale: true,
        entityCache: null,
      ),
      throwOnRefresh: true,
    );
    final errServices = AppServices(
      storageRoot: services.storageRoot,
      db: services.db,
      manifestRefresh: failRefresh,
      offlineCatalog: OfflineCatalog(storageRoot: services.storageRoot),
      oauthSession: session,
      profileClient: profile,
      inventorySync: InventorySyncController(
        db: services.db,
        session: session,
        profileClient: profile,
      ),
      writeClient: createMockWriteClient(),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: _settingsUnderTest(errServices),
      ),
    );
    await _pumpFrames(tester);

    await tester.scrollUntilVisible(
      find.byKey(const Key('refresh_manifest')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('refresh_manifest')));
    await _pumpFrames(tester);

    expect(failRefresh.refreshCalls, 1);
    expect(find.textContaining('refresh failed'), findsOneWidget);
    await _drainFontCallbacks(tester);
  });

  testWidgets('status error surfaces message', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _emptySession();
    await session.restore();
    final profile = FakeProfileClient();
    final errServices = AppServices(
      storageRoot: services.storageRoot,
      db: services.db,
      manifestRefresh: _FakeRefresh(
        const ManifestStatus(
          cachedVersion: null,
          remoteVersion: null,
          isStale: true,
          entityCache: null,
        ),
        throwOnStatus: true,
      ),
      offlineCatalog: OfflineCatalog(storageRoot: services.storageRoot),
      oauthSession: session,
      profileClient: profile,
      inventorySync: InventorySyncController(
        db: services.db,
        session: session,
        profileClient: profile,
      ),
      writeClient: createMockWriteClient(),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: _settingsUnderTest(errServices),
      ),
    );
    await _pumpFrames(tester);

    expect(find.textContaining('status failed'), findsOneWidget);
    await _drainFontCallbacks(tester);
  });

  testWidgets(
      'AUDIT-20261231-BUG-42 loads saved Warlock matrix path and DIM CSV cache status on open',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final matrixFile = File('${tempDir.path}/warlock-matrix.json');
    await tester.runAsync(() async {
      await matrixFile.writeAsString('{"exotics":{}}');
      await WarlockMatrixPathSetting(root: services.storageRoot)
          .save(matrixFile.path);
    });

    var armorLoadCalls = 0;
    var weaponsLoadCalls = 0;
    final armor = DimCsvImportController.forTest(
      kind: DimCsvImportKind.armor,
      cachePath: 'fill_in/dim_armor_inventory.csv',
      loadCache: () async {
        armorLoadCalls += 1;
        return (count: 42, error: null);
      },
      importFromPath: (_) async => (count: null, error: 'unused'),
    );
    final weapons = DimCsvImportController.forTest(
      kind: DimCsvImportKind.weapons,
      cachePath: 'fill_in/dim_weapons_inventory.csv',
      loadCache: () async {
        weaponsLoadCalls += 1;
        return (count: 17, error: null);
      },
      importFromPath: (_) async => (count: null, error: 'unused'),
    );
    addTearDown(armor.dispose);
    addTearDown(weapons.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: SettingsPage(
          services: services,
          dimArmorImportController: armor,
          dimWeaponsImportController: weapons,
          environment: const <String, String>{},
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump();
    }
    await _pumpFrames(tester);

    expect(armorLoadCalls, 1);
    expect(weaponsLoadCalls, 1);
    expect(find.textContaining('Cached: 42 items'), findsOneWidget);
    expect(find.textContaining('Cached: 17 items'), findsOneWidget);
    expect(find.textContaining('warlock-matrix.json'), findsOneWidget);
    expect(find.textContaining('File found'), findsOneWidget);
    await _drainFontCallbacks(tester);
  });

  testWidgets(
      'AUDIT-20261231-BUG-42 wires environment into WarlockMatrixPathController',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final envMatrix = File('${tempDir.path}/env-warlock-matrix.json');
    await tester.runAsync(() async {
      await envMatrix.writeAsString('{"exotics":{}}');
    });

    final armor = _fakeDimArmor();
    final weapons = _fakeDimWeapons();
    addTearDown(armor.dispose);
    addTearDown(weapons.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: _settingsTheme(),
        home: SettingsPage(
          services: services,
          dimArmorImportController: armor,
          dimWeaponsImportController: weapons,
          environment: <String, String>{warlockMatrixPathEnv: envMatrix.path},
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump();
    }
    await _pumpFrames(tester);

    expect(find.textContaining('env-warlock-matrix.json'), findsOneWidget);
    expect(find.textContaining('File found'), findsOneWidget);
    await _drainFontCallbacks(tester);
  });
}
