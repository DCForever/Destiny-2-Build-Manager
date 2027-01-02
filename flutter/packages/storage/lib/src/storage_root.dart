import 'package:path/path.dart' as p;

import 'io/layout.dart' as layout;
import 'version_dir.dart';

/// Canonical on-disk layout root for multiplatform Dart shells.
///
/// Production hosts (Flutter Windows first) resolve the base via
/// **path_provider** `getApplicationSupportDirectory()` and pass that path
/// into [StorageRoot.windowsAppSupport]. Do **not** use process CWD or the
/// legacy repo `.cache` tree as the production root.
///
/// Layout (relative to [basePath]):
/// ```text
/// app.db
/// current-version.json
/// manifest/<versionDir>/<table>.json
/// entities/<versionDir>/<store>.json
/// entities/<versionDir>/meta.json
/// entities/<versionDir>/perk-weapon-index.json
/// users/<membershipId>/preferences.json
/// fill_in/dim_armor_inventory.csv
/// fill_in/dim_weapons_inventory.csv
/// fill_in/missing_by_build.json
/// fill_in/optimize_by_build.json
/// fill_in/bulk_undo_snapshot/
/// settings/warlock_matrix_path.txt
/// settings/bulk_fill_in_enabled.txt
/// settings/new_ui_enabled.txt
/// builds/character_backups.json
/// builds/apply_log.json
/// ```
class StorageRoot {
  /// Absolute or root-relative base directory for all app storage.
  final String basePath;

  /// Creates a [StorageRoot] rooted at [basePath].
  ///
  /// [basePath] must be non-empty after trim. Tests inject a fake path;
  /// Windows hosts inject the path_provider application-support directory.
  StorageRoot({required String basePath}) : basePath = _validateBase(basePath);

  /// Windows / Flutter host factory: application support path from
  /// `path_provider.getApplicationSupportDirectory().path`.
  ///
  /// The Flutter Windows runner already scopes company/product under AppData;
  /// this root is that directory (no extra nested product folder, no `.cache`).
  factory StorageRoot.windowsAppSupport(String applicationSupportPath) {
    return StorageRoot(basePath: applicationSupportPath);
  }

  static String _validateBase(String basePath) {
    final trimmed = basePath.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        basePath,
        'basePath',
        'StorageRoot base path must be non-empty',
      );
    }
    return trimmed;
  }

  /// Primary SQLite database path (opened by Drift in later slices).
  String get appDbPath => p.join(basePath, 'app.db');

  /// Sidecar tracking which manifest version is current.
  String get currentVersionPath => p.join(basePath, 'current-version.json');

  /// Directory for raw Bungie manifest tables.
  String get manifestDir => p.join(basePath, 'manifest');

  /// Directory for derived entity stores.
  String get entitiesDir => p.join(basePath, 'entities');

  /// Directory for per-user files.
  String get usersDir => p.join(basePath, 'users');

  /// App-private Fill In cache directory (DIM Armor / Weapons CSV snapshots).
  ///
  /// Not Mario's files and not the SQLite/preferences schema — a new folder
  /// under the existing [StorageRoot] layout.
  String get fillInCacheDir => p.join(basePath, 'fill_in');

  /// Cached DIM Armor CSV bytes kept until the next successful import.
  ///
  /// Exact path: `{basePath}/fill_in/dim_armor_inventory.csv`
  String get dimArmorInventoryCachePath =>
      p.join(fillInCacheDir, 'dim_armor_inventory.csv');

  /// Cached DIM Weapons CSV bytes kept until the next successful import.
  ///
  /// Exact path: `{basePath}/fill_in/dim_weapons_inventory.csv`
  String get dimWeaponsInventoryCachePath =>
      p.join(fillInCacheDir, 'dim_weapons_inventory.csv');

  /// Per-build Fill In missing lists (+ similar weapon plan).
  ///
  /// Exact path: `{basePath}/fill_in/missing_by_build.json`
  /// Additive JSON map keyed by build id — not Mario data, not SQLite.
  String get fillInMissingByBuildPath =>
      p.join(fillInCacheDir, 'missing_by_build.json');

  /// Per-build Optimize overlays (armor slots / stats / Optimized flag).
  ///
  /// Exact path: `{basePath}/fill_in/optimize_by_build.json`
  /// Additive JSON map keyed by build id — never Mario / warlock matrix.
  String get optimizeByBuildPath =>
      p.join(fillInCacheDir, 'optimize_by_build.json');

  /// Directory for the compiled DIM share-link loadouts cache (read-only).
  ///
  /// Path only — readers must not create this folder. Fetch/compile stays
  /// outside the app until a later PR.
  String get dimLoadoutsDir => p.join(basePath, 'dim_loadouts');

  /// Compiled DIM loadouts JSON.
  ///
  /// Exact path: `{basePath}/dim_loadouts/dim-loadouts.json`
  String get dimLoadoutsCachePath =>
      p.join(dimLoadoutsDir, 'dim-loadouts.json');

  /// App-private settings directory (path preferences only — not SQLite).
  ///
  /// Exact path: `{basePath}/settings`
  String get settingsDir => p.join(basePath, 'settings');

  /// Saved Warlock matrix file path (plain text, one path).
  ///
  /// Exact path: `{basePath}/settings/warlock_matrix_path.txt`
  /// Written via `.tmp` + rename; does not store builds or credentials.
  String get warlockMatrixPathSettingPath =>
      p.join(settingsDir, 'warlock_matrix_path.txt');

  /// Bulk Fill In feature gate (`1` / `0`, default OFF when missing).
  ///
  /// Exact path: `{basePath}/settings/bulk_fill_in_enabled.txt`
  /// Written via `.tmp` + rename; does not store builds or credentials.
  String get bulkFillInEnabledSettingPath =>
      p.join(settingsDir, 'bulk_fill_in_enabled.txt');

  /// New UI (preview) feature gate (`1` / `0`, default OFF when missing).
  ///
  /// Exact path: `{basePath}/settings/new_ui_enabled.txt`
  /// Written via `.tmp` + rename; does not store builds or credentials.
  String get newUiEnabledSettingPath =>
      p.join(settingsDir, 'new_ui_enabled.txt');

  /// App-private generated builds directory (character auto-backups).
  ///
  /// Exact path: `{basePath}/builds`
  /// Never Mario's matrix, DIM CSV, or inventory files.
  String get buildsDir => p.join(basePath, 'builds');

  /// Character Apply auto-backup store (New UI).
  ///
  /// Exact path: `{basePath}/builds/character_backups.json`
  /// Written via `.tmp` + rename; in-memory list only — never matrix.
  String get characterBackupsPath =>
      p.join(buildsDir, 'character_backups.json');

  /// Apply-to-character recent log (New UI).
  ///
  /// Exact path: `{basePath}/builds/apply_log.json`
  /// Written via `.tmp` + rename; capped newest-first list — never matrix.
  /// Corrupt / unsupported schema is left in place (no `.bak-*` copies).
  String get applyLogPath => p.join(buildsDir, 'apply_log.json');

  /// Pre-bulk Fill In undo snapshot directory.
  ///
  /// Exact path: `{basePath}/fill_in/bulk_undo_snapshot`
  String get bulkFillInUndoSnapshotDir =>
      p.join(fillInCacheDir, 'bulk_undo_snapshot');

  /// Per-build opaque blobs inside the bulk undo snapshot.
  ///
  /// Exact path: `{basePath}/fill_in/bulk_undo_snapshot/builds`
  /// Undo also stores scoped prior plans under `…/plans/` + `manifest.json`.
  String get bulkFillInUndoBuildsDir =>
      p.join(bulkFillInUndoSnapshotDir, 'builds');

  static String _requireSafeSegment(String value, String name) {
    if (value.isEmpty ||
        RegExp(r'^\.+$').hasMatch(value) ||
        value.contains('/') ||
        value.contains(r'\') ||
        value.contains(':') ||
        value.contains('\x00') ||
        p.basename(value) != value) {
      throw ArgumentError.value(value, name, 'Invalid path segment');
    }
    return value;
  }

  /// One build blob: `{basePath}/fill_in/bulk_undo_snapshot/builds/<id>.json`
  String bulkFillInUndoBuildSnapshotPath(String buildId) {
    final safeId = _requireSafeSegment(buildId, 'buildId');
    return p.join(bulkFillInUndoBuildsDir, '$safeId.json');
  }

  /// Raw table JSON path: `manifest/<versionDir>/<table>.json`.
  String rawTablePath(String version, String table) {
    final safeTable = _requireSafeSegment(table, 'table');
    return p.join(
      manifestDir,
      versionToDirName(version),
      '$safeTable.json',
    );
  }

  /// Entity store JSON path: `entities/<versionDir>/<store>.json`.
  String entityStorePath(String version, String store) {
    final safeStore = _requireSafeSegment(store, 'store');
    return p.join(
      entitiesDir,
      versionToDirName(version),
      '$safeStore.json',
    );
  }

  /// Entity cache meta: `entities/<versionDir>/meta.json`.
  String entityCacheMetaPath(String version) {
    return p.join(
      entitiesDir,
      versionToDirName(version),
      'meta.json',
    );
  }

  /// Perk–weapon index: `entities/<versionDir>/perk-weapon-index.json`.
  String perkWeaponIndexPath(String version) {
    return p.join(
      entitiesDir,
      versionToDirName(version),
      'perk-weapon-index.json',
    );
  }

  /// User preferences: `users/<membershipId>/preferences.json`.
  String userPreferencesPath(String bungieMembershipId) {
    final safeId = _requireSafeSegment(
      bungieMembershipId,
      'bungieMembershipId',
    );
    return p.join(usersDir, safeId, 'preferences.json');
  }

  /// Creates top-level layout directories under [basePath] if missing.
  ///
  /// Does not create versioned subfolders (writers create those as needed).
  /// On web (no dart:io) this is a no-op — entity data uses prebuilt bundles.
  Future<void> ensureLayout() async {
    await layout.ensureStorageLayout(basePath, [
      manifestDir,
      entitiesDir,
      usersDir,
      fillInCacheDir,
      settingsDir,
    ]);
  }
}
