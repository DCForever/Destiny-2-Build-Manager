/// Pure kit enumeration for armor optimizer (TS `enumerate.ts`).
library;

import '../models/equipment.dart';
import '../models/optimizer.dart';
import 'optimizer_constraints.dart';

/// Upper bound on evaluated kits before returning best-so-far (R9 / product).
const int defaultMaxCombinations = 250000;

/// Group candidate pieces by armor optimizer slot (empty lists for missing slots).
Map<EquipmentSlot, List<CandidatePiece>> groupBySlot(
  List<CandidatePiece> pieces,
) {
  final bySlot = <EquipmentSlot, List<CandidatePiece>>{
    for (final slot in armorOptimizerSlots) slot: <CandidatePiece>[],
  };
  for (final piece in pieces) {
    bySlot[piece.slot]?.add(piece);
  }
  return bySlot;
}

class _SearchContext {
  _SearchContext({
    required this.slots,
    required this.constraints,
    required this.max,
  })  : requireExotic = constraints.requireExotic == true,
        hasLockedConstraint = constraints.effectiveLockedExoticHashes.isNotEmpty {
    final slotCount = slots.length;

    // Normalize set-bonus goals (case-insensitive, max minPieces per key).
    final goalMinByKey = <String, int>{};
    for (final g in constraints.setBonusGoals ?? const <SetBonusCoverageGoal>[]) {
      final key = g.setBonusKey.trim().toLowerCase();
      if (key.isEmpty || g.minPieces <= 0) continue;
      final prev = goalMinByKey[key];
      if (prev == null || g.minPieces > prev) {
        goalMinByKey[key] = g.minPieces;
      }
    }
    goalKeys = goalMinByKey.keys.toList();
    goalMins = [for (final k in goalKeys) goalMinByKey[k]!];
    final goalIndexByKey = <String, int>{
      for (var i = 0; i < goalKeys.length; i++) goalKeys[i]: i,
    };

    var anyLockedFound = false;
    var allLockedExotic = true;
    pieceMatchesLocked = List<List<bool>>.generate(slotCount, (s) {
      final list = slots[s];
      return List<bool>.generate(list.length, (p) {
        final piece = list[p];
        final matches = hasLockedConstraint &&
            constraints.matchesLockedExotic(piece.itemHash);
        if (matches) {
          anyLockedFound = true;
          if (!piece.isExotic) allLockedExotic = false;
        }
        return matches;
      });
    });
    allLockedAreExotic = hasLockedConstraint && anyLockedFound && allLockedExotic;

    pieceGoalIndex = List<List<int>>.generate(slotCount, (s) {
      final list = slots[s];
      return List<int>.generate(list.length, (p) {
        final piece = list[p];
        if (piece.isExotic) return -1;
        final key = piece.setBonusKey?.trim().toLowerCase();
        if (key == null || key.isEmpty) return -1;
        return goalIndexByKey[key] ?? -1;
      });
    });

    hasExoticFrom = List<bool>.filled(slotCount + 1, false);
    hasLockedFrom = List<bool>.filled(slotCount + 1, false);
    goalPossibleFrom = List<List<int>>.generate(
      goalKeys.length,
      (_) => List<int>.filled(slotCount + 1, 0),
    );
    for (var s = slotCount - 1; s >= 0; s--) {
      final list = slots[s];
      var slotHasExotic = false;
      var slotHasLocked = false;
      final slotGoalHit = List<bool>.filled(goalKeys.length, false);
      for (var p = 0; p < list.length; p++) {
        if (list[p].isExotic) slotHasExotic = true;
        if (pieceMatchesLocked[s][p]) slotHasLocked = true;
        final gIdx = pieceGoalIndex[s][p];
        if (gIdx >= 0) slotGoalHit[gIdx] = true;
      }
      hasExoticFrom[s] = slotHasExotic || hasExoticFrom[s + 1];
      hasLockedFrom[s] = slotHasLocked || hasLockedFrom[s + 1];
      for (var g = 0; g < goalKeys.length; g++) {
        goalPossibleFrom[g][s] =
            goalPossibleFrom[g][s + 1] + (slotGoalHit[g] ? 1 : 0);
      }
    }

    goalCounts = List<int>.filled(goalKeys.length, 0);
    initialGoalDeficit = goalMins.fold<int>(0, (sum, m) => sum + m);
  }

  final List<List<CandidatePiece>> slots;
  final KitConstraints constraints;
  final int max;
  final bool requireExotic;
  final bool hasLockedConstraint;
  late final bool allLockedAreExotic;
  late final List<String> goalKeys;
  late final List<int> goalMins;
  late final List<List<bool>> pieceMatchesLocked;
  late final List<List<int>> pieceGoalIndex;
  late final List<bool> hasExoticFrom;
  late final List<bool> hasLockedFrom;
  late final List<List<int>> goalPossibleFrom;
  late final List<int> goalCounts;
  late final int initialGoalDeficit;

  final List<List<CandidatePiece>> kits = [];
  int evaluated = 0;
  bool truncated = false;
}

void _evaluateKit(_SearchContext context, List<CandidatePiece> current) {
  if (context.evaluated >= context.max) {
    context.truncated = true;
    return;
  }
  context.evaluated += 1;
  if (isKitValid(current, context.constraints)) {
    context.kits.add(List<CandidatePiece>.from(current));
  }
}

bool _isFeasible(
  _SearchContext context,
  int nextIndex,
  int exotics,
  bool hasLocked,
  int goalDeficit,
) {
  if (context.requireExotic &&
      exotics == 0 &&
      !context.hasExoticFrom[nextIndex]) {
    return false;
  }
  if (context.hasLockedConstraint && !hasLocked) {
    if (!context.hasLockedFrom[nextIndex]) return false;
    if (context.allLockedAreExotic && exotics >= 1) return false;
  }
  if (goalDeficit > 0) {
    final remaining = context.slots.length - nextIndex;
    final mustReserveExoticSlot =
        (context.requireExotic && exotics == 0) ||
            (context.allLockedAreExotic && !hasLocked);
    final remainingForSets =
        mustReserveExoticSlot ? remaining - 1 : remaining;
    if (goalDeficit > remainingForSets) return false;
    for (var g = 0; g < context.goalMins.length; g++) {
      final need = context.goalMins[g] - context.goalCounts[g];
      if (need > 0 && need > context.goalPossibleFrom[g][nextIndex]) {
        return false;
      }
    }
  }
  return true;
}

void _search(
  _SearchContext context,
  int index,
  List<CandidatePiece> current,
  int exotics,
  bool hasLocked,
  int goalDeficit,
) {
  if (context.truncated) return;
  if (index == context.slots.length) {
    _evaluateKit(context, current);
    return;
  }

  final list = context.slots[index];
  final lockedFlags = context.pieceMatchesLocked[index];
  final goalIndices = context.pieceGoalIndex[index];
  final nextIndex = index + 1;

  for (var i = 0; i < list.length; i++) {
    final piece = list[i];
    final nextExotics = exotics + (piece.isExotic ? 1 : 0);
    if (nextExotics > 1) continue;
    final nextHasLocked = hasLocked || lockedFlags[i];
    final gIdx = goalIndices[i];
    var nextDeficit = goalDeficit;
    if (gIdx >= 0) {
      if (context.goalCounts[gIdx] < context.goalMins[gIdx]) {
        nextDeficit -= 1;
      }
      context.goalCounts[gIdx] += 1;
    }

    if (_isFeasible(context, nextIndex, nextExotics, nextHasLocked, nextDeficit)) {
      current.add(piece);
      _search(
        context,
        nextIndex,
        current,
        nextExotics,
        nextHasLocked,
        nextDeficit,
      );
      current.removeLast();
    }

    if (gIdx >= 0) {
      context.goalCounts[gIdx] -= 1;
    }
    if (context.truncated) return;
  }
}

EnumerateResult enumerateKits(
  Map<EquipmentSlot, List<CandidatePiece>> bySlot,
  EnumerateOptions options,
) {
  final slots = armorOptimizerSlots
      .map((slot) => bySlot[slot] ?? const <CandidatePiece>[])
      .toList();
  if (slots.any((list) => list.isEmpty)) {
    return const EnumerateResult(
      kits: [],
      evaluatedCount: 0,
      truncated: false,
    );
  }

  final context = _SearchContext(
    slots: slots,
    constraints: options.constraints,
    max: options.maxCombinations ?? defaultMaxCombinations,
  );
  if (_isFeasible(context, 0, 0, false, context.initialGoalDeficit)) {
    _search(context, 0, <CandidatePiece>[], 0, false, context.initialGoalDeficit);
  }

  return EnumerateResult(
    kits: context.kits,
    evaluatedCount: context.evaluated,
    truncated: context.truncated,
  );
}
