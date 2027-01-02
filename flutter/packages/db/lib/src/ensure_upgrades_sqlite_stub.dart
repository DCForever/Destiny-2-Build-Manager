import 'ensure_upgrades.dart';

/// Web/non-FFI stub for [SqliteEnsureUpgradeExecutor].
class SqliteEnsureUpgradeExecutor implements EnsureUpgradeExecutor {
  SqliteEnsureUpgradeExecutor(Object db) {
    throw UnsupportedError(
      'SqliteEnsureUpgradeExecutor is native/FFI only; use DriftEnsureUpgradeExecutor on web.',
    );
  }

  @override
  Future<bool> tableExists(String name) => throw UnsupportedError('native/FFI only');

  @override
  Future<List<String>> columnNames(String table) =>
      throw UnsupportedError('native/FFI only');

  @override
  Future<bool?> columnIsNotNull(String table, String column) =>
      throw UnsupportedError('native/FFI only');

  @override
  Future<void> exec(String sql) => throw UnsupportedError('native/FFI only');
}

/// Web/non-FFI stub for [openSqliteMemory].
Never openSqliteMemory() {
  throw UnsupportedError('openSqliteMemory is native/FFI only.');
}
