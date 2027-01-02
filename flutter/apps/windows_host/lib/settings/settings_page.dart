import 'dart:async' show unawaited;
import 'dart:io' show Platform;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../host_bootstrap.dart';
import '../new_ui/settings/new_ui_auto_backup_cleanup_page.dart';
import '../new_ui/settings/new_ui_settings_page.dart';
import '../new_ui/apply/character_backups_db_import.dart';
import 'bulk_fill_in_enabled_controller.dart';
import 'dim_csv_import_controller.dart';
import 'inventory_sync_controller.dart';
import 'legacy_db_import_controller.dart';
import 'open_file_path_picker.dart';
import 'warlock_matrix_path_controller.dart';

/// Settings: account (OAuth) + inventory sync + DIM CSV / legacy DB import +
/// Warlock matrix path + Bulk Fill In gate + manifest (DART-019/023/025/048).
/// New UI is the only Settings chrome (no preview toggle).
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.services,
    this.legacyImportController,
    this.dimArmorImportController,
    this.dimWeaponsImportController,
    this.warlockMatrixPathController,
    this.bulkFillInEnabledController,
    this.onWarlockMatrixPathSaved,
    this.onBulkFillInEnabledChanged,
    this.themeMode = ThemeMode.light,
    this.onThemeModeChanged,
    this.openFilePicker,
    this.environment,
    this.isActive = true,
  });

  final AppServices services;

  /// Injectable open-file picker (tests). Defaults to [defaultOpenFilePathPicker].
  final OpenFilePathPicker? openFilePicker;

  /// Optional process environment override (defaults to [Platform.environment]).
  final Map<String, String>? environment;

  /// Optional injectable importer controller (tests).
  final LegacyDbImportController? legacyImportController;

  /// Optional injectable DIM Armor CSV import controller (tests).
  final DimCsvImportController? dimArmorImportController;

  /// Optional injectable DIM Weapons CSV import controller (tests).
  final DimCsvImportController? dimWeaponsImportController;

  /// Optional injectable Warlock matrix path controller (tests).
  final WarlockMatrixPathController? warlockMatrixPathController;

  /// Optional injectable Bulk Fill In gate controller (tests).
  final BulkFillInEnabledController? bulkFillInEnabledController;

  /// Invoked after a successful matrix path Save (null when cleared).
  final ValueChanged<String?>? onWarlockMatrixPathSaved;

  /// Invoked after the Bulk Fill In Settings toggle changes.
  final ValueChanged<bool>? onBulkFillInEnabledChanged;

  /// Appearance preference (Cold Graphite dark / Paper Ledger light).
  final ThemeMode themeMode;

  /// When non-null, appearance controls cycle light/dark.
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  /// Defers manifest-status IO while this page is offstage in the host stack.
  final bool isActive;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  ManifestStatus? _status;
  Object? _error;
  bool _loading = true;
  bool _refreshing = false;
  Object? _refreshError;
  String? _refreshMessage;
  late final LegacyDbImportController _legacyImport;
  late final DimCsvImportController _dimArmorImport;
  late final DimCsvImportController _dimWeaponsImport;
  late final WarlockMatrixPathController _matrixPath;
  late final BulkFillInEnabledController _bulkFillIn;
  var _ownsLegacyImport = false;
  var _ownsDimArmorImport = false;
  var _ownsDimWeaponsImport = false;
  var _ownsMatrixPath = false;
  var _ownsBulkFillIn = false;
  var _activated = false;

  @override
  void initState() {
    super.initState();
    if (widget.legacyImportController != null) {
      _legacyImport = widget.legacyImportController!;
    } else {
      _legacyImport = LegacyDbImportController(
        storageRoot: widget.services.storageRoot,
      );
      _ownsLegacyImport = true;
    }
    if (widget.dimArmorImportController != null) {
      _dimArmorImport = widget.dimArmorImportController!;
    } else {
      _dimArmorImport = DimCsvImportController.armor(
        storageRoot: widget.services.storageRoot,
      );
      _ownsDimArmorImport = true;
    }
    if (widget.dimWeaponsImportController != null) {
      _dimWeaponsImport = widget.dimWeaponsImportController!;
    } else {
      _dimWeaponsImport = DimCsvImportController.weapons(
        storageRoot: widget.services.storageRoot,
      );
      _ownsDimWeaponsImport = true;
    }
    if (widget.warlockMatrixPathController != null) {
      _matrixPath = widget.warlockMatrixPathController!;
    } else {
      _matrixPath = WarlockMatrixPathController(
        storageRoot: widget.services.storageRoot,
        environment: widget.environment ?? Platform.environment,
      );
      _ownsMatrixPath = true;
    }
    if (widget.bulkFillInEnabledController != null) {
      _bulkFillIn = widget.bulkFillInEnabledController!;
    } else {
      _bulkFillIn = BulkFillInEnabledController(
        storageRoot: widget.services.storageRoot,
      );
      _ownsBulkFillIn = true;
    }
    _bulkFillIn.addListener(_onGateChanged);
    _matrixPath.addListener(_onGateChanged);
    _dimArmorImport.addListener(_onGateChanged);
    _dimWeaponsImport.addListener(_onGateChanged);
    _legacyImport.addListener(_onGateChanged);
    widget.services.inventorySync.addListener(_onGateChanged);
    if (widget.isActive) _activate();
  }

  void _activate() {
    if (_activated) return;
    _activated = true;
    _loadStatus();
    unawaited(_matrixPath.load());
    unawaited(_dimArmorImport.loadCachedStatus());
    unawaited(_dimWeaponsImport.loadCachedStatus());
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _activate();
    }
  }

  /// Rebuild after gate/sync/matrix changes without marking dirty mid-build
  /// (IndexedStack keeps Settings alive beside Catalog).
  void _onGateChanged() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.services.inventorySync.removeListener(_onGateChanged);
    _legacyImport.removeListener(_onGateChanged);
    _dimWeaponsImport.removeListener(_onGateChanged);
    _dimArmorImport.removeListener(_onGateChanged);
    _matrixPath.removeListener(_onGateChanged);
    _bulkFillIn.removeListener(_onGateChanged);
    if (_ownsLegacyImport) {
      _legacyImport.dispose();
    }
    if (_ownsDimArmorImport) {
      _dimArmorImport.dispose();
    }
    if (_ownsDimWeaponsImport) {
      _dimWeaponsImport.dispose();
    }
    if (_ownsMatrixPath) {
      _matrixPath.dispose();
    }
    if (_ownsBulkFillIn) {
      _bulkFillIn.dispose();
    }
    super.dispose();
  }

  Future<void> _loadStatus() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await widget.services.manifestRefresh.status();
      if (!mounted) return;
      setState(() {
        _status = status;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// Download/partial update + rebuild entity stores (DART-018). Inventory sync
  /// alone cannot populate entity definitions (GAP-INV-06).
  Future<void> _refreshManifest() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshError = null;
      _refreshMessage = null;
    });
    try {
      final status = await widget.services.manifestRefresh.refresh();
      if (!mounted) return;

      var message = 'Manifest refreshed.';
      if (widget.services.inventorySync.isSignedIn) {
        await widget.services.inventorySync.syncNow();
        if (!mounted) return;
        final syncError = widget.services.inventorySync.errorMessage;
        if (syncError != null &&
            widget.services.inventorySync.phase == InventorySyncPhase.error) {
          message =
              'Manifest refreshed. Inventory sync failed: $syncError';
        } else {
          final count = widget.services.inventorySync.itemCount;
          message = count == null
              ? 'Manifest refreshed. Inventory synced.'
              : 'Manifest refreshed. Inventory synced ($count items).';
        }
      }

      if (!mounted) return;
      setState(() {
        _status = status;
        _loading = false;
        _error = null;
        _refreshing = false;
        _refreshMessage = message;
      });

      // Warm OfflineCatalog for Catalog's next loadBase (tab select reloads too).
      try {
        await widget.services.offlineCatalog.loadBase(force: true);
      } catch (_) {
        // Non-fatal: Catalog retries on next visit / reloadToken.
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _refreshError = e;
        _refreshing = false;
      });
    }
  }

  OpenFilePathPicker get _pickFile =>
      widget.openFilePicker ?? defaultOpenFilePathPicker;

  /// Same browse + Save path as [WarlockMatrixPathCard].
  Future<void> _changeMatrixFile() async {
    final path = await _pickFile(
      extensions: const <String>['json'],
      label: 'JSON',
    );
    if (path == null || !mounted) return;
    _matrixPath.setPathField(path);
    await _matrixPath.save(onSaved: widget.onWarlockMatrixPathSaved);
  }

  /// Same browse + Import path as [DimCsvImportCard] (armor).
  Future<void> _importDimArmorCsv() async {
    final path = await _pickFile(
      extensions: const <String>['csv'],
      label: 'CSV',
    );
    if (path == null || !mounted) return;
    _dimArmorImport.setSourcePath(path);
    await _dimArmorImport.importFromPath();
  }

  /// Same browse + Import path as [DimCsvImportCard] (weapons).
  Future<void> _importDimWeaponsCsv() async {
    final path = await _pickFile(
      extensions: const <String>['csv'],
      label: 'CSV',
    );
    if (path == null || !mounted) return;
    _dimWeaponsImport.setSourcePath(path);
    await _dimWeaponsImport.importFromPath();
  }

  /// Same browse + dry-run/apply entry as [LegacyDbImportCard] (path fill).
  Future<void> _importLegacyDb() async {
    final path = await _pickFile(
      extensions: const <String>['db'],
      label: 'SQLite DB',
    );
    if (path == null || !mounted) return;
    _legacyImport.setSourcePath(path);
    await _legacyImport.dryRun();
  }

  @override
  Widget build(BuildContext context) {
    final sync = widget.services.inventorySync;
    return NewUiSettingsPage(
      session: widget.services.oauthSession,
      inventorySignedIn: sync.isSignedIn,
      inventoryLastSyncLabel: formatLastSyncLabel(
        lastFullSyncAt: sync.lastFullSyncAt,
      ),
      inventorySyncing: sync.isSyncing,
      onSyncInventory: () {
        sync.syncNow();
      },
      matrixPathLabel: _matrixPath.pathField,
      matrixStatus: _matrixPath.displayStatus,
      onChangeMatrixFile: () {
        _changeMatrixFile();
      },
      dimArmorStatus: _dimArmorImport.displayStatus,
      dimWeaponsStatus: _dimWeaponsImport.displayStatus,
      onImportDimArmorCsv: () {
        _importDimArmorCsv();
      },
      onImportDimWeaponsCsv: () {
        _importDimWeaponsCsv();
      },
      onImportLegacyDb: () {
        _importLegacyDb();
      },
      legacyImport: _legacyImport,
      onApplyLegacyDb: () {
        _legacyImport.apply();
      },
      bulkFillIn: _bulkFillIn,
      onBulkFillInChanged: (value) {
        widget.onBulkFillInEnabledChanged?.call(value);
      },
      themeMode: widget.themeMode,
      onThemeModeChanged: widget.onThemeModeChanged ?? (_) {},
      manifestStatus: _status,
      manifestLoading: _loading,
      manifestRefreshing: _refreshing,
      manifestError: _refreshError ?? _error,
      manifestMessage: _refreshMessage,
      onRefreshManifest: _refreshManifest,
      onOpenAutoBackupCleanup: () {
        _openAutoBackupCleanup();
      },
      autoBackupAttentionMessage: _autoBackupAttention,
      autoBackupBannerEnabled: _autoBackupBannerEnabled,
      onAutoBackupBannerEnabledChanged: (value) {
        _setAutoBackupBannerEnabled(value);
      },
    );
  }

  String? _autoBackupAttention;
  bool _autoBackupBannerEnabled = true;
  var _autoBackupMetaLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_autoBackupMetaLoaded) {
      _autoBackupMetaLoaded = true;
      _loadAutoBackupSettingsMeta();
    }
  }

  Future<void> _loadAutoBackupSettingsMeta() async {
    final db = widget.services.db;
    final attention = await getCharacterBackupsImportAttention(db);
    final bannerOn = await isAutoBackupCleanupBannerEnabled(db);
    if (!mounted) return;
    setState(() {
      _autoBackupAttention = attention;
      _autoBackupBannerEnabled = bannerOn;
    });
  }

  Future<void> _setAutoBackupBannerEnabled(bool value) async {
    await setAutoBackupCleanupBannerEnabled(widget.services.db, value);
    if (!mounted) return;
    setState(() => _autoBackupBannerEnabled = value);
  }

  Future<void> _openAutoBackupCleanup() async {
    final db = widget.services.db;
    final userId = await resolveAutoBackupUserId(db);
    final attention = await getCharacterBackupsImportAttention(db);
    final bannerOn = await isAutoBackupCleanupBannerEnabled(db);
    if (!mounted) return;
    setState(() {
      _autoBackupAttention = attention;
      _autoBackupBannerEnabled = bannerOn;
    });
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NewUiAutoBackupCleanupPage(
          db: db,
          userId: userId,
          attentionMessage: attention,
          bannerEnabled: bannerOn,
          onBannerEnabledChanged: (v) {
            if (mounted) setState(() => _autoBackupBannerEnabled = v);
          },
        ),
      ),
    );
    if (!mounted) return;
    final refreshed = await getCharacterBackupsImportAttention(db);
    final bannerAfter = await isAutoBackupCleanupBannerEnabled(db);
    if (!mounted) return;
    setState(() {
      _autoBackupAttention = refreshed;
      _autoBackupBannerEnabled = bannerAfter;
    });
  }
}
