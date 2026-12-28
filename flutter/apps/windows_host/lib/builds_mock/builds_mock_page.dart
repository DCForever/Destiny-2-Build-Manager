import 'dart:async';
import 'dart:math';

import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_ui_tokens/destiny2_ui_tokens.dart';
import 'package:flutter/material.dart';

import '../dim_loadouts/dim_loadout_details_panel.dart'
    show DimLoadoutsPanelStatus;
import '../fill_in/bulk_fill_in_engine.dart';
import '../fill_in/fill_in_apply_build.dart';
import '../fill_in/fill_in_cache_loader.dart';
import '../fill_in/fill_in_dialog.dart';
import '../fill_in/fill_in_plan_one.dart';
import '../fill_in/fill_in_saved_plan_card.dart';
import '../fill_in/fill_in_weapon_apply.dart';
import '../host_bootstrap.dart';
import '../optimize/builds_armor_pool_panel.dart';
import '../optimize/builds_optimize_apply.dart';
import '../optimize/builds_optimize_controller.dart';
import '../optimize/builds_optimize_results_panel.dart';
import '../optimize/builds_weapon_optimize_results_panel.dart';
import '../optimize/weapon_optimize_apply.dart';
import '../sets/armor_base_roll_provider.dart';
import '../sets/set_bonus_families.dart';
import 'apply_character_picker_dialog.dart';
import 'apply_sign_in_dialog.dart';
import 'bulk_fill_in_dialog.dart';
import 'bulk_optimize_dialog.dart';
import 'builds_gap_report_section.dart';
import 'builds_mock_apply.dart';
import 'builds_mock_build_id_links.dart';
import 'builds_mock_controller.dart';
import 'builds_mock_derived_name.dart';
import 'builds_mock_derived_title.dart';
import 'builds_mock_icon_paths.dart';
import 'builds_mock_loadout_card.dart';
import 'builds_mock_matrix.dart';
import 'builds_mock_matrix_loader.dart';
import 'builds_mock_models.dart';
import 'builds_mock_presentation.dart'
    hide placeDimMods, armorSlotWireFromModSlotCategory;
import 'builds_mock_page_place_mods.dart';
import 'builds_mock_stats_from_armor.dart';
import '../new_ui/apply/apply_backup_name.dart';
import '../new_ui/apply/apply_backup_prompt_dialog.dart';
import '../new_ui/apply/apply_log_store.dart';
import '../new_ui/apply/auto_backup_build.dart';
import '../new_ui/apply/character_backup_build_store.dart';
import '../new_ui/apply/character_backups_db_import.dart';
import '../new_ui/apply/db_character_backup_store.dart';
import '../new_ui/apply/saved_build_fingerprint.dart';
import '../new_ui/apply/shared_retryable_load.dart';
import '../new_ui/apply/worn_loadout.dart';
import '../new_ui/apply/worn_loadout_reader.dart';
import '../new_ui/builds/new_ui_auto_backup_cleanup_banner.dart';
import '../new_ui/builds/new_ui_builds_browse.dart';
import '../new_ui/builds/new_ui_builds_rail.dart';
import '../new_ui/builds/new_ui_builds_workspace.dart';
import '../new_ui/builds/new_ui_recent_applies_panel.dart';
import '../new_ui/detail/new_ui_build_detail_page.dart';
import '../new_ui/detail/new_ui_save_as_build_dialog.dart';
import '../new_ui/detail/new_ui_weapon_draft.dart';
import '../new_ui/detail/new_ui_weapons_tab.dart';
import '../new_ui/detail/new_ui_set_bonus_descriptions.dart';
import '../new_ui/detail/new_ui_set_bonus_perk_line.dart';
import '../new_ui/detail/subclass_plug_presentation.dart';
import '../new_ui/settings/new_ui_auto_backup_cleanup_page.dart';
import '../new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_db/destiny2_db.dart';
part 'builds_mock_page_rail.dart';
part 'builds_mock_page_detail.dart';
part 'builds_mock_page_build_detail.dart';

/// Flip to `true` when Re-optimize ships. While false the tab and its hint are
/// not rendered (Daniel 2026-12-05 12:11 PM PT: "Hide Re-optimize until it works.").
const bool kBuildsShowReoptimizeTab = false;

/// Builds list page — production feeds the Warlock matrix; tests inject a
/// controller with the synthetic fixture.
class BuildsMockPage extends StatefulWidget {
  const BuildsMockPage({
    super.key,
    this.controller,
    this.storageRoot,
    this.warlockMatrixPath,
    this.matrixPathSettingResolved = true,
    this.matrixMaxBytes = kCachedDimLoadoutsMaxBytes,
    this.services,
    this.applyPorts,
    this.fillInCacheLoader,
    this.optimizeController,
    this.bulkFillInEnabled = false,
    this.bulkFillInEnabledRecheck,
    this.gapReportsByBuildId,
    this.newUiEnabled = false,
    this.setBonusDescriptionsBySetAndPieces,
    this.onOpenCatalog,
    this.fillInRandomSeed,
    this.wornLoadoutReaderForTest,
    this.initialFillInPlansForTest,
    this.backupStoreFactoryForTest,
    this.applyLogStoreFactoryForTest,
    this.isActive = true,
  });

  /// Injectable for tests / widget previews. Page does not dispose it.
  final BuildsMockController? controller;

  /// When set, read-only load of `{StorageRoot}/dim_loadouts/dim-loadouts.json`.
  final StorageRoot? storageRoot;

  /// Test inject: overrides DIM Armor/Weapons cache load for Fill In.
  final FillInCacheLoader? fillInCacheLoader;

  /// Test inject: Fill In RNG seed. Production leaves null.
  ///
  /// Drawer preview/Apply always use [Random] `(seed ?? 0)` so they stay
  /// aligned. Legacy Fill In dialog gets that seed only when injected; when
  /// null it passes no Random (fresh re-roll, matching main).
  final int? fillInRandomSeed;

  /// Test inject: Builds Optimize controller (CSV pool + results).
  final BuildsOptimizeController? optimizeController;

  /// Settings gate for Bulk Fill In AppBar action (default OFF).
  final bool bulkFillInEnabled;

  /// Test inject: overrides the on-open Settings re-read for Bulk Fill In.
  ///
  /// Production reads `{StorageRoot}/settings/bulk_fill_in_enabled.txt`.
  final Future<bool> Function()? bulkFillInEnabledRecheck;

  /// Optional per-build gap reports (fixture / benchmark inject). Shown on
  /// build detail only when the report has gaps — no live Collections read.
  final Map<String, BuildGapReport>? gapReportsByBuildId;

  /// Path source: Settings saved path → `WARLOCK_MATRIX_PATH`.
  /// Ignored when [controller] is injected.
  final String? warlockMatrixPath;

  /// False while the host is still loading `{StorageRoot}/settings/…`.
  ///
  /// When false, the page stays on the matrix loading indicator instead of
  /// flashing "No matrix file path" before the saved preference arrives.
  /// Defaults to true so direct/test construction still fails closed on null.
  final bool matrixPathSettingResolved;

  /// Size cap for the matrix file read (same helper as DIM loadouts reader).
  final int matrixMaxBytes;

  /// Host services (oauth + write client) for Apply to character.
  final AppServices? services;

  /// Test inject: overrides [services] for Apply to character ports.
  final BuildsMockApplyPorts? applyPorts;

  /// New UI branch flag (product always passes true; false retained for PR2).
  /// When true, browse/rail use
  /// widgets under `lib/new_ui/builds/` (presentation only).
  final bool newUiEnabled;

  /// Test inject: catalog perk descriptions keyed by lowercased set name +
  /// `|` + pieces. Production loads the same map from
  /// [loadArmorSetBonusCatalogRecords]. Missing entries keep name-only cards.
  final Map<String, String>? setBonusDescriptionsBySetAndPieces;

  /// Existing host Catalog destination (Gap "Find in Catalog").
  final void Function(String setBonusKey)? onOpenCatalog;

  /// Test inject: overrides the live equipped-gear read for the New UI backup
  /// gate. Production leaves null and uses [readWornLoadout].
  final Future<WornLoadoutReadResult> Function({
    required BuildsMockApplyPorts ports,
    required BuildsMockApplyTarget target,
    required Map<int, String> nameByHash,
  })? wornLoadoutReaderForTest;

  /// Test inject: seed Fill In plans without waiting on disk IO.
  final Map<String, FillInSavedBuildPlan>? initialFillInPlansForTest;

  /// Test inject: backup store factory (in-memory for widget tests).
  final CharacterBackupStoreApi Function(StorageRoot root)?
      backupStoreFactoryForTest;

  /// Test inject: apply log store factory (in-memory for widget tests).
  final ApplyLogStoreApi Function(StorageRoot root)?
      applyLogStoreFactoryForTest;

  /// Defers matrix, CSV, DB, manifest, and network work until this page is shown.
  final bool isActive;

  @override
  State<BuildsMockPage> createState() => _BuildsMockPageState();
}

class _BuildsMockPageState extends State<BuildsMockPage> {
  late final BuildsMockController _controller;
  late final bool _ownsController;
  late final BuildsOptimizeController _optimize;
  late final bool _ownsOptimize;
  late final TextEditingController _search;
  late final ScrollController _buildsGridScroll;
  final BuildsMockEnrichmentCache _enrichmentCache = BuildsMockEnrichmentCache();
  final BuildsMockDerivedNameDuplicateIndexCache _derivedNameDupeCache =
      BuildsMockDerivedNameDuplicateIndexCache();
  Map<String, FillInSavedBuildPlan> _savedFillInPlans =
      const <String, FillInSavedBuildPlan>{};
  /// Pre-Apply build snapshots for drawer Undo (dialog-style exact restore).
  final Map<String, MockBuild> _fillInUndoBaselines = <String, MockBuild>{};
  final Map<String, ApplyToCharacterProgress> _applyProgressByBuild =
      <String, ApplyToCharacterProgress>{};
  final Map<String, String> _applyErrorByBuild = <String, String>{};
  String? _applyingBuildId;
  BuildsMockApplyTarget? _applyTarget;
  String? _applyTargetLabel;
  String? _applyDisabledReason;
  /// Class-matching candidates when DBR-EQP-005 requires a picker (length ≥ 2).
  List<BuildsMockApplyTarget> _applyCandidates = const [];
  /// Visible when optimize_by_build.json is corrupt (never overwritten).
  String? _optimizeStoreError;
  /// Visible when missing_by_build.json is corrupt (never overwritten).
  String? _fillInStoreError;
  int _matrixLoadGeneration = 0;
  List<CatalogItem> _catalogItems = const [];
  Map<String, String> _setIconByLowerName = const {};
  Map<String, String> _setBonusDescriptionsBySetAndPieces = const {};
  Map<String, SetBonusCatalogPerkNames> _setBonusPerkNamesByLowerKey = const {};
  /// Mod hash → ModSlotCategory.json (from offline entity store).
  Map<int, String> _modSlotCategoryByHash = const {};
  /// Unique lowercase mod name → ModSlotCategory.json (hash-miss fallback).
  Map<String, String> _modSlotCategoryByName = const {};
  Map<int, String> _catalogSlotByHashCache = const {};
  bool _activated = false;
  BuildsMockFixture? _synergyFixture;
  List<CachedDimLoadout?> _synergyLoadouts = const [];
  /// Item hash → DestinyInventoryItemDefinition inventory.bucketTypeHash
  /// for combat armor/weapon slots (New UI Apply same-build fingerprint).
  final SharedRetryableLoad<Map<int, int>> _manifestBucketLoad =
      SharedRetryableLoad<Map<int, int>>(isSuccess: (m) => m.isNotEmpty);

  /// In-flight DestinyInventoryItemDefinition plug-resolver load (Optimize path).
  Future<void>? _armorPoolPlugResolverLoad;

  /// Offline catalog base rows (shared in-flight; retry when empty/failed).
  final SharedRetryableLoad<List<CatalogItem>> _catalogBaseLoad =
      SharedRetryableLoad<List<CatalogItem>>(isSuccess: (items) => items.isNotEmpty);

  String _detailTab = 'detail';
  /// In-memory auto-backups projected into the Builds list (never matrix).
  List<MockBuild> _autoBackupBuilds = const [];

  /// Promoted / other origin=user rows owned by the auto-backup library user.
  List<MockBuild> _dbLibraryUserBuilds = const [];

  /// Stored worn fingerprints for auto-backups (hashes preserved for match).
  List<CharacterBackupBuildRecord> _autoBackupRecords = const [];

  /// Newest-first Apply log rows for the Builds browse panel (New UI only).
  List<ApplyLogEntry> _applyLogEntries = const [];
  bool _applyLogLoadError = false;

  /// Weekly cleanup banner (DB meta + untouched count).
  bool _showAutoBackupCleanupBanner = false;
  int _untouchedAutoBackupCount = 0;

  @override
  void initState() {
    super.initState();
    final injected = widget.controller;
    _ownsController = injected == null;
    _controller = injected ?? BuildsMockController.forMatrixLoad();
    _controller.addListener(_onController);
    _ownsOptimize = widget.optimizeController == null;
    _optimize = widget.optimizeController ??
        BuildsOptimizeController(
          loadArmorItems: _defaultArmorCsvLoader,
          loadWeaponItems: _defaultWeaponsCsvLoader,
          optimizeStore: widget.storageRoot == null
              ? null
              : OptimizeBuildStore(root: widget.storageRoot!),
          fillInStore: widget.storageRoot == null
              ? null
              : FillInMissingListStore(root: widget.storageRoot!),
          knownSetKeys: {
            for (final s in _controller.fixture.sets) s.id,
          },
        );
    // BUG-022: prefer local synced inventory over DIM Armor CSV when present.
    // Also wire StorageRoot onto injected controllers so refreshArmorCsv can
    // see the sync (tests inject optimizeController without a loader).
    // FEAT-033: reuse the host AppDatabase (never open a second connection).
    _optimize.storageRoot ??= widget.storageRoot;
    _optimize.appDatabase ??= widget.services?.db;
    _optimize.addListener(_onOptimize);
    _search = TextEditingController(text: _controller.query);
    _buildsGridScroll = ScrollController();
    final injectedPlans = widget.initialFillInPlansForTest;
    if (injectedPlans != null) {
      _savedFillInPlans = Map<String, FillInSavedBuildPlan>.unmodifiable(
        injectedPlans,
      );
      _controller.adoptFillInPlans(_savedFillInPlans);
    }
    final injectedDescs = widget.setBonusDescriptionsBySetAndPieces;
    if (injectedDescs != null) {
      _setBonusDescriptionsBySetAndPieces =
          Map<String, String>.unmodifiable(injectedDescs);
    }
    if (widget.isActive) _activate();
  }

  void _activate() {
    if (_activated) return;
    _activated = true;
    _rebuildSynergyCorporaIfNeeded();
    if (_ownsController) {
      _startOrHoldMatrixLoad();
    }
    final root = widget.storageRoot;
    if (root != null) {
      _loadDimLoadouts(root);
      if (widget.initialFillInPlansForTest == null) {
        _loadFillInPlans(root);
      }
      _loadOptimizeOverlays(root);
      if (widget.newUiEnabled) {
        _loadCharacterBackups(root);
        _loadApplyLog(root);
      }
    }
    _optimize.refreshArmorCsv();
    _optimize.refreshWeaponsCsv();
    _refreshApplyTarget();
    _ensureCatalogIcons();
    _ensureModSlotCategories();
    // FEAT-20261224-029: do not load DestinyInventoryItemDefinition (~190MB)
    // on Builds list open. Load on build-detail (option a) / Optimize via
    // [_ensureArmorPoolPlugResolver].
  }

  /// Local DestinyInventoryItemDefinition → plug resolver for base+tuning pool
  /// stats (BUG-022). No Bungie network — reads the already-downloaded manifest.
  ///
  /// FEAT-20261224-029: not from `_activate` (list open). Call from build-detail
  /// first show (option a — stats must match main once detail is visible) and
  /// from Optimize / Fill-In Optimize / Bulk Optimize. Shared in-flight Future;
  /// failed loads leave the resolver unset so the next caller retries.
  Future<void> _ensureArmorPoolPlugResolver() async {
    if (_optimize.armorPoolPlugResolver != null) return;
    final pending = _armorPoolPlugResolverLoad;
    if (pending != null) {
      await pending;
      return;
    }
    final future = _loadArmorPoolPlugResolver();
    _armorPoolPlugResolverLoad = future;
    try {
      await future;
    } finally {
      if (identical(_armorPoolPlugResolverLoad, future)) {
        _armorPoolPlugResolverLoad = null;
      }
    }
  }

  Future<void> _loadArmorPoolPlugResolver() async {
    final services = widget.services;
    if (services == null) return;
    final refresh = services.manifestRefresh;
    if (refresh is! WindowsManifestRefresh) return;
    final enrichment = await createWindowsArmorBaseRollEnrichment(
      manifestService: refresh.service,
    );
    if (!mounted) return;
    final resolve = enrichment.resolvePlug;
    if (resolve == null) return;
    if (_optimize.armorPoolPlugResolver != null) return;
    _optimize.armorPoolPlugResolver = resolve;
    await _optimize.refreshArmorCsv();
  }

  Map<int, int> get _manifestBucketByHash =>
      _manifestBucketLoad.value ?? const <int, int>{};

  /// Load combat bucket hashes from DestinyInventoryItemDefinition.
  ///
  /// Concurrent callers await the same in-flight load. Empty/failed results
  /// clear the in-flight slot so a later Apply can retry.
  Future<void> _ensureManifestEquipmentBuckets() async {
    final beforeLen = _manifestBucketByHash.length;
    await _manifestBucketLoad.ensure(() async {
      final services = widget.services;
      if (services == null) return const <int, int>{};
      final refresh = services.manifestRefresh;
      if (refresh is! WindowsManifestRefresh) return const <int, int>{};
      final version = await refresh.service.readCurrentVersion();
      if (version == null || version.isEmpty) return const <int, int>{};
      final table = await refresh.service.loadRawTable(
        version,
        'DestinyInventoryItemDefinition',
      );
      return manifestEquipmentBucketsFromRawTable(table);
    });
    if (!mounted) return;
    final afterLen = _manifestBucketByHash.length;
    if (afterLen == beforeLen || afterLen == 0) return;
    // Rebuild so DIM weapon enrichment can use late-loaded buckets.
    _enrichmentCache.invalidate();
    setState(() {});
  }

  /// Await offline catalog base items (shared with [_ensureCatalogIcons]).
  Future<void> _ensureOfflineCatalogBase() async {
    await _catalogBaseLoad.ensure(() async {
      final services = widget.services;
      if (services == null) return const <CatalogItem>[];
      final catalog = services.offlineCatalog;
      if (catalog.baseItems.isEmpty) {
        await catalog.loadBase();
      }
      return List<CatalogItem>.from(catalog.baseItems);
    });
    final loaded = _catalogBaseLoad.value;
    if (!mounted || loaded == null || loaded.isEmpty) return;
    setState(() {
      _catalogItems = loaded;
      _catalogSlotByHashCache = {
        for (final item in loaded)
          if ((item.slot ?? '').trim().isNotEmpty) item.hash: item.slot!.trim(),
      };
      // Slot maps feed weapon enrichment — drop stale empty-weapon hits.
      _enrichmentCache.invalidate();
    });
    // Class filter for synced armor pool (Warlock + class-agnostic).
    _optimize.armorPoolCatalogByHash = {
      for (final item in loaded) item.hash: item,
    };
  }

  Future<List<FillInInventoryItem>?> _defaultArmorCsvLoader() async {
    final root = widget.storageRoot;
    if (root == null) return null;
    final result = await DimArmorCsvImporter(root: root).loadCache();
    if (!result.isOk) return null;
    return result.items;
  }

  Future<List<FillInInventoryItem>?> _defaultWeaponsCsvLoader() async {
    final root = widget.storageRoot;
    if (root == null) return null;
    final result = await DimWeaponsCsvImporter(root: root).loadCache();
    if (!result.isOk) return null;
    return result.items;
  }

  /// Load ModRecord.slotCategory by item hash (and unique name) for Builds
  /// mod placement.
  ///
  /// Data source: offline entity store `mods` (manifest plugCategoryIdentifier
  /// → helmet/arms/chest/legs/classItem/general/tuning). No Bungie network.
  Future<void> _ensureModSlotCategories() async {
    final services = widget.services;
    if (services == null) return;
    try {
      final refresh = services.manifestRefresh;
      if (refresh is! WindowsManifestRefresh) return;
      final version = await refresh.service.readCurrentVersion();
      if (version == null || version.isEmpty) return;
      final cache = FileEntityCache(
        storageRoot: services.storageRoot,
        version: version,
      );
      final rows = await cache.getStore<ModRecord>(MvpStoreName.mods);
      if (!mounted || rows.isEmpty) return;
      final byHash = <int, String>{
        for (final r in rows) r.hash: r.slotCategory.json,
      };
      final byName = <String, String>{};
      final ambiguousNames = <String>{};
      for (final r in rows) {
        final key = r.name.trim().toLowerCase();
        if (key.isEmpty) continue;
        final existing = byName[key];
        if (existing == null) {
          byName[key] = r.slotCategory.json;
        } else if (existing != r.slotCategory.json) {
          ambiguousNames.add(key);
        }
      }
      for (final key in ambiguousNames) {
        byName.remove(key);
      }
      setState(() {
        _modSlotCategoryByHash = byHash;
        _modSlotCategoryByName = byName;
      });
    } catch (_) {
      // Best-effort — placeDimMods falls back to name cues / general + guessed.
    }
  }

  /// OfflineCatalog rows already carry `displayProperties.icon` — reuse for
  /// Super / exotic segments / filter exotic badges (same path Catalog grids
  /// use). Set-bonus catalog icons feed the Set filter when available.
  Future<void> _ensureCatalogIcons() async {
    final services = widget.services;
    if (services == null) return;
    try {
      await _ensureOfflineCatalogBase();
    } catch (_) {
      // Icon enrichment is best-effort; titles still render without paths.
    }
    try {
      final rows = await loadArmorSetBonusCatalogRecords(services);
      if (!mounted) return;
      final map = <String, String>{};
      for (final r in rows) {
        final icon = r.icon?.trim();
        if (icon == null || icon.isEmpty) continue;
        final name = r.name.trim().toLowerCase();
        if (name.isEmpty) continue;
        map.putIfAbsent(name, () => icon);
      }
      // Stamp optimizer candidates so proposed-set goals match inventory keys.
      // proposedSetBonusesFor rematches Mario proposals from this map.
      _optimize.setBonusKeyByItemHash =
          setBonusKeyByItemHashFromCatalog(rows);
      // Keep catalog perk descriptions for new-UI set-bonus cards (mockup).
      // Test inject wins over live catalog.
      final families = mapSetBonusFamiliesFromCatalog(rows);
      final descMap = widget.setBonusDescriptionsBySetAndPieces ??
          setBonusDescriptionsFromFamilyRows(
            families: families.map(
              (f) => (
                name: f.name,
                twoPcDescription: f.twoPcDescription,
                fourPcDescription: f.fourPcDescription,
              ),
            ),
          );
      final perkNames = setBonusPerkNamesFromFamilies(
        families: families.map(
          (f) => (
            name: f.name,
            twoPcName: f.twoPcName,
            fourPcName: f.fourPcName,
          ),
        ),
      );
      setState(() {
        _setIconByLowerName = map;
        _setBonusDescriptionsBySetAndPieces = descMap;
        _setBonusPerkNamesByLowerKey = perkNames;
      });
    } catch (_) {
      // Set filter falls back to text-only (no letter badge).
    }
  }

  BuildsMockSegmentIcons _segmentIcons({
    required MockBuild build,
    CachedDimLoadout? loadout,
  }) {
    return resolveBuildsMockSegmentIcons(
      build: build,
      loadout: loadout,
      catalogItems: _catalogItems,
    );
  }

  /// Catalog Kinetic/Energy/Power (and manifest buckets) for DIM weapon rows.
  Map<int, String> get _catalogSlotByHash => _catalogSlotByHashCache;

  /// Overlay matched DIM weapons/armor onto a matrix build for display.
  MockBuild _enrichBuild(MockBuild build, [CachedDimLoadout? loadout]) {
    return _enrichmentCache.enrich(
      build,
      loadout ?? _controller.dimLoadoutFor(build),
      catalogSlotByHash: _catalogSlotByHash,
      manifestBucketByHash: _manifestBucketByHash,
    );
  }

  @override
  void didUpdateWidget(BuildsMockPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasActivated = _activated;
    if (!oldWidget.isActive && widget.isActive) {
      _activate();
      if (!wasActivated) return;
    }
    if (!_activated) return;
    if (!oldWidget.newUiEnabled && widget.newUiEnabled) {
      final root = widget.storageRoot;
      if (root != null) {
        _loadCharacterBackups(root);
        _loadApplyLog(root);
      }
    }
    if (!_ownsController) return;
    final pathChanged =
        oldWidget.warlockMatrixPath != widget.warlockMatrixPath;
    final resolvedNow = !oldWidget.matrixPathSettingResolved &&
        widget.matrixPathSettingResolved;
    if (pathChanged || resolvedNow) {
      _startOrHoldMatrixLoad();
    }
  }

  BuildsMockApplyPorts get _applyPorts =>
      widget.applyPorts ?? BuildsMockApplyPorts(services: widget.services);

  /// Signed-out Apply opens the Bungie sign-in dialog (system browser).
  bool get _canOpenApplySignIn {
    final oauth = _applyPorts.resolvedOauth;
    return oauth != null && oauth.isConfigured && !oauth.isSignedIn;
  }

  bool get _isApplyButtonEnabled {
    if (_applyingBuildId != null) return false;
    if (_applyTarget != null) return true;
    if (_applyCandidates.length > 1) return true;
    return _canOpenApplySignIn;
  }

  Future<void> _refreshApplyTarget() async {
    final resolution = await resolveBuildsMockApplyTarget(_applyPorts);
    if (!mounted) return;
    setState(() {
      if (resolution.hasTarget) {
        final target = resolution.target!;
        _applyTarget = target;
        _applyTargetLabel =
            formatBuildsMockApplyTargetLabel(target.character);
        _applyCandidates = const [];
        _applyDisabledReason = null;
      } else if (resolution.needsChoice) {
        // No preselected character — Apply stays enabled and shows a picker.
        _applyTarget = null;
        _applyTargetLabel = null;
        _applyCandidates = resolution.candidates;
        _applyDisabledReason = null;
      } else {
        _applyTarget = null;
        _applyTargetLabel = null;
        _applyCandidates = const [];
        // When Apply can open the sign-in dialog, do not show the old
        // "Sign in from Settings" disable reason beside an enabled button.
        _applyDisabledReason =
            !_canOpenApplySignIn ? resolution.reason : null;
      }
    });
  }

  Future<void> _loadFillInPlans(StorageRoot root) async {
    try {
      final plans = await FillInMissingListStore(root: root).loadAll();
      if (!mounted) return;
      setState(() {
        _fillInStoreError = null;
        _savedFillInPlans = plans;
      });
      _controller.adoptFillInPlans(plans);
    } on FillInMissingListStoreException catch (e) {
      // Corrupt / oversized: fail closed, never rewrite the file.
      if (!mounted) return;
      _reportFillInStoreError(e.message);
    }
  }

  void _clearFillInStoreError() {
    if (!mounted || _fillInStoreError == null) return;
    setState(() => _fillInStoreError = null);
  }

  void _reportFillInStoreError(String message) {
    if (!mounted) return;
    setState(() {
      _fillInStoreError = message;
      _savedFillInPlans = const <String, FillInSavedBuildPlan>{};
    });
    _controller.adoptFillInPlans(const <String, FillInSavedBuildPlan>{});
  }

  Future<void> _loadOptimizeOverlays(StorageRoot root) async {
    try {
      final records = await OptimizeBuildStore(root: root).loadAll();
      if (!mounted) return;
      setState(() => _optimizeStoreError = null);
      if (records.isEmpty) return;
      for (final entry in records.entries) {
        if (!entry.value.isOptimized) continue;
        MockBuild? build;
        for (final b in _controller.fixture.builds) {
          if (b.id == entry.key) {
            build = b;
            break;
          }
        }
        if (build == null) continue;
        _controller.replaceBuild(
          applyOptimizedRecordToBuild(build: build, record: entry.value),
        );
      }
    } on OptimizeBuildStoreException catch (e) {
      // Fail closed — leave fixture builds unchanged; never rewrite corrupt file.
      if (!mounted) return;
      setState(() => _optimizeStoreError = e.message);
    }
  }

  /// Hold on the loading indicator until the host finishes reading the saved
  /// path preference; otherwise load [widget.warlockMatrixPath].
  void _startOrHoldMatrixLoad() {
    if (!widget.matrixPathSettingResolved) {
      _controller.beginMatrixLoad();
      return;
    }
    _loadMatrix(widget.warlockMatrixPath);
  }

  Future<void> _loadMatrix(String? path) async {
    final generation = ++_matrixLoadGeneration;
    await loadBuildsMatrixIntoController(
      controller: _controller,
      path: path,
      maxBytes: widget.matrixMaxBytes,
      shouldApply: () => mounted && generation == _matrixLoadGeneration,
    );
    if (!mounted || generation != _matrixLoadGeneration) return;
    _mergeAutoBackupsIntoController();
  }

  /// Cached routing store after import / userId resolution (New UI + services).
  CharacterBackupStoreApi? _routingStoreCache;

  Future<CharacterBackupStoreApi> _resolveBackupStore(StorageRoot root) async {
    final factory = widget.backupStoreFactoryForTest;
    if (factory != null) return factory(root);
    final cached = _routingStoreCache;
    if (cached != null) return cached;
    final services = widget.services;
    if (services == null) return CharacterBackupBuildStore(root: root);
    final userId = await resolveAutoBackupUserId(services.db);
    final store = RoutingCharacterBackupStore(
      db: services.db,
      userId: userId,
      fileStore: CharacterBackupBuildStore(root: root),
    );
    _routingStoreCache = store;
    return store;
  }

  ApplyLogStoreApi _applyLogStore(StorageRoot root) {
    final factory = widget.applyLogStoreFactoryForTest;
    if (factory != null) return factory(root);
    return ApplyLogStore(root: root);
  }

  Future<void> _loadApplyLog(StorageRoot root) async {
    try {
      final entries = await _applyLogStore(root).loadAll();
      if (!mounted) return;
      setState(() {
        _applyLogLoadError = false;
        _applyLogEntries = List<ApplyLogEntry>.unmodifiable(entries);
      });
    } on ApplyLogStoreException {
      if (!mounted) return;
      setState(() {
        _applyLogLoadError = true;
        _applyLogEntries = const [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applyLogLoadError = true;
        _applyLogEntries = const [];
      });
    }
  }

  Future<void> _loadCharacterBackups(StorageRoot root) async {
    try {
      final services = widget.services;
      if (services != null) {
        await maybeImportCharacterBackups(db: services.db, root: root);
        await _refreshAutoBackupBanner(services.db);
      }
      final store = await _resolveBackupStore(root);
      final records = await store.loadAll();
      var libraryUserBuilds = const <MockBuild>[];
      if (services != null) {
        final userId = await resolveAutoBackupUserId(services.db);
        final listed = await listBuilds(services.db, userId);
        libraryUserBuilds = [
          for (final b in listed)
            if (b.origin == kBuildOriginUser) mockBuildFromLibraryBuildRecord(b),
        ];
      }
      if (!mounted) return;
      setState(() {
        _autoBackupRecords = List<CharacterBackupBuildRecord>.unmodifiable(
          records,
        );
        _autoBackupBuilds = [
          for (final r in records) mockBuildFromCharacterBackup(r),
        ];
        _dbLibraryUserBuilds =
            List<MockBuild>.unmodifiable(libraryUserBuilds);
      });
      _mergeAutoBackupsIntoController();
    } on CharacterBackupBuildStoreException {
      // Fail closed: keep list without backups; Apply save path surfaces errors.
      if (!mounted) return;
    } catch (_) {
      if (!mounted) return;
    }
  }

  Future<void> _refreshAutoBackupBanner(AppDatabase db) async {
    final userId = await resolveAutoBackupUserId(db);
    final listed = await listAutoBackupBuilds(db, userId);
    final untouched = listed.where((e) => e.untouched).length;
    final show = await shouldShowAutoBackupCleanupBanner(
      db,
      untouchedCount: untouched,
    );
    if (!mounted) return;
    setState(() {
      _untouchedAutoBackupCount = untouched;
      _showAutoBackupCleanupBanner = show;
    });
  }

  Future<void> _dismissAutoBackupBanner() async {
    final db = widget.services?.db;
    if (db != null) {
      await setAutoBackupBannerLastShown(db, DateTime.now().toUtc());
    }
    if (!mounted) return;
    setState(() => _showAutoBackupCleanupBanner = false);
  }

  Future<void> _openAutoBackupCleanup() async {
    final services = widget.services;
    if (services == null || !mounted) return;
    final userId = await resolveAutoBackupUserId(services.db);
    final attention = await getCharacterBackupsImportAttention(services.db);
    final bannerOn = await isAutoBackupCleanupBannerEnabled(services.db);
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NewUiAutoBackupCleanupPage(
          db: services.db,
          userId: userId,
          attentionMessage: attention,
          bannerEnabled: bannerOn,
          onDeleted: () {
            final root = widget.storageRoot;
            if (root != null) _loadCharacterBackups(root);
          },
        ),
      ),
    );
    await _dismissAutoBackupBanner();
  }

  Future<void> _promoteAutoBackup(MockBuild build) async {
    final services = widget.services;
    if (services == null) return;
    final result = await showSaveAsBuildDialog(
      context: context,
      currentName: build.name,
    );
    if (result == null || !mounted) return;
    final userId = await resolveAutoBackupUserId(services.db);
    final now = DateTime.now().toUtc().toIso8601String();
    final promoted = await promoteAutoBackupToUserBuild(
      services.db,
      userId,
      build.id,
      newName: result.newName,
      now: now,
    );
    if (promoted == null || !mounted) return;
    // Drop Auto backup markers so the badge clears while keeping the same id.
    final updated = MockBuild(
      id: build.id,
      name: promoted.name,
      subclass: build.subclass,
      exoticArmor: build.exoticArmor,
      exoticWeapon: build.exoticWeapon,
      slots: build.slots,
      loop: '',
      note: null,
      artifact: build.artifact,
      setBonuses: build.setBonuses,
      stats: build.stats,
      splitWhy: build.splitWhy,
      creator: build.creator,
      dimLink: build.dimLink,
      exoticWeaponType: build.exoticWeaponType,
      exoticWeaponDamageType: build.exoticWeaponDamageType,
      exoticWeaponSlot: build.exoticWeaponSlot,
      armorSetProposal: build.armorSetProposal,
      setBonusUnresolvedNote: build.setBonusUnresolvedNote,
      does: build.does,
      usesWeaponNames: build.usesWeaponNames,
      aspectNames: build.aspectNames,
      fragmentNames: build.fragmentNames,
      modNames: build.modNames,
      creatorClaims: build.creatorClaims,
      isOptimized: build.isOptimized,
    );
    setState(() {
      _autoBackupRecords = [
        for (final r in _autoBackupRecords)
          if ('$kAutoBackupBuildIdPrefix${r.id}' != build.id) r,
      ];
      _autoBackupBuilds = [
        for (final b in _autoBackupBuilds)
          if (b.id != build.id) b,
      ];
      _dbLibraryUserBuilds = [
        updated,
        for (final b in _dbLibraryUserBuilds)
          if (b.id != build.id) b,
      ];
    });
    _mergeAutoBackupsIntoController();
  }

  Map<String, WornLoadout> _autoBackupWornByBuildId() {
    return <String, WornLoadout>{
      for (final r in _autoBackupRecords)
        '$kAutoBackupBuildIdPrefix${r.id}': r.worn,
    };
  }

  void _mergeAutoBackupsIntoController() {
    if (!widget.newUiEnabled) return;
    final fix = _controller.fixture;
    final libraryIds = <String>{
      for (final b in _autoBackupBuilds) b.id,
      for (final b in _dbLibraryUserBuilds) b.id,
    };
    final matrixOnly = [
      for (final b in fix.builds)
        if (!isAutoBackupBuild(b) && !libraryIds.contains(b.id)) b,
    ];
    final merged = <MockBuild>[
      ..._autoBackupBuilds,
      ..._dbLibraryUserBuilds,
      ...matrixOnly,
    ];
    final sameLength = merged.length == fix.builds.length;
    final sameIds = sameLength &&
        List.generate(merged.length, (i) => merged[i].id == fix.builds[i].id)
            .every((v) => v);
    if (sameIds) return;
    _controller.adoptFixture(
      BuildsMockFixture(
        sets: fix.sets,
        builds: List<MockBuild>.unmodifiable(merged),
        held: fix.held,
        swaps: fix.swaps,
      ),
      showMockBanner: _controller.showMockBanner,
    );
  }

  Future<void> _loadDimLoadouts(StorageRoot root) async {
    final result = await DimLoadoutsReader(root: root).load();
    if (!mounted) return;
    // DIM catalog changed — drop enrichment keyed to prior shareIds.
    _enrichmentCache.invalidate();
    switch (result.status) {
      case DimLoadoutsReadStatus.notLoaded:
        _controller.adoptDimLoadouts(status: DimLoadoutsPanelStatus.notLoaded);
      case DimLoadoutsReadStatus.unreadable:
        _controller.adoptDimLoadouts(status: DimLoadoutsPanelStatus.unreadable);
      case DimLoadoutsReadStatus.loaded:
        _controller.adoptDimLoadouts(
          status: DimLoadoutsPanelStatus.loaded,
          loadouts: result.loadouts,
        );
    }
  }

  void _clearApplyingBuildId() {
    if (_applyingBuildId == null) return;
    if (mounted) {
      setState(() => _applyingBuildId = null);
    } else {
      _applyingBuildId = null;
    }
  }

  Future<void> _applyToCharacter(MockBuild build) async {
    if (_applyingBuildId != null) return;
    // Mark in flight before any await (sign-in, catalog, worn read, prompt)
    // so a second tap cannot start another backup gate or Apply.
    if (!mounted) return;
    setState(() {
      _applyingBuildId = build.id;
      _applyErrorByBuild.remove(build.id);
    });

    try {
      final ports = _applyPorts;
      final oauth = ports.resolvedOauth;

      // Already signed in with a valid token → skip dialog, go straight to Apply.
      // Signed out → mockup dialog; Bungie opens in the system browser (PKCE).
      if (oauth != null && oauth.isConfigured && !oauth.isSignedIn) {
        final result = await showApplySignInDialog(
          context: context,
          session: oauth,
        );
        if (!mounted) return;
        if (result != ApplySignInDialogResult.signedIn) return;
        await _refreshApplyTarget();
        if (!mounted) return;
      }

      // DBR-EQP-005: multiple class-matching characters → picker before writes.
      var target = _applyTarget;
      if (target == null && _applyCandidates.length > 1) {
        final picked = await showApplyCharacterPickerDialog(
          context: context,
          candidates: _applyCandidates,
        );
        if (!mounted) return;
        if (picked == null) return;
        setState(() {
          _applyTarget = picked;
          _applyTargetLabel =
              formatBuildsMockApplyTargetLabel(picked.character);
        });
        target = picked;
      }
      if (target == null) return;

      // Confirm highlighted Optimize result (same as Use this result) so Undo
      // works. Never auto-fires Apply from select/Use this result. DIM mods stay.
      // Not a user-facing Optimize confirmation dialog (Daniel Dec 7 3:58 PM PT).
      var applyBuild = build;
      if (shouldConfirmHighlightedOptimizeBeforeApply(
        panelOpen: _optimize.panelOpen,
        combinationCount: _optimize.combinations.length,
        applying: _optimize.applying,
      )) {
        final confirmed =
            await _optimize.applySelectedResult(build: applyBuild);
        if (!mounted || confirmed == null) return;
        _controller.replaceBuild(confirmed);
        applyBuild = confirmed;
        final root = widget.storageRoot;
        if (root != null) await _loadFillInPlans(root);
        if (!mounted) return;
      }

      // BUG-20261224-013: worn-gear backup gate runs on default Apply too
      // (New UI OFF). Toast + apply log stay New-UI-only below.
      final gate = await _runNewUiApplyBackupGate(
        applyBuild: applyBuild,
        ports: ports,
        target: target,
      );
      if (!mounted) return;
      if (gate == null) return; // cancelled, read failed, or store error
      final gateContinue = gate;

      final outcome = await runBuildsMockApplyToCharacter(
        build: applyBuild,
        plan: _savedFillInPlans[applyBuild.id],
        ports: ports,
        target: target,
        loadout: _controller.dimLoadoutFor(applyBuild),
        isMounted: () => mounted,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _applyProgressByBuild[applyBuild.id] = progress);
        },
      );

      if (!mounted) return;
      setState(() {
        if (outcome.progress != null) {
          _applyProgressByBuild[applyBuild.id] = outcome.progress!;
        }
        if (outcome.error != null) {
          _applyErrorByBuild[applyBuild.id] = outcome.error!;
        }
      });
      if (widget.newUiEnabled &&
          outcome.error == null &&
          outcome.progress != null &&
          !outcome.progress!.running) {
        _showNewUiApplyBackupToast(
          progress: outcome.progress!,
          suffix: gateContinue.toastSuffix,
        );
      }
      if (widget.newUiEnabled) {
        await _tryAppendApplyLog(
          applyBuild: applyBuild,
          outcome: outcome,
          backupOutcome: gateContinue.backupOutcome,
          // Label from the target captured at Apply start — not live state.
          characterLabel: formatBuildsMockApplyTargetLabel(target.character),
        );
      }
      // Refresh in case memberships/characters changed mid-session.
      await _refreshApplyTarget();
    } finally {
      _clearApplyingBuildId();
    }
  }

  /// Best-effort Apply log write. Never fails Apply; never rewrites a corrupt file.
  Future<void> _tryAppendApplyLog({
    required MockBuild applyBuild,
    required BuildsMockApplyOutcome outcome,
    required String backupOutcome,
    required String characterLabel,
  }) async {
    final root = widget.storageRoot;
    if (root == null) return;
    final progress = outcome.progress;
    if (progress == null || progress.running) return;
    final reachedWrites = applyProgressReachedWrites(
      progress,
      inventoryMissingReason: kApplyLiveInventoryMissingReason,
      inventoryReadFailedReason: kApplyLiveInventoryReadFailedReason,
    );
    if (!reachedWrites) return;

    // Counts + entry construction stay inside try so a throw cannot skip
    // the caller's `_refreshApplyTarget`.
    try {
      final counts = applyEquipMoveCounts([
        for (final item in progress.items)
          (
            auxiliary: isAuxiliaryApplyRow(item),
            done: item.state == ApplyItemState.done,
          ),
      ]);
      final entry = ApplyLogEntry(
        timestamp: DateTime.now().toIso8601String(),
        buildId: applyBuild.id,
        buildName: newUiMatchedBuildLabel(applyBuild),
        characterLabel: characterLabel,
        result: classifyApplyLogResult(
          appliedCount: progress.appliedCount,
          failedCount: progress.failedCount,
        ),
        equips: counts.equips,
        moves: counts.moves,
        backupOutcome: backupOutcome,
      );
      await _applyLogStore(root).append(entry);
      if (!mounted) return;
      setState(() {
        _applyLogLoadError = false;
        final next = <ApplyLogEntry>[entry, ..._applyLogEntries];
        if (next.length > kApplyLogMaxEntries) {
          next.removeRange(kApplyLogMaxEntries, next.length);
        }
        _applyLogEntries = List<ApplyLogEntry>.unmodifiable(next);
      });
    } on ApplyLogStoreException {
      // Corrupt / unsupported: leave file alone; show panel error; Apply ok.
      if (!mounted) return;
      setState(() => _applyLogLoadError = true);
    } catch (_) {
      if (!mounted) return;
    }
  }

  /// New UI backup gate. Returns continue payload, or null when Apply must stop.
  Future<_NewUiApplyBackupGateContinue?> _runNewUiApplyBackupGate({
    required MockBuild applyBuild,
    required BuildsMockApplyPorts ports,
    required BuildsMockApplyTarget target,
  }) async {
    final oauth = ports.resolvedOauth;
    final profile = ports.resolvedProfile;
    if (oauth == null ||
        oauth.tokens == null ||
        profile == null ||
        widget.storageRoot == null) {
      // Brief item 8: cannot read equipped gear → do not treat as saved,
      // do not write a backup, do not start Apply.
      setState(() {
        _applyErrorByBuild[applyBuild.id] = kWornLoadoutReadFailedReason;
      });
      return null;
    }

    // Slot maps + fragment classification need catalog / manifest ready.
    await _ensureOfflineCatalogBase();
    await _ensureManifestEquipmentBuckets();
    if (!mounted) return null;

    final nameByHash = <int, String>{
      for (final item in _catalogItems)
        if (item.name.trim().isNotEmpty) item.hash: item.name.trim(),
    };
    final plugNameByHash = <int, String>{
      for (final item in _catalogItems)
        if (item.name.trim().isNotEmpty) item.hash: item.name.trim(),
    };
    final fragmentPlugHashes = <int>{
      for (final item in _catalogItems)
        if ((item.itemTypeName ?? '').trim().toLowerCase() == 'fragment')
          item.hash,
    };
    final aspectPlugHashes = <int>{
      for (final item in _catalogItems)
        if ((item.itemTypeName ?? '').trim().toLowerCase() == 'aspect')
          item.hash,
    };
    final fragmentNames = <String>{
      for (final b in _controller.fixture.builds) ...b.fragmentNames,
      for (final item in _catalogItems)
        if ((item.itemTypeName ?? '').trim().toLowerCase() == 'fragment' &&
            item.name.trim().isNotEmpty)
          item.name.trim(),
    };
    final inject = widget.wornLoadoutReaderForTest;
    final read = inject != null
        ? await inject(
            ports: ports,
            target: target,
            nameByHash: nameByHash,
          )
        : await readWornLoadout(
            profile: profile,
            accessToken: oauth.tokens!.accessToken,
            membership: target.membership,
            characterId: target.characterId,
            nameByHash: nameByHash,
            plugNameByHash: plugNameByHash,
            fragmentPlugHashes: fragmentPlugHashes,
            aspectPlugHashes: aspectPlugHashes,
            fragmentPlugNames: fragmentNames,
          );
    if (!mounted) return null;
    if (!read.isOk || read.loadout == null) {
      setState(() {
        _applyErrorByBuild[applyBuild.id] =
            read.error ?? kWornLoadoutReadFailedReason;
      });
      return null;
    }

    final worn = read.loadout!;
    final subclassHashToElement = subclassHashToElementFromDimLoadouts([
      for (final b in _controller.fixture.builds) _controller.dimLoadoutFor(b),
    ]);
    final catalogSlotByHash = <int, String>{
      for (final item in _catalogItems)
        if ((item.slot ?? '').trim().isNotEmpty) item.hash: item.slot!.trim(),
    };
    final matched = findMatchingSavedBuild(
      worn: worn,
      savedBuilds: _controller.fixture.builds,
      fillInPlans: _savedFillInPlans,
      dimLoadoutFor: _controller.dimLoadoutFor,
      autoBackupWornByBuildId: _autoBackupWornByBuildId(),
      subclassHashToElement: subclassHashToElement,
      catalogSlotByHash: catalogSlotByHash,
      manifestBucketByHash: _manifestBucketByHash,
      fragmentPlugHashes: fragmentPlugHashes,
      fragmentPlugNames: fragmentNames,
    );
    if (matched != null) {
      final title = newUiMatchedBuildLabel(matched);
      return _NewUiApplyBackupGateContinue(
        toastSuffix:
            "Character already saved in build '$title'. Applying changes…",
        backupOutcome: applyLogAlreadySavedOutcome(title),
      );
    }

    final generatedName = formatApplyBackupBuildName(DateTime.now());
    final choice = await showApplyBackupPromptDialog(
      context: context,
      applyBuildName: applyBuild.name,
      generatedBackupName: generatedName,
    );
    if (!mounted) return null;
    if (choice == ApplyBackupPromptResult.cancel) return null;
    if (choice == ApplyBackupPromptResult.applyWithoutBackup) {
      return const _NewUiApplyBackupGateContinue(
        toastSuffix: '',
        backupOutcome: kApplyLogNoBackupOutcome,
      );
    }

    try {
      final store = await _resolveBackupStore(widget.storageRoot!);
      final exotic = _exoticNamesFromWorn(worn);
      final record = await store.saveBackup(
        name: generatedName,
        worn: worn,
        exoticArmorName: exotic.armor,
        exoticWeaponName: exotic.weapon,
      );
      if (!mounted) return null;
      final projected = mockBuildFromCharacterBackup(record);
      setState(() {
        _autoBackupRecords = [record, ..._autoBackupRecords];
        _autoBackupBuilds = [projected, ..._autoBackupBuilds];
      });
      _mergeAutoBackupsIntoController();
      return _NewUiApplyBackupGateContinue(
        toastSuffix: "Backed up as '$generatedName'",
        backupOutcome: applyLogBackedUpOutcome(generatedName),
      );
    } on CharacterBackupBuildStoreException catch (e) {
      if (!mounted) return null;
      setState(() {
        _applyErrorByBuild[applyBuild.id] =
            'Backup store unreadable — Apply cancelled (${e.message}).';
      });
      return null;
    } catch (e) {
      if (!mounted) return null;
      setState(() {
        _applyErrorByBuild[applyBuild.id] =
            'Could not save backup — Apply cancelled ($e).';
      });
      return null;
    }
  }

  ({String? armor, String? weapon}) _exoticNamesFromWorn(WornLoadout worn) {
    String? armor;
    for (final slot in kWornArmorSlots) {
      final id = worn.armorSlot(slot);
      final hash = id.itemHash;
      if (hash == null || hash == 0) continue;
      for (final item in _catalogItems) {
        if (item.hash == hash && item.isExotic) {
          armor = (id.name ?? item.name).trim();
          if (armor.isEmpty) armor = item.name.trim();
          break;
        }
      }
      if (armor != null) break;
    }
    String? weapon;
    for (final slot in kWornWeaponSlots) {
      final id = worn.weaponSlot(slot);
      final hash = id.itemHash;
      if (hash == null || hash == 0) continue;
      for (final item in _catalogItems) {
        if (item.hash == hash && item.isExotic) {
          weapon = (id.name ?? item.name).trim();
          if (weapon.isEmpty) weapon = item.name.trim();
          break;
        }
      }
      if (weapon != null) break;
    }
    return (armor: armor, weapon: weapon);
  }

  void _showNewUiApplyBackupToast({
    required ApplyToCharacterProgress progress,
    required String suffix,
  }) {
    if (suffix.isEmpty) return;
    final counts = applyEquipMoveCounts([
      for (final item in progress.items)
        (
          auxiliary: isAuxiliaryApplyRow(item),
          done: item.state == ApplyItemState.done,
        ),
    ]);
    final text =
        'Applied: ${counts.equips} equips, ${counts.moves} moves • $suffix';
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: const Key('new_ui_apply_backup_toast'),
        content: Text(text),
        action: SnackBarAction(
          key: const Key('new_ui_apply_backup_toast_dismiss'),
          label: 'Dismiss',
          onPressed: messenger.hideCurrentSnackBar,
        ),
        duration: const Duration(seconds: 8),
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onController);
    _optimize.removeListener(_onOptimize);
    _search.dispose();
    _buildsGridScroll.dispose();
    if (_ownsController) _controller.dispose();
    if (_ownsOptimize) _optimize.dispose();
    super.dispose();
  }

  void _onController() {
    // replaceBuild / adoptDimLoadouts keep build id + share id; clear so
    // identity-aware enrich cannot briefly reuse a prior entry either.
    _enrichmentCache.invalidate();
    if (_activated) {
      _rebuildSynergyCorporaIfNeeded();
    }
    // FEAT-20261224-029 option (a): when build-detail stats are first shown,
    // load item defs via the shared Future and re-sync armor pool stats so
    // displayed numbers match main. List open alone still does not load.
    if (_controller.showingBuildDetail) {
      _scheduleArmorPoolPlugResolverForDetail();
    }
    if (mounted) setState(() {});
  }

  /// Fire-and-forget ensure for option (a); guarded so build()/listener
  /// storms cannot start overlapping loads beyond the shared Future.
  void _scheduleArmorPoolPlugResolverForDetail() {
    if (_optimize.armorPoolPlugResolver != null) return;
    if (_armorPoolPlugResolverLoad != null) return;
    unawaited(_ensureArmorPoolPlugResolver());
  }

  bool _sameSynergyLoadouts(List<CachedDimLoadout?> next) {
    if (_synergyLoadouts.length != next.length) return false;
    for (var i = 0; i < next.length; i++) {
      if (!identical(_synergyLoadouts[i], next[i])) return false;
    }
    return true;
  }

  void _rebuildSynergyCorporaIfNeeded() {
    final fixture = _controller.fixture;
    final loadouts = [
      for (final build in fixture.builds) _controller.dimLoadoutFor(build),
    ];
    if (identical(_synergyFixture, fixture) &&
        _sameSynergyLoadouts(loadouts)) {
      return;
    }
    _synergyFixture = fixture;
    _synergyLoadouts = loadouts;
    _optimize.knownSetKeys = {
      for (final set in fixture.sets) set.id,
    };
    // Read-only corpus for Rank-by-synergy set derivation (never writes Mario).
    _optimize.setArmorSetCorpus([
      for (final b in fixture.builds)
        ArmorSetCorpusEntry(
          id: b.id,
          exoticName: b.exoticArmor.isNotEmpty ? b.exoticArmor : b.exoticWeapon,
          subclassKey: b.subclass,
          name: b.name,
          loop: b.loop,
          does: b.does,
          note: b.note,
          armorSetProposal: b.armorSetProposal,
        ),
    ]);
    // Read-only peer Uses corpus for weapon recommendations (DBD-43).
    _optimize.setWeaponPeerCorpus([
      for (final b in fixture.builds)
        WeaponPeerCorpusEntry(
          id: b.id,
          exoticName: b.exoticArmor.isNotEmpty ? b.exoticArmor : b.exoticWeapon,
          subclassKey: b.subclass,
          name: b.name,
          loop: b.loop,
          does: b.does,
          note: b.note,
          usesWeaponNames: [
            ...b.usesWeaponNames,
            if (b.exoticWeapon.isNotEmpty) b.exoticWeapon,
          ],
        ),
    ]);
    // Read-only peer plugs corpus for aspects/fragments/mods (DBD-44).
    // Prefer matrix/enriched fields; fall back to matched DIM subclass plugs.
    _optimize.setPlugPeerCorpus([
      for (final b in fixture.builds)
        plugPeerCorpusEntryForBuild(
          b,
          loadout: _controller.dimLoadoutFor(b),
        ),
    ]);
  }

  void _onOptimize() {
    if (mounted) setState(() {});
  }

  void _selectDetailTab(String tab) {
    setState(() => _detailTab = tab);
  }

  bool get _bulkFillInFiltered => bulkFillInScopeIsFiltered(
        query: _controller.query,
        exoticArmor: _controller.filterExoticArmor,
        exoticWeapon: _controller.filterExoticWeapon,
        subclass: _controller.filterSubclass,
        setId: _controller.filterSetId,
        readiness: _controller.filterReadiness,
      );

  Widget _bulkFillInAction(BuildContext context, {bool newUiStyle = false}) {
    final visible = _controller.visibleBuilds;
    final filtered = _bulkFillInFiltered;
    final label = bulkFillInActionLabel(
      visibleCount: visible.length,
      filtered: filtered,
    );
    final onPressed = visible.isEmpty
        ? null
        : () => _openBulkFillIn(
              context,
              frozenIds: [for (final b in visible) b.id],
              filtered: filtered,
            );
    if (newUiStyle) {
      final tokens = NewUiTokens.of(context);
      return TextButton(
        key: const Key('builds_mock_bulk_fill_in'),
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: tokens.signal,
          disabledForegroundColor: tokens.muted,
        ),
        child: Text(label),
      );
    }
    return TextButton(
      key: const Key('builds_mock_bulk_fill_in'),
      onPressed: onPressed,
      child: Text(label),
    );
  }

  /// Bulk Optimize — always shown (not gated by Bulk Fill In). All library builds.
  Widget _bulkOptimizeAction(BuildContext context, {bool newUiStyle = false}) {
    final total = _controller.fixture.builds.length;
    final onPressed = total == 0 ? null : () => _openBulkOptimize(context);
    if (newUiStyle) {
      final tokens = NewUiTokens.of(context);
      return TextButton(
        key: const Key('builds_mock_bulk_optimize'),
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: tokens.signal,
          disabledForegroundColor: tokens.muted,
        ),
        child: const Text('Optimize all builds'),
      );
    }
    return TextButton(
      key: const Key('builds_mock_bulk_optimize'),
      onPressed: onPressed,
      child: const Text('Optimize all builds'),
    );
  }

  Future<void> _openBulkOptimize(BuildContext context) async {
    if (!context.mounted) return;
    // FEAT-20261224-029: load item defs only when Optimize needs plug stats.
    await _ensureArmorPoolPlugResolver();
    if (!context.mounted) return;
    await showBulkOptimizeDialog(
      context: context,
      controller: _controller,
      optimizeController: _optimize,
      existingPlans: _savedFillInPlans,
      onPlansChanged: widget.storageRoot == null
          ? null
          : () => _loadFillInPlans(widget.storageRoot!),
    );
  }

  Future<void> _openBulkFillIn(
    BuildContext context, {
    required List<String> frozenIds,
    required bool filtered,
  }) async {
    final root = widget.storageRoot;
    if (root == null) return;
    // Re-check Settings gate on open — AppBar prop can lag a just-disabled toggle.
    final recheck = widget.bulkFillInEnabledRecheck;
    final stillEnabled = recheck != null
        ? await recheck()
        : await BulkFillInEnabledSetting(root: root).load();
    if (!stillEnabled) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: Key('bulk_fill_in_disabled_snack'),
          content: Text('Bulk Fill In is disabled in Settings'),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    final loader = widget.fillInCacheLoader ?? defaultFillInCacheLoader(root);
    final engine = BulkFillInEngine(
      loadCaches: loader,
      fillInStore: FillInMissingListStore(root: root),
      undoSnapshot: BulkFillInUndoSnapshotStore(root: root),
    );
    await showBulkFillInDialog(
      context: context,
      controller: _controller,
      engine: engine,
      frozenBuildIds: List<String>.unmodifiable(frozenIds),
      filtered: filtered,
      existingPlans: _savedFillInPlans,
      onPlansChanged: () => _loadFillInPlans(root),
      catalogSlotByHash: _catalogSlotByHash,
      manifestBucketByHash: _manifestBucketByHash,
    );
  }

  @override
  Widget build(BuildContext context) {
    final newUi = widget.newUiEnabled;
    return Scaffold(
      key: const Key('builds_mock_page'),
      backgroundColor: Colors.transparent,
      // New UI browse already owns the Builds title; design/screens/builds_list*
      // has no AppBar and no Cap. Keep legacy AppBar + Cap when toggle is off.
      // Follow-up: _CapControl / inventoryCap appear unused outside this AppBar.
      appBar: newUi
          ? null
          : AppBar(
              title: const Text('Builds'),
              actions: [
                // Bulk Optimize is always shown (Daniel BUG-023; not behind Bulk Fill In).
                _bulkOptimizeAction(context),
                // Bulk Fill In lives on the new-UI browse toolbar when gated on.
                if (widget.bulkFillInEnabled) _bulkFillInAction(context),
                _CapControl(controller: _controller),
              ],
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_controller.showMockBanner && !newUi) const _MockBanner(),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_controller.matrixLoading && _controller.fixture.builds.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          key: Key('builds_mock_matrix_loading'),
        ),
      );
    }
    final error = _controller.matrixError;
    if (error != null && _controller.fixture.builds.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            error,
            key: const Key('builds_mock_matrix_error'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (_controller.showingBuildDetail) {
      // Full-bleed detail: grid (not the old left build list) is the picker.
      return _buildBuildDetail(context);
    }
    if (widget.newUiEnabled) {
      return NewUiBuildsWorkspace(
        rail: _buildRail(context),
        detail: _buildBrowse(context),
      );
    }
    return LibraryWorkspace(
      rail: _buildRail(context),
      detail: _buildBrowse(context),
    );
  }
}

class _MockBanner extends StatelessWidget {
  const _MockBanner();

  @override
  Widget build(BuildContext context) {
    final palette = FlapPalette.of(context);
    return Container(
      key: const Key('builds_mock_banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: palette.accent.withValues(alpha: 0.14),
      child: Text(
        'MOCK-UP — example data',
        textAlign: TextAlign.center,
        style: neonDisplay(
          color: palette.accent,
          fontSize: 11,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _CapControl extends StatelessWidget {
  const _CapControl({required this.controller});

  final BuildsMockController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Cap',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(width: 8),
          DropdownButton<int>(
            key: const Key('builds_mock_cap'),
            value: controller.inventoryCap,
            underline: const SizedBox.shrink(),
            items: [
              for (var c = kMockMinInventoryCap; c <= kMockMaxInventoryCap; c++)
                DropdownMenuItem(value: c, child: Text('$c')),
            ],
            onChanged: (v) {
              if (v != null) controller.setInventoryCap(v);
            },
          ),
        ],
      ),
    );
  }
}

/// Backup-gate continue payload for New UI Apply (toast + apply-log outcome).
class _NewUiApplyBackupGateContinue {
  const _NewUiApplyBackupGateContinue({
    required this.toastSuffix,
    required this.backupOutcome,
  });

  final String toastSuffix;
  final String backupOutcome;
}
