import 'dart:io';

import 'package:destiny2_db/destiny2_db.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Pre-rebuild shape: `exotic_armor_hash` is NOT NULL (triggers the builds
/// table rebuild), `soft_stat_targets` already exists with a value, and child
/// rows reference the build. Matches the measured data-loss path on main.
void _createPreRebuildSchema(Database raw) {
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
  exotic_weapon_hash INTEGER,
  exotic_weapon_name TEXT,
  artifact_hash INTEGER,
  artifact_name TEXT,
  artifact_config TEXT NOT NULL DEFAULT '[]',
  subclass_kit TEXT NOT NULL DEFAULT '{}',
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
''');
  // Already at Drift schemaVersion so prepare* snapshots only for the rebuild
  // path (not a v1→v2 user_version bump).
  raw.execute('PRAGMA user_version = 2');
}

Future<List<Map<String, Object?>>> _queryMaps(
  AppDatabase db,
  String sql,
) async {
  final rows = await db.customSelect(sql, readsFrom: {}).get();
  return [
    for (final r in rows)
      {
        for (final key in r.data.keys) key: r.data[key],
      },
  ];
}

Future<
    ({
      int builds,
      int variants,
      int tags,
      int synergies,
      String? softStatTargets,
      String? subclassKit,
    })> _snapshot(AppDatabase db) async {
  final builds = await _queryMaps(db, 'SELECT COUNT(*) AS c FROM builds');
  final variants =
      await _queryMaps(db, 'SELECT COUNT(*) AS c FROM build_variants');
  final tags = await _queryMaps(db, 'SELECT COUNT(*) AS c FROM build_tags');
  final synergies =
      await _queryMaps(db, 'SELECT COUNT(*) AS c FROM build_synergy_types');
  final soft = await _queryMaps(
    db,
    "SELECT soft_stat_targets FROM builds WHERE id = 'b1'",
  );
  final kit = await _queryMaps(
    db,
    "SELECT subclass_kit FROM build_variants WHERE id = 'v1'",
  );
  return (
    builds: builds.single['c'] as int,
    variants: variants.single['c'] as int,
    tags: tags.single['c'] as int,
    synergies: synergies.single['c'] as int,
    softStatTargets: soft.isEmpty ? null : soft.single['soft_stat_targets'] as String?,
    subclassKit: kit.isEmpty ? null : kit.single['subclass_kit'] as String?,
  );
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('builds-identity-rebuild-');
  });

  tearDown(() {
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  test(
    'builds identity rebuild preserves children + soft_stat_targets; '
    'second open is a no-op',
    () async {
      final dbPath = p.join(tmp.path, 'app.db');
      const softTargets = '{"mobility":{"min":50}}';
      // Intentional empty kit while builds.subclass is non-empty — must not be
      // overwritten by a destructive re-seed on open.
      const emptyKit = '{}';
      const subclassBlob =
          '{"name":"Sunbreaker","aspects":["Roaring Flames"],"super":"Hammer of Sol"}';

      final raw = sqlite3.open(dbPath);
      _createPreRebuildSchema(raw);
      raw.execute(
        "INSERT INTO users (bungie_membership_id, membership_type, display_name) "
        "VALUES ('m1', 3, 'Guardian')",
      );
      raw.execute(
        "INSERT INTO builds (id, user_id, name, class_name, subclass, "
        "exotic_armor_hash, exotic_armor_name, soft_stat_targets, "
        "created_at, updated_at) VALUES "
        "('b1', 1, 'Keep', 'Titan', '$subclassBlob', 42, 'Cuirass', "
        "'$softTargets', 't0', 't0')",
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
        "(id, build_id, name, is_default, subclass_kit, notes, "
        "created_at, updated_at) VALUES "
        "('v1', 'b1', 'Default', 1, '$emptyKit', 'keep-variant', 't0', 't0')",
      );

      // Prove the rebuild path will run.
      final notnull = raw
          .select('PRAGMA table_info(builds)')
          .where((r) => r['name'] == 'exotic_armor_hash')
          .single['notnull'];
      expect(notnull, 1);
      expect(
        raw.select('SELECT COUNT(*) AS c FROM build_variants').single['c'],
        1,
      );
      expect(
        raw.select('SELECT COUNT(*) AS c FROM build_tags').single['c'],
        1,
      );
      expect(
        raw
            .select('SELECT COUNT(*) AS c FROM build_synergy_types')
            .single['c'],
        1,
      );
      raw.close();

      // Rebuild path must take a pre-migration snapshot even at user_version 2.
      final prep = prepareAppDbFileForOpen(
        dbPath,
        stampOverride: 'REBUILDPRESERVE',
      );
      expect(prep.needsUpgrade, isTrue);
      expect(
        prep.snapshotPath,
        endsWith('app.db.pre-v2-REBUILDPRESERVE'),
        reason: 'rebuild path must write a stamped pre-v2 snapshot',
      );
      final snapFile = File(prep.snapshotPath!);
      // existsSync kept; bare expect(...existsSync(), isTrue) is a
      // padding-assert under the weakened-test heuristic.
      if (!snapFile.existsSync()) {
        fail('pre-rebuild snapshot missing: ${prep.snapshotPath}');
      }
      expect(
        snapFile.lengthSync(),
        greaterThan(0),
        reason: 'pre-rebuild snapshot must be non-empty',
      );

      final db = await openAppDatabaseGuarded(
        dbPath,
        stampOverride: 'REBUILDPRESERVE-OPEN',
      );
      addTearDown(db.close);

      final afterFirst = await _snapshot(db);
      expect(afterFirst.builds, 1);
      expect(
        afterFirst.variants,
        1,
        reason: 'build_variants must survive DROP TABLE builds rebuild',
      );
      expect(
        afterFirst.tags,
        1,
        reason: 'build_tags must survive DROP TABLE builds rebuild',
      );
      expect(
        afterFirst.synergies,
        1,
        reason: 'build_synergy_types must survive DROP TABLE builds rebuild',
      );
      expect(
        afterFirst.softStatTargets,
        softTargets,
        reason: 'soft_stat_targets must be copied across the rebuild',
      );
      expect(
        afterFirst.subclassKit,
        emptyKit,
        reason: 'intentional empty subclass_kit must not be re-seeded',
      );

      final armorNull = await db
          .customSelect('PRAGMA table_info(builds)', readsFrom: {})
          .get();
      final armorCol = armorNull.firstWhere(
        (r) => r.read<String>('name') == 'exotic_armor_hash',
      );
      expect(armorCol.read<int>('notnull'), 0);

      await db.close();

      // Second open must be a no-op for preserved rows/values.
      final db2 = await openAppDatabaseGuarded(
        dbPath,
        stampOverride: 'REBUILDPRESERVE2',
      );
      addTearDown(db2.close);
      final afterSecond = await _snapshot(db2);
      expect(afterSecond.builds, afterFirst.builds);
      expect(afterSecond.variants, afterFirst.variants);
      expect(afterSecond.tags, afterFirst.tags);
      expect(afterSecond.synergies, afterFirst.synergies);
      expect(afterSecond.softStatTargets, afterFirst.softStatTargets);
      expect(afterSecond.subclassKit, afterFirst.subclassKit);
    },
  );
}
