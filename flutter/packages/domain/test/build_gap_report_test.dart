import 'dart:convert';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

CandidatePiece _piece({
  required EquipmentSlot slot,
  required int itemHash,
  required String instanceId,
  bool isExotic = false,
  String? itemName,
  String? setBonusKey,
  Map<ArmorStatName, int>? stats,
}) {
  return CandidatePiece(
    slot: slot,
    itemHash: itemHash,
    instanceId: instanceId,
    itemName: itemName,
    isExotic: isExotic,
    setBonusKey: setBonusKey,
    statValues: stats ??
        const {
          ArmorStatName.health: 20,
          ArmorStatName.melee: 10,
          ArmorStatName.grenade: 10,
          ArmorStatName.superStat: 10,
          ArmorStatName.classStat: 10,
          ArmorStatName.weapons: 10,
        },
  );
}

List<CandidatePiece> _fillerLegendaries({
  required String setKey,
  required List<EquipmentSlot> slots,
  int weapons = 10,
}) {
  return [
    for (var i = 0; i < slots.length; i++)
      _piece(
        slot: slots[i],
        itemHash: 1000 + i,
        instanceId: 'leg-${slots[i].wireName}',
        setBonusKey: setKey,
        stats: {
          ArmorStatName.health: 20,
          ArmorStatName.melee: 10,
          ArmorStatName.grenade: 10,
          ArmorStatName.superStat: 10,
          ArmorStatName.classStat: 10,
          ArmorStatName.weapons: weapons,
        },
      ),
  ];
}

void main() {
  group('analyzeBuildGaps', () {
    test('fully satisfiable build produces no gaps', () {
      const exoticHash = 555;
      final candidates = [
        _piece(
          slot: EquipmentSlot.helmet,
          itemHash: exoticHash,
          instanceId: 'exo',
          isExotic: true,
          itemName: 'Ophidian Aspect',
        ),
        ..._fillerLegendaries(
          setKey: 'Techsec',
          slots: const [
            EquipmentSlot.arms,
            EquipmentSlot.chest,
            EquipmentSlot.legs,
            EquipmentSlot.classItem,
          ],
          weapons: 30,
        ),
      ];
      final report = analyzeBuildGaps(
        BuildGapAnalysisInput(
          candidates: candidates,
          constraints: const KitConstraints(
            lockedExoticItemHash: exoticHash,
            setBonusGoals: [
              SetBonusCoverageGoal(setBonusKey: 'Techsec', minPieces: 4),
            ],
          ),
          lockedExoticName: 'Ophidian Aspect',
          statTargets: const {ArmorStatName.weapons: 50},
          requireThresholds: true,
          statPriorities: const [ArmorStatName.weapons],
        ),
      );

      expect(report.hasGaps, isFalse);
      expect(report.gaps, isEmpty);
      expect(report.bestOwned, isNull);
      expect(report.ideal.lockedExoticName, 'Ophidian Aspect');
      expect(report.ideal.setBonusGoals, hasLength(1));
      expect(report.toJson()['hasGaps'], isFalse);
    });

    test('missing exotic names the exotic and Collections note', () {
      final candidates = _fillerLegendaries(
        setKey: 'Techsec',
        slots: EquipmentSlot.armorSlots,
        weapons: 20,
      );
      final report = analyzeBuildGaps(
        BuildGapAnalysisInput(
          candidates: candidates,
          constraints: const KitConstraints(
            lockedExoticItemHash: 777,
            lockedExoticEquivalentHashes: {777, 778},
            setBonusGoals: [
              SetBonusCoverageGoal(setBonusKey: 'Techsec', minPieces: 4),
            ],
          ),
          lockedExoticName: 'Ophidian Aspect',
        ),
      );

      expect(report.gaps, hasLength(1));
      final gap = report.gaps.single;
      expect(gap.kind, BuildGapKind.missingExotic);
      expect(gap.exoticItemHash, 777);
      expect(gap.exoticName, 'Ophidian Aspect');
      expect(gap.summary, contains('missing exotic Ophidian Aspect'));
      expect(gap.summary, contains('may be pullable from Collections'));
      expect(gap.summary, isNot(contains('instance')));
      final best = report.bestOwned;
      expect(best?.combination?.pieces, hasLength(5));
      // Softened search drops the exotic lock and still finds a kit.
      expect(
        best!.combination!.pieces.any((p) => p.isExotic),
        isFalse,
      );
    });

    test('missing set pieces names owned and missing slots exactly', () {
      final candidates = [
        _piece(
          slot: EquipmentSlot.helmet,
          itemHash: 1,
          instanceId: 'h',
          setBonusKey: 'Techsec',
        ),
        _piece(
          slot: EquipmentSlot.arms,
          itemHash: 2,
          instanceId: 'a',
          setBonusKey: 'Techsec',
        ),
        // Other slots: wrong set — cannot contribute to Techsec 4pc.
        _piece(
          slot: EquipmentSlot.chest,
          itemHash: 3,
          instanceId: 'c',
          setBonusKey: 'Other',
        ),
        _piece(
          slot: EquipmentSlot.legs,
          itemHash: 4,
          instanceId: 'l',
          setBonusKey: 'Other',
        ),
        _piece(
          slot: EquipmentSlot.classItem,
          itemHash: 5,
          instanceId: 'ci',
          setBonusKey: 'Other',
        ),
      ];
      final report = analyzeBuildGaps(
        BuildGapAnalysisInput(
          candidates: candidates,
          constraints: const KitConstraints(
            setBonusGoals: [
              SetBonusCoverageGoal(setBonusKey: 'Techsec', minPieces: 4),
            ],
          ),
        ),
      );

      expect(report.gaps.map((g) => g.kind), [BuildGapKind.missingSetPieces]);
      final setGaps =
          report.gaps.where((g) => g.kind == BuildGapKind.missingSetPieces);
      expect(setGaps, hasLength(1));
      final gap = setGaps.single;
      expect(gap.setBonusKey, 'Techsec');
      expect(gap.minPieces, 4);
      expect(
        gap.ownedSlots.map((s) => s.wireName).toList(),
        ['helmet', 'arms'],
      );
      expect(
        gap.missingSlots.map((s) => s.wireName).toList(),
        ['chest', 'legs', 'class_item'],
      );
      expect(gap.summary, contains('need 2 more Techsec pieces'));
      expect(gap.summary, contains('have helmet+arms'));
      expect(gap.summary, contains('missing chest+legs+class item'));
      // Softened best still returns a 5-slot kit without Techsec 4pc.
      expect(report.bestOwned?.combination?.pieces, hasLength(5));
    });

    test('stat shortfall reports target and best reachable numbers', () {
      // Flat 10 weapons × 5 = 50; target 100 is unreachable.
      final candidates = [
        for (final slot in EquipmentSlot.armorSlots)
          _piece(
            slot: slot,
            itemHash: slot.index + 10,
            instanceId: 's-${slot.wireName}',
            setBonusKey: 'Techsec',
            stats: const {
              ArmorStatName.health: 20,
              ArmorStatName.melee: 10,
              ArmorStatName.grenade: 10,
              ArmorStatName.superStat: 10,
              ArmorStatName.classStat: 10,
              ArmorStatName.weapons: 10,
            },
          ),
      ];
      final report = analyzeBuildGaps(
        BuildGapAnalysisInput(
          candidates: candidates,
          constraints: const KitConstraints(
            setBonusGoals: [
              SetBonusCoverageGoal(setBonusKey: 'Techsec', minPieces: 4),
            ],
          ),
          statTargets: const {ArmorStatName.weapons: 100},
          requireThresholds: true,
          statPriorities: const [ArmorStatName.weapons],
        ),
      );

      expect(report.gaps.length, 1);
      final statGaps =
          report.gaps.where((g) => g.kind == BuildGapKind.statShortfall);
      expect(statGaps, hasLength(1));
      final gap = statGaps.single;
      expect(gap.stat, ArmorStatName.weapons);
      expect(gap.targetValue, 100);
      expect(gap.bestReachable, 50);
      expect(
        gap.summary,
        'Weapons target 100, best reachable 50',
      );
      expect(report.bestOwned?.statShortfalls[ArmorStatName.weapons], 50);
      expect(report.gaps.any((g) => g.kind == BuildGapKind.missingExotic), isFalse);
      expect(
        report.gaps.any((g) => g.kind == BuildGapKind.missingSetPieces),
        isFalse,
      );
    });

    test('skeptic_toJson_omits_instance_ids_even_when_best_owned_present', () {
      final candidates = [
        for (final p in _fillerLegendaries(
          setKey: 'Techsec',
          slots: EquipmentSlot.armorSlots,
        ))
          _piece(
            slot: p.slot,
            itemHash: p.itemHash,
            instanceId: p.instanceId,
            itemName: 'Named ${p.slot.wireName}',
            setBonusKey: p.setBonusKey,
            stats: p.statValues,
          ),
      ];
      final report = analyzeBuildGaps(
        BuildGapAnalysisInput(
          candidates: candidates,
          constraints: const KitConstraints(
            lockedExoticItemHash: 999,
          ),
          lockedExoticName: 'Fake Exotic',
        ),
      );
      expect(report.gaps.single.kind, BuildGapKind.missingExotic);
      final json = report.toJson();
      final encoded = jsonEncode(json);
      expect(encoded.contains('instanceId'), isFalse);
      expect(encoded.contains('leg-helmet'), isFalse);
      // Privacy: itemName must not appear in bestOwned.pieces JSON.
      expect(encoded.contains('itemName'), isFalse);
      expect(encoded.contains('Named helmet'), isFalse);
      final best = json['bestOwned'] as Map<String, Object?>;
      final pieces = best['pieces'] as List<Object?>;
      expect(pieces.length, 5);
      final first = pieces.first! as Map<String, Object?>;
      expect(first.containsKey('instanceId'), isFalse);
      expect(first.containsKey('itemName'), isFalse);
      expect(first['slot'], 'helmet');
      expect(first['itemHash'], isA<int>());
      // Negative: in-memory model still carries the display name.
      expect(
        report.bestOwned?.combination?.pieces.first.itemName,
        'Named helmet',
      );
    });

    test(
      'AUDIT-20261231-BUG-34 does not emit false statShortfall when another valid kit meets all thresholds',
      () {
        // Two helmet choices:
        // - h-high-weapons: total {weapons: 180, grenade: 80} (outranks on weapons priority)
        // - h-balanced:     total {weapons: 155, grenade: 105} (meets both 150 and 100!)
        final candidates = <CandidatePiece>[
          _piece(
            slot: EquipmentSlot.helmet,
            itemHash: 101,
            instanceId: 'h-high-weapons',
            stats: const {
              ArmorStatName.weapons: 100,
              ArmorStatName.grenade: 0,
            },
          ),
          _piece(
            slot: EquipmentSlot.helmet,
            itemHash: 102,
            instanceId: 'h-balanced',
            stats: const {
              ArmorStatName.weapons: 75,
              ArmorStatName.grenade: 25,
            },
          ),
          for (final slot in const [
            EquipmentSlot.arms,
            EquipmentSlot.chest,
            EquipmentSlot.legs,
            EquipmentSlot.classItem,
          ])
            _piece(
              slot: slot,
              itemHash: 200 + slot.index,
              instanceId: 'base-${slot.wireName}',
              stats: const {
                ArmorStatName.weapons: 20,
                ArmorStatName.grenade: 20,
              },
            ),
        ];

        final report = analyzeBuildGaps(
          BuildGapAnalysisInput(
            candidates: candidates,
            statPriorities: const [ArmorStatName.weapons],
            statTargets: const {
              ArmorStatName.weapons: 150,
              ArmorStatName.grenade: 100,
            },
            requireThresholds: true,
          ),
        );

        expect(report.gaps, isEmpty);
        expect(report.hasGaps, isFalse);
        expect(report.bestOwned, isNull);
      },
    );

    test(
      'AUDIT-20261231-BUG-34 detects exotic-vs-set slot conflict for 4pc + locked exotic',
      () {
        // Locked exotic is a Helmet; Techsec is owned on Helmet, Arms, Chest, Legs
        // (only 3 non-exotic slots available -> 4pc Techsec is impossible!).
        final candidates = <CandidatePiece>[
          _piece(
            slot: EquipmentSlot.helmet,
            itemHash: 9001,
            instanceId: 'exo-helm',
            isExotic: true,
          ),
          _piece(
            slot: EquipmentSlot.helmet,
            itemHash: 1,
            instanceId: 'leg-helm',
            setBonusKey: 'Techsec',
          ),
          _piece(
            slot: EquipmentSlot.arms,
            itemHash: 2,
            instanceId: 'leg-arms',
            setBonusKey: 'Techsec',
          ),
          _piece(
            slot: EquipmentSlot.chest,
            itemHash: 3,
            instanceId: 'leg-chest',
            setBonusKey: 'Techsec',
          ),
          _piece(
            slot: EquipmentSlot.legs,
            itemHash: 4,
            instanceId: 'leg-legs',
            setBonusKey: 'Techsec',
          ),
          _piece(
            slot: EquipmentSlot.classItem,
            itemHash: 5,
            instanceId: 'leg-ci',
            setBonusKey: 'Other',
          ),
        ];

        final report = analyzeBuildGaps(
          BuildGapAnalysisInput(
            candidates: candidates,
            constraints: const KitConstraints(
              lockedExoticItemHash: 9001,
              setBonusGoals: [
                SetBonusCoverageGoal(setBonusKey: 'Techsec', minPieces: 4),
              ],
            ),
            lockedExoticName: 'Crown of Tempests',
          ),
        );

        expect(report.hasGaps, isTrue);
        expect(
          report.gaps.map((g) => g.kind).toList(),
          [BuildGapKind.missingSetPieces],
        );
        final gap = report.gaps.single;
        expect(gap.ownedSlots, [
          EquipmentSlot.arms,
          EquipmentSlot.chest,
          EquipmentSlot.legs,
        ]);
        expect(gap.missingSlots, [EquipmentSlot.classItem]);
      },
    );
  });
}
