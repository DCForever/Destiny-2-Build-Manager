import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

CandidatePiece piece({
  required EquipmentSlot slot,
  required int itemHash,
  required String instanceId,
  Map<ArmorStatName, int>? stats,
}) {
  return CandidatePiece(
    slot: slot,
    itemHash: itemHash,
    instanceId: instanceId,
    isExotic: false,
    statValues: stats ??
        const {
          ArmorStatName.health: 10,
          ArmorStatName.melee: 10,
          ArmorStatName.grenade: 10,
          ArmorStatName.superStat: 10,
          ArmorStatName.classStat: 10,
          ArmorStatName.weapons: 10,
        },
  );
}

ArmorOptimizeRequest sampleRequest() {
  return ArmorOptimizeRequest(
    candidates: [
      piece(slot: EquipmentSlot.helmet, itemHash: 1, instanceId: 'h1'),
      piece(slot: EquipmentSlot.helmet, itemHash: 11, instanceId: 'h2'),
      piece(slot: EquipmentSlot.arms, itemHash: 2, instanceId: 'a1'),
      piece(slot: EquipmentSlot.chest, itemHash: 3, instanceId: 'c1'),
      piece(slot: EquipmentSlot.legs, itemHash: 4, instanceId: 'l1'),
      piece(slot: EquipmentSlot.classItem, itemHash: 5, instanceId: 'ci1'),
    ],
    maxResults: 10,
    classType: 'Warlock',
  );
}

void main() {
  group('US2 optimizer isolate', () {
    test('local runner matches pure core', () {
      final request = sampleRequest();
      final local = optimizeArmorLocal(request);
      final core = optimizeArmorCore(request);
      expect(local.combinations.length, core.combinations.length);
      expect(local.evaluatedCount, core.evaluatedCount);
      expect(local.truncated, core.truncated);
      expect(
        local.combinations.map((c) => c.score).toList(),
        core.combinations.map((c) => c.score).toList(),
      );
    });

    test('isolate runner matches local', () async {
      final request = sampleRequest();
      final local = optimizeArmorLocal(request);
      final remote = await optimizeArmorInIsolate(request);
      expect(remote.combinations.length, local.combinations.length);
      expect(remote.evaluatedCount, local.evaluatedCount);
      expect(remote.truncated, local.truncated);
      expect(
        remote.combinations.map((c) => c.score).toList(),
        local.combinations.map((c) => c.score).toList(),
      );
      expect(
        remote.combinations.first.pieces.map((p) => p.instanceId).toSet(),
        local.combinations.first.pieces.map((p) => p.instanceId).toSet(),
      );
    });

    test('request encode/decode round-trip', () {
      final request = sampleRequest();
      final again = decodeArmorOptimizeRequest(
        encodeArmorOptimizeRequest(request),
      );
      expect(again.candidates.length, request.candidates.length);
      expect(again.maxResults, request.maxResults);
      expect(again.classType, 'Warlock');
    });
  });

  group('AUDIT-20261231-BUG-13 isolate serialization preserves equivalent hashes and assumedMods', () {
    test('optimizeArmorInIsolate honors lockedExoticEquivalentHashes for reissued exotic', () async {
      const legacyHash = 555;
      const reissueHash = 777;
      final request = ArmorOptimizeRequest(
        candidates: [
          const CandidatePiece(
            slot: EquipmentSlot.helmet,
            itemHash: reissueHash,
            instanceId: 'reissue-helm',
            isExotic: true,
            statValues: {ArmorStatName.melee: 20},
          ),
          piece(slot: EquipmentSlot.arms, itemHash: 2, instanceId: 'a1'),
          piece(slot: EquipmentSlot.chest, itemHash: 3, instanceId: 'c1'),
          piece(slot: EquipmentSlot.legs, itemHash: 4, instanceId: 'l1'),
          piece(slot: EquipmentSlot.classItem, itemHash: 5, instanceId: 'ci1'),
        ],
        constraints: const KitConstraints(
          lockedExoticItemHash: legacyHash,
          lockedExoticEquivalentHashes: {legacyHash, reissueHash},
        ),
        maxResults: 10,
        classType: 'Warlock',
      );

      final decodedReq = decodeArmorOptimizeRequest(
        encodeArmorOptimizeRequest(request),
      );
      expect(
        decodedReq.constraints.lockedExoticEquivalentHashes,
        {legacyHash, reissueHash},
      );

      final remote = await optimizeArmorInIsolate(request);
      expect(remote.emptyReason, isNull);
      expect(remote.combinations, hasLength(1));
      expect(
        remote.combinations.single.pieces
            .any((p) => p.instanceId == 'reissue-helm'),
        isTrue,
      );
    });

    test('response encode/decode preserves assumedMods on ArmorCombination', () {
      const mod = AssumedMod(
        armorSlot: EquipmentSlot.helmet,
        itemHash: 4242,
        name: 'Discipline Mod',
        energyCost: 3,
        statDeltas: {ArmorStatName.grenade: 10},
      );
      const response = ArmorOptimizeResponse(
        combinations: [
          ArmorCombination(
            pieces: [],
            estimatedStats: {ArmorStatName.grenade: 100},
            incompleteEstimate: false,
            setBonusSummary: [],
            assumedMods: [mod],
            reusePieceCount: 0,
            score: 100,
            meetsSoftThresholds: true,
          ),
        ],
        truncated: false,
        evaluatedCount: 1,
        seed: ArmorOptimizeSeed(),
      );

      final roundTripped = decodeArmorOptimizeResponse(
        encodeArmorOptimizeResponse(response),
      );
      expect(roundTripped.combinations.single.assumedMods, hasLength(1));
      final got = roundTripped.combinations.single.assumedMods.single;
      expect(got.armorSlot, EquipmentSlot.helmet);
      expect(got.itemHash, 4242);
      expect(got.name, 'Discipline Mod');
      expect(got.energyCost, 3);
      expect(got.statDeltas, {ArmorStatName.grenade: 10});
    });
  });
}
