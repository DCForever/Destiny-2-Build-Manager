import 'dart:io';

import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_db/src/ensure_upgrades.dart'
    show failAfterBuildsIdentityDropForTest;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Seed pre-rebuild rows into an already-open [raw] connection.
void _seedPreRebuildOn(Database raw) {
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
  exotic_armor_hash INTEGER NOT NULL,
  exotic_armor_name TEXT,
  exotic_weapon_hash INTEGER,
  exotic_weapon_name TEXT,
  pinned_super TEXT,
  soft_stat_targets TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE build_tags (
  build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
  tag_id TEXT NOT NULL,
  UNIQUE(build_id, tag_id)
);
CREATE TABLE build_variants (
  id TEXT NOT NULL PRIMARY KEY,
  build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  is_default INTEGER NOT NULL DEFAULT 0,
  notes TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE build_synergy_types (
  build_id TEXT NOT NULL REFERENCES builds(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  sub_type TEXT,
  attached_at TEXT NOT NULL,
  UNIQUE(build_id, type, sub_type)
);
CREATE TABLE sets (
  id TEXT NOT NULL PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE variant_set_attachments (
  id TEXT NOT NULL PRIMARY KEY,
  variant_id TEXT NOT NULL REFERENCES build_variants(id) ON DELETE CASCADE,
  set_id TEXT NOT NULL REFERENCES sets(id) ON DELETE RESTRICT,
  mode TEXT NOT NULL,
  snapshot_configs TEXT,
  attached_at TEXT NOT NULL
);
''');
  raw.execute('PRAGMA user_version = 2');
  raw.execute(
    "INSERT INTO users (bungie_membership_id, membership_type, display_name) "
    "VALUES ('m-guard', 3, 'Guard')",
  );
  raw.execute(
    "INSERT INTO builds (id, user_id, name, class_name, subclass, "
    "exotic_armor_hash, exotic_armor_name, soft_stat_targets, "
    "created_at, updated_at) VALUES "
    "('b1', 1, 'Keep', 'Titan', '{}', 42, 'Cuirass', "
    "'{\"resilience\":{\"min\":60}}', 't0', 't0')",
  );
  raw.execute(
    "INSERT INTO build_tags (build_id, tag_id) VALUES ('b1', 'raid')",
  );
  raw.execute(
    "INSERT INTO build_synergy_types "
    "(build_id, type, sub_type, attached_at) "
    "VALUES ('b1', 'element', 'solar', 't0')",
  );
  raw.execute(
    "INSERT INTO build_variants "
    "(id, build_id, name, is_default, notes, created_at, updated_at) "
    "VALUES ('v1', 'b1', 'Default', 1, 'keep', 't0', 't0')",
  );
  raw.execute(
    "INSERT INTO sets (id, user_id, name, type, created_at, updated_at) "
    "VALUES ('s1', 1, 'Armor', 'armor', 't0', 't0')",
  );
  raw.execute(
    "INSERT INTO variant_set_attachments "
    "(id, variant_id, set_id, mode, attached_at) "
    "VALUES ('a1', 'v1', 's1', 'live', 't0')",
  );
}

/// Pre-rebuild fixture with children + attachment (for txn rollback proof).
void _seedPreRebuildDb(String dbPath) {
  final raw = sqlite3.open(dbPath);
  _seedPreRebuildOn(raw);
  raw.close();
}

Map<String, int> _childCounts(Database raw) {
  int count(String table) =>
      raw.select('SELECT COUNT(*) AS c FROM $table').single['c'] as int;
  return {
    'builds': count('builds'),
    'build_tags': count('build_tags'),
    'build_variants': count('build_variants'),
    'build_synergy_types': count('build_synergy_types'),
    'variant_set_attachments': count('variant_set_attachments'),
  };
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('builds-identity-guards-');
    failAfterBuildsIdentityDropForTest = null;
  });

  tearDown(() {
    failAfterBuildsIdentityDropForTest = null;
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  test(
    'identity rebuild aborts after DROP: transaction restores builds + children',
    () async {
      final dbPath = p.join(tmp.path, 'app.db');
      _seedPreRebuildDb(dbPath);

      final before = sqlite3.open(dbPath);
      final beforeCounts = _childCounts(before);
      expect(beforeCounts['builds'], 1);
      expect(beforeCounts['build_tags'], 1);
      expect(beforeCounts['build_variants'], 1);
      expect(beforeCounts['build_synergy_types'], 1);
      expect(beforeCounts['variant_set_attachments'], 1);
      final armorNotNull = before
          .select('PRAGMA table_info(builds)')
          .where((r) => r['name'] == 'exotic_armor_hash')
          .single['notnull'];
      expect(armorNotNull, 1);
      before.close();

      failAfterBuildsIdentityDropForTest = () async {
        throw StateError('forced failure after DROP TABLE builds');
      };

      // Direct file open — no prepareAppDbFileForOpen snapshot.
      await expectLater(
        () async {
          final db = AppDatabase.file(dbPath);
          try {
            await db.customSelect('SELECT 1').get();
          } finally {
            await db.close();
          }
        }(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('forced failure after DROP TABLE builds'),
          ),
        ),
      );

      failAfterBuildsIdentityDropForTest = null;

      final after = sqlite3.open(dbPath);
      try {
        final afterCounts = _childCounts(after);
        expect(
          afterCounts['builds'],
          beforeCounts['builds'],
          reason: 'builds row must survive aborted identity rebuild',
        );
        expect(
          afterCounts['build_tags'],
          beforeCounts['build_tags'],
          reason: 'build_tags must survive aborted identity rebuild',
        );
        expect(
          afterCounts['build_variants'],
          beforeCounts['build_variants'],
          reason: 'build_variants must survive aborted identity rebuild',
        );
        expect(
          afterCounts['build_synergy_types'],
          beforeCounts['build_synergy_types'],
          reason: 'build_synergy_types must survive aborted identity rebuild',
        );
        expect(
          afterCounts['variant_set_attachments'],
          beforeCounts['variant_set_attachments'],
          reason:
              'variant_set_attachments must survive aborted identity rebuild',
        );
        final stillNotNull = after
            .select('PRAGMA table_info(builds)')
            .where((r) => r['name'] == 'exotic_armor_hash')
            .single['notnull'];
        expect(
          stillNotNull,
          1,
          reason: 'aborted rebuild must not leave nullable armor schema',
        );
      } finally {
        after.close();
      }
    },
  );

  test(
    'after identity rebuild, foreign_keys is ON and orphan build_tags rejected',
    () async {
      final dbPath = p.join(tmp.path, 'app.db');
      _seedPreRebuildDb(dbPath);

      final db = AppDatabase.file(dbPath);
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(
        fk.read<int>('foreign_keys'),
        1,
        reason: 'rebuild must leave PRAGMA foreign_keys = ON',
      );

      await expectLater(
        db.customStatement(
          "INSERT INTO build_tags (build_id, tag_id) VALUES ('missing', 'x')",
        ),
        throwsA(anything),
        reason: 'orphan build_tags insert must be rejected with FK ON',
      );

      final tags = await db
          .customSelect(
            "SELECT COUNT(*) AS c FROM build_tags WHERE build_id = 'missing'",
            readsFrom: {},
          )
          .getSingle();
      expect(tags.read<int>('c'), 0);
    },
  );

  test(
    'createPreMigrationSnapshot refuses same stamp and leaves first bytes intact',
    () {
      final dbPath = p.join(tmp.path, 'app.db');
      _seedPreRebuildDb(dbPath);

      const stamp = 'GUARDSTAMP';
      final first = createPreMigrationSnapshot(
        dbPath: dbPath,
        targetVersion: driftSchemaVersionCurrent,
        stampOverride: stamp,
      );
      final firstBytes = File(first).readAsBytesSync();
      expect(firstBytes.length, greaterThan(0));

      expect(
        () => createPreMigrationSnapshot(
          dbPath: dbPath,
          targetVersion: driftSchemaVersionCurrent,
          stampOverride: stamp,
        ),
        throwsA(
          isA<PreMigrationSnapshotException>().having(
            (e) => e.message,
            'message',
            contains('snapshot already exists'),
          ),
        ),
      );

      expect(
        File(first).readAsBytesSync(),
        equals(firstBytes),
        reason: 'second create must not overwrite the first snapshot bytes',
      );
    },
  );

  test(
    'SqliteEnsureUpgradeExecutor: ROLLBACK after DROP abort; COMMIT cannot '
    'finalize a half-applied rebuild',
    () async {
      final raw = sqlite3.openInMemory();
      addTearDown(raw.close);
      _seedPreRebuildOn(raw);
      final beforeCounts = _childCounts(raw);
      expect(beforeCounts['builds'], 1);
      expect(beforeCounts['variant_set_attachments'], 1);

      failAfterBuildsIdentityDropForTest = () async {
        throw StateError('forced failure after DROP TABLE builds');
      };

      await expectLater(
        applyEnsureUpgrades(SqliteEnsureUpgradeExecutor(raw)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('forced failure after DROP TABLE builds'),
          ),
        ),
      );
      failAfterBuildsIdentityDropForTest = null;

      // Still-open connection: ROLLBACK must have restored builds + children.
      final afterAbort = _childCounts(raw);
      expect(
        afterAbort['builds'],
        beforeCounts['builds'],
        reason: 'ROLLBACK must restore builds on the open connection',
      );
      expect(
        afterAbort['build_tags'],
        beforeCounts['build_tags'],
        reason: 'ROLLBACK must restore build_tags on the open connection',
      );
      expect(
        afterAbort['build_variants'],
        beforeCounts['build_variants'],
        reason: 'ROLLBACK must restore build_variants on the open connection',
      );
      expect(
        afterAbort['build_synergy_types'],
        beforeCounts['build_synergy_types'],
        reason:
            'ROLLBACK must restore build_synergy_types on the open connection',
      );
      expect(
        afterAbort['variant_set_attachments'],
        beforeCounts['variant_set_attachments'],
        reason:
            'ROLLBACK must restore variant_set_attachments on the open connection',
      );
      expect(
        raw
            .select('PRAGMA table_info(builds)')
            .where((r) => r['name'] == 'exotic_armor_hash')
            .single['notnull'],
        1,
        reason: 'aborted rebuild must leave exotic_armor_hash NOT NULL',
      );

      // Attempt COMMIT on the still-open connection. After ROLLBACK there is
      // no open txn to finalize; without ROLLBACK, COMMIT would persist DROP.
      try {
        raw.execute('COMMIT');
      } catch (_) {
        // "cannot commit - no transaction is active" is expected after ROLLBACK.
      }

      final afterCommit = _childCounts(raw);
      expect(
        afterCommit['builds'],
        beforeCounts['builds'],
        reason: 'COMMIT after abort must not leave builds dropped',
      );
      expect(
        afterCommit['build_tags'],
        beforeCounts['build_tags'],
        reason: 'COMMIT after abort must not leave build_tags cascaded away',
      );
      expect(
        afterCommit['build_variants'],
        beforeCounts['build_variants'],
        reason:
            'COMMIT after abort must not leave build_variants cascaded away',
      );
      expect(
        afterCommit['build_synergy_types'],
        beforeCounts['build_synergy_types'],
        reason:
            'COMMIT after abort must not leave build_synergy_types cascaded away',
      );
      expect(
        afterCommit['variant_set_attachments'],
        beforeCounts['variant_set_attachments'],
        reason:
            'COMMIT after abort must not leave variant_set_attachments cascaded away',
      );
      final migLeft = raw.select(
        "SELECT name FROM sqlite_master WHERE type='table' "
        "AND name='builds_identity_mig'",
      );
      expect(
        migLeft,
        isEmpty,
        reason: 'mig table must not remain after aborted rebuild',
      );
    },
  );
}
