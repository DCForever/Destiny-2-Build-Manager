import 'dart:async';

import 'package:destiny2_db/destiny2_db.dart';

import '../inventory/build_stored_socket_plugs.dart';
import '../inventory/roll_tag_lookups.dart';
import '../inventory/roll_tags.dart';
import '../inventory/weapon_socket_context.dart';
import '../profile/bungie_profile_client.dart';
import '../profile/equipment_bucket_lookup.dart';
import '../profile/inventory_buckets.dart';
import '../profile/inventory_parse.dart';
import '../profile/profile_types.dart';

/// Result of a successful full inventory sync into Drift.
class SyncInventoryResult {
  const SyncInventoryResult({
    required this.itemCount,
    required this.syncVersion,
    required this.lastFullSyncAt,
    required this.diagnostics,
  });

  final int itemCount;
  final int syncVersion;
  final String lastFullSyncAt;
  final InventoryParseDiagnostics diagnostics;
}

/// Thrown when inventory sync is already in progress for the user.
///
/// Mirrors product `SyncInProgressError` / DART-016 busy lock.
class SyncInProgressError implements Exception {
  SyncInProgressError([this.message = 'Inventory sync already in progress for this user']);

  final String message;

  @override
  String toString() => 'SyncInProgressError: $message';
}

/// Thrown when a sync must abort without replacing Drift inventory rows.
///
/// BUG-20261224-001: incomplete GetProfile sections (privacy / partial) or an
/// empty parse after a previously non-empty sync must not wipe prior rows.
class IncompleteInventorySyncError implements Exception {
  IncompleteInventorySyncError([
    this.message =
        'Inventory sync aborted: incomplete or empty profile inventory; prior rows retained',
  ]);

  final String message;

  @override
  String toString() => 'IncompleteInventorySyncError: $message';
}

/// Resolve Destiny membership, fetch inventory, full-replace into Drift.
///
/// - Uses first membership from [BungieProfileClient.getMemberships] (primary-sorted).
/// - Updates local user membership type/display when changed.
/// - [equipmentBucketLookup] / [equipmentBucketLookupBuilder] map itemHash → equipment
///   bucketHash for vault/postmaster resolution.
/// - **Production hosts MUST wire a non-empty lookup** whenever entity/manifest data
///   is available (DART-050 / GAP-INV-01). Empty lookup is test-only — transfer
///   containers (vault General / postmaster) are dropped before Drift write.
/// - [perkNameMap] / [perkNameMapBuilder] + [weaponRollMetaLookup] /
///   [weaponRollMetaLookupBuilder] supply DART-051 roll tag enrichment inputs
///   (Next `computeRollTags` parity). Empty maps → Crafted-only when `isCrafted`.
/// - [weaponSocketContextBuilder] supplies DART-052 socket plug enrichment
///   (Next `buildStoredSocketPlugs` + `loadWeaponSocketContext`). Without it,
///   weapons keep raw capture maps (no columnKind) — incomplete for perk grids.
/// - [now] ISO-8601 timestamp written as syncedAt / lastFullSyncAt (injectable for tests).
Future<SyncInventoryResult> syncUserInventory({
  required AppDatabase db,
  required int userId,
  required String accessToken,
  required BungieProfileClient profileClient,
  Map<int, int>? equipmentBucketLookup,
  EquipmentBucketLookupBuilder? equipmentBucketLookupBuilder,
  Map<int, String>? perkNameMap,
  PerkNameMapBuilder? perkNameMapBuilder,
  Map<int, RollTagWeaponMeta>? weaponRollMetaLookup,
  WeaponRollMetaLookupBuilder? weaponRollMetaLookupBuilder,
  WeaponSocketContextBuilder? weaponSocketContextBuilder,
  Map<int, int>? tierTypeByItemHash,
  String? now,
  InventoryBusyLock? lock,
}) async {
  try {
    return await (lock ?? defaultInventoryBusyLock).runExclusive(userId, () async {
      return _performSync(
        db: db,
        userId: userId,
        accessToken: accessToken,
        profileClient: profileClient,
        equipmentBucketLookup: equipmentBucketLookup,
        equipmentBucketLookupBuilder: equipmentBucketLookupBuilder,
        perkNameMap: perkNameMap,
        perkNameMapBuilder: perkNameMapBuilder,
        weaponRollMetaLookup: weaponRollMetaLookup,
        weaponRollMetaLookupBuilder: weaponRollMetaLookupBuilder,
        weaponSocketContextBuilder: weaponSocketContextBuilder,
        tierTypeByItemHash: tierTypeByItemHash,
        now: now ?? DateTime.now().toUtc().toIso8601String(),
      );
    });
  } on InventoryReplaceBusyException {
    throw SyncInProgressError();
  }
}

Future<SyncInventoryResult> _performSync({
  required AppDatabase db,
  required int userId,
  required String accessToken,
  required BungieProfileClient profileClient,
  Map<int, int>? equipmentBucketLookup,
  EquipmentBucketLookupBuilder? equipmentBucketLookupBuilder,
  Map<int, String>? perkNameMap,
  PerkNameMapBuilder? perkNameMapBuilder,
  Map<int, RollTagWeaponMeta>? weaponRollMetaLookup,
  WeaponRollMetaLookupBuilder? weaponRollMetaLookupBuilder,
  WeaponSocketContextBuilder? weaponSocketContextBuilder,
  Map<int, int>? tierTypeByItemHash,
  required String now,
}) async {
  final memberships = await profileClient.getMemberships(accessToken);
  if (memberships.isEmpty) {
    throw StateError('No Destiny memberships found');
  }
  final membership = memberships.first;

  final user = await getUser(db, userId);
  if (user == null) {
    throw StateError('User $userId not found');
  }
  if (user.membershipType != membership.membershipType ||
      user.displayName != membership.displayName) {
    await updateUserMembership(
      db,
      userId,
      membershipType: membership.membershipType,
      displayName: membership.displayName,
    );
  }

  final parsed = await profileClient.getFullInventoryWithDiagnostics(
    accessToken,
    membership,
    tierTypeByItemHash: tierTypeByItemHash,
  );

  // BUG-20261224-001: never full-replace Drift from a partial/privacy-blocked
  // GetProfile, and never wipe a prior non-empty inventory with an empty parse.
  // Apply already refuses incomplete inventory; sync must match that fail-closed.
  if (!parsed.diagnostics.inventorySectionsComplete) {
    throw IncompleteInventorySyncError(
      'Inventory sync aborted: profile inventory sections incomplete; prior rows retained',
    );
  }
  if (parsed.items.isEmpty) {
    final priorRows = await listInventoryItems(db, userId);
    if (priorRows.isNotEmpty) {
      throw IncompleteInventorySyncError(
        'Inventory sync aborted: empty inventory after prior non-empty sync; prior rows retained',
      );
    }
  }

  final transferHashes = <int>[
    for (final item in parsed.items)
      if (needsEquipmentBucketResolution(item.bucketHash)) item.itemHash,
  ];
  final Map<int, int> lookup;
  try {
    lookup = await resolveEquipmentBucketLookup(
      transferHashes: transferHashes,
      equipmentBucketLookup: equipmentBucketLookup,
      equipmentBucketLookupBuilder: equipmentBucketLookupBuilder,
      rethrowOnError: true,
    );
  } catch (_) {
    throw IncompleteInventorySyncError(
      'Inventory sync aborted: equipment bucket lookup failed; prior rows retained',
    );
  }

  final resolved = resolveTransferContainerBuckets(
    parsed.items,
    lookup,
  );

  // Fail closed after transfer resolution too: never wipe prior inventory or
  // prior vault/postmaster gear if bucket lookup dropped everything.
  if (resolved.items.isEmpty) {
    final priorRows = await listInventoryItems(db, userId);
    if (priorRows.isNotEmpty) {
      throw IncompleteInventorySyncError(
        'Inventory sync aborted: empty inventory after transfer bucket resolution; prior rows retained',
      );
    }
  } else if (transferHashes.isNotEmpty && resolved.resolvedFromTransfer == 0) {
    final priorRows = await listInventoryItems(db, userId);
    if (priorRows.any((r) => r.location == 'vault')) {
      throw IncompleteInventorySyncError(
        'Inventory sync aborted: transfer container bucket lookup resolved 0 items while prior vault rows exist; prior rows retained',
      );
    }
  }

  // Unique hashes only — inventory can repeat plugs across copies.
  final plugHashes = <int>{
    for (final item in resolved.items) ...item.plugHashes,
  }.toList(growable: false);
  final itemHashes = <int>{
    for (final item in resolved.items) item.itemHash,
  }.toList(growable: false);

  // Enrichment is soft: never abort the Drift write if raw-def loading OOMs
  // or a builder returns null (common with 190MB item definition tables).
  final resolvedPerkMap = await _resolvePerkNameMap(
    plugHashes: plugHashes,
    perkNameMap: perkNameMap,
    perkNameMapBuilder: perkNameMapBuilder,
  );
  final resolvedWeaponMeta = await _resolveWeaponRollMetaLookup(
    itemHashes: itemHashes,
    weaponRollMetaLookup: weaponRollMetaLookup,
    weaponRollMetaLookupBuilder: weaponRollMetaLookupBuilder,
  );

  Map<String, List<Map<String, Object?>>?> socketPlugsByInstance;
  try {
    socketPlugsByInstance = await _buildSocketPlugsForItems(
      resolved.items,
      weaponSocketContextBuilder: weaponSocketContextBuilder,
    );
  } catch (_) {
    socketPlugsByInstance = const {};
  }

  final records = _normalizeItems(
    resolved.items,
    now,
    perkNameMap: resolvedPerkMap,
    weaponRollMetaLookup: resolvedWeaponMeta,
    socketPlugsByInstance: socketPlugsByInstance,
  );

  parsed.diagnostics.resolution = InventoryResolutionCounts(
    resolvedFromTransfer: resolved.resolvedFromTransfer,
    droppedNonEquipment: resolved.droppedNonEquipment,
    storedTotal: records.length,
    storedEquipment:
        records.where((i) => i.bucket != inventoryBucketLabel(kSubclassBucketHash)).length,
  );

  // Exclusive lock already held — use non-exclusive replace inside.
  final status = await replaceInventoryBatch(
    db,
    userId,
    items: records,
    now: now,
  );

  return SyncInventoryResult(
    itemCount: status.itemCount,
    syncVersion: status.syncVersion,
    lastFullSyncAt: status.lastFullSyncAt ?? now,
    diagnostics: parsed.diagnostics,
  );
}

/// Merge explicit map with async builder (explicit entries win on conflict).
///
/// Shared by inventory sync and Apply live reads so vault/postmaster rows use
/// the same itemHash → equipment bucketHash lookup.
Future<Map<int, int>> resolveEquipmentBucketLookup({
  required List<int> transferHashes,
  Map<int, int>? equipmentBucketLookup,
  EquipmentBucketLookupBuilder? equipmentBucketLookupBuilder,
  bool rethrowOnError = false,
}) async {
  final merged = <int, int>{};
  if (equipmentBucketLookupBuilder != null && transferHashes.isNotEmpty) {
    try {
      final dynamic raw = await equipmentBucketLookupBuilder(transferHashes);
      if (raw is Map) {
        for (final e in raw.entries) {
          final k = e.key;
          final v = e.value;
          final hash = k is int
              ? k
              : k is num
                  ? k.toInt()
                  : int.tryParse('$k');
          final bucket = v is int
              ? v
              : v is num
                  ? v.toInt()
                  : int.tryParse('$v');
          if (hash != null && bucket != null) merged[hash] = bucket;
        }
      }
    } catch (_) {
      if (rethrowOnError) rethrow;
      // Soft: vault resolution may drop items; sync still writes rest.
    }
  }
  if (equipmentBucketLookup != null) {
    merged.addAll(equipmentBucketLookup);
  }
  return merged;
}

Future<Map<int, String>> _resolvePerkNameMap({
  required List<int> plugHashes,
  Map<int, String>? perkNameMap,
  PerkNameMapBuilder? perkNameMapBuilder,
}) async {
  final merged = <int, String>{};
  if (perkNameMapBuilder != null && plugHashes.isNotEmpty) {
    try {
      final dynamic raw = await perkNameMapBuilder(plugHashes);
      if (raw is Map) {
        for (final e in raw.entries) {
          final k = e.key;
          final v = e.value;
          final hash = k is int
              ? k
              : k is num
                  ? k.toInt()
                  : int.tryParse('$k');
          if (hash != null && v is String && v.isNotEmpty) {
            merged[hash] = v;
          }
        }
      }
    } catch (_) {
      // Soft: roll tags degrade to Crafted-only when names unavailable.
    }
  }
  if (perkNameMap != null) {
    merged.addAll(perkNameMap);
  }
  return merged;
}

Future<Map<int, RollTagWeaponMeta>> _resolveWeaponRollMetaLookup({
  required List<int> itemHashes,
  Map<int, RollTagWeaponMeta>? weaponRollMetaLookup,
  WeaponRollMetaLookupBuilder? weaponRollMetaLookupBuilder,
}) async {
  final merged = <int, RollTagWeaponMeta>{};
  if (weaponRollMetaLookupBuilder != null && itemHashes.isNotEmpty) {
    try {
      final dynamic raw = await weaponRollMetaLookupBuilder(itemHashes);
      if (raw is Map) {
        for (final e in raw.entries) {
          final k = e.key;
          final v = e.value;
          final hash = k is int
              ? k
              : k is num
                  ? k.toInt()
                  : int.tryParse('$k');
          if (hash != null && v is RollTagWeaponMeta) {
            merged[hash] = v;
          }
        }
      }
    } catch (_) {
      // Soft: champion frame tags optional.
    }
  }
  if (weaponRollMetaLookup != null) {
    merged.addAll(weaponRollMetaLookup);
  }
  return merged;
}

/// Next parity: `buildSocketPlugsForItems` — weapons only; null for non-weapons.
Future<Map<String, List<Map<String, Object?>>?>> _buildSocketPlugsForItems(
  List<RawInventoryItem> rawItems, {
  WeaponSocketContextBuilder? weaponSocketContextBuilder,
}) async {
  final byInstance = <String, List<Map<String, Object?>>?>{};
  final contextCache = <int, WeaponSocketContext>{};

  for (final raw in rawItems) {
    if (!isWeaponBucketHash(raw.bucketHash) ||
        raw.socketCapture == null ||
        raw.socketCapture!.isEmpty) {
      byInstance[raw.instanceId] = null;
      continue;
    }

    final capture = raw.socketCapture!;
    final allPlugHashes = <int>{
      for (final row in capture) ...[
        row.equippedPlugHash,
        ...row.reusablePlugHashes,
      ],
    }.toList(growable: false);

    if (weaponSocketContextBuilder == null) {
      // Degradation: raw capture without columnKind (incomplete for perk grids).
      byInstance[raw.instanceId] =
          capture.map((s) => s.toJsonMap()).toList(growable: false);
      continue;
    }

    var ctx = contextCache[raw.itemHash];
    if (ctx == null) {
      ctx = await weaponSocketContextBuilder(raw.itemHash, allPlugHashes);
      contextCache[raw.itemHash] = ctx;
    } else {
      final missing = allPlugHashes
          .where((h) => !ctx!.plugCategoryByHash.containsKey(h))
          .toList(growable: false);
      if (missing.isNotEmpty) {
        final extra = await weaponSocketContextBuilder(
          raw.itemHash,
          [...allPlugHashes, ...missing],
        );
        ctx = ctx.mergePlugMaps(extra);
        contextCache[raw.itemHash] = ctx;
      }
    }

    final hasEnrichment = ctx.plugCategoryByHash.isNotEmpty ||
        ctx.weaponPerkSocketIndexes.isNotEmpty;
    if (!hasEnrichment) {
      byInstance[raw.instanceId] =
          capture.map((s) => s.toJsonMap()).toList(growable: false);
      continue;
    }

    final stored = buildStoredSocketPlugs(
      socketCapture: capture,
      plugCategoryByHash: ctx.plugCategoryByHash,
      plugItemTypeByHash: ctx.plugItemTypeByHash,
      weaponPerkSocketIndexes: ctx.weaponPerkSocketIndexes,
    );
    byInstance[raw.instanceId] =
        stored.map((p) => p.toJsonMap()).toList(growable: false);
  }

  return byInstance;
}

List<InventoryItemRecord> _normalizeItems(
  List<RawInventoryItem> rawItems,
  String syncedAt, {
  Map<int, String> perkNameMap = const {},
  Map<int, RollTagWeaponMeta> weaponRollMetaLookup = const {},
  Map<String, List<Map<String, Object?>>?> socketPlugsByInstance = const {},
}) {
  return rawItems.map((raw) {
    final rollTags = computeRollTags(
      raw.plugHashes,
      perkNameMap,
      weapon: weaponRollMetaLookup[raw.itemHash],
      isCrafted: raw.isCrafted,
    );
    final socketPlugs = socketPlugsByInstance.containsKey(raw.instanceId)
        ? socketPlugsByInstance[raw.instanceId]
        : (!isWeaponBucketHash(raw.bucketHash)
            ? null
            : raw.socketCapture
                ?.map((s) => s.toJsonMap())
                .toList(growable: false));
    return InventoryItemRecord(
      instanceId: raw.instanceId,
      itemHash: raw.itemHash,
      bucket: inventoryBucketLabel(raw.bucketHash),
      location: raw.location,
      characterId: raw.characterId,
      power: raw.power,
      isMasterwork: raw.isMasterwork,
      isCrafted: raw.isCrafted,
      plugHashes: raw.plugHashes,
      rollTags: rollTags,
      statValues: raw.statValues,
      gearTier: raw.gearTier,
      socketPlugs: socketPlugs,
      syncedAt: syncedAt,
    );
  }).toList(growable: false);
}
