import 'package:drift/drift.dart';
import 'package:meta/meta.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

import 'migration_version_table.dart';

/// Minimal SQL surface for idempotent ensure* upgrades (DART-014).
///
/// Product parity: `src/lib/db/client.ts` ensure functions use PRAGMA table_info
/// and conditional ALTER / CREATE / rebuild.
abstract class EnsureUpgradeExecutor {
  /// Whether a user table exists.
  Future<bool> tableExists(String name);

  /// Column names from `PRAGMA table_info(table)`.
  Future<List<String>> columnNames(String table);

  /// Whether [column] has NOT NULL (PRAGMA notnull=1). Null if column missing.
  Future<bool?> columnIsNotNull(String table, String column);

  /// Execute raw SQL (may contain multiple statements separated by `;`).
  Future<void> exec(String sql);
}

/// Drift-backed executor used from [AppDatabase] `beforeOpen`.
class DriftEnsureUpgradeExecutor implements EnsureUpgradeExecutor {
  DriftEnsureUpgradeExecutor(this._db);

  final GeneratedDatabase _db;

  static final _ident = RegExp(r'^[a-z_][a-z0-9_]*$');

  void _assertIdent(String name) {
    if (!_ident.hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'expected safe SQL identifier');
    }
  }

  @override
  Future<bool> tableExists(String name) async {
    _assertIdent(name);
    final rows = await _db.customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(name)],
      readsFrom: {},
    ).get();
    return rows.isNotEmpty;
  }

  Future<List<QueryRow>> _tableInfo(String table) async {
    _assertIdent(table);
    return _db
        .customSelect(
          'PRAGMA table_info($table)',
          readsFrom: {},
        )
        .get();
  }

  @override
  Future<List<String>> columnNames(String table) async {
    final rows = await _tableInfo(table);
    return rows.map((r) => r.read<String>('name')).toList();
  }

  @override
  Future<bool?> columnIsNotNull(String table, String column) async {
    final rows = await _tableInfo(table);
    for (final r in rows) {
      if (r.read<String>('name') == column) {
        return r.read<int>('notnull') == 1;
      }
    }
    return null;
  }

  @override
  Future<void> exec(String sql) async {
    // Split multi-statement product rebuild scripts; sqlite3 allows one at a time
    // via Drift customStatement (single statement).
    final parts = sql
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    for (final part in parts) {
      await _db.customStatement(part);
    }
  }
}

/// Direct sqlite3 executor for unit tests / import tooling without Drift createAll.
class SqliteEnsureUpgradeExecutor implements EnsureUpgradeExecutor {
  SqliteEnsureUpgradeExecutor(this.db);

  final sqlite3.Database db;

  static final _ident = RegExp(r'^[a-z_][a-z0-9_]*$');

  void _assertIdent(String name) {
    if (!_ident.hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'expected safe SQL identifier');
    }
  }

  @override
  Future<bool> tableExists(String name) async {
    _assertIdent(name);
    final rows = db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [name],
    );
    return rows.isNotEmpty;
  }

  @override
  Future<List<String>> columnNames(String table) async {
    _assertIdent(table);
    final rows = db.select('PRAGMA table_info($table)');
    return rows.map((r) => r['name'] as String).toList();
  }

  @override
  Future<bool?> columnIsNotNull(String table, String column) async {
    _assertIdent(table);
    final rows = db.select('PRAGMA table_info($table)');
    for (final r in rows) {
      if (r['name'] == column) {
        return (r['notnull'] as int) == 1;
      }
    }
    return null;
  }

  @override
  Future<void> exec(String sql) async {
    final parts = sql
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    for (final part in parts) {
      db.execute(part);
    }
  }
}

/// Test-only: invoked immediately after `DROP TABLE builds` inside the
/// identity-rebuild transaction (before rename/commit). Throw to abort and
/// prove ROLLBACK leaves builds + children unchanged.
///
/// Not re-exported from `destiny2_db.dart` — import `src/ensure_upgrades.dart`
/// from package tests only.
@visibleForTesting
Future<void> Function()? failAfterBuildsIdentityDropForTest;

/// Apply all product-mirroring ensure* upgrades (idempotent).
///
/// Order matches `runMigrations` ensure block in `src/lib/db/client.ts`.
/// Safe no-op when tables/columns already match current schema.
///
/// If a target table is missing, steps that would ALTER it are skipped
/// (safer than product for incomplete fixtures; greenfield uses createAll first).
Future<void> applyEnsureUpgrades(EnsureUpgradeExecutor ex) async {
  await _ensureSynergySubTypeColumn(ex);
  await _ensureStatValuesColumn(ex);
  await _ensureGearTierColumn(ex);
  await _ensureSocketPlugsColumn(ex);
  await _ensureSetItemInstanceIdColumn(ex);
  await _ensureBuildsIdentityColumns(ex);
  await _ensureVariantArtifactColumns(ex);
  await _ensureSoftStatTargetsColumn(ex);
  await _ensureSetOptimizerColumns(ex);
  await _ensureBuildSynergyTypesTable(ex);
  await _ensureSynergyLinkRequiredColumn(ex);
  await _ensureVariantSubclassKitColumn(ex);
  await _ensureWeaponRollTargetsTables(ex);
  await _ensureCatalogFilterCollectionsTable(ex);
  await ensureBuildsAutoBackupColumns(ex);
}

Future<void> _addColumnIfMissing(
  EnsureUpgradeExecutor ex, {
  required String table,
  required String column,
  required String alterSql,
}) async {
  if (!await ex.tableExists(table)) return;
  final cols = await ex.columnNames(table);
  if (cols.contains(column)) return;
  await ex.exec(alterSql);
}

Future<void> _ensureSynergySubTypeColumn(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'synergies',
    column: 'sub_type',
    alterSql: 'ALTER TABLE synergies ADD COLUMN sub_type TEXT',
  );
}

Future<void> _ensureSynergyLinkRequiredColumn(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'synergy_links',
    column: 'required',
    alterSql:
        'ALTER TABLE synergy_links ADD COLUMN required INTEGER NOT NULL DEFAULT 0',
  );
}

Future<void> _ensureStatValuesColumn(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'inventory_items',
    column: 'stat_values',
    alterSql: 'ALTER TABLE inventory_items ADD COLUMN stat_values TEXT',
  );
}

Future<void> _ensureGearTierColumn(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'inventory_items',
    column: 'gear_tier',
    alterSql: 'ALTER TABLE inventory_items ADD COLUMN gear_tier INTEGER',
  );
}

Future<void> _ensureSocketPlugsColumn(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'inventory_items',
    column: 'socket_plugs',
    alterSql: 'ALTER TABLE inventory_items ADD COLUMN socket_plugs TEXT',
  );
}

Future<void> _ensureSetItemInstanceIdColumn(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'set_items',
    column: 'instance_id',
    alterSql: 'ALTER TABLE set_items ADD COLUMN instance_id TEXT',
  );
}

Future<void> _ensureSoftStatTargetsColumn(EnsureUpgradeExecutor ex) async {
  // Product: if builds table missing (cols.length === 0) return
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'soft_stat_targets',
    alterSql: 'ALTER TABLE builds ADD COLUMN soft_stat_targets TEXT',
  );
}

Future<void> _ensureSetOptimizerColumns(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'sets',
    column: 'optimizer_constraints',
    alterSql: 'ALTER TABLE sets ADD COLUMN optimizer_constraints TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'sets',
    column: 'linked_mod_set_id',
    alterSql: 'ALTER TABLE sets ADD COLUMN linked_mod_set_id TEXT',
  );
}

Future<void> _ensureVariantArtifactColumns(EnsureUpgradeExecutor ex) async {
  // Check each column independently: a prior partial upgrade may have
  // artifact_hash without artifact_name (second ALTER failed / interrupted).
  await _addColumnIfMissing(
    ex,
    table: 'build_variants',
    column: 'artifact_hash',
    alterSql: 'ALTER TABLE build_variants ADD COLUMN artifact_hash INTEGER',
  );
  await _addColumnIfMissing(
    ex,
    table: 'build_variants',
    column: 'artifact_name',
    alterSql: 'ALTER TABLE build_variants ADD COLUMN artifact_name TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'build_variants',
    column: 'artifact_config',
    alterSql:
        "ALTER TABLE build_variants ADD COLUMN artifact_config TEXT NOT NULL DEFAULT '[]'",
  );
}

/// Add `build_variants.subclass_kit` and seed kit pieces from legacy builds.subclass.
///
/// Tree identity remains on builds.subclass (DBR-SUB-001). Kit composition moves
/// per-variant (DBR-SUB-003 / pkg-variant-subclass-kit).
Future<void> _ensureVariantSubclassKitColumn(EnsureUpgradeExecutor ex) async {
  if (!await ex.tableExists('build_variants')) return;
  final cols = await ex.columnNames('build_variants');
  final hadColumn = cols.contains('subclass_kit');
  if (!hadColumn) {
    await ex.exec(
      "ALTER TABLE build_variants ADD COLUMN subclass_kit TEXT NOT NULL DEFAULT '{}'",
    );
  }
  // Seed only when the column was just added. Re-seeding every open would
  // overwrite intentional empty '{}' kits from builds.subclass.
  if (hadColumn) return;
  if (!await ex.tableExists('builds')) return;
  await ex.exec('''
UPDATE build_variants
SET subclass_kit = (
  SELECT subclass FROM builds WHERE builds.id = build_variants.build_id
)
WHERE (subclass_kit IS NULL OR subclass_kit = '' OR subclass_kit = '{}')
  AND EXISTS (
    SELECT 1 FROM builds
    WHERE builds.id = build_variants.build_id
      AND builds.subclass IS NOT NULL
      AND builds.subclass != ''
      AND builds.subclass != '{}'
  )
''');
}

/// Extra `builds` columns copied during identity rebuild when already present.
///
/// Hardcoded CREATE columns (id, user_id, …, pinned_super, created_at,
/// updated_at) are always rewritten into `builds_identity_mig`; this map is
/// only the late / ensure-added user-data columns that would otherwise be
/// dropped by `DROP TABLE builds`.
///
/// Exposed for the sync test that pins this list against Drift + [lateColumnsByTable].
@visibleForTesting
const buildsIdentityRebuildKeepIfPresent = <String, String>{
  'soft_stat_targets': 'soft_stat_targets TEXT',
  'origin': "origin TEXT NOT NULL DEFAULT 'user'",
  'backup_id': 'backup_id TEXT',
  'backup_created_at': 'backup_created_at TEXT',
  'source_character_id': 'source_character_id TEXT',
  'worn_loadout_json': 'worn_loadout_json TEXT',
  'original_backup_name': 'original_backup_name TEXT',
  'notes': 'notes TEXT',
};

Future<void> _ensureBuildsIdentityColumns(EnsureUpgradeExecutor ex) async {
  if (!await ex.tableExists('builds')) return;
  final cols = await ex.columnNames('builds');

  if (!cols.contains('exotic_weapon_hash')) {
    await ex.exec(
      'ALTER TABLE builds ADD COLUMN exotic_weapon_hash INTEGER',
    );
    await ex.exec(
      'ALTER TABLE builds ADD COLUMN exotic_weapon_name TEXT',
    );
  }
  if (!cols.contains('pinned_super')) {
    await ex.exec('ALTER TABLE builds ADD COLUMN pinned_super TEXT');
  }

  final armorNotNull = await ex.columnIsNotNull('builds', 'exotic_armor_hash');
  if (armorNotNull == true) {
    // Drop NOT NULL on exotic_armor_hash via SQLite's documented 12-step ALTER:
    // foreign_keys OFF outside the transaction, copy, drop, rename,
    // foreign_key_check, commit, foreign_keys back ON. Copy any already-
    // present user-data columns (soft_stat_targets, auto-backup fields) so
    // the rebuild never wipes them.
    final extraDefs = <String>[];
    final extraNames = <String>[];
    void keepIfPresent(String name, String def) {
      if (!cols.contains(name)) return;
      extraDefs.add('  $def');
      extraNames.add(name);
    }

    for (final entry in buildsIdentityRebuildKeepIfPresent.entries) {
      keepIfPresent(entry.key, entry.value);
    }

    final extraDefSql =
        extraDefs.isEmpty ? '' : '\n${extraDefs.join(',\n')},';
    final extraListSql =
        extraNames.isEmpty ? '' : ',\n  ${extraNames.join(',\n  ')}';

    await ex.exec('PRAGMA foreign_keys = OFF');
    try {
      await ex.exec('''
BEGIN TRANSACTION;
CREATE TABLE builds_identity_mig (
  id TEXT PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  class_name TEXT NOT NULL,
  subclass TEXT NOT NULL,
  exotic_armor_hash INTEGER,
  exotic_armor_name TEXT,
  exotic_weapon_hash INTEGER,
  exotic_weapon_name TEXT,
  pinned_super TEXT,$extraDefSql
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
INSERT INTO builds_identity_mig (
  id, user_id, name, class_name, subclass,
  exotic_armor_hash, exotic_armor_name,
  exotic_weapon_hash, exotic_weapon_name, pinned_super$extraListSql,
  created_at, updated_at
)
SELECT
  id, user_id, name, class_name, subclass,
  exotic_armor_hash, exotic_armor_name,
  exotic_weapon_hash, exotic_weapon_name, pinned_super$extraListSql,
  created_at, updated_at
FROM builds;
''');
      await ex.exec('DROP TABLE builds');
      final failAfterDrop = failAfterBuildsIdentityDropForTest;
      if (failAfterDrop != null) {
        await failAfterDrop();
      }
      await ex.exec('''
ALTER TABLE builds_identity_mig RENAME TO builds;
PRAGMA foreign_key_check;
COMMIT;
''');
    } catch (_) {
      // Abort mid-rebuild must not leave a half-applied txn (DROP without
      // rename). ROLLBACK restores builds + cascaded children.
      try {
        await ex.exec('ROLLBACK');
      } catch (_) {}
      rethrow;
    } finally {
      await ex.exec('PRAGMA foreign_keys = ON');
    }
  }
}

Future<void> _ensureBuildSynergyTypesTable(EnsureUpgradeExecutor ex) async {
  if (!await ex.tableExists('build_synergy_types')) {
    await ex.exec('''
CREATE TABLE build_synergy_types (
  build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  sub_type TEXT,
  attached_at TEXT NOT NULL,
  UNIQUE(build_id, type, sub_type)
)
''');
  }

  if (!await ex.tableExists('build_synergies')) return;

  await ex.exec('''
INSERT OR IGNORE INTO build_synergy_types (build_id, type, sub_type, attached_at)
SELECT DISTINCT bs.build_id, s.type, COALESCE(s.sub_type, ''), bs.attached_at
FROM build_synergies bs
INNER JOIN synergies s ON s.id = bs.synergy_id;
DROP TABLE build_synergies;
''');
}

/// DART-073: Catalog roll targets (preferred + avoid).
Future<void> _ensureWeaponRollTargetsTables(EnsureUpgradeExecutor ex) async {
  if (!await ex.tableExists('weapon_roll_targets')) {
    await ex.exec('''
CREATE TABLE weapon_roll_targets (
  id TEXT NOT NULL PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  weapon_key TEXT NOT NULL,
  name TEXT NOT NULL,
  columns_json TEXT NOT NULL DEFAULT '[]',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE UNIQUE INDEX idx_weapon_roll_targets_user_weapon_name
  ON weapon_roll_targets (user_id, weapon_key, name);
CREATE INDEX idx_weapon_roll_targets_user_weapon
  ON weapon_roll_targets (user_id, weapon_key);
''');
  }
  if (!await ex.tableExists('weapon_roll_target_active')) {
    await ex.exec('''
CREATE TABLE weapon_roll_target_active (
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  weapon_key TEXT NOT NULL,
  target_id TEXT NOT NULL REFERENCES weapon_roll_targets(id) ON DELETE CASCADE,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (user_id, weapon_key)
);
''');
  }
}

/// Heal builds.origin / backup_* / notes + app_meta + backup_id unique index.
///
/// Covers legacy import (user_version 0 + old builds table) where Drift
/// onCreate createAll skips existing tables and would otherwise miss columns.
/// Also used from [AppDatabase] onUpgrade v1→v2 (idempotent ADD COLUMN).
Future<void> ensureBuildsAutoBackupColumns(EnsureUpgradeExecutor ex) async {
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'origin',
    alterSql:
        "ALTER TABLE builds ADD COLUMN origin TEXT NOT NULL DEFAULT 'user'",
  );
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'backup_id',
    alterSql: 'ALTER TABLE builds ADD COLUMN backup_id TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'backup_created_at',
    alterSql: 'ALTER TABLE builds ADD COLUMN backup_created_at TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'source_character_id',
    alterSql: 'ALTER TABLE builds ADD COLUMN source_character_id TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'worn_loadout_json',
    alterSql: 'ALTER TABLE builds ADD COLUMN worn_loadout_json TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'original_backup_name',
    alterSql: 'ALTER TABLE builds ADD COLUMN original_backup_name TEXT',
  );
  await _addColumnIfMissing(
    ex,
    table: 'builds',
    column: 'notes',
    alterSql: 'ALTER TABLE builds ADD COLUMN notes TEXT',
  );
  if (!await ex.tableExists('app_meta')) {
    await ex.exec(
      'CREATE TABLE IF NOT EXISTS app_meta ('
      'key TEXT NOT NULL PRIMARY KEY, '
      'value TEXT NOT NULL'
      ')',
    );
  }
  if (await ex.tableExists('builds')) {
    final cols = await ex.columnNames('builds');
    if (cols.contains('backup_id')) {
      await ex.exec(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_builds_backup_id '
        'ON builds (backup_id)',
      );
    }
  }
}

/// FEAT-20260807-004: named Catalog filter collections / presets.
Future<void> _ensureCatalogFilterCollectionsTable(
  EnsureUpgradeExecutor ex,
) async {
  if (!await ex.tableExists('catalog_filter_collections')) {
    await ex.exec('''
CREATE TABLE catalog_filter_collections (
  id TEXT NOT NULL PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  browse_mode TEXT NOT NULL,
  name TEXT NOT NULL,
  filters_json TEXT NOT NULL DEFAULT '{}',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE UNIQUE INDEX idx_catalog_filter_collections_user_mode_name
  ON catalog_filter_collections (user_id, browse_mode, name);
CREATE INDEX idx_catalog_filter_collections_user_mode
  ON catalog_filter_collections (user_id, browse_mode);
''');
  }
}

/// Convenience: open a raw in-memory sqlite3 DB (tests / tools).
sqlite3.Database openSqliteMemory() => sqlite3.sqlite3.openInMemory();

/// Late columns that greenfield create-all must expose (spot-check list).
const lateColumnsByTable = <String, List<String>>{
  'synergies': ['sub_type'],
  'inventory_items': ['stat_values', 'gear_tier', 'socket_plugs'],
  'set_items': ['instance_id'],
  'builds': [
    'exotic_weapon_hash',
    'exotic_weapon_name',
    'pinned_super',
    'soft_stat_targets',
    'origin',
    'backup_id',
    'backup_created_at',
    'source_character_id',
    'worn_loadout_json',
    'original_backup_name',
    'notes',
  ],
  'build_variants': [
    'artifact_hash',
    'artifact_name',
    'artifact_config',
    'subclass_kit',
  ],
  'sets': ['optimizer_constraints', 'linked_mod_set_id'],
};

/// Number of catalog steps (must match product ensure count).
int get ensureStepCount => ensureStepCatalog.length;
