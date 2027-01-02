/// Pure per-slot prune for armor optimizer (TS `prune.ts`).
library;

import '../models/equipment.dart';
import '../models/optimizer.dart';
import '../models/soft_stats.dart';
import 'optimizer_score.dart';

/// Per-slot retention cap. With five slots this bounds the Cartesian product
/// near the ~250k evaluation budget; enumeration truncates beyond it.
const int defaultPruneK = 16;

int _pieceScore(CandidatePiece piece, List<ArmorStatName>? priorities) {
  return sumPrioritizedStats(piece.statValues, priorities);
}

List<CandidatePiece> _topK(
  List<CandidatePiece> pieces,
  List<ArmorStatName>? priorities,
  int k,
) {
  final sorted = List<CandidatePiece>.from(pieces)
    ..sort((a, b) => _pieceScore(b, priorities) - _pieceScore(a, priorities));
  if (sorted.length <= k) return sorted;
  return sorted.sublist(0, k);
}

/// One piece whose [stat] is closest to the per-slot fair share of [threshold].
///
/// Kit targets are shared across [armorOptimizerSlots]; without a fair-share
/// hint, top-K by total stats drops the low-contribution piece that fits a
/// low soft target (e.g. Melee 20).
CandidatePiece? _closestToStatThreshold(
  List<CandidatePiece> pieces,
  ArmorStatName stat,
  int threshold,
) {
  if (pieces.isEmpty) return null;
  final fairShare = threshold / armorOptimizerSlots.length;
  CandidatePiece? best;
  var bestDist = double.infinity;
  for (final piece in pieces) {
    final value = (piece.statValues[stat] ?? 0).toDouble();
    final dist = (value - fairShare).abs();
    if (dist < bestDist) {
      bestDist = dist;
      best = piece;
    }
  }
  return best;
}

List<CandidatePiece> prunePiecesForSlot(
  List<CandidatePiece> pieces,
  PruneOptions options,
) {
  final k = options.k ?? defaultPruneK;
  final locked = options.effectiveLockedExoticHashes;
  // When an exotic is locked, non-locked exotics can never appear in a valid
  // kit (at most one exotic per kit). Filter them out before top-K and
  // threshold selection so high-stat exotics cannot crowd out legendaries.
  final eligible = locked.isNotEmpty
      ? pieces
          .where((p) => !p.isExotic || locked.contains(p.itemHash))
          .toList()
      : pieces;
  final kept = <String, CandidatePiece>{};

  void retain(List<CandidatePiece> list) {
    for (final piece in list) {
      kept[piece.instanceId] = piece;
    }
  }

  retain(_topK(eligible, options.priorities, k));

  // Even without a locked exotic, ensure high-stat exotics in a slot cannot
  // crowd out all legendaries (other slots may supply the single exotic).
  if (locked.isEmpty && !kept.values.any((p) => !p.isExotic)) {
    final legendaries = eligible.where((p) => !p.isExotic).toList();
    if (legendaries.isNotEmpty) {
      retain(_topK(legendaries, options.priorities, k));
    }
  }

  final thresholds = options.statThresholds;
  if (thresholds != null) {
    for (final entry in thresholds.entries) {
      final closest = _closestToStatThreshold(eligible, entry.key, entry.value);
      if (closest != null) retain([closest]);
    }
  }

  if (locked.isNotEmpty) {
    retain(eligible.where((p) => locked.contains(p.itemHash)).toList());
  }

  for (final goal in options.setBonusGoals ?? const <SetBonusCoverageGoal>[]) {
    final want = goal.setBonusKey.trim().toLowerCase();
    final family = eligible.where((p) {
      final key = p.setBonusKey?.trim().toLowerCase();
      return key != null && key.isNotEmpty && key == want;
    }).toList();
    retain(_topK(family, options.priorities, k));
  }

  return kept.values.toList();
}

Map<EquipmentSlot, List<CandidatePiece>> prunePiecesBySlot(
  Map<EquipmentSlot, List<CandidatePiece>> bySlot,
  PruneOptions options,
) {
  final result = <EquipmentSlot, List<CandidatePiece>>{};
  for (final slot in armorOptimizerSlots) {
    result[slot] = prunePiecesForSlot(bySlot[slot] ?? const [], options);
  }
  return result;
}

/// After prune: pin the locked exotic's slot to matching copies only.
///
/// Mutates [bySlot] in place. [lockedHashes] empty → no-op. Accepts reissue
/// hashes so a different Manifest definition of the same exotic still pins.
void pinLockedExoticSlot(
  Map<EquipmentSlot, List<CandidatePiece>> bySlot,
  Set<int> lockedHashes,
) {
  if (lockedHashes.isEmpty) return;
  for (final slot in armorOptimizerSlots) {
    final list = bySlot[slot] ?? const <CandidatePiece>[];
    final hits = list.where((p) => lockedHashes.contains(p.itemHash)).toList();
    if (hits.isEmpty) continue;
    bySlot[slot] = hits;
    return;
  }
}
