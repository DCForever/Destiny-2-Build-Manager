/// Read-only Optimize armor pool from the local synced inventory (BUG-022).
///
/// Opens the Drift app DB only when the file already exists. Never starts a
/// Bungie sync, never writes inventory/CSV/build stores, and never logs item
/// contents. When synced armor rows exist they **replace** the DIM Armor CSV.
library;

import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';

import '../optimizer/optimizer_candidate_map.dart';
import 'builds_optimize_synced_stats.dart';

/// Load armor-bucket rows from the last local inventory sync as Fill In items.
///
/// Returns `null` when there is no DB file, no synced Bungie user, or no armor
/// rows — callers then keep today's DIM Armor CSV behavior.
///
/// When [catalogByHash] is non-empty, keeps [keepClass] armor and class-agnostic
/// pieces (empty/missing [CatalogItem.classType]); other classes are dropped.
/// When the catalog is empty/absent, every armor-bucket row is kept and
/// [FillInInventoryItem.guardianClass] is left null (no class guessed from
/// the bucket).
///
/// [statValues] use [syncedArmorPoolStatValues] (base + tuning when
/// [resolvePlug] can resolve contributions; otherwise synced current stats).
Future<List<FillInInventoryItem>?> loadSyncedArmorPoolItems({
  required StorageRoot root,
  Map<int, CatalogItem>? catalogByHash,
  GuardianClass keepClass = GuardianClass.warlock,
  PlugStatSource? Function(int hash)? resolvePlug,
}) async {
  final path = root.appDbPath;
  if (!File(path).existsSync()) return null;

  final db = await openAppDatabaseGuarded(path);
  try {
    final user = await findLastSyncedBungieUser(db);
    if (user == null) return null;

    final rows = await listInventoryItems(db, user.id);
    final catalog = catalogByHash ?? const <int, CatalogItem>{};
    final catalogLoaded = catalog.isNotEmpty;
    final out = <FillInInventoryItem>[];

    for (final item in rows) {
      final slot = armorSlotFromInventoryBucket(item.bucket);
      if (slot == null) continue;

      final cat = catalog[item.itemHash];
      GuardianClass? guardianClass;

      if (catalogLoaded) {
        if (cat == null) {
          // Definition missing from catalog — do not guess class.
          guardianClass = null;
        } else {
          final raw = cat.classType?.trim();
          if (raw == null || raw.isEmpty) {
            // Class-agnostic — keep in the active class pool.
            guardianClass = keepClass;
          } else {
            final parsed = GuardianClass.tryParse(raw);
            if (parsed == null || parsed != keepClass) continue;
            guardianClass = parsed;
          }
        }
      }

      out.add(
        FillInInventoryItem(
          instanceId: item.instanceId,
          itemHash: item.itemHash,
          slot: slot,
          isExotic: cat?.isExotic ?? false,
          guardianClass: guardianClass,
          name: cat?.name,
          location: item.location,
          statValues: syncedArmorPoolStatValues(
            currentStatValues: item.statValues,
            plugHashes: item.plugHashes,
            isMasterwork: item.isMasterwork,
            resolvePlug: resolvePlug,
          ),
        ),
      );
    }

    if (out.isEmpty) return null;
    return List<FillInInventoryItem>.unmodifiable(out);
  } finally {
    await db.close();
  }
}
