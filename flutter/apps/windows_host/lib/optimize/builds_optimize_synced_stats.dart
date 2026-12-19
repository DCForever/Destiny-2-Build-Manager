/// Synced-inventory → Optimize pool stats (BUG-022 / Daniel 2026-12-19 2:50 PM ET).
///
/// Synced `statValues` are Bungie **current** stats (mods + masterwork + tuning).
/// Daniel: "Work back to base stats, then add tuning".
///
/// When a [resolvePlug] can identify plug categories and investment stats from
/// local DestinyInventoryItemDefinition data, this removes known non-base
/// contributions and re-adds tuning (BUG-019 intent: base + tuning deltas).
/// When a contribution cannot be resolved, it is left untouched — never guessed.
library;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_domain/destiny2_domain.dart';

import '../optimizer/optimizer_candidate_map.dart';

/// Convert synced current stats into Optimize pool stats (base + tuning).
///
/// [resolvePlug] is optional local-manifest resolution only (no Bungie network).
/// Null / empty plugs → return [currentStatValues] unchanged (documented gap).
Map<ArmorStatName, int> syncedArmorPoolStatValues({
  required Map<String, Object?>? currentStatValues,
  required List<int> plugHashes,
  required bool isMasterwork,
  PlugStatSource? Function(int hash)? resolvePlug,
}) {
  final current = parseArmorStatValues(currentStatValues);
  final resolve = resolvePlug;
  if (resolve == null || plugHashes.isEmpty) {
    return current;
  }

  // Preferred path: armor_stats plugs give true base; add tuning investments.
  final plugBase = computeArmorBaseStatsFromPlugs(plugHashes, resolve);
  if (plugBase != null) {
    final tuning = _tuningDeltasFromPlugs(plugHashes, resolve);
    return _mergeStringStats(plugBase, tuning);
  }

  // No armor_stats plugs resolved — subtract only known non-base contributions
  // from the live current map, then re-add tuning.
  final stats = Map<ArmorStatName, int>.from(current);
  final tuning = <ArmorStatName, int>{};

  for (final hash in plugHashes) {
    if (hash == 0) continue;
    final plug = resolve(hash);
    if (plug == null) continue; // unknown plug — leave its contribution
    final cat = plug.plugCategoryIdentifier ?? '';
    if (cat.contains('armor_stats')) continue;

    final isTuning = cat.contains('tuning');
    final isKnownNonBase = isTuning ||
        cat.contains('enhancements') ||
        cat.contains('masterwork');
    if (!isKnownNonBase) continue; // unrecognized category — do not guess

    for (final inv in plug.investmentStats) {
      if (inv.value == 0) continue;
      if (inv.isConditionallyActive && !isMasterwork) continue;
      final name = _armorStatName(inv.statTypeHash);
      if (name == null) continue;
      stats[name] = (stats[name] ?? 0) - inv.value;
      if (isTuning) {
        tuning[name] = (tuning[name] ?? 0) + inv.value;
      }
    }
  }

  for (final e in tuning.entries) {
    stats[e.key] = (stats[e.key] ?? 0) + e.value;
  }
  return Map<ArmorStatName, int>.unmodifiable(stats);
}

Map<String, int> _tuningDeltasFromPlugs(
  Iterable<int> plugHashes,
  PlugStatSource? Function(int hash) resolvePlug,
) {
  final out = <String, int>{};
  for (final hash in plugHashes) {
    if (hash == 0) continue;
    final plug = resolvePlug(hash);
    if (plug == null) continue;
    final cat = plug.plugCategoryIdentifier ?? '';
    if (!cat.contains('tuning')) continue;
    for (final inv in plug.investmentStats) {
      if (inv.value == 0) continue;
      if (inv.isConditionallyActive) continue;
      final wire = _hashToStatName(inv.statTypeHash);
      if (wire == null) continue;
      out[wire] = (out[wire] ?? 0) + inv.value;
    }
  }
  return out;
}

Map<ArmorStatName, int> _mergeStringStats(
  Map<String, int> base,
  Map<String, int> tuning,
) {
  final out = <ArmorStatName, int>{};
  for (final name in kArmorBaseStatNames) {
    final n = ArmorStatName.tryParse(name);
    if (n == null) continue;
    if (!base.containsKey(name) && !tuning.containsKey(name)) continue;
    out[n] = (base[name] ?? 0) + (tuning[name] ?? 0);
  }
  return Map<ArmorStatName, int>.unmodifiable(out);
}

ArmorStatName? _armorStatName(int statTypeHash) {
  final wire = _hashToStatName(statTypeHash);
  if (wire == null) return null;
  return ArmorStatName.tryParse(wire);
}

String? _hashToStatName(int statTypeHash) {
  switch (statTypeHash) {
    case 392767087:
      return 'Health';
    case 4244567218:
      return 'Melee';
    case 1735777505:
      return 'Grenade';
    case 144602215:
      return 'Super';
    case 1943323491:
      return 'Class';
    case 2996146975:
      return 'Weapons';
    default:
      return null;
  }
}
