import 'dart:io';

import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_mobile_host/host_bootstrap.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

class _FakeRefresh implements ManifestRefreshApi {
  _FakeRefresh(this.fixed);

  final ManifestStatus fixed;

  @override
  Future<bool> isStale() async => fixed.isStale;

  @override
  Future<ManifestStatus> refresh({
    bool forceFullDownload = false,
    bool rebuildInIsolate = true,
  }) async =>
      fixed;

  @override
  Future<ManifestStatus> status() async => fixed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dart040_bootstrap_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('open ensures layout, opens single DB, dispose closes', () async {
    final root = StorageRoot(basePath: tempDir.path);
    final db = AppDatabase.file(root.appDbPath);
    final services = await MobileHostBootstrap.open(
      storageRoot: root,
      database: db,
      manifestRefresh: _FakeRefresh(
        const ManifestStatus(
          cachedVersion: null,
          remoteVersion: null,
          isStale: true,
          entityCache: null,
        ),
      ),
    );

    expect(services.db, same(db));
    expect(services.isClosed, isFalse);
    expect(File(root.appDbPath).existsSync(), isTrue);
    expect(Directory(root.manifestDir).existsSync(), isTrue);
    expect(Directory(root.entitiesDir).existsSync(), isTrue);

    await services.dispose();
    expect(services.isClosed, isTrue);
  });

  /// BUG-20261224-003: mobile open must restore a pre-vN snapshot when a
  /// mid-migration failure leaves partial ADD COLUMN changes (same proof as
  /// auto_backup_migration_test (a2), through MobileHostBootstrap.open).
  test(
    'open restores pre-v2 snapshot after mid-migration failure',
    () async {
      final root = StorageRoot(basePath: tempDir.path);
      await root.ensureLayout();

      final raw = sqlite3.open(root.appDbPath);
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
      raw.execute(
        "INSERT INTO users (bungie_membership_id, membership_type, display_name) "
        "VALUES ('m-mobile', 3, 'Mobile')",
      );
      raw.execute(
        "INSERT INTO builds (id, user_id, name, class_name, subclass, "
        "created_at, updated_at) VALUES "
        "('b-mobile', 1, 'KeepMobile', 'Warlock', '{}', 't0', 't0')",
      );
      raw.close();

      Object? openError;
      try {
        await MobileHostBootstrap.open(
          storageRoot: root,
          stampOverride: 'MOBILERESTORE',
          manifestRefresh: _FakeRefresh(
            const ManifestStatus(
              cachedVersion: null,
              remoteVersion: null,
              isStale: true,
              entityCache: null,
            ),
          ),
          upgradeHook: ({
            required int from,
            required int to,
            required String phase,
          }) async {
            // after_all is outside the Drift upgrade txn — ADD COLUMN has
            // committed; without openAppDatabaseGuarded the partial schema
            // remains (after_columns alone rolls back inside the txn).
            if (phase == 'after_all') {
              throw StateError('forced failure after_all');
            }
          },
        );
      } catch (e) {
        openError = e;
      }
      expect(
        openError.toString(),
        contains('forced failure after_all'),
      );

      final check = sqlite3.open(root.appDbPath);
      try {
        expect(
          check.select('PRAGMA user_version').first['user_version'],
          1,
          reason: 'restore must leave user_version at pre-migration 1',
        );
        final cols = check
            .select('PRAGMA table_info(builds)')
            .map((r) => r['name'] as String)
            .toSet();
        expect(
          cols.contains('origin'),
          isFalse,
          reason: 'restore from pre-v2 snapshot must drop partial ALTER',
        );
        expect(
          check.select('SELECT name FROM builds').single['name'],
          'KeepMobile',
        );
      } finally {
        check.close();
      }
    },
  );
}
