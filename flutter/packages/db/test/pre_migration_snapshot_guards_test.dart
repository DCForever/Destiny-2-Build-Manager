import 'dart:io';

import 'package:destiny2_db/destiny2_db.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Minimal v1 schema for snapshot/restore guard fixtures.
void _createV1Schema(Database raw) {
  raw.execute('PRAGMA foreign_keys = ON');
  raw.execute('''
CREATE TABLE users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  bungie_membership_id TEXT NOT NULL UNIQUE,
  membership_type INTEGER NOT NULL,
  display_name TEXT NOT NULL DEFAULT '',
  last_sync_at TEXT
);
CREATE TABLE builds (
  id TEXT NOT NULL PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  class_name TEXT NOT NULL,
  subclass TEXT NOT NULL,
  exotic_armor_hash INTEGER,
  exotic_armor_name TEXT,
  exotic_weapon_hash INTEGER,
  exotic_weapon_name TEXT,
  pinned_super TEXT,
  soft_stat_targets TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
''');
  raw.execute('PRAGMA user_version = 1');
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pre-mig-guards-');
  });

  tearDown(() {
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  group('M7 restore refuses missing or empty snapshot', () {
    test('missing snapshot throws; app.db byte-identical afterwards', () {
      final dbPath = p.join(tmp.path, 'app.db');
      final raw = sqlite3.open(dbPath);
      _createV1Schema(raw);
      raw.execute(
        "INSERT INTO users (bungie_membership_id, membership_type, display_name) "
        "VALUES ('m-m7', 3, 'M7')",
      );
      raw.close();

      final before = File(dbPath).readAsBytesSync();
      final missingSnap = p.join(tmp.path, 'app.db.pre-v2-MISSING');

      expect(
        () => restoreAppDbFromPreMigrationSnapshot(
          dbPath: dbPath,
          snapshotPath: missingSnap,
        ),
        throwsA(
          isA<PreMigrationSnapshotException>().having(
            (e) => e.message,
            'message',
            contains('cannot restore — snapshot missing or empty'),
          ),
        ),
      );

      expect(
        File(dbPath).readAsBytesSync(),
        equals(before),
        reason: 'refused restore must not alter app.db bytes',
      );
      expect(readSqliteUserVersion(dbPath), 1);
    });

    test('empty snapshot throws; app.db byte-identical afterwards', () {
      final dbPath = p.join(tmp.path, 'app.db');
      final raw = sqlite3.open(dbPath);
      _createV1Schema(raw);
      raw.execute(
        "INSERT INTO users (bungie_membership_id, membership_type, display_name) "
        "VALUES ('m-m7e', 3, 'M7Empty')",
      );
      raw.close();

      final before = File(dbPath).readAsBytesSync();
      final emptySnap = p.join(tmp.path, 'app.db.pre-v2-EMPTY');
      File(emptySnap).writeAsBytesSync(const []);

      expect(
        () => restoreAppDbFromPreMigrationSnapshot(
          dbPath: dbPath,
          snapshotPath: emptySnap,
        ),
        throwsA(
          isA<PreMigrationSnapshotException>().having(
            (e) => e.message,
            'message',
            contains('cannot restore — snapshot missing or empty'),
          ),
        ),
      );

      expect(
        File(dbPath).readAsBytesSync(),
        equals(before),
        reason: 'refused restore must not alter app.db bytes',
      );
      expect(readSqliteUserVersion(dbPath), 1);
    });
  });

  group('M8b snapshot create failure in guarded open', () {
    test(
      'forceSnapshotFail propagates; schema stays v1 (no migration)',
      () async {
        final dbPath = p.join(tmp.path, 'app.db');
        final raw = sqlite3.open(dbPath);
        _createV1Schema(raw);
        raw.execute(
          "INSERT INTO users (bungie_membership_id, membership_type, display_name) "
          "VALUES ('m-m8b', 3, 'M8b')",
        );
        raw.execute(
          "INSERT INTO builds (id, user_id, name, class_name, subclass, "
          "created_at, updated_at) VALUES "
          "('b-m8b', 1, 'StayV1', 'Warlock', '{}', 't0', 't0')",
        );
        raw.close();

        await expectLater(
          openAppDatabaseGuarded(
            dbPath,
            stampOverride: 'M8BFAIL',
            forceSnapshotFailForTest: () => true,
          ),
          throwsA(
            isA<PreMigrationSnapshotException>().having(
              (e) => e.message,
              'message',
              contains('forced snapshot failure'),
            ),
          ),
        );

        expect(readSqliteUserVersion(dbPath), 1);
        final check = sqlite3.open(dbPath);
        try {
          final cols = check
              .select('PRAGMA table_info(builds)')
              .map((r) => r['name'] as String)
              .toSet();
          expect(
            cols.contains('origin'),
            isFalse,
            reason: 'snapshot failure must abort before Drift migration',
          );
          expect(
            check.select('SELECT name FROM builds').single['name'],
            'StayV1',
          );
        } finally {
          check.close();
        }
        expect(
          File(p.join(tmp.path, 'app.db.pre-v2-M8BFAIL')).existsSync(),
          isFalse,
          reason: 'failed snapshot must not leave a pre-vN file',
        );
      },
    );
  });

  group('stampOverride path safety', () {
    test('rejects forward slash', () {
      expect(
        () => preMigrationSnapshotPath(
          dbPath: p.join(tmp.path, 'app.db'),
          targetVersion: 2,
          stampOverride: '../escape',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            'stampOverride',
          ),
        ),
      );
    });

    test('rejects leading slash', () {
      expect(
        () => preMigrationSnapshotPath(
          dbPath: p.join(tmp.path, 'app.db'),
          targetVersion: 2,
          stampOverride: '/abs',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(r'rejects backslash', () {
      expect(
        () => preMigrationSnapshotPath(
          dbPath: p.join(tmp.path, 'app.db'),
          targetVersion: 2,
          stampOverride: r'..\escape',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects ".." without separators', () {
      expect(
        () => preMigrationSnapshotPath(
          dbPath: p.join(tmp.path, 'app.db'),
          targetVersion: 2,
          stampOverride: '..',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('accepts normal stamp and keeps path under DB dir', () {
      final dbPath = p.join(tmp.path, 'app.db');
      final dest = preMigrationSnapshotPath(
        dbPath: dbPath,
        targetVersion: 2,
        stampOverride: 'SAFE-STAMP-1',
      );
      expect(p.dirname(dest), equals(tmp.path));
      expect(p.basename(dest), 'app.db.pre-v2-SAFE-STAMP-1');
      expect(dest.contains('..'), isFalse);
    });
  });
}
