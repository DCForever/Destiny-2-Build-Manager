import 'package:sqlite3/sqlite3.dart' as sqlite3;

import 'ensure_upgrades.dart';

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

/// Convenience: open a raw in-memory sqlite3 DB (tests / tools).
sqlite3.Database openSqliteMemory() => sqlite3.sqlite3.openInMemory();
