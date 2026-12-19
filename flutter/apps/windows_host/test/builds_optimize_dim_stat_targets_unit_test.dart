/// BUG-20261218-018 unit coverage for DIM min/max Optimize ranking helpers.
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_dim_stat_targets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ArmorCombination combo(Map<ArmorStatName, int> stats, {required int score}) {
    return ArmorCombination(
      pieces: const [],
      estimatedStats: stats,
      incompleteEstimate: false,
      setBonusSummary: const [],
      reusePieceCount: 0,
      score: score,
      meetsSoftThresholds: true,
    );
  }

  test('maps constraints by statHash and name; skips tier-only rows', () {
    final bounds = dimOptimizeStatBoundsFromConstraints([
      const CachedDimStatConstraint(
        statHash: DimStatHashes.melee,
        name: 'Melee',
        minStat: 20,
      ),
      const CachedDimStatConstraint(
        statHash: DimStatHashes.health,
        name: 'Health',
        maxStat: 30,
      ),
      const CachedDimStatConstraint(
        statHash: DimStatHashes.grenade,
        name: 'Grenade',
        minTier: 5,
        maxTier: 8,
      ),
    ]);
    expect(bounds.minimums, {ArmorStatName.melee: 20});
    expect(bounds.maximums, {ArmorStatName.health: 30});
  });

  test('build with preferred stats path: absolute distance unchanged helper',
      () {
    // Preferred absolute-distance rule lives in preferred_stats; this asserts
    // DIM helpers do not invent a preferred-style absolute penalty for mins.
    expect(
      dimStatConstraintDistanceScore(
        estimatedStats: const {ArmorStatName.melee: 80},
        minimums: const {ArmorStatName.melee: 20},
        maximums: const {},
      ),
      0,
      reason: 'BUG-018: overshooting a DIM minimum must not be penalized',
    );
  });

  test('max-only constraint does not penalize kits under the maximum', () {
    final under = combo(
      const {ArmorStatName.health: 20, ArmorStatName.weapons: 40},
      score: 60,
    );
    final atMax = combo(
      const {ArmorStatName.health: 30, ArmorStatName.weapons: 40},
      score: 70,
    );
    final over = combo(
      const {ArmorStatName.health: 40, ArmorStatName.weapons: 40},
      score: 80,
    );
    expect(
      dimStatConstraintDistanceScore(
        estimatedStats: under.estimatedStats,
        minimums: const {},
        maximums: const {ArmorStatName.health: 30},
      ),
      0,
    );
    expect(
      dimStatConstraintDistanceScore(
        estimatedStats: atMax.estimatedStats,
        minimums: const {},
        maximums: const {ArmorStatName.health: 30},
      ),
      0,
    );
    expect(
      dimStatConstraintDistanceScore(
        estimatedStats: over.estimatedStats,
        minimums: const {},
        maximums: const {ArmorStatName.health: 30},
      ),
      greaterThan(0),
    );
    final ranked = rankCombinationsByDimStatConstraints(
      combinations: [over, under, atMax],
      minimums: const {},
      maximums: const {ArmorStatName.health: 30},
    );
    expect(ranked.first.estimatedStats[ArmorStatName.health], lessThanOrEqualTo(30));
    expect(ranked.last, same(over));
  });

  test('empty constraints keep relative order (today total-stats path)', () {
    final a = combo(const {ArmorStatName.weapons: 10}, score: 10);
    final b = combo(const {ArmorStatName.weapons: 90}, score: 90);
    final ranked = rankCombinationsByDimStatConstraints(
      combinations: [a, b],
      minimums: const {},
      maximums: const {},
    );
    expect(ranked, [a, b]);
  });

  test('undershoot of minStat is penalized; meeting min is not', () {
    expect(
      dimStatConstraintDistanceScore(
        estimatedStats: const {ArmorStatName.melee: 10},
        minimums: const {ArmorStatName.melee: 20},
        maximums: const {},
      ),
      10 * 20,
    );
    expect(
      dimStatConstraintDistanceScore(
        estimatedStats: const {ArmorStatName.melee: 20},
        minimums: const {ArmorStatName.melee: 20},
        maximums: const {},
      ),
      0,
    );
  });
}
