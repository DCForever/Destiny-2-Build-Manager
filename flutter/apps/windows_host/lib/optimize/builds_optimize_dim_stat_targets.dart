/// BUG-20261218-018: map matched DIM loadout minStat/maxStat into Optimize
/// soft thresholds and one-sided re-rank (undershoot mins / overshoot maxes).
library;

import 'package:destiny2_domain/destiny2_domain.dart';

/// Soft DIM constraint bounds for Builds Optimize (no DB / request schema).
class DimOptimizeStatBounds {
  const DimOptimizeStatBounds({
    required this.minimums,
    required this.maximums,
  });

  /// `minStat` values (soft thresholds; overshoot is not penalized).
  final Map<ArmorStatName, int> minimums;

  /// `maxStat` values (session re-rank only; undershoot is not penalized).
  final Map<ArmorStatName, int> maximums;

  bool get isEmpty => minimums.isEmpty && maximums.isEmpty;

  static const empty = DimOptimizeStatBounds(
    minimums: {},
    maximums: {},
  );
}

/// Map a DIM constraint row to [ArmorStatName] via name, else [DimStatHashes].
ArmorStatName? armorStatFromDimConstraint(CachedDimStatConstraint row) {
  final byName = ArmorStatName.tryParse(row.name);
  if (byName != null) return byName;
  for (final stat in ArmorStatName.all) {
    if (DimStatHashes.forArmorStat(stat) == row.statHash) return stat;
  }
  return null;
}

/// Extract Optimize bounds from DIM `statConstraints`.
///
/// Only `minStat` / `maxStat` count. Rows with only `minTier` / `maxTier` are
/// skipped (no invented tier→stat conversion). Keyword-inferred priorities are
/// not constraints and must not be passed here.
DimOptimizeStatBounds dimOptimizeStatBoundsFromConstraints(
  List<CachedDimStatConstraint>? constraints,
) {
  if (constraints == null || constraints.isEmpty) {
    return DimOptimizeStatBounds.empty;
  }
  final minimums = <ArmorStatName, int>{};
  final maximums = <ArmorStatName, int>{};
  for (final row in constraints) {
    final stat = armorStatFromDimConstraint(row);
    if (stat == null) continue;
    final minStat = row.minStat;
    if (minStat != null && minStat > 0) {
      minimums[stat] = minStat;
    }
    final maxStat = row.maxStat;
    if (maxStat != null) {
      maximums[stat] = maxStat;
    }
  }
  if (minimums.isEmpty && maximums.isEmpty) {
    return DimOptimizeStatBounds.empty;
  }
  return DimOptimizeStatBounds(
    minimums: Map<ArmorStatName, int>.unmodifiable(minimums),
    maximums: Map<ArmorStatName, int>.unmodifiable(maximums),
  );
}

/// One-sided distance for DIM mins/maxes (lower is better).
///
/// Below a minimum: penalize by shortfall × min value.
/// At/above a minimum: no penalty for going higher.
/// Above a maximum: penalize by overshoot × max value.
/// At/below a maximum: no penalty.
int dimStatConstraintDistanceScore({
  required Map<ArmorStatName, int> estimatedStats,
  required Map<ArmorStatName, int> minimums,
  required Map<ArmorStatName, int> maximums,
}) {
  var sum = 0;
  for (final e in minimums.entries) {
    final actual = estimatedStats[e.key] ?? 0;
    if (actual < e.value) {
      sum += (e.value - actual) * e.value;
    }
  }
  for (final e in maximums.entries) {
    final actual = estimatedStats[e.key] ?? 0;
    if (actual > e.value) {
      sum += (actual - e.value) * e.value;
    }
  }
  return sum;
}

/// Sort combinations by DIM one-sided min/max distance; ties keep order.
List<ArmorCombination> rankCombinationsByDimStatConstraints({
  required List<ArmorCombination> combinations,
  required Map<ArmorStatName, int> minimums,
  required Map<ArmorStatName, int> maximums,
}) {
  if ((minimums.isEmpty && maximums.isEmpty) || combinations.length < 2) {
    return List<ArmorCombination>.from(combinations);
  }
  final indexed = <({int index, ArmorCombination combo, int distance})>[
    for (var i = 0; i < combinations.length; i++)
      (
        index: i,
        combo: combinations[i],
        distance: dimStatConstraintDistanceScore(
          estimatedStats: combinations[i].estimatedStats,
          minimums: minimums,
          maximums: maximums,
        ),
      ),
  ];
  indexed.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    if (byDistance != 0) return byDistance;
    return a.index.compareTo(b.index);
  });
  return [for (final row in indexed) row.combo];
}
