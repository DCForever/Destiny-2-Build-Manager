import 'dart:io';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import 'builds_mock/builds_mock_controller.dart';
import 'builds_mock/builds_mock_page.dart';
import 'catalog/catalog_page.dart';
import 'fill_in/fill_in_cache_loader.dart';
import 'host_bootstrap.dart';
import 'new_ui/shell/new_ui_shell.dart';
import 'sets/sets_library_page.dart';
import 'settings/bulk_fill_in_enabled_controller.dart';
import 'settings/settings_page.dart';
import 'theme/flap_theme.dart';

/// Root Flutter app for the Windows host.
///
/// **UX rebuild shell:** Catalog + **Sets** (Armor MVP implement) + Builds
/// (Warlock matrix list) + Settings. In-game Loadouts shell retired; Build /
/// Synergy return via the area UX redesign loop.
/// Appearance: **Neutral stage** light (default) + **Neutral charcoal** dark.
class Destiny2WindowsApp extends StatefulWidget {
  const Destiny2WindowsApp({
    super.key,
    required this.services,
    this.warlockMatrixPath,
    this.buildsController,
    this.gapReportsByBuildId,
    this.fillInCacheLoader,
    this.fillInRandomSeed,
  });

  final AppServices services;

  /// Test inject: when non-null, used as the matrix path (skips saved/env).
  /// Production leaves this null so Settings saved path → env → none applies.
  final String? warlockMatrixPath;

  /// Test inject: Builds controller (skips matrix load). Production leaves null.
  final BuildsMockController? buildsController;

  /// Test inject: per-build Gap reports for New UI Gap tab. Production null.
  final Map<String, BuildGapReport>? gapReportsByBuildId;

  /// Test inject: Fill In cache loader. Production leaves null.
  final FillInCacheLoader? fillInCacheLoader;

  /// Test inject: Fill In RNG seed. Production leaves null (legacy fresh
  /// Random; drawer still uses seed `?? 0`).
  final int? fillInRandomSeed;

  /// Primary nav labels (product order subset until full shell returns).
  static const List<String> navLabels = [
    'Catalog',
    'Sets',
    'Builds',
    'Settings',
  ];

  static const int catalogNavIndex = 0;
  static const int setsNavIndex = 1;
  static const int buildsMockNavIndex = 2;
  static const int settingsNavIndex = 3;

  @override
  State<Destiny2WindowsApp> createState() => _Destiny2WindowsAppState();
}

class _Destiny2WindowsAppState extends State<Destiny2WindowsApp> {
  int _index = Destiny2WindowsApp.catalogNavIndex;
  ThemeMode _themeMode = ThemeMode.light;
  final GlobalKey _pageStackKey = GlobalKey();
  late final ThemeData _lightTheme;
  late final ThemeData _darkTheme;

  /// Bumped when Catalog is re-selected so IndexedStack reloads after Settings sync.
  int _catalogReloadToken = 0;

  /// Gap "Find in Catalog" free-text seed (null = clear / normal Catalog visit).
  String? _catalogSeedQuery;

  /// Bumped whenever [_catalogSeedQuery] should be applied to the alive Catalog.
  int _catalogSeedQueryToken = 0;

  /// Bumped when the Warlock matrix path is saved so Builds remounts.
  int _matrixReloadToken = 0;

  /// Bumped when auto-backups are deleted in Settings so Builds reloads.
  int _autoBackupRevision = 0;

  /// Path from `{StorageRoot}/settings/warlock_matrix_path.txt`, if any.
  String? _savedMatrixPath;

  /// False until the async preference read finishes (or test inject skips it).
  bool _savedMatrixPathResolved = false;

  /// Bulk Fill In Settings gate (default OFF).
  late final BulkFillInEnabledController _bulkFillInEnabled;

  @override
  void initState() {
    super.initState();
    _lightTheme = buildFlapTheme(brightness: Brightness.light);
    _darkTheme = buildFlapTheme(brightness: Brightness.dark);
    _bulkFillInEnabled = BulkFillInEnabledController(
      storageRoot: widget.services.storageRoot,
    );
    _bulkFillInEnabled.addListener(_onBulkFillInEnabled);
    if (widget.warlockMatrixPath != null) {
      // Test inject: skip saved-file wait; Builds loads the override immediately.
      _savedMatrixPathResolved = true;
    } else {
      _loadSavedMatrixPath();
    }
  }

  void _onBulkFillInEnabled() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _bulkFillInEnabled.removeListener(_onBulkFillInEnabled);
    _bulkFillInEnabled.dispose();
    super.dispose();
  }

  Future<void> _loadSavedMatrixPath() async {
    try {
      final saved = await WarlockMatrixPathSetting(
        root: widget.services.storageRoot,
      ).load();
      if (!mounted) return;
      setState(() {
        _savedMatrixPath = saved;
        _savedMatrixPathResolved = true;
      });
    } catch (_) {
      // Prefer env / none when the preference file is unreadable.
      if (!mounted) return;
      setState(() {
        _savedMatrixPath = null;
        _savedMatrixPathResolved = true;
      });
    }
  }

  void _onMatrixPathSaved(String? path) {
    setState(() {
      _savedMatrixPath = path;
      _savedMatrixPathResolved = true;
      _matrixReloadToken++;
    });
  }

  void _onDestinationSelected(int i) {
    setState(() {
      if (i == Destiny2WindowsApp.catalogNavIndex) {
        if (_index != Destiny2WindowsApp.catalogNavIndex) {
          _catalogReloadToken++;
        }
        // Normal Catalog visits must not keep a prior Gap set-name query.
        _catalogSeedQuery = null;
        _catalogSeedQueryToken++;
      }
      _index = i;
    });
  }

  /// Gap "Find in Catalog": open Catalog with [setBonusKey] in the search field.
  void _openCatalogWithSetQuery(String setBonusKey) {
    final q = setBonusKey.trim();
    setState(() {
      _catalogSeedQuery = q.isEmpty ? null : q;
      _catalogSeedQueryToken++;
      if (_index != Destiny2WindowsApp.catalogNavIndex) {
        _catalogReloadToken++;
      }
      _index = Destiny2WindowsApp.catalogNavIndex;
    });
  }

  /// Precedence: test inject → saved Settings path → WARLOCK_MATRIX_PATH → none.
  String? get _matrixPath => resolveWarlockMatrixPath(
        testInject: widget.warlockMatrixPath,
        savedSetting: _savedMatrixPath,
        environment: Platform.environment,
      );

  Widget _pageStack() {
    return IndexedStack(
      key: _pageStackKey,
      index: _index,
      children: [
        CatalogPage(
          key: const Key('catalog_page'),
          services: widget.services,
          reloadToken: _catalogReloadToken,
          seedQuery: _catalogSeedQuery,
          seedQueryToken: _catalogSeedQueryToken,
          onOpenSettings: () => _onDestinationSelected(
            Destiny2WindowsApp.settingsNavIndex,
          ),
        ),
        SetsLibraryPage(
          key: const Key('sets_library_page'),
          services: widget.services,
          isActive: _index == Destiny2WindowsApp.setsNavIndex,
        ),
        KeyedSubtree(
          key: ValueKey<String>(
            'builds_mock_matrix_$_matrixReloadToken',
          ),
          child: BuildsMockPage(
            key: const Key('builds_mock_page_host'),
            controller: widget.buildsController,
            storageRoot: widget.services.storageRoot,
            warlockMatrixPath: _matrixPath,
            matrixPathSettingResolved: _savedMatrixPathResolved,
            services: widget.services,
            fillInCacheLoader: widget.fillInCacheLoader,
            fillInRandomSeed: widget.fillInRandomSeed,
            gapReportsByBuildId: widget.gapReportsByBuildId,
            bulkFillInEnabled: _bulkFillInEnabled.enabled,
            isActive: _index == Destiny2WindowsApp.buildsMockNavIndex,
            autoBackupRevision: _autoBackupRevision,
            onOpenCatalog: _openCatalogWithSetQuery,
          ),
        ),
        SettingsPage(
          key: const Key('settings_page'),
          services: widget.services,
          isActive: _index == Destiny2WindowsApp.settingsNavIndex,
          themeMode: _themeMode,
          onThemeModeChanged: (m) => setState(() => _themeMode = m),
          onWarlockMatrixPathSaved: _onMatrixPathSaved,
          bulkFillInEnabledController: _bulkFillInEnabled,
          onBulkFillInEnabledChanged: (_) {
            if (mounted) setState(() {});
          },
          onAutoBackupsDeleted: () {
            if (mounted) setState(() => _autoBackupRevision++);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Destiny 2 Build Creator',
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: _themeMode,
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: NeonShellBackground(
          child: NewUiShell(
            selectedIndex: _index,
            onDestinationSelected: _onDestinationSelected,
            child: _pageStack(),
          ),
        ),
      ),
    );
  }
}
