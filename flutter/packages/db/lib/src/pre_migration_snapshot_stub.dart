import 'migration_version_table.dart';

/// Thrown when a required pre-migration snapshot cannot be created.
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

int readSqliteUserVersion(String dbPath) =>
    throw UnsupportedError('readSqliteUserVersion is native/IO only.');

bool needsBuildsIdentityRebuild(String dbPath) =>
    throw UnsupportedError('needsBuildsIdentityRebuild is native/IO only.');

String preMigrationSnapshotPath({
  required String dbPath,
  required int targetVersion,
  DateTime? utcNow,
  String? stampOverride,
}) =>
    throw UnsupportedError('preMigrationSnapshotPath is native/IO only.');

String createPreMigrationSnapshot({
  required String dbPath,
  required int targetVersion,
  DateTime? utcNow,
  String? stampOverride,
  bool Function()? forceFailForTest,
}) =>
    throw UnsupportedError('createPreMigrationSnapshot is native/IO only.');

AppDbOpenPrep prepareAppDbFileForOpen(
  String dbPath, {
  int targetVersion = driftSchemaVersionCurrent,
  DateTime? utcNow,
  String? stampOverride,
  bool Function()? forceFailForTest,
}) =>
    throw UnsupportedError('prepareAppDbFileForOpen is native/IO only.');

void restoreAppDbFromPreMigrationSnapshot({
  required String dbPath,
  required String snapshotPath,
  bool Function()? forceFailForTest,
  bool Function()? forceRenameFailForTest,
}) =>
    throw UnsupportedError(
      'restoreAppDbFromPreMigrationSnapshot is native/IO only.',
    );
