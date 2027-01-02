import 'package:drift/drift.dart';

import '../app_database.dart';
import '../migration_version_table.dart';
import 'json_codec.dart';
import 'library_records.dart';

BuildRecord _rowToBuild(
  Build row,
  List<String> tagIds,
  List<SynergyTypeDesignationRecord> synergyTypes,
) {
  return BuildRecord(
    id: row.id,
    userId: row.userId,
    name: row.name,
    className: row.className,
    subclass: decodeJsonValue(row.subclass),
    exoticArmorHash: row.exoticArmorHash,
    exoticArmorName: row.exoticArmorName,
    exoticWeaponHash: row.exoticWeaponHash,
    exoticWeaponName: row.exoticWeaponName,
    pinnedSuper: row.pinnedSuper,
    softStatTargets: parseSoftStatTargetsJson(row.softStatTargets),
    tagIds: tagIds,
    synergyTypes: synergyTypes,
    origin: row.origin,
    backupId: row.backupId,
    backupCreatedAt: row.backupCreatedAt,
    sourceCharacterId: row.sourceCharacterId,
    wornLoadoutJson: row.wornLoadoutJson,
    originalBackupName: row.originalBackupName,
    notes: row.notes,
    createdAt: row.createdAt,
    updatedAt: row.updatedAt,
  );
}

Future<List<String>> _loadBuildTags(AppDatabase db, String buildId) async {
  final rows = await (db.select(db.buildTags)
        ..where((t) => t.buildId.equals(buildId)))
      .get();
  final tags = rows.map((r) => r.tagId).toList()..sort();
  return tags;
}

Future<List<SynergyTypeDesignationRecord>> _loadBuildSynergyTypes(
  AppDatabase db,
  String buildId,
) async {
  final rows = await (db.select(db.buildSynergyTypes)
        ..where((t) => t.buildId.equals(buildId)))
      .get();
  return rows
      .map(
        (r) => SynergyTypeDesignationRecord(
          type: r.type,
          subType: (r.subType?.trim().isEmpty ?? true) ? null : r.subType,
        ),
      )
      .toList();
}

Future<Map<String, List<String>>> _loadBuildTagsForIds(
  AppDatabase db,
  List<String> buildIds,
) async {
  final map = {for (final id in buildIds) id: <String>[]};
  if (buildIds.isEmpty) return map;
  final rows = await (db.select(db.buildTags)
        ..where((t) => t.buildId.isIn(buildIds)))
      .get();
  for (final row in rows) {
    map.putIfAbsent(row.buildId, () => <String>[]).add(row.tagId);
  }
  for (final id in map.keys) {
    map[id]!.sort();
  }
  return map;
}

Future<Map<String, List<SynergyTypeDesignationRecord>>>
    _loadBuildSynergyTypesForIds(
  AppDatabase db,
  List<String> buildIds,
) async {
  final map = {
    for (final id in buildIds) id: <SynergyTypeDesignationRecord>[],
  };
  if (buildIds.isEmpty) return map;
  final rows = await (db.select(db.buildSynergyTypes)
        ..where((t) => t.buildId.isIn(buildIds)))
      .get();
  for (final row in rows) {
    final d = SynergyTypeDesignationRecord(
      type: row.type,
      subType: (row.subType?.trim().isEmpty ?? true) ? null : row.subType,
    );
    map.putIfAbsent(row.buildId, () => <SynergyTypeDesignationRecord>[]).add(d);
  }
  return map;
}

Future<List<BuildRecord>> _rowsToBuilds(
  AppDatabase db,
  List<Build> rows,
) async {
  if (rows.isEmpty) return const [];
  final ids = rows.map((r) => r.id).toList();
  final tagsByBuild = await _loadBuildTagsForIds(db, ids);
  final synergyByBuild = await _loadBuildSynergyTypesForIds(db, ids);
  return rows
      .map(
        (row) => _rowToBuild(
          row,
          tagsByBuild[row.id] ?? const [],
          synergyByBuild[row.id] ?? const [],
        ),
      )
      .toList();
}

Future<void> _insertSynergyTypes(
  AppDatabase db,
  String buildId,
  List<SynergyTypeDesignationRecord> designations,
  String now,
) async {
  for (final d in designations) {
    final sub =
        d.subType != null && d.subType!.trim().isNotEmpty ? d.subType! : '';
    await db.into(db.buildSynergyTypes).insert(
          BuildSynergyTypesCompanion.insert(
            buildId: buildId,
            type: d.type,
            subType: Value(sub),
            attachedAt: now,
          ),
        );
  }
}

/// List all builds for [userId].
Future<List<BuildRecord>> listBuilds(AppDatabase db, int userId) async {
  final rows = await (db.select(db.builds)
        ..where((t) => t.userId.equals(userId)))
      .get();
  return _rowsToBuilds(db, rows);
}

/// Get one build scoped to [userId], or null.
Future<BuildRecord?> getBuild(
  AppDatabase db,
  int userId,
  String id,
) async {
  final row = await (db.select(db.builds)
        ..where((t) => t.id.equals(id) & t.userId.equals(userId)))
      .getSingleOrNull();
  if (row == null) return null;
  final tags = await _loadBuildTags(db, row.id);
  final types = await _loadBuildSynergyTypes(db, row.id);
  return _rowToBuild(row, tags, types);
}

/// Create a build with optional tags and synergy type designations.
Future<BuildRecord> createBuildRecord(
  AppDatabase db,
  int userId, {
  required String id,
  required String name,
  required String className,
  Object? subclass,
  int? exoticArmorHash,
  String? exoticArmorName,
  int? exoticWeaponHash,
  String? exoticWeaponName,
  String? pinnedSuper,
  Map<String, Object?>? softStatTargets,
  List<String> tagIds = const [],
  List<SynergyTypeDesignationRecord> synergyTypes = const [],
  String origin = kBuildOriginUser,
  String? backupId,
  String? backupCreatedAt,
  String? sourceCharacterId,
  String? wornLoadoutJson,
  String? originalBackupName,
  String? notes,
  required String now,
}) {
  return db.transaction(() async {
    await db.into(db.builds).insert(
          BuildsCompanion.insert(
            id: id,
            userId: userId,
            name: name,
            className: className,
            subclass: encodeJsonValue(subclass ?? const <String, Object?>{}),
            exoticArmorHash: Value(exoticArmorHash),
            exoticArmorName: Value(exoticArmorName),
            exoticWeaponHash: Value(exoticWeaponHash),
            exoticWeaponName: Value(exoticWeaponName),
            pinnedSuper: Value(pinnedSuper),
            softStatTargets: Value(encodeSoftStatTargetsJson(softStatTargets)),
            origin: Value(origin),
            backupId: Value(backupId),
            backupCreatedAt: Value(backupCreatedAt),
            sourceCharacterId: Value(sourceCharacterId),
            wornLoadoutJson: Value(wornLoadoutJson),
            originalBackupName: Value(originalBackupName),
            notes: Value(notes),
            createdAt: now,
            updatedAt: now,
          ),
        );
    for (final tagId in tagIds) {
      await db.into(db.buildTags).insert(
            BuildTagsCompanion.insert(buildId: id, tagId: tagId),
          );
    }
    await _insertSynergyTypes(db, id, synergyTypes, now);
    return (await getBuild(db, userId, id))!;
  });
}

/// Patch a build; returns null if missing.
///
/// Nullable fields use [Value] wrappers: omit (null param) keeps existing;
/// pass [Value] with null to clear.
Future<BuildRecord?> updateBuildRecord(
  AppDatabase db,
  int userId,
  String id, {
  String? name,
  String? className,
  Object? subclass,
  Value<int?> exoticArmorHash = const Value.absent(),
  Value<String?> exoticArmorName = const Value.absent(),
  Value<int?> exoticWeaponHash = const Value.absent(),
  Value<String?> exoticWeaponName = const Value.absent(),
  Value<String?> pinnedSuper = const Value.absent(),
  Map<String, Object?>? softStatTargets,
  List<String>? tagIds,
  List<SynergyTypeDesignationRecord>? synergyTypes,
  Value<String?> notes = const Value.absent(),
  required String now,
}) {
  return db.transaction(() async {
    final existing = await getBuild(db, userId, id);
    if (existing == null) return null;

    await (db.update(db.builds)
          ..where((t) => t.id.equals(id) & t.userId.equals(userId)))
        .write(
      BuildsCompanion(
        name: Value(name ?? existing.name),
        className: Value(className ?? existing.className),
        subclass: Value(encodeJsonValue(subclass ?? existing.subclass)),
        exoticArmorHash: exoticArmorHash.present
            ? exoticArmorHash
            : Value(existing.exoticArmorHash),
        exoticArmorName: exoticArmorName.present
            ? exoticArmorName
            : Value(existing.exoticArmorName),
        exoticWeaponHash: exoticWeaponHash.present
            ? exoticWeaponHash
            : Value(existing.exoticWeaponHash),
        exoticWeaponName: exoticWeaponName.present
            ? exoticWeaponName
            : Value(existing.exoticWeaponName),
        pinnedSuper:
            pinnedSuper.present ? pinnedSuper : Value(existing.pinnedSuper),
        softStatTargets: Value(
          encodeSoftStatTargetsJson(
            softStatTargets ?? existing.softStatTargets,
          ),
        ),
        notes: notes.present ? notes : Value(existing.notes),
        updatedAt: Value(now),
      ),
    );

    if (tagIds != null) {
      await (db.delete(db.buildTags)..where((t) => t.buildId.equals(id))).go();
      for (final tagId in tagIds) {
        await db.into(db.buildTags).insert(
              BuildTagsCompanion.insert(buildId: id, tagId: tagId),
            );
      }
    }
    if (synergyTypes != null) {
      await (db.delete(db.buildSynergyTypes)
            ..where((t) => t.buildId.equals(id)))
          .go();
      await _insertSynergyTypes(db, id, synergyTypes, now);
    }

    return getBuild(db, userId, id);
  });
}

/// Delete build (cascades variants/attachments/tags). Returns true if deleted.
Future<bool> deleteBuildRecord(
  AppDatabase db,
  int userId,
  String id,
) async {
  final n = await (db.delete(db.builds)
        ..where((t) => t.id.equals(id) & t.userId.equals(userId)))
      .go();
  return n > 0;
}

/// Whether an auto-backup row is untouched (eligible for cleanup).
///
/// Untouched = auto-generated name, no notes, `updatedAt == createdAt`
/// (covers build-level edits: subclass, exotics, soft targets, pinned super),
/// empty tags/synergies, and a single default variant with no notes /
/// attachments and matching timestamps.
Future<bool> isAutoBackupUntouched(
  AppDatabase db,
  BuildRecord build,
) async {
  if (build.origin != kBuildOriginAutoBackup) return false;
  final original = (build.originalBackupName ?? '').trim();
  if (original.isEmpty || build.name.trim() != original) return false;
  if ((build.notes ?? '').trim().isNotEmpty) return false;
  // Build-level edits bump updatedAt (subclass / exotics / soft targets /
  // pinned super / name already gated above).
  if (build.updatedAt.trim() != build.createdAt.trim()) return false;
  if (build.tagIds.isNotEmpty) return false;
  if (build.synergyTypes.isNotEmpty) return false;

  final variants = await (db.select(db.buildVariants)
        ..where((t) => t.buildId.equals(build.id)))
      .get();
  if (variants.isEmpty) return true;
  if (variants.length != 1) return false;
  final v = variants.single;
  if ((v.notes ?? '').trim().isNotEmpty) return false;
  if (v.updatedAt.trim() != v.createdAt.trim()) return false;
  final attachments = await (db.select(db.variantSetAttachments)
        ..where((t) => t.variantId.equals(v.id)))
      .get();
  if (attachments.isNotEmpty) return false;
  return true;
}

/// List auto-backup builds for [userId], with [untouched] computed.
Future<List<({BuildRecord build, bool untouched})>> listAutoBackupBuilds(
  AppDatabase db,
  int userId,
) async {
  final rows = await (db.select(db.builds)
        ..where(
          (t) =>
              t.userId.equals(userId) &
              t.origin.equals(kBuildOriginAutoBackup),
        ))
      .get();
  final builds = await _rowsToBuilds(db, rows);
  final out = <({BuildRecord build, bool untouched})>[];
  for (final b in builds) {
    out.add((build: b, untouched: await isAutoBackupUntouched(db, b)));
  }
  return out;
}

/// Promote an auto-backup to an official user build.
///
/// Sets [origin] to [kBuildOriginUser]. Optional [newName]. Keeps notes,
/// variants, tags, and synergies. Promoted rows are excluded from cleanup.
Future<BuildRecord?> promoteAutoBackupToUserBuild(
  AppDatabase db,
  int userId,
  String buildId, {
  String? newName,
  required String now,
}) async {
  final existing = await getBuild(db, userId, buildId);
  if (existing == null) return null;
  if (existing.origin != kBuildOriginAutoBackup) return existing;

  await (db.update(db.builds)
        ..where((t) => t.id.equals(buildId) & t.userId.equals(userId)))
      .write(
    BuildsCompanion(
      origin: const Value(kBuildOriginUser),
      name: Value(
        (newName != null && newName.trim().isNotEmpty)
            ? newName.trim()
            : existing.name,
      ),
      updatedAt: Value(now),
    ),
  );
  return getBuild(db, userId, buildId);
}

/// Delete only the given auto-backup ids that are still untouched.
///
/// Re-checks `origin='auto_backup'` and untouched at delete time inside one
/// transaction. Returns the ids actually deleted (child rows cascade).
Future<List<String>> deleteUntouchedAutoBackups(
  AppDatabase db,
  int userId,
  Iterable<String> buildIds,
) async {
  final wanted = buildIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
  if (wanted.isEmpty) return const [];

  return db.transaction(() async {
    final deleted = <String>[];
    for (final id in wanted) {
      final build = await getBuild(db, userId, id);
      if (build == null) continue;
      if (build.origin != kBuildOriginAutoBackup) continue;
      if (!await isAutoBackupUntouched(db, build)) continue;
      final n = await (db.delete(db.builds)
            ..where(
              (t) =>
                  t.id.equals(id) &
                  t.userId.equals(userId) &
                  t.origin.equals(kBuildOriginAutoBackup),
            ))
          .go();
      if (n > 0) deleted.add(id);
    }
    return deleted;
  });
}

/// Find a build by [backupId] (UNIQUE), or null.
Future<BuildRecord?> getBuildByBackupId(
  AppDatabase db,
  String backupId,
) async {
  final trimmed = backupId.trim();
  if (trimmed.isEmpty) return null;
  final row = await (db.select(db.builds)
        ..where((t) => t.backupId.equals(trimmed)))
      .getSingleOrNull();
  if (row == null) return null;
  final tags = await _loadBuildTags(db, row.id);
  final types = await _loadBuildSynergyTypes(db, row.id);
  return _rowToBuild(row, tags, types);
}
