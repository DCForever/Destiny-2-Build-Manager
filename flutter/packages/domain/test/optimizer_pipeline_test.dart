import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

CandidatePiece piece({
  required EquipmentSlot slot,
  required int itemHash,
  required String instanceId,
  bool isExotic = false,
  String? setBonusKey,
  Map<ArmorStatName, int> stats = const {
    ArmorStatName.health: 10,
    ArmorStatName.melee: 10,
    ArmorStatName.grenade: 10,
    ArmorStatName.superStat: 10,
    ArmorStatName.classStat: 10,
    ArmorStatName.weapons: 10,
  },
  List<ReuseSetRef> usedInSets = const [],
}) {
  return CandidatePiece(
    slot: slot,
    itemHash: itemHash,
    instanceId: instanceId,
    isExotic: isExotic,
    setBonusKey: setBonusKey,
    statValues: stats,
    usedInSets: usedInSets,
  );
}

List<CandidatePiece> onePerSlot({int meleeBoostLegs = 0}) {
  return [
    piece(slot: EquipmentSlot.helmet, itemHash: 1, instanceId: 'h1'),
    piece(slot: EquipmentSlot.arms, itemHash: 2, instanceId: 'a1'),
    piece(slot: EquipmentSlot.chest, itemHash: 3, instanceId: 'c1'),
    piece(
      slot: EquipmentSlot.legs,
      itemHash: 4,
      instanceId: 'l1',
      stats: {
        ArmorStatName.health: 10,
        ArmorStatName.melee: 10 + meleeBoostLegs,
        ArmorStatName.grenade: 10,
        ArmorStatName.superStat: 10,
        ArmorStatName.classStat: 10,
        ArmorStatName.weapons: 10,
      },
    ),
    piece(slot: EquipmentSlot.classItem, itemHash: 5, instanceId: 'ci1'),
  ];
}

void main() {
  group('optimizeArmorCore US1', () {
    test('one piece per slot yields single combination', () {
      final result = optimizeArmorCore(
        ArmorOptimizeRequest(candidates: onePerSlot()),
      );
      expect(result.combinations, hasLength(1));
      expect(result.combinations.single.pieces, hasLength(5));
      expect(result.truncated, isFalse);
      expect(result.evaluatedCount, 1);
      expect(result.emptyReason, isNull);
      // 5 pieces × 6 stats × 10 = 300
      expect(result.combinations.single.score, 300);
      expect(result.combinations.single.assumedMods, isEmpty);
    });

    test('maxResults truncates ranked list', () {
      final candidates = <CandidatePiece>[
        piece(slot: EquipmentSlot.helmet, itemHash: 1, instanceId: 'h1'),
        piece(slot: EquipmentSlot.helmet, itemHash: 11, instanceId: 'h2'),
        piece(slot: EquipmentSlot.arms, itemHash: 2, instanceId: 'a1'),
        piece(slot: EquipmentSlot.arms, itemHash: 22, instanceId: 'a2'),
        piece(slot: EquipmentSlot.chest, itemHash: 3, instanceId: 'c1'),
        piece(slot: EquipmentSlot.legs, itemHash: 4, instanceId: 'l1'),
        piece(slot: EquipmentSlot.classItem, itemHash: 5, instanceId: 'ci1'),
      ];
      final result = optimizeArmorCore(
        ArmorOptimizeRequest(candidates: candidates, maxResults: 2),
      );
      expect(result.combinations, hasLength(2));
      expect(result.truncated, isTrue);
      expect(result.evaluatedCount, greaterThanOrEqualTo(2));
    });

    test('dual exotic board yields no valid kits', () {
      final candidates = [
        piece(
          slot: EquipmentSlot.helmet,
          itemHash: 100,
          instanceId: 'ex1',
          isExotic: true,
        ),
        piece(
          slot: EquipmentSlot.arms,
          itemHash: 200,
          instanceId: 'ex2',
          isExotic: true,
        ),
        piece(slot: EquipmentSlot.chest, itemHash: 3, instanceId: 'c1'),
        piece(slot: EquipmentSlot.legs, itemHash: 4, instanceId: 'l1'),
        piece(slot: EquipmentSlot.classItem, itemHash: 5, instanceId: 'ci1'),
      ];
      // Only dual-exotic path exists (one piece per remaining slots) — enumerate
      // prunes dual exotic during DFS so kits empty.
      final result = optimizeArmorCore(
        ArmorOptimizeRequest(candidates: candidates),
      );
      expect(result.combinations, isEmpty);
      expect(
        result.emptyReason?.code,
        ArmorOptimizeEmptyReasonCode.noValidKits,
      );
    });

    test('soft thresholds do not filter when requireThresholds false', () {
      final result = optimizeArmorCore(
        ArmorOptimizeRequest(
          candidates: onePerSlot(),
          statThresholds: {ArmorStatName.melee: 999},
          requireThresholds: false,
        ),
      );
      expect(result.combinations, hasLength(1));
      expect(result.combinations.single.meetsSoftThresholds, isFalse);
    });

    test('requireThresholds filters below-target kits', () {
      final low = onePerSlot();
      final high = onePerSlot(meleeBoostLegs: 50)
          .map(
            (p) => p.slot == EquipmentSlot.legs
                ? piece(
                    slot: p.slot,
                    itemHash: 44,
                    instanceId: 'l-high',
                    stats: p.statValues,
                  )
                : p,
          )
          .toList();
      final result = optimizeArmorCore(
        ArmorOptimizeRequest(
          candidates: [...low, ...high.where((p) => p.slot == EquipmentSlot.legs)],
          statThresholds: {ArmorStatName.melee: 50},
          requireThresholds: true,
          maxResults: 10,
        ),
      );
      expect(result.combinations, isNotEmpty);
      for (final c in result.combinations) {
        expect(c.meetsSoftThresholds, isTrue);
      }
    });

    test('empty candidates with hasInventory false → NO_INVENTORY', () {
      final result = optimizeArmorCore(
        const ArmorOptimizeRequest(candidates: [], hasInventory: false),
      );
      expect(result.combinations, isEmpty);
      expect(
        result.emptyReason?.code,
        ArmorOptimizeEmptyReasonCode.noInventory,
      );
    });

    test('ranking prefers higher priority stat', () {
      final legsLow = piece(
        slot: EquipmentSlot.legs,
        itemHash: 4,
        instanceId: 'l-low',
        stats: {
          ArmorStatName.health: 10,
          ArmorStatName.melee: 5,
          ArmorStatName.grenade: 10,
          ArmorStatName.superStat: 10,
          ArmorStatName.classStat: 10,
          ArmorStatName.weapons: 10,
        },
      );
      final legsHigh = piece(
        slot: EquipmentSlot.legs,
        itemHash: 44,
        instanceId: 'l-high',
        stats: {
          ArmorStatName.health: 10,
          ArmorStatName.melee: 40,
          ArmorStatName.grenade: 10,
          ArmorStatName.superStat: 10,
          ArmorStatName.classStat: 10,
          ArmorStatName.weapons: 10,
        },
      );
      final base = onePerSlot().where((p) => p.slot != EquipmentSlot.legs);
      final result = optimizeArmorCore(
        ArmorOptimizeRequest(
          candidates: [...base, legsLow, legsHigh],
          statPriorities: [ArmorStatName.melee],
          maxResults: 2,
        ),
      );
      expect(result.combinations.first.pieces
          .firstWhere((p) => p.slot == EquipmentSlot.legs)
          .instanceId, 'l-high');
    });
  });

  group('validateCombinationPieces', () {
    test('accepts five distinct armor slots', () {
      final pieces = armorOptimizerSlots
          .map(
            (s) => CombinationPieceInput(
              slot: s,
              itemHash: 1,
              instanceId: s.wireName,
            ),
          )
          .toList();
      expect(validateCombinationPieces(pieces), isNull);
    });

    test('rejects incomplete kit', () {
      expect(
        validateCombinationPieces([
          const CombinationPieceInput(
            slot: EquipmentSlot.helmet,
            itemHash: 1,
            instanceId: 'h',
          ),
        ]),
        isNotNull,
      );
    });
  });

  group('explainEmpty', () {
    test('locked exotic unavailable', () {
      final reason = explainEmpty(
        const EmptyReasonInput(
          hasInventory: true,
          classArmorCount: 5,
          lockedExoticItemHash: 99,
          lockedExoticAvailable: false,
          setBonusReachable: true,
        ),
      );
      expect(reason.code, ArmorOptimizeEmptyReasonCode.exoticUnavailable);
    });
  });

  group('AUDIT-20261231-BUG-05 DFS budget starvation and branch-and-bound', () {
    test('4pc set-bonus pieces are not starved behind 16 high-stat non-set pieces per slot', () {
      final candidates = <CandidatePiece>[];
      for (final slot in armorOptimizerSlots) {
        // 16 high-stat non-set pieces per slot (16^5 = 1,048,576 > 250,000).
        for (var i = 0; i < 16; i++) {
          candidates.add(
            piece(
              slot: slot,
              itemHash: 1000 + slot.index * 100 + i,
              instanceId: 'hi-${slot.wireName}-$i',
              stats: const {
                ArmorStatName.health: 20,
                ArmorStatName.melee: 20,
                ArmorStatName.grenade: 20,
                ArmorStatName.superStat: 10,
                ArmorStatName.classStat: 10,
                ArmorStatName.weapons: 10,
              },
            ),
          );
        }
        // 2 lower-stat TechSec set pieces on Helmet/Arms/Chest/Legs only
        // (none on Class Item, so a 4pc TechSec kit MUST use a TechSec Helmet,
        // which prune appends at index 16 behind 16 non-set helmets).
        if (slot != EquipmentSlot.classItem) {
          for (var j = 0; j < 2; j++) {
            candidates.add(
              piece(
                slot: slot,
                itemHash: 2000 + slot.index * 100 + j,
                instanceId: 'tech-${slot.wireName}-$j',
                setBonusKey: 'TechSec',
                stats: const {
                  ArmorStatName.health: 10,
                  ArmorStatName.melee: 10,
                  ArmorStatName.grenade: 10,
                  ArmorStatName.superStat: 10,
                  ArmorStatName.classStat: 10,
                  ArmorStatName.weapons: 10,
                },
              ),
            );
          }
        }
      }

      final result = optimizeArmorCore(
        ArmorOptimizeRequest(
          candidates: candidates,
          constraints: const KitConstraints(
            setBonusGoals: [
              SetBonusCoverageGoal(setBonusKey: 'TechSec', minPieces: 4),
            ],
          ),
        ),
      );

      expect(result.emptyReason, isNull);
      expect(
        result.combinations,
        isNotEmpty,
        reason: '4pc TechSec kits exist in inventory and must not starve under 250k budget',
      );
      expect(
        result.combinations.first.setBonusSummary
            .any((s) => s.setBonusKey == 'TechSec' && s.pieceCount >= 4),
        isTrue,
      );
    });

    test('threshold-matching pieces are not starved behind 16^5 > 250k non-matching pieces', () {
      final candidates = <CandidatePiece>[];
      for (final slot in armorOptimizerSlots) {
        // 16 high-total pieces with 0 Melee (total 120 each).
        for (var i = 0; i < 16; i++) {
          candidates.add(
            piece(
              slot: slot,
              itemHash: 3000 + slot.index * 100 + i,
              instanceId: 'zero-melee-${slot.wireName}-$i',
              stats: const {
                ArmorStatName.health: 30,
                ArmorStatName.melee: 0,
                ArmorStatName.grenade: 30,
                ArmorStatName.superStat: 20,
                ArmorStatName.classStat: 20,
                ArmorStatName.weapons: 20,
              },
            ),
          );
        }
        // 1 lower-total piece with 20 Melee (5 × 20 = 100 Melee threshold).
        candidates.add(
          piece(
            slot: slot,
            itemHash: 4000 + slot.index,
            instanceId: 'melee-target-${slot.wireName}',
            stats: const {
              ArmorStatName.health: 5,
              ArmorStatName.melee: 20,
              ArmorStatName.grenade: 5,
              ArmorStatName.superStat: 5,
              ArmorStatName.classStat: 5,
              ArmorStatName.weapons: 5,
            },
          ),
        );
      }

      final result = optimizeArmorCore(
        ArmorOptimizeRequest(
          candidates: candidates,
          statThresholds: const {ArmorStatName.melee: 100},
          requireThresholds: true,
        ),
      );

      expect(result.emptyReason, isNull);
      expect(
        result.combinations,
        isNotEmpty,
        reason: 'valid threshold-satisfying kit must be found within 250k budget',
      );
      expect(result.combinations.first.meetsSoftThresholds, isTrue);
    });

    test('requireExotic prunes non-exotic subtrees instead of burning budget', () {
      final candidates = <CandidatePiece>[];
      for (final slot in armorOptimizerSlots) {
        for (var i = 0; i < 10; i++) {
          candidates.add(
            piece(
              slot: slot,
              itemHash: 5000 + slot.index * 100 + i,
              instanceId: 'leg-${slot.wireName}-$i',
            ),
          );
        }
      }
      // Single exotic at the end of helmet slot.
      candidates.add(
        piece(
          slot: EquipmentSlot.helmet,
          itemHash: 9999,
          instanceId: 'exotic-helm',
          isExotic: true,
        ),
      );

      // Without branch-and-bound, 10 non-exotic helmets × 10^4 = 100,000
      // non-exotic leaves burn maxCombinations: 50 before ever visiting
      // helmet[10] (the only exotic).
      final result = enumerateKits(
        groupBySlot(candidates),
        const EnumerateOptions(
          constraints: KitConstraints(requireExotic: true),
          maxCombinations: 50,
        ),
      );

      expect(
        result.kits,
        isNotEmpty,
        reason: 'requireExotic branch-and-bound must skip non-exotic dead ends',
      );
    });
  });
}
