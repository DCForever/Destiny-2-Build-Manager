import 'dart:developer' as developer;

import '../app_database.dart';
import '../migration_version_table.dart';
import 'app_meta_repository.dart';
import 'build_repository.dart';
import 'library_records.dart';
import 'user_repository.dart';
import 'variant_repository.dart';

/// Resolve the stable library user that owns all auto-backup builds.
///
/// Always [kAutoBackupLibraryMembershipId] — never the last-synced Bungie user —
/// so backups stay listed/cleanable after inventory sync.
Future<int> ensureAutoBackupUserId(AppDatabase db) async {
  final user = await ensureUser(
    db,
    bungieMembershipId: kAutoBackupLibraryMembershipId,
    membershipType: 0,
    displayName: 'Auto-backups',
  );
  return user.id;
}

/// One character backup ready to insert as `origin=auto_backup`.
class AutoBackupInsert {
  const AutoBackupInsert({
    required this.backupId,
    required this.name,
    required this.createdAt,
    required this.wornLoadoutJson,
    this.className = 'Warlock',
    this.sourceCharacterId,
    this.exoticArmorHash,
    this.exoticArmorName,
    this.exoticWeaponHash,
    this.exoticWeaponName,
    this.subclass,
  });

  final String backupId;
  final String name;
  final String createdAt;
  final String wornLoadoutJson;
  final String className;
  final String? sourceCharacterId;
  final int? exoticArmorHash;
  final String? exoticArmorName;
  final int? exoticWeaponHash;
  final String? exoticWeaponName;
  final Object? subclass;
}

/// Stable build id for an auto-backup row (`auto-backup-<backupId>`).
String autoBackupBuildId(String backupId) => 'auto-backup-$backupId';

/// Insert one auto-backup build + default empty variant (idempotent on backupId).
///
/// Returns the existing row when [backupId] is already present.
Future<BuildRecord> insertAutoBackupBuild(
  AppDatabase db,
  int userId,
  AutoBackupInsert backup, {
  required String now,
}) {
  return db.transaction(() async {
    final existing = await getBuildByBackupId(db, backup.backupId);
    if (existing != null) return existing;

    final buildId = autoBackupBuildId(backup.backupId);
    final created = await createBuildRecord(
      db,
      userId,
      id: buildId,
      name: backup.name,
      className: backup.className,
      subclass: backup.subclass ?? const <String, Object?>{},
      exoticArmorHash: backup.exoticArmorHash,
      exoticArmorName: backup.exoticArmorName,
      exoticWeaponHash: backup.exoticWeaponHash,
      exoticWeaponName: backup.exoticWeaponName,
      origin: kBuildOriginAutoBackup,
      backupId: backup.backupId,
      backupCreatedAt: backup.createdAt,
      sourceCharacterId: backup.sourceCharacterId,
      wornLoadoutJson: backup.wornLoadoutJson,
      originalBackupName: backup.name,
      notes: null,
      now: now,
    );
    await createVariantRecord(
      db,
      id: '$buildId-default',
      buildId: buildId,
      name: 'Default',
      isDefault: true,
      notes: null,
      now: backup.createdAt.isNotEmpty ? backup.createdAt : now,
    );
    return created;
  });
}

/// Result of a one-time JSON → DB import attempt.
class CharacterBackupsImportResult {
  const CharacterBackupsImportResult({
    required this.insertedCount,
    required this.alreadyDone,
    required this.markerSet,
    this.attentionMessage,
  });

  final int insertedCount;
  final bool alreadyDone;
  final bool markerSet;
  final String? attentionMessage;

  bool get needsAttention =>
      attentionMessage != null && attentionMessage!.trim().isNotEmpty;
}

/// Import parsed backups in ONE transaction with the done-marker.
///
/// - When the marker is already set: no-op (insertedCount 0, alreadyDone true).
/// - [backups] empty with [attentionMessage]: sets attention, leaves marker
///   unset, inserts nothing (caller used this for corrupt/oversize).
/// - Success: inserts keyed on UNIQUE backup_id, sets marker in same txn.
///
/// Does not read or write any file — caller owns JSON I/O and must leave
/// character_backups.json / .bak-* untouched.
Future<CharacterBackupsImportResult> importCharacterBackupsInTransaction(
  AppDatabase db, {
  required int userId,
  required List<AutoBackupInsert> backups,
  String? attentionMessage,
  required String now,
  bool Function()? crashBeforeCommitForTest,
}) async {
  if (await isCharacterBackupsImportDone(db)) {
    return const CharacterBackupsImportResult(
      insertedCount: 0,
      alreadyDone: true,
      markerSet: true,
    );
  }

  final attention = attentionMessage?.trim();
  if (attention != null && attention.isNotEmpty) {
    await setCharacterBackupsImportAttention(db, attention);
    return CharacterBackupsImportResult(
      insertedCount: 0,
      alreadyDone: false,
      markerSet: false,
      attentionMessage: attention,
    );
  }

  try {
    final inserted = await db.transaction(() async {
      var count = 0;
      for (final b in backups) {
        final before = await getBuildByBackupId(db, b.backupId);
        await insertAutoBackupBuild(db, userId, b, now: now);
        if (before == null) count += 1;
      }
      if (crashBeforeCommitForTest?.call() == true) {
        throw StateError('simulated crash before import commit');
      }
      await markCharacterBackupsImportDone(db);
      await clearCharacterBackupsImportAttention(db);
      return count;
    });
    return CharacterBackupsImportResult(
      insertedCount: inserted,
      alreadyDone: false,
      markerSet: true,
    );
  } catch (e, st) {
    // Transaction rolled back — marker unset, zero durable inserts.
    final message = 'character_backups import failed: $e';
    developer.log(
      message,
      name: 'destiny2_db.auto_backup_import',
      error: e,
      stackTrace: st,
    );
    await setCharacterBackupsImportAttention(db, message);
    return CharacterBackupsImportResult(
      insertedCount: 0,
      alreadyDone: false,
      markerSet: false,
      attentionMessage: message,
    );
  }
}
