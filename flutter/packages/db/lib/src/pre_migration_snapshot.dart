import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'migration_version_table.dart';

/// Thrown when a required pre-migration snapshot cannot be created.
///
/// Callers must abort opening Drift so the DB stays at its old version.
class PreMigrationSnapshotException implements Exception {
  PreMigrationSnapshotException(this.message);

  final String message;

  @override
  String toString() => 'PreMigrationSnapshotException: $message';
}

/// Result of [prepareAppDbFileForOpen].
class AppDbOpenPrep {
  const AppDbOpenPrep({
    required this.dbPath,
    this.snapshotPath,
    required this.fromVersion,
    required this.needsUpgrade,
  });

  final String dbPath;
  final String? snapshotPath;
  final int fromVersion;
  final bool needsUpgrade;
}

/// Reads sqlite `user_version` without opening Drift.
int readSqliteUserVersion(String dbPath) {
  final file = File(dbPath);
  if (!file.existsSync()) return 0;
  final db = sqlite3.open(dbPath);
  try {
    final row = db.select('PRAGMA user_version').first;
    return row['user_version'] as int? ?? 0;
  } finally {
    db.close();
  }
}

/// True when `builds.exotic_armor_hash` is NOT NULL — the ensure* identity
/// rebuild path will DROP/recreate `builds` on open.
bool needsBuildsIdentityRebuild(String dbPath) {
  final file = File(dbPath);
  if (!file.existsSync()) return false;
  final db = sqlite3.open(dbPath);
  try {
    final tables = db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'builds'",
    );
    if (tables.isEmpty) return false;
    for (final row in db.select('PRAGMA table_info(builds)')) {
      if (row['name'] == 'exotic_armor_hash') {
        return (row['notnull'] as int? ?? 0) == 1;
      }
    }
    return false;
  } finally {
    db.close();
  }
}

/// Rejects [stampOverride] values that could escape the DB directory.
///
/// Test-only stamps must stay basename-safe: no `/`, `\`, or `..`.
void _assertSafeStampOverride(String? stampOverride) {
  if (stampOverride == null) return;
  if (stampOverride.contains('/') ||
      stampOverride.contains(r'\') ||
      stampOverride.contains('..')) {
    throw ArgumentError.value(
      stampOverride,
      'stampOverride',
      'must not contain path separators or ".."',
    );
  }
}

/// Builds `app.db.pre-v<N>-<UTC stamp>` beside [dbPath].
String preMigrationSnapshotPath({
  required String dbPath,
  required int targetVersion,
  DateTime? utcNow,
  String? stampOverride,
}) {
  _assertSafeStampOverride(stampOverride);
  final stamp = stampOverride ??
      (utcNow ?? DateTime.now().toUtc())
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '')
          .replaceAll('-', '');
  final dir = p.dirname(dbPath);
  final base = p.basename(dbPath);
  return p.join(dir, '$base.pre-v$targetVersion-$stamp');
}

/// Checkpoints WAL then copies db / -wal / -shm into [destPath] siblings,
/// or uses `VACUUM INTO` when available.
///
/// Prefer VACUUM INTO (single consistent file). Fallback: WAL checkpoint +
/// byte copy of db and sidecars so WAL-only rows are captured.
String createPreMigrationSnapshot({
  required String dbPath,
  required int targetVersion,
  DateTime? utcNow,
  String? stampOverride,
  bool Function()? forceFailForTest,
}) {
  if (forceFailForTest?.call() == true) {
    throw PreMigrationSnapshotException('forced snapshot failure (test)');
  }
  final source = File(dbPath);
  if (!source.existsSync()) {
    throw PreMigrationSnapshotException('database file missing: $dbPath');
  }
  final dest = preMigrationSnapshotPath(
    dbPath: dbPath,
    targetVersion: targetVersion,
    utcNow: utcNow,
    stampOverride: stampOverride,
  );
  if (File(dest).existsSync()) {
    throw PreMigrationSnapshotException('snapshot already exists: $dest');
  }

  // VACUUM INTO yields one consistent file including WAL contents.
  final db = sqlite3.open(dbPath);
  try {
    db.execute('PRAGMA wal_checkpoint(FULL)');
    final escaped = dest.replaceAll("'", "''");
    try {
      db.execute("VACUUM INTO '$escaped'");
      if (!File(dest).existsSync() || File(dest).lengthSync() < 1) {
        throw PreMigrationSnapshotException('VACUUM INTO produced empty file');
      }
      return dest;
    } catch (e) {
      if (e is PreMigrationSnapshotException) rethrow;
      // Fallback: copy main + wal + shm after checkpoint.
      source.copySync(dest);
      final wal = File('$dbPath-wal');
      final shm = File('$dbPath-shm');
      if (wal.existsSync()) {
        wal.copySync('$dest-wal');
      }
      if (shm.existsSync()) {
        shm.copySync('$dest-shm');
      }
      if (!File(dest).existsSync() || File(dest).lengthSync() < 1) {
        throw PreMigrationSnapshotException(
          'snapshot copy failed after VACUUM INTO error: $e',
        );
      }
      return dest;
    }
  } catch (e) {
    if (e is PreMigrationSnapshotException) rethrow;
    throw PreMigrationSnapshotException('snapshot failed: $e');
  } finally {
    db.close();
  }
}

/// Before Drift opens [dbPath]: if an upgrade to [driftSchemaVersionCurrent]
/// is needed, or the builds identity rebuild will run, write a pre-vN snapshot.
/// Snapshot failure aborts (no Drift open).
///
/// Brand-new paths (missing file) skip the snapshot — Drift will create vN.
AppDbOpenPrep prepareAppDbFileForOpen(
  String dbPath, {
  int targetVersion = driftSchemaVersionCurrent,
  DateTime? utcNow,
  String? stampOverride,
  bool Function()? forceFailForTest,
}) {
  final file = File(dbPath);
  if (!file.existsSync()) {
    return AppDbOpenPrep(
      dbPath: dbPath,
      fromVersion: 0,
      needsUpgrade: false,
    );
  }
  final from = readSqliteUserVersion(dbPath);
  final versionUpgrade = from < targetVersion;
  final identityRebuild = needsBuildsIdentityRebuild(dbPath);
  if (!versionUpgrade && !identityRebuild) {
    return AppDbOpenPrep(
      dbPath: dbPath,
      fromVersion: from,
      needsUpgrade: false,
    );
  }
  final snapshot = createPreMigrationSnapshot(
    dbPath: dbPath,
    targetVersion: targetVersion,
    utcNow: utcNow,
    stampOverride: stampOverride,
    forceFailForTest: forceFailForTest,
  );
  return AppDbOpenPrep(
    dbPath: dbPath,
    snapshotPath: snapshot,
    fromVersion: from,
    needsUpgrade: true,
  );
}

/// Replace [dbPath] with [snapshotPath] contents without deleting [dbPath] first.
///
/// Copies the snapshot to `app.db.restore-tmp`, renames that over [dbPath],
/// then removes `-wal` / `-shm`. Never deletes [dbPath] before the replacement
/// is in place — sidecars are dropped only after [File.renameSync] succeeds so
/// a failed rename cannot orphan WAL-only rows. [forceFailForTest] simulates a
/// copy failure after the tmp write; [forceRenameFailForTest] fails immediately
/// before rename (leaves [dbPath], `-wal`/`-shm`, and the snapshot untouched).
void restoreAppDbFromPreMigrationSnapshot({
  required String dbPath,
  required String snapshotPath,
  bool Function()? forceFailForTest,
  bool Function()? forceRenameFailForTest,
}) {
  final snap = File(snapshotPath);
  if (!snap.existsSync() || snap.lengthSync() < 1) {
    throw PreMigrationSnapshotException(
      'cannot restore — snapshot missing or empty: $snapshotPath',
    );
  }
  final tmpPath = '$dbPath.restore-tmp';
  final tmp = File(tmpPath);
  if (tmp.existsSync()) {
    tmp.deleteSync();
  }
  try {
    snap.copySync(tmpPath);
    if (forceFailForTest?.call() == true) {
      throw PreMigrationSnapshotException(
        'forced restore copy failure (test); snapshot=$snapshotPath',
      );
    }
    if (!tmp.existsSync() || tmp.lengthSync() < 1) {
      throw PreMigrationSnapshotException(
        'restore tmp missing or empty: $tmpPath (snapshot=$snapshotPath)',
      );
    }
    if (forceRenameFailForTest?.call() == true) {
      throw PreMigrationSnapshotException(
        'forced restore rename failure (test); snapshot=$snapshotPath',
      );
    }
    // Atomic-ish replace of the main file, then drop sidecars.
    tmp.renameSync(dbPath);
    for (final suffix in ['-wal', '-shm']) {
      final f = File('$dbPath$suffix');
      if (f.existsSync()) {
        f.deleteSync();
      }
    }
    final snapWal = File('$snapshotPath-wal');
    final snapShm = File('$snapshotPath-shm');
    if (snapWal.existsSync()) {
      snapWal.copySync('$dbPath-wal');
    }
    if (snapShm.existsSync()) {
      snapShm.copySync('$dbPath-shm');
    }
  } catch (e) {
    if (tmp.existsSync()) {
      try {
        tmp.deleteSync();
      } catch (_) {}
    }
    if (e is PreMigrationSnapshotException) rethrow;
    throw PreMigrationSnapshotException(
      'restore failed ($e); snapshot intact at $snapshotPath',
    );
  }
}

