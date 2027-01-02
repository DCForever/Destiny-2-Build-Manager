/// Per-build armor gap report when owned inventory cannot fully satisfy a
/// build's exotic / set-bonus / stat requirements (DBD-38).
///
/// Pure analysis on [optimizeArmorCore] + [KitConstraints]. No IO, no Bungie
/// Collections lookup — missing exotics only note that Collections may hold a
/// pullable copy.
library;

import '../models/equipment.dart';
import '../models/optimizer.dart';
import '../models/soft_stats.dart';
import 'optimizer_pipeline.dart';

/// Typed gap classification for a single unmet requirement.
enum BuildGapKind {
  missingExotic,
  missingSetPieces,
  statShortfall,
}

/// One concrete gap with a human-readable summary.
class BuildGap {
  const BuildGap({
    required this.kind,
    required this.summary,
    this.exoticItemHash,
    this.exoticName,
    this.setBonusKey,
    this.minPieces,
    this.ownedSlots = const [],
    this.missingSlots = const [],
    this.stat,
    this.targetValue,
    this.bestReachable,
  });

  final BuildGapKind kind;
  final String summary;

  /// Present when [kind] is [BuildGapKind.missingExotic].
  final int? exoticItemHash;
  final String? exoticName;

  /// Present when [kind] is [BuildGapKind.missingSetPieces].
  final String? setBonusKey;
  final int? minPieces;
  final List<EquipmentSlot> ownedSlots;
  final List<EquipmentSlot> missingSlots;

  /// Present when [kind] is [BuildGapKind.statShortfall].
  final ArmorStatName? stat;
  final int? targetValue;
  final int? bestReachable;
}

/// Ideal requirements the build asks for (exotic, set goals, stat targets).
class BuildGapIdealRequirements {
  const BuildGapIdealRequirements({
    this.lockedExoticItemHash,
    this.lockedExoticName,
    this.setBonusGoals = const [],
    this.statTargets = const {},
  });

  final int? lockedExoticItemHash;
  final String? lockedExoticName;
  final List<SetBonusCoverageGoal> setBonusGoals;
  final Map<ArmorStatName, int> statTargets;
}

/// Best kit reachable from owned inventory after softening unmet hard locks.
class BuildGapBestOwned {
  const BuildGapBestOwned({
    this.combination,
    this.estimatedStats = const {},
    this.statShortfalls = const {},
    this.note,
  });

  final ArmorCombination? combination;
  final Map<ArmorStatName, int> estimatedStats;

  /// Target − best for each unmet stat (positive = shortfall).
  final Map<ArmorStatName, int> statShortfalls;
  final String? note;
}

/// Full gap report attached to one build.
class BuildGapReport {
  const BuildGapReport({
    required this.ideal,
    this.gaps = const [],
    this.bestOwned,
  });

  final BuildGapIdealRequirements ideal;
  final List<BuildGap> gaps;
  final BuildGapBestOwned? bestOwned;

  bool get hasGaps => gaps.isNotEmpty;

  /// JSON without instance ids (safe for real-inventory benchmark output).
  Map<String, Object?> toJson() => {
        'hasGaps': hasGaps,
        'ideal': {
          'lockedExoticItemHash': ideal.lockedExoticItemHash,
          'lockedExoticName': ideal.lockedExoticName,
          'setBonusGoals': [
            for (final g in ideal.setBonusGoals)
              {
                'setBonusKey': g.setBonusKey,
                'minPieces': g.minPieces,
              },
          ],
          'statTargets': {
            for (final e in ideal.statTargets.entries) e.key.wireName: e.value,
          },
        },
        'gaps': [
          for (final g in gaps)
            {
              'kind': g.kind.name,
              'summary': g.summary,
              if (g.exoticItemHash != null)
                'exoticItemHash': g.exoticItemHash,
              if (g.exoticName != null) 'exoticName': g.exoticName,
              if (g.setBonusKey != null) 'setBonusKey': g.setBonusKey,
              if (g.minPieces != null) 'minPieces': g.minPieces,
              if (g.ownedSlots.isNotEmpty)
                'ownedSlots': [
                  for (final s in g.ownedSlots) s.wireName,
                ],
              if (g.missingSlots.isNotEmpty)
                'missingSlots': [
                  for (final s in g.missingSlots) s.wireName,
                ],
              if (g.stat != null) 'stat': g.stat!.wireName,
              if (g.targetValue != null) 'targetValue': g.targetValue,
              if (g.bestReachable != null) 'bestReachable': g.bestReachable,
            },
        ],
        'bestOwned': bestOwned == null
            ? null
            : {
                'note': bestOwned!.note,
                'estimatedStats': {
                  for (final e in bestOwned!.estimatedStats.entries)
                    e.key.wireName: e.value,
                },
                'statShortfalls': {
                  for (final e in bestOwned!.statShortfalls.entries)
                    e.key.wireName: e.value,
                },
                // Privacy: omit itemName (and instance ids) from serialized pieces.
                'pieces': [
                  for (final p in bestOwned!.combination?.pieces ??
                      const <ArmorOptimizePiece>[])
                    {
                      'slot': p.slot.wireName,
                      'itemHash': p.itemHash,
                      'isExotic': p.isExotic,
                      if (p.setBonusKey != null) 'setBonusKey': p.setBonusKey,
                    },
                ],
              },
      };
}

/// Inputs for [analyzeBuildGaps].
class BuildGapAnalysisInput {
  const BuildGapAnalysisInput({
    required this.candidates,
    this.constraints = const KitConstraints(),
    this.statTargets,
    this.statPriorities = const [],
    this.requireThresholds = false,
    this.lockedExoticName,
    this.maxResults = 25,
    this.classType,
    this.optimizeResponse,
  });

  final List<CandidatePiece> candidates;
  final KitConstraints constraints;
  final Map<ArmorStatName, int>? statTargets;
  final List<ArmorStatName> statPriorities;
  final bool requireThresholds;
  final String? lockedExoticName;
  final int maxResults;
  final String? classType;

  /// Optional reuse of a prior [optimizeArmorCore] response under the same
  /// hard constraints (avoids a second search when already computed).
  final ArmorOptimizeResponse? optimizeResponse;
}

String _slotLabel(EquipmentSlot slot) {
  switch (slot) {
    case EquipmentSlot.classItem:
      return 'class item';
    default:
      return slot.wireName;
  }
}

String _slotsCsv(Iterable<EquipmentSlot> slots) {
  final labels = [for (final s in slots) _slotLabel(s)];
  if (labels.isEmpty) return 'none';
  if (labels.length == 1) return labels.first;
  if (labels.length == 2) return '${labels[0]}+${labels[1]}';
  return '${labels.sublist(0, labels.length - 1).join('+')}'
      '+${labels.last}';
}

/// Distinct non-exotic slots that contribute to [setBonusKey].
Set<EquipmentSlot> ownedSetSlots({
  required List<CandidatePiece> candidates,
  required String setBonusKey,
}) {
  final want = setBonusKey.trim().toLowerCase();
  final slots = <EquipmentSlot>{};
  if (want.isEmpty) return slots;
  for (final c in candidates) {
    if (c.isExotic) continue;
    final key = c.setBonusKey?.trim().toLowerCase();
    if (key == want) slots.add(c.slot);
  }
  return slots;
}

bool _exoticOwned(BuildGapAnalysisInput input) {
  final locked = input.constraints.effectiveLockedExoticHashes;
  if (locked.isEmpty) return true;
  return input.candidates.any((c) => locked.contains(c.itemHash));
}

List<BuildGap> _exoticGaps(BuildGapAnalysisInput input) {
  final locked = input.constraints.effectiveLockedExoticHashes;
  if (locked.isEmpty || _exoticOwned(input)) return const [];
  final hash = input.constraints.lockedExoticItemHash ?? locked.first;
  final name = (input.lockedExoticName ?? '').trim();
  final label = name.isEmpty ? 'hash:$hash' : name;
  return [
    BuildGap(
      kind: BuildGapKind.missingExotic,
      exoticItemHash: hash,
      exoticName: name.isEmpty ? null : name,
      summary:
          'missing exotic $label — not in inventory, may be pullable from '
          'Collections',
    ),
  ];
}

EquipmentSlot? _lockedExoticOccupiedSlot(BuildGapAnalysisInput input) {
  final locked = input.constraints.effectiveLockedExoticHashes;
  if (locked.isEmpty) return null;
  final slots = <EquipmentSlot>{
    for (final c in input.candidates)
      if (locked.contains(c.itemHash)) c.slot,
  };
  return slots.length == 1 ? slots.single : null;
}

List<BuildGap> _setGaps(BuildGapAnalysisInput input) {
  final goals = input.constraints.setBonusGoals;
  if (goals == null || goals.isEmpty) return const [];
  final blockedSlot = _lockedExoticOccupiedSlot(input);
  final gaps = <BuildGap>[];
  for (final goal in goals) {
    final owned = ownedSetSlots(
      candidates: input.candidates,
      setBonusKey: goal.setBonusKey,
    )..remove(blockedSlot);
    if (owned.length >= goal.minPieces) continue;
    final need = goal.minPieces - owned.length;
    final missing = [
      for (final s in EquipmentSlot.armorSlots)
        if (s != blockedSlot && !owned.contains(s)) s,
    ];
    final haveLabel = _slotsCsv(owned);
    final missLabel = _slotsCsv(missing);
    gaps.add(
      BuildGap(
        kind: BuildGapKind.missingSetPieces,
        setBonusKey: goal.setBonusKey,
        minPieces: goal.minPieces,
        ownedSlots: owned.toList()..sort((a, b) => a.index.compareTo(b.index)),
        missingSlots: missing,
        summary:
            'need $need more ${goal.setBonusKey} pieces; have $haveLabel, '
            'missing $missLabel',
      ),
    );
  }
  return gaps;
}

KitConstraints _softenedConstraints({
  required BuildGapAnalysisInput input,
  required bool exoticOwned,
  required List<BuildGap> setGaps,
}) {
  final unmetKeys = {
    for (final g in setGaps)
      if (g.setBonusKey != null) g.setBonusKey!.trim().toLowerCase(),
  };
  final goals = input.constraints.setBonusGoals;
  final keptGoals = goals == null
      ? null
      : [
          for (final g in goals)
            if (!unmetKeys.contains(g.setBonusKey.trim().toLowerCase())) g,
        ];
  return KitConstraints(
    lockedExoticItemHash:
        exoticOwned ? input.constraints.lockedExoticItemHash : null,
    lockedExoticEquivalentHashes:
        exoticOwned ? input.constraints.lockedExoticEquivalentHashes : null,
    requireExotic: exoticOwned ? input.constraints.requireExotic : null,
    setBonusGoals: keptGoals == null || keptGoals.isEmpty ? null : keptGoals,
  );
}

BuildGapBestOwned _bestOwned({
  required BuildGapAnalysisInput input,
  required bool exoticOwned,
  required List<BuildGap> setGaps,
}) {
  final soft = _softenedConstraints(
    input: input,
    exoticOwned: exoticOwned,
    setGaps: setGaps,
  );
  // Reuse a prior full-constraint response only when hard locks already hold.
  final canReuse = exoticOwned &&
      setGaps.isEmpty &&
      input.optimizeResponse != null &&
      input.optimizeResponse!.combinations.isNotEmpty;
  final targets = input.statTargets ?? const <ArmorStatName, int>{};
  ArmorCombination? top;
  String? emptyNote;

  // When thresholds are required, prefer a kit that meets all targets before
  // falling back to threshold-free ranking (prevents false statShortfall gaps).
  if (input.requireThresholds && targets.isNotEmpty) {
    if (canReuse) {
      for (final c in input.optimizeResponse!.combinations) {
        if (c.meetsSoftThresholds) {
          top = c;
          break;
        }
      }
    }
    if (top == null) {
      final meeting = optimizeArmorCore(
        ArmorOptimizeRequest(
          candidates: input.candidates,
          constraints: soft,
          statPriorities: input.statPriorities,
          statThresholds: input.statTargets,
          requireThresholds: true,
          maxResults: 1,
          classType: input.classType,
          hasInventory: input.candidates.isNotEmpty,
        ),
      );
      if (meeting.combinations.isNotEmpty) {
        top = meeting.combinations.first;
      }
    }
  }

  if (top == null) {
    final response = canReuse
        ? input.optimizeResponse!
        : optimizeArmorCore(
            ArmorOptimizeRequest(
              candidates: input.candidates,
              constraints: soft,
              statPriorities: input.statPriorities,
              statThresholds: input.statTargets,
              requireThresholds: false,
              maxResults: input.maxResults,
              classType: input.classType,
              hasInventory: input.candidates.isNotEmpty,
            ),
          );

    if (response.combinations.isEmpty) {
      return BuildGapBestOwned(
        note: response.emptyReason?.message ??
            emptyNote ??
            'No complete kit from owned inventory.',
      );
    }
    top = response.combinations.first;
  }

  final shortfalls = <ArmorStatName, int>{};
  for (final e in targets.entries) {
    final best = top.estimatedStats[e.key] ?? 0;
    if (best < e.value) shortfalls[e.key] = e.value - best;
  }
  return BuildGapBestOwned(
    combination: top,
    estimatedStats: Map<ArmorStatName, int>.from(top.estimatedStats),
    statShortfalls: shortfalls,
    note: 'Best loadout from owned inventory '
        '(softened unmet exotic/set locks).',
  );
}

List<BuildGap> _statGaps({
  required BuildGapAnalysisInput input,
  required BuildGapBestOwned best,
}) {
  if (!input.requireThresholds) return const [];
  final targets = input.statTargets;
  if (targets == null || targets.isEmpty) return const [];
  final gaps = <BuildGap>[];
  for (final e in targets.entries) {
    final bestVal = best.estimatedStats[e.key] ?? 0;
    if (bestVal >= e.value) continue;
    gaps.add(
      BuildGap(
        kind: BuildGapKind.statShortfall,
        stat: e.key,
        targetValue: e.value,
        bestReachable: bestVal,
        summary:
            '${e.key.wireName} target ${e.value}, best reachable $bestVal',
      ),
    );
  }
  return gaps;
}

/// Analyze owned inventory against a build's ideal armor requirements.
///
/// Returns a report with empty [BuildGapReport.gaps] when every exotic lock,
/// set-bonus goal, and (when [BuildGapAnalysisInput.requireThresholds] is
/// true) stat target is reachable from [BuildGapAnalysisInput.candidates].
BuildGapReport analyzeBuildGaps(BuildGapAnalysisInput input) {
  final ideal = BuildGapIdealRequirements(
    lockedExoticItemHash: input.constraints.lockedExoticItemHash,
    lockedExoticName: input.lockedExoticName,
    setBonusGoals: List<SetBonusCoverageGoal>.from(
      input.constraints.setBonusGoals ?? const [],
    ),
    statTargets: Map<ArmorStatName, int>.from(input.statTargets ?? const {}),
  );

  final exoticOwned = _exoticOwned(input);
  final exoticGaps = _exoticGaps(input);
  final setGaps = _setGaps(input);
  final best = _bestOwned(
    input: input,
    exoticOwned: exoticOwned,
    setGaps: setGaps,
  );
  final statGaps = _statGaps(input: input, best: best);
  final gaps = [...exoticGaps, ...setGaps, ...statGaps];

  return BuildGapReport(
    ideal: ideal,
    gaps: gaps,
    bestOwned: gaps.isEmpty ? null : best,
  );
}
