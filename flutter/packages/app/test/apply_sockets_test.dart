import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:test/test.dart';

void main() {
  const ctx = WriteClientContext(accessToken: 'test-token', membershipType: 3);
  const target = 'char-1';
  const helmetBucket = 3448274439;
  const subclassBucket = kSubclassBucketHash;

  group('planApplySockets', () {
    test('orders super → abilities → aspects → fragments; skips no-ops', () {
      const subclassHash = 100;
      const superHash = 11;
      const aspectHash = 21;
      const fragmentHash = 31;

      final manifest = ApplySocketManifestLookup(
        itemDef: (h) {
          if (h == subclassHash) {
            return const ApplyManifestItemDef(
              hash: subclassHash,
              name: 'Broodweaver',
              socketCategories: [
                ApplyManifestSocketCategory(
                  socketCategoryHash: 457473665, // Super
                  socketIndexes: [0],
                ),
                ApplyManifestSocketCategory(
                  socketCategoryHash: 309722977, // Abilities
                  socketIndexes: [1, 2, 3, 4],
                ),
                ApplyManifestSocketCategory(
                  socketCategoryHash: 2047681910, // Aspects
                  socketIndexes: [5, 6],
                ),
                ApplyManifestSocketCategory(
                  socketCategoryHash: 271461480, // Fragments
                  socketIndexes: [7, 8, 9],
                ),
              ],
              socketPlugCategoryHint: {
                0: 'warlock.strand.supers',
                1: 'warlock.strand.class_abilities',
                2: 'warlock.strand.movement',
                3: 'warlock.strand.melee',
                4: 'warlock.strand.grenades',
                5: 'warlock.strand.aspects',
                6: 'warlock.strand.aspects',
                7: 'shared.strand.fragments',
                8: 'shared.strand.fragments',
                9: 'shared.strand.fragments',
              },
            );
          }
          return null;
        },
        plugDef: (h) {
          switch (h) {
            case superHash:
              return const ApplyManifestPlugDef(
                hash: superHash,
                name: 'Needlestorm',
                plugCategoryIdentifier: 'warlock.strand.supers',
              );
            case 12:
              return const ApplyManifestPlugDef(
                hash: 12,
                name: 'Healing Rift',
                plugCategoryIdentifier: 'warlock.strand.class_abilities',
              );
            case aspectHash:
              return const ApplyManifestPlugDef(
                hash: aspectHash,
                name: "Weaver's Call",
                plugCategoryIdentifier: 'warlock.strand.aspects',
              );
            case fragmentHash:
              return const ApplyManifestPlugDef(
                hash: fragmentHash,
                name: 'Thread of Fury',
                plugCategoryIdentifier: 'shared.strand.fragments',
              );
            default:
              return null;
          }
        },
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassName: 'Broodweaver',
          subclassPlugs: [
            ApplyNamedPlug(name: "Weaver's Call", hash: aspectHash),
            ApplyNamedPlug(name: 'Needlestorm', hash: superHash),
            ApplyNamedPlug(name: 'Thread of Fury', hash: fragmentHash),
            ApplyNamedPlug(name: 'Healing Rift', hash: 12),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: {
              0: superHash, // already Needlestorm — no-op
              5: 999, // different aspect
            },
            ownedPlugHashes: {superHash, 12, aspectHash, fragmentHash},
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );

      expect(plan.subclassMissingReason, isNull);
      expect(plan.subclassAlreadyEquipped, isTrue);
      expect(plan.subclassPlugs.map((s) => s.kind).toList(), [
        ApplyPlugKind.superAbility,
        ApplyPlugKind.classAbility,
        ApplyPlugKind.aspect,
        ApplyPlugKind.fragment,
      ]);
      expect(plan.subclassPlugs[0].shouldCall, isFalse); // already equipped
      expect(plan.subclassPlugs[0].label, 'Super: Needlestorm');
      expect(plan.subclassPlugs[2].shouldCall, isTrue);
      expect(plan.subclassPlugs[2].label, "Aspect: Weaver's Call");
    });

    test('unowned plug skipped with fixed text; no call', () {
      const subclassHash = 100;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Broodweaver',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 2047681910,
                    socketIndexes: [5],
                  ),
                ],
              )
            : null,
        plugDef: (h) => h == 21
            ? const ApplyManifestPlugDef(
                hash: 21,
                name: "Weaver's Call",
                plugCategoryIdentifier: 'warlock.strand.aspects',
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: "Weaver's Call", hash: 21),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {1}, // does not include 21
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );

      expect(plan.subclassPlugs, hasLength(1));
      expect(plan.subclassPlugs.single.shouldCall, isFalse);
      expect(
        plan.subclassPlugs.single.skipReason,
        notUnlockedOrUnknownPlugMessage("Weaver's Call"),
      );
    });

    test('unresolvable name skipped with fixed text', () {
      const subclassHash = 100;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Broodweaver',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 2047681910,
                    socketIndexes: [5],
                  ),
                ],
              )
            : null,
        plugDef: (_) => null,
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Ambiguous Aspect'),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );

      expect(
        plan.subclassPlugs.single.skipReason,
        unresolvablePlugMessage('Ambiguous Aspect'),
      );
    });

    test('subclass missing reports fixed reason', () {
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: 100,
          subclassName: 'Broodweaver',
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (_) => null,
          plugDef: (_) => null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [],
        equippedArmor: const [],
      );
      expect(plan.subclassMissingReason, kApplySubclassNotOnCharacterMessage);
      expect(plan.subclassPlugs, isEmpty);
    });

    test('armor mod skips when not enough energy after clears', () {
      const armorHash = 200;
      const modHash = 301;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {modHash},
                },
              )
            : null,
        plugDef: (h) => h == modHash
            ? const ApplyManifestPlugDef(
                hash: modHash,
                name: 'Heavy Handed',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 5,
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Heavy Handed', hash: modHash),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 3,
            energyUsed: 0,
            ownedPlugHashes: {modHash},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {modHash},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      expect(plan.armorMods, hasLength(1));
      expect(
        plan.armorMods.single.skipReason,
        notEnoughArmorEnergyMessage('Heavy Handed'),
      );
    });

    test('R1: head mod never placed on gauntlets', () {
      const helmHash = 200;
      const armsHash = 201;
      const headMod = 301;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) {
          if (h == helmHash || h == armsHash) {
            return ApplyManifestItemDef(
              hash: h,
              name: h == helmHash ? 'Helmet' : 'Gauntlets',
              socketCategories: const [
                ApplyManifestSocketCategory(
                  socketCategoryHash: 590099826,
                  socketIndexes: [0, 1],
                ),
              ],
              allowedPlugHashesBySocket: {
                0: {headMod},
                1: {headMod},
              },
            );
          }
          return null;
        },
        plugDef: (h) => h == headMod
            ? const ApplyManifestPlugDef(
                hash: headMod,
                name: 'Hands-On',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 1,
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Hands-On', hash: headMod),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'arms-1',
            itemHash: armsHash,
            bucketHash: 3551918588, // gauntlets
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {headMod},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {headMod},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'arms',
            label: 'Gauntlets',
            itemHash: armsHash,
            instanceId: 'arms-1',
            slot: 'arms',
          ),
        ],
      );

      expect(plan.armorMods, isNotEmpty);
      expect(
        plan.armorMods
            .every((s) => s.itemInstanceId != 'arms-1' || s.skipReason != null),
        isTrue,
      );
      expect(
        plan.armorMods.any((s) => s.shouldCall && s.itemInstanceId == 'arms-1'),
        isFalse,
      );
      expect(
        plan.armorMods.single.skipReason,
        doesNotFitPlugMessage('Hands-On'),
      );
      // Helmet pin present → places on helmet only.
      final withHelm = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Hands-On', hash: headMod),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: helmHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {headMod},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {headMod},
            },
            socketDataKnown: true,
          ),
          ApplyInstanceSocketState(
            instanceId: 'arms-1',
            itemHash: armsHash,
            bucketHash: 3551918588,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {headMod},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {headMod},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: helmHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
          ApplyArmorPin(
            id: 'arms',
            label: 'Gauntlets',
            itemHash: armsHash,
            instanceId: 'arms-1',
            slot: 'arms',
          ),
        ],
      );
      final inserts = withHelm.armorMods.where((s) => s.shouldCall).toList();
      expect(inserts, hasLength(1));
      expect(inserts.single.itemInstanceId, 'helm-1');
    });

    test('R1: general mod placed once, not five times', () {
      const generalMod = 401;
      ApplyManifestItemDef armorDef(int hash) => ApplyManifestItemDef(
            hash: hash,
            name: 'Armor $hash',
            socketCategories: const [
              ApplyManifestSocketCategory(
                socketCategoryHash: 590099826,
                socketIndexes: [0],
              ),
            ],
            allowedPlugHashesBySocket: {
              0: {generalMod},
            },
          );
      final manifest = ApplySocketManifestLookup(
        itemDef: armorDef,
        plugDef: (h) => h == generalMod
            ? const ApplyManifestPlugDef(
                hash: generalMod,
                name: 'Powerful Friends',
                plugCategoryIdentifier: 'enhancements.v2_general',
                energyCost: 1,
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );
      final pieces = <ApplyArmorPin>[
        for (var i = 0; i < 5; i++)
          ApplyArmorPin(
            id: 'a$i',
            label: 'Piece $i',
            itemHash: 500 + i,
            instanceId: 'inst-$i',
            slot: const ['helmet', 'arms', 'chest', 'legs', 'class_item'][i],
          ),
      ];
      final instances = [
        for (var i = 0; i < 5; i++)
          ApplyInstanceSocketState(
            instanceId: 'inst-$i',
            itemHash: 500 + i,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {generalMod},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {generalMod},
            },
            socketDataKnown: true,
          ),
      ];
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Powerful Friends', hash: generalMod),
          ],
        ),
        manifest: manifest,
        instances: instances,
        equippedArmor: pieces,
      );
      final inserts = plan.armorMods.where((s) => s.shouldCall).toList();
      expect(inserts, hasLength(1));
      expect(inserts.single.plugItemHash, generalMod);
    });

    test('R2: socketIndex per plug kind; grenade never in super socket', () {
      const subclassHash = 100;
      const superHash = 11;
      const grenadeHash = 14;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Broodweaver',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 457473665,
                    socketIndexes: [0],
                  ),
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 309722977,
                    socketIndexes: [1, 2, 3, 4],
                  ),
                ],
                socketPlugCategoryHint: {
                  0: 'warlock.strand.supers',
                  1: 'warlock.strand.class_abilities',
                  2: 'warlock.strand.movement',
                  3: 'warlock.strand.melee',
                  4: 'warlock.strand.grenades',
                },
              )
            : null,
        plugDef: (h) {
          switch (h) {
            case superHash:
              return const ApplyManifestPlugDef(
                hash: superHash,
                name: 'Needlestorm',
                plugCategoryIdentifier: 'warlock.strand.supers',
              );
            case grenadeHash:
              return const ApplyManifestPlugDef(
                hash: grenadeHash,
                name: 'Threadling Grenade',
                plugCategoryIdentifier: 'warlock.strand.grenades',
              );
            default:
              return null;
          }
        },
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Needlestorm', hash: superHash),
            ApplyNamedPlug(name: 'Threadling Grenade', hash: grenadeHash),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {superHash, grenadeHash},
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final byKind = {
        for (final s in plan.subclassPlugs) s.kind: s,
      };
      expect(byKind[ApplyPlugKind.superAbility]!.socketIndex, 0);
      expect(byKind[ApplyPlugKind.grenade]!.socketIndex, 4);
      expect(byKind[ApplyPlugKind.grenade]!.socketIndex, isNot(0));
    });

    test('R3: unknown armor mod data → single fixed skip row', () {
      const modHash = 301;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => const ApplyManifestItemDef(
          hash: 200,
          name: 'Helmet',
          socketCategories: [
            ApplyManifestSocketCategory(
              socketCategoryHash: 590099826,
              socketIndexes: [0],
            ),
          ],
        ),
        plugDef: (h) => h == modHash
            ? const ApplyManifestPlugDef(
                hash: modHash,
                name: 'Heavy Handed',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 1,
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Heavy Handed', hash: modHash),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: 200,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 0,
            energyUsed: 0,
            ownedPlugHashes: {},
            armorModDataKnown: false,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: 200,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );
      expect(plan.armorMods, hasLength(1));
      expect(
        plan.armorMods.single.skipReason,
        kArmorModsSkippedUnavailableMessage,
      );
      expect(plan.armorMods.single.shouldCall, isFalse);
    });

    test('R4: skipped insert plans no clear', () {
      const armorHash = 200;
      const expensive = 301;
      const cheap = 302;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0, 1],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {expensive},
                  1: {cheap},
                },
              )
            : null,
        plugDef: (h) {
          switch (h) {
            case expensive:
              return const ApplyManifestPlugDef(
                hash: expensive,
                name: 'Expensive Mod',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 10,
              );
            case cheap:
              return const ApplyManifestPlugDef(
                hash: cheap,
                name: 'Cheap Mod',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 3,
              );
            default:
              return null;
          }
        },
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Expensive Mod', hash: expensive),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 5,
            energyUsed: 3,
            ownedPlugHashes: {expensive, cheap},
            armorModDataKnown: true,
            equippedPlugBySocket: {1: cheap},
            emptyPlugHashBySocket: {1: 999},
            allowedPlugHashesBySocket: {
              0: {expensive},
              1: {cheap},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );
      expect(
        plan.armorMods.any((s) => s.kind == ApplyPlugKind.armorModClear),
        isFalse,
      );
      expect(
        plan.armorMods.single.skipReason,
        notEnoughArmorEnergyMessage('Expensive Mod'),
      );
    });

    test('subclass match ignores vault (null characterId)', () {
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: 100,
          subclassName: 'Broodweaver',
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == 100
              ? const ApplyManifestItemDef(hash: 100, name: 'Broodweaver')
              : null,
          plugDef: (_) => null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'vault-sub',
            itemHash: 100,
            bucketHash: subclassBucket,
            characterId: null,
            location: 'vault',
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      expect(plan.subclassMissingReason, kApplySubclassNotOnCharacterMessage);
    });

    test('F1: reserves wanted fragment sockets before free fills', () {
      const subclassHash = 100;
      const f1 = 71;
      const f3 = 73;
      const x = 99;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Broodweaver',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 271461480,
                    socketIndexes: [7, 8, 9],
                  ),
                ],
              )
            : null,
        plugDef: (h) {
          switch (h) {
            case f1:
              return const ApplyManifestPlugDef(
                hash: f1,
                name: 'Thread of Fury',
                plugCategoryIdentifier: 'shared.strand.fragments',
              );
            case f3:
              return const ApplyManifestPlugDef(
                hash: f3,
                name: 'Thread of Winding',
                plugCategoryIdentifier: 'shared.strand.fragments',
              );
            default:
              return null;
          }
        },
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Thread of Winding', hash: f3),
            ApplyNamedPlug(name: 'Thread of Fury', hash: f1),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: {7: f1, 8: x},
            ownedPlugHashes: {f1, f3},
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final byHash = {for (final s in plan.subclassPlugs) s.plugItemHash: s};
      expect(byHash[f1]!.socketIndex, 7);
      expect(byHash[f1]!.shouldCall, isFalse);
      expect(byHash[f3]!.socketIndex, 8);
      expect(byHash[f3]!.shouldCall, isTrue);
    });

    test('F1: reserves wanted aspect sockets before free fills', () {
      const subclassHash = 100;
      const a1 = 51;
      const a2 = 52;
      const other = 59;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Broodweaver',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 2047681910,
                    socketIndexes: [5, 6],
                  ),
                ],
              )
            : null,
        plugDef: (h) {
          switch (h) {
            case a1:
              return const ApplyManifestPlugDef(
                hash: a1,
                name: "Weaver's Call",
                plugCategoryIdentifier: 'warlock.strand.aspects',
              );
            case a2:
              return const ApplyManifestPlugDef(
                hash: a2,
                name: 'Mindspun Invocation',
                plugCategoryIdentifier: 'warlock.strand.aspects',
              );
            default:
              return null;
          }
        },
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Mindspun Invocation', hash: a2),
            ApplyNamedPlug(name: "Weaver's Call", hash: a1),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: {5: a1, 6: other},
            ownedPlugHashes: {a1, a2},
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final byHash = {for (final s in plan.subclassPlugs) s.plugItemHash: s};
      expect(byHash[a1]!.socketIndex, 5);
      expect(byHash[a1]!.shouldCall, isFalse);
      expect(byHash[a2]!.socketIndex, 6);
      expect(byHash[a2]!.shouldCall, isTrue);
    });

    test('F2: Prismatic-like layout; extras beyond fragment slots skipped', () {
      const subclassHash = 900;
      // Prismatic-like: fewer fragment sockets (7..9 only), aspects at 10..11.
      const f1 = 81;
      const f2 = 82;
      const f3 = 83;
      const f4 = 84;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Prismatic',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 457473665,
                    socketIndexes: [0],
                  ),
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 309722977,
                    socketIndexes: [1, 2, 3, 4],
                  ),
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 2047681910,
                    socketIndexes: [10, 11],
                  ),
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 271461480,
                    socketIndexes: [7, 8, 9],
                  ),
                ],
                socketPlugCategoryHint: {
                  0: 'shared.supers',
                  10: 'shared.aspects',
                  11: 'shared.aspects',
                },
              )
            : null,
        plugDef: (h) => ApplyManifestPlugDef(
          hash: h,
          name: 'Frag $h',
          plugCategoryIdentifier: 'shared.fragments',
        ),
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Frag 81', hash: f1),
            ApplyNamedPlug(name: 'Frag 82', hash: f2),
            ApplyNamedPlug(name: 'Frag 83', hash: f3),
            ApplyNamedPlug(name: 'Frag 84', hash: f4),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {f1, f2, f3, f4},
            subclassPlugOwnershipKnown: true,
            unlockedSocketIndexes: {7, 8, 9},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final inserts = plan.subclassPlugs.where((s) => s.shouldCall).toList();
      final skipped =
          plan.subclassPlugs.where((s) => s.skipReason != null).toList();
      expect(inserts, hasLength(3));
      expect(inserts.map((s) => s.socketIndex).toSet(), {7, 8, 9});
      expect(skipped, hasLength(1));
      expect(skipped.single.skipReason, noFragmentSocketMessage('Frag 84'));
    });

    test('F2: unresolved subclass layout skips plugs with fixed text', () {
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: 100,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Needlestorm', hash: 11),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == 100
              ? const ApplyManifestItemDef(
                  hash: 100,
                  name: 'Broodweaver',
                  // empty categories → unresolved
                )
              : null,
          plugDef: (h) => h == 11
              ? const ApplyManifestPlugDef(
                  hash: 11,
                  name: 'Needlestorm',
                  plugCategoryIdentifier: 'warlock.strand.supers',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: 100,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {11},
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      expect(
        plan.subclassPlugs.single.skipReason,
        kApplySubclassSocketsUnavailableMessage,
      );
    });

    test('F3: empty owned set is UNKNOWN — skip with fixed text', () {
      const subclassHash = 100;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: "Weaver's Call", hash: 21),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == subclassHash
              ? const ApplyManifestItemDef(
                  hash: subclassHash,
                  name: 'Broodweaver',
                  socketCategories: [
                    ApplyManifestSocketCategory(
                      socketCategoryHash: 2047681910,
                      socketIndexes: [5],
                    ),
                  ],
                )
              : null,
          plugDef: (h) => h == 21
              ? const ApplyManifestPlugDef(
                  hash: 21,
                  name: "Weaver's Call",
                  plugCategoryIdentifier: 'warlock.strand.aspects',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {},
            subclassPlugOwnershipKnown: false,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      expect(
        plan.subclassPlugs.single.skipReason,
        notUnlockedOrUnknownPlugMessage("Weaver's Call"),
      );
      expect(plan.subclassPlugs.single.shouldCall, isFalse);
    });

    test('F4: armorModDataKnown false → single skip (host defer contract)', () {
      // Host sets armorModDataKnown false when socket/energy capture is missing.
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Heavy Handed', hash: 301),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (_) => const ApplyManifestItemDef(
            hash: 200,
            name: 'Helmet',
            socketCategories: [
              ApplyManifestSocketCategory(
                socketCategoryHash: 590099826,
                socketIndexes: [0],
              ),
            ],
          ),
          plugDef: (h) => h == 301
              ? const ApplyManifestPlugDef(
                  hash: 301,
                  name: 'Heavy Handed',
                  plugCategoryIdentifier: 'enhancements.v2_head',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: 200,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            armorModDataKnown: false,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: 200,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );
      expect(
        plan.armorMods.single.skipReason,
        kArmorModsSkippedUnavailableMessage,
      );
    });
  });

  group('applyToCharacter socket phase', () {
    test('call order: moves, EquipItems, subclass equip, plugs, mods',
        () async {
      final calls = <String>[];
      final client = createMockWriteClient(
        transferItem: (c, a) async {
          calls.add('transfer:${a.instanceId}');
        },
        equipItems: (c, a) async {
          calls.add('equipItems:${a.itemIds.join(',')}');
          return [
            for (final id in a.itemIds)
              EquipItemResultEntry(
                instanceId: id,
                equipStatus: kPlatformErrorSuccess,
              ),
          ];
        },
        equipItem: (c, a) async {
          calls.add('equipItem:${a.instanceId}');
        },
        insertSocketPlugFree: (c, a) async {
          calls.add(
            'plug:${a.itemId}:${a.socketIndex}:${a.plugItemHash}',
          );
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'vault-1',
            slot: 'helmet',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'vault-1',
            itemHash: 1,
            location: 'vault',
            bucketHash: helmetBucket,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          subclass: ApplySubclassPin(
            id: 'subclass:sub-1',
            label: 'Broodweaver',
            itemHash: 100,
            instanceId: 'sub-1',
          ),
          subclassAlreadyEquipped: false,
          subclassPlugs: [
            ApplyPlugStep(
              id: 'plug-super',
              label: 'Super: Needlestorm',
              kind: ApplyPlugKind.superAbility,
              itemInstanceId: 'sub-1',
              socketIndex: 0,
              plugItemHash: 11,
              currentPlugHash: 0,
            ),
            ApplyPlugStep(
              id: 'plug-aspect',
              label: "Aspect: Weaver's Call",
              kind: ApplyPlugKind.aspect,
              itemInstanceId: 'sub-1',
              socketIndex: 5,
              plugItemHash: 21,
              currentPlugHash: 0,
            ),
          ],
          armorMods: [
            ApplyPlugStep(
              id: 'plug-mod',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'vault-1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
            ),
          ],
        ),
      );

      expect(calls, [
        'transfer:vault-1',
        'equipItems:vault-1',
        'equipItem:sub-1',
        'plug:sub-1:0:11',
        'plug:sub-1:5:21',
        'plug:vault-1:0:301',
      ]);
      expect(
        result.items.map((i) => i.label).toList(),
        containsAll([
          'Helmet A',
          'Broodweaver',
          'Super: Needlestorm',
          "Aspect: Weaver's Call",
          'Mod: Heavy Handed',
        ]),
      );
      expect(
        result.items.where((i) => i.state == ApplyItemState.done).length,
        greaterThanOrEqualTo(5),
      );
    });

    test('no insertSocketPlugFree call when socket already has target',
        () async {
      final plugCalls = <InsertSocketPlugFreeArgs>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async => plugCalls.add(a),
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          subclassAlreadyEquipped: true,
          subclass: ApplySubclassPin(
            id: 'subclass:sub-1',
            label: 'Broodweaver',
            itemHash: 100,
            instanceId: 'sub-1',
          ),
          subclassPlugs: [
            ApplyPlugStep(
              id: 'plug-aspect',
              label: "Aspect: Weaver's Call",
              kind: ApplyPlugKind.aspect,
              itemInstanceId: 'sub-1',
              socketIndex: 5,
              plugItemHash: 21,
              currentPlugHash: 21,
            ),
          ],
        ),
      );

      expect(plugCalls, isEmpty);
      final aspect = result.items.firstWhere((i) => i.id == 'plug-aspect');
      expect(aspect.state, ApplyItemState.done);
      expect(aspect.reason, kApplyAlreadySetMessage);
    });

    test('skip reason rows make no call', () async {
      final plugCalls = <InsertSocketPlugFreeArgs>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async => plugCalls.add(a),
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: ApplySocketPlan(
          subclassPlugs: [
            ApplyPlugStep(
              id: 'plug-aspect',
              label: "Aspect: Weaver's Call",
              kind: ApplyPlugKind.aspect,
              itemInstanceId: 'sub-1',
              socketIndex: 5,
              plugItemHash: 21,
              skipReason: notUnlockedPlugMessage("Weaver's Call"),
            ),
          ],
        ),
      );

      expect(plugCalls, isEmpty);
      expect(
        result.items.firstWhere((i) => i.id == 'plug-aspect').reason,
        notUnlockedPlugMessage("Weaver's Call"),
      );
    });

    test('in-activity during plug stops remaining socket steps', () async {
      final plugCalls = <int>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          plugCalls.add(a.plugItemHash);
          if (a.plugItemHash == 11) {
            throw const BungiePlatformException(
              'in activity',
              errorCode: kDestinyCannotPerformActionAtThisLocation,
              errorStatus: 'DestinyCannotPerformActionAtThisLocation',
            );
          }
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          subclassAlreadyEquipped: true,
          subclass: ApplySubclassPin(
            id: 'subclass:sub-1',
            label: 'Broodweaver',
            itemHash: 100,
            instanceId: 'sub-1',
          ),
          subclassPlugs: [
            ApplyPlugStep(
              id: 'plug-super',
              label: 'Super: Needlestorm',
              kind: ApplyPlugKind.superAbility,
              itemInstanceId: 'sub-1',
              socketIndex: 0,
              plugItemHash: 11,
              currentPlugHash: 0,
            ),
            ApplyPlugStep(
              id: 'plug-aspect',
              label: "Aspect: Weaver's Call",
              kind: ApplyPlugKind.aspect,
              itemInstanceId: 'sub-1',
              socketIndex: 5,
              plugItemHash: 21,
              currentPlugHash: 0,
            ),
          ],
          armorMods: [
            ApplyPlugStep(
              id: 'plug-mod',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
            ),
          ],
        ),
      );

      expect(plugCalls, [11]); // aspect + mod never called
      expect(
        result.items.firstWhere((i) => i.id == 'plug-super').reason,
        kInActivityEquipMessage,
      );
      expect(
        result.items.firstWhere((i) => i.id == 'plug-aspect').reason,
        kInActivityEquipMessage,
      );
      expect(
        result.items.firstWhere((i) => i.id == 'plug-mod').reason,
        kInActivityEquipMessage,
      );
    });

    test('R4: failed insert after clear attempts restore once', () async {
      final plugCalls = <String>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          plugCalls.add('${a.itemId}:${a.socketIndex}:${a.plugItemHash}');
          if (a.plugItemHash == 301) {
            throw const BungiePlatformException(
              'raw bungie text must not surface',
              errorCode: 1665,
              errorStatus: 'DestinySocketAlreadyHasPlug',
            );
          }
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'clear-1',
              label: 'Clear mod: Old',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 1,
              plugItemHash: 999,
              currentPlugHash: 302,
            ),
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
              requiresClearStepId: 'clear-1',
              restorePlugHash: 302,
              restoreSocketIndex: 1,
              restoreItemInstanceId: 'i1',
            ),
          ],
        ),
      );

      expect(plugCalls, [
        'i1:1:999', // clear
        'i1:0:301', // insert fails
        'i1:1:302', // restore original
      ]);
      final insertRow = result.items.firstWhere((i) => i.id == 'insert-1');
      expect(insertRow.state, ApplyItemState.failed);
      expect(insertRow.reason, kApplySocketRestoredMessage);
      expect(insertRow.reason!.contains('raw bungie'), isFalse);
    });

    test('failed clear stops its matching insert', () async {
      final plugCalls = <String>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          plugCalls.add('${a.socketIndex}:${a.plugItemHash}');
          if (a.plugItemHash == 999) {
            throw const BungiePlatformException(
              'clear failed',
              errorCode: 1665,
              errorStatus: 'DestinySocketAlreadyHasPlug',
            );
          }
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'clear-1',
              label: 'Clear mod: Old',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 1,
              plugItemHash: 999,
              currentPlugHash: 302,
            ),
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
              requiresClearStepId: 'clear-1',
              restorePlugHash: 302,
              restoreSocketIndex: 1,
              restoreItemInstanceId: 'i1',
            ),
          ],
        ),
      );

      expect(plugCalls, ['1:999']); // insert never called
      expect(
        result.items.firstWhere((i) => i.id == 'clear-1').reason,
        kApplySocketClearFailedMessage,
      );
      expect(
        result.items.firstWhere((i) => i.id == 'insert-1').reason,
        kApplySocketClearFailedMessage,
      );
    });

    test('could not restore row uses fixed text', () async {
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          throw const BungiePlatformException(
            'always fails',
            errorCode: 1665,
            errorStatus: 'DestinySocketAlreadyHasPlug',
          );
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'clear-1',
              label: 'Clear mod: Old',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 1,
              plugItemHash: 999,
              currentPlugHash: 302,
            ),
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
              requiresClearStepId: 'clear-1',
              restorePlugHash: 302,
              restoreSocketIndex: 1,
              restoreItemInstanceId: 'i1',
            ),
          ],
        ),
      );

      // Clear fails → insert stopped (no restore attempt for clear failure).
      expect(
        result.items.firstWhere((i) => i.id == 'insert-1').reason,
        kApplySocketClearFailedMessage,
      );
    });

    test('restore failure after insert uses could-not-restore text', () async {
      var calls = 0;
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          calls += 1;
          // clear succeeds (1), insert fails (2), restore fails (3)
          if (calls >= 2) {
            throw const BungiePlatformException(
              'fail',
              errorCode: 1665,
              errorStatus: 'DestinySocketAlreadyHasPlug',
            );
          }
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'clear-1',
              label: 'Clear mod: Old',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 1,
              plugItemHash: 999,
              currentPlugHash: 302,
            ),
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
              requiresClearStepId: 'clear-1',
              restorePlugHash: 302,
              restoreSocketIndex: 1,
              restoreItemInstanceId: 'i1',
            ),
          ],
        ),
      );

      expect(calls, 3);
      expect(
        result.items.firstWhere((i) => i.id == 'insert-1').reason,
        kApplySocketRestoreFailedMessage,
      );
      expect(
        result.items.firstWhere((i) => i.id == 'clear-1').reason,
        kApplySocketRestoreFailedMessage,
        reason: 'clear row must be marked when restore fails',
      );
    });

    test('prebuilt plan filtered to successfully equipped instances', () async {
      final plugCalls = <String>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          plugCalls.add(a.itemId);
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
            slot: 'helmet',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlanBuilder: (equipped) {
          final prebuilt = const ApplySocketPlan(
            armorMods: [
              ApplyPlugStep(
                id: 'mod-equipped',
                label: 'Mod: On Equipped',
                kind: ApplyPlugKind.armorMod,
                itemInstanceId: 'i1',
                socketIndex: 0,
                plugItemHash: 301,
                currentPlugHash: 0,
              ),
              ApplyPlugStep(
                id: 'mod-other',
                label: 'Mod: Other Piece',
                kind: ApplyPlugKind.armorMod,
                itemInstanceId: 'other-never-equipped',
                socketIndex: 0,
                plugItemHash: 302,
                currentPlugHash: 0,
              ),
            ],
          );
          return filterApplySocketPlanToEquipped(
            prebuilt,
            equipped.map((e) => e.instanceId),
          );
        },
      );

      expect(plugCalls, ['i1']);
      expect(
        result.items.firstWhere((i) => i.id == 'mod-other').reason,
        'Item not equipped',
      );
    });

    test('runtime plug errors use fixed text, never e.toString', () async {
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          throw Exception('secret stack / raw bungie Exception.toString');
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
            ),
          ],
        ),
      );

      final row = result.items.firstWhere((i) => i.id == 'insert-1');
      expect(row.reason, kApplySocketChangeFailedMessage);
      expect(row.reason!.contains('Exception'), isFalse);
      expect(row.reason!.contains('secret'), isFalse);
    });

    test('in-activity after clear restores every clear then stops', () async {
      final plugCalls = <String>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          plugCalls.add('${a.itemId}:${a.socketIndex}:${a.plugItemHash}');
          // Clears succeed; wanted insert hits in-activity; restores succeed.
          if (a.plugItemHash == 301) {
            throw const BungiePlatformException(
              'DestinyCannotPerformActionAtThisLocation',
              errorCode: kDestinyCannotPerformActionAtThisLocation,
              errorStatus: 'DestinyCannotPerformActionAtThisLocation',
            );
          }
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'clear-1',
              label: 'Clear mod: A',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 1,
              plugItemHash: 999,
              currentPlugHash: 302,
            ),
            ApplyPlugStep(
              id: 'clear-2',
              label: 'Clear mod: B',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 2,
              plugItemHash: 998,
              currentPlugHash: 303,
            ),
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
              requiresClearStepIds: ['clear-1', 'clear-2'],
              restores: [
                ApplySocketRestore(
                  clearStepId: 'clear-1',
                  itemInstanceId: 'i1',
                  socketIndex: 1,
                  plugItemHash: 302,
                ),
                ApplySocketRestore(
                  clearStepId: 'clear-2',
                  itemInstanceId: 'i1',
                  socketIndex: 2,
                  plugItemHash: 303,
                ),
              ],
            ),
            ApplyPlugStep(
              id: 'later-mod',
              label: 'Mod: Later',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 3,
              plugItemHash: 304,
              currentPlugHash: 0,
            ),
          ],
        ),
      );

      expect(plugCalls, [
        'i1:1:999',
        'i1:2:998',
        'i1:0:301',
        'i1:1:302', // restore clear-1
        'i1:2:303', // restore clear-2
      ]);
      expect(
        result.items.firstWhere((i) => i.id == 'insert-1').reason,
        kApplySocketRestoredMessage,
      );
      expect(
        result.items.firstWhere((i) => i.id == 'later-mod').reason,
        kInActivityEquipMessage,
      );
    });

    test('failed insert restores every clear (multi-clear)', () async {
      final plugCalls = <String>[];
      final client = createMockWriteClient(
        equipItems: (c, a) async => [
          for (final id in a.itemIds)
            EquipItemResultEntry(
              instanceId: id,
              equipStatus: kPlatformErrorSuccess,
            ),
        ],
        insertSocketPlugFree: (c, a) async {
          plugCalls.add('${a.itemId}:${a.socketIndex}:${a.plugItemHash}');
          if (a.plugItemHash == 301) {
            throw const BungiePlatformException(
              'insert failed',
              errorCode: 1665,
              errorStatus: 'DestinySocketAlreadyHasPlug',
            );
          }
        },
      );

      final result = await applyToCharacter(
        writeClient: client,
        ctx: ctx,
        characterId: target,
        items: const [
          ApplyToCharacterItem(
            id: 'helmet',
            label: 'Helmet A',
            itemHash: 1,
            instanceId: 'i1',
          ),
        ],
        inventory: const [
          ApplyInventoryItem(
            instanceId: 'i1',
            itemHash: 1,
            location: 'character',
            bucketHash: helmetBucket,
            characterId: target,
          ),
        ],
        socketPlan: const ApplySocketPlan(
          armorMods: [
            ApplyPlugStep(
              id: 'clear-1',
              label: 'Clear mod: A',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 1,
              plugItemHash: 999,
              currentPlugHash: 302,
            ),
            ApplyPlugStep(
              id: 'clear-2',
              label: 'Clear mod: B',
              kind: ApplyPlugKind.armorModClear,
              itemInstanceId: 'i1',
              socketIndex: 2,
              plugItemHash: 998,
              currentPlugHash: 303,
            ),
            ApplyPlugStep(
              id: 'insert-1',
              label: 'Mod: Heavy Handed',
              kind: ApplyPlugKind.armorMod,
              itemInstanceId: 'i1',
              socketIndex: 0,
              plugItemHash: 301,
              currentPlugHash: 0,
              requiresClearStepIds: ['clear-1', 'clear-2'],
              restores: [
                ApplySocketRestore(
                  clearStepId: 'clear-1',
                  itemInstanceId: 'i1',
                  socketIndex: 1,
                  plugItemHash: 302,
                ),
                ApplySocketRestore(
                  clearStepId: 'clear-2',
                  itemInstanceId: 'i1',
                  socketIndex: 2,
                  plugItemHash: 303,
                ),
              ],
            ),
          ],
        ),
      );

      expect(plugCalls, [
        'i1:1:999',
        'i1:2:998',
        'i1:0:301',
        'i1:1:302',
        'i1:2:303',
      ]);
      expect(
        result.items.firstWhere((i) => i.id == 'insert-1').reason,
        kApplySocketRestoredMessage,
      );
    });
  });

  group('armor planning: energy budget, exotic_armor, visible skips', () {
    test('two head mods share capacity and do not reuse a socket', () {
      const armorHash = 200;
      const modA = 301;
      const modB = 302;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0, 1],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {modA, modB},
                  1: {modA, modB},
                },
              )
            : null,
        plugDef: (h) {
          if (h == modA) {
            return const ApplyManifestPlugDef(
              hash: modA,
              name: 'Mod A',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 3,
            );
          }
          if (h == modB) {
            return const ApplyManifestPlugDef(
              hash: modB,
              name: 'Mod B',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 3,
            );
          }
          return null;
        },
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Mod A', hash: modA),
            ApplyNamedPlug(name: 'Mod B', hash: modB),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 5,
            energyUsed: 0,
            ownedPlugHashes: {modA, modB},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {modA, modB},
              1: {modA, modB},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      final inserts = plan.armorMods
          .where((s) => s.kind == ApplyPlugKind.armorMod)
          .toList();
      expect(inserts.where((s) => s.shouldCall), hasLength(1));
      expect(
        inserts.where((s) => s.skipReason != null),
        hasLength(1),
        reason: 'second mod must skip — capacity 5 cannot hold 3+3',
      );
      expect(
        inserts.singleWhere((s) => s.skipReason != null).skipReason,
        notEnoughArmorEnergyMessage('Mod B'),
      );
      final sockets =
          inserts.where((s) => s.shouldCall).map((s) => s.socketIndex).toSet();
      expect(sockets, hasLength(1));
    });

    test('exotic_armor wire maps to real slot via bucket hash', () {
      const armorHash = 200;
      const headMod = 301;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Exotic Helm',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {headMod},
                },
              )
            : null,
        plugDef: (h) => h == headMod
            ? const ApplyManifestPlugDef(
                hash: headMod,
                name: 'Hands-On',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 1,
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );

      expect(
        resolveArmorSlot(wireSlot: 'exotic_armor', bucketHash: helmetBucket),
        ApplyArmorSlot.helmet,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Hands-On', hash: headMod),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {headMod},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {headMod},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'exotic',
            label: 'Exotic Helm',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'exotic_armor',
          ),
        ],
      );

      final inserts = plan.armorMods.where((s) => s.shouldCall).toList();
      expect(inserts, hasLength(1));
      expect(inserts.single.itemInstanceId, 'helm-1');
    });

    test('wanted hash that is not a mod → visible skipped row', () {
      const notAMod = 999001;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Some Aspect', hash: notAMod),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (_) => const ApplyManifestItemDef(
            hash: 200,
            name: 'Helmet',
            socketCategories: [
              ApplyManifestSocketCategory(
                socketCategoryHash: 590099826,
                socketIndexes: [0],
              ),
            ],
          ),
          plugDef: (h) => h == notAMod
              ? const ApplyManifestPlugDef(
                  hash: notAMod,
                  name: 'Some Aspect',
                  plugCategoryIdentifier: 'warlock.shared.aspects',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: 200,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {notAMod},
            armorModDataKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: 200,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      expect(plan.armorMods, hasLength(1));
      expect(
        plan.armorMods.single.skipReason,
        unresolvablePlugMessage('Some Aspect'),
      );
      expect(plan.armorMods.single.shouldCall, isFalse);
    });

    test('M1: unknown energy cost skips; never used as empty clear', () {
      const armorHash = 200;
      const wanted = 301;
      const equippedUnknown = 302;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0, 1],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {wanted},
                  1: {equippedUnknown},
                },
                emptyPlugHashBySocket: {1: 999},
              )
            : null,
        plugDef: (h) {
          if (h == wanted) {
            return const ApplyManifestPlugDef(
              hash: wanted,
              name: 'Wanted Mod',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 5,
            );
          }
          if (h == equippedUnknown) {
            return const ApplyManifestPlugDef(
              hash: equippedUnknown,
              name: 'Unknown Cost Mod',
              plugCategoryIdentifier: 'enhancements.v2_head',
              // energyCost null — must skip, never clear via inventing 0.
            );
          }
          return null;
        },
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Wanted Mod', hash: wanted),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 3,
            energyUsed: 3,
            ownedPlugHashes: {wanted, equippedUnknown},
            armorModDataKnown: true,
            equippedPlugBySocket: {1: equippedUnknown},
            emptyPlugHashBySocket: {1: 999},
            allowedPlugHashesBySocket: {
              0: {wanted},
              1: {equippedUnknown},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      expect(
        plan.armorMods.any((s) => s.kind == ApplyPlugKind.armorModClear),
        isFalse,
        reason: 'unknown-cost plug must never be cleared as empty',
      );
      expect(
        plan.armorMods.single.skipReason,
        armorEnergyCostUnknownMessage('Unknown Cost Mod'),
      );
    });

    test('M1: wanted mod with null energyCost → visible skip', () {
      const armorHash = 200;
      const wanted = 301;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Mystery Mod', hash: wanted),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (_) => const ApplyManifestItemDef(
            hash: armorHash,
            name: 'Helmet',
            socketCategories: [
              ApplyManifestSocketCategory(
                socketCategoryHash: 590099826,
                socketIndexes: [0],
              ),
            ],
          ),
          plugDef: (h) => h == wanted
              ? const ApplyManifestPlugDef(
                  hash: wanted,
                  name: 'Mystery Mod',
                  plugCategoryIdentifier: 'enhancements.v2_head',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {wanted},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {wanted},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );
      expect(
        plan.armorMods.single.skipReason,
        armorEnergyCostUnknownMessage('Mystery Mod'),
      );
    });

    test('M2: empty unlocked fragment socket gets plug; filled not overwritten',
        () {
      const subclassHash = 100;
      const fragA = 31;
      const fragB = 32;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Broodweaver',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 271461480,
                    socketIndexes: [7, 8, 9],
                  ),
                ],
              )
            : null,
        plugDef: (h) {
          if (h == fragA) {
            return const ApplyManifestPlugDef(
              hash: fragA,
              name: 'Fragment A',
              plugCategoryIdentifier: 'shared.fragments',
            );
          }
          if (h == fragB) {
            return const ApplyManifestPlugDef(
              hash: fragB,
              name: 'Fragment B',
              plugCategoryIdentifier: 'shared.fragments',
            );
          }
          return null;
        },
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Fragment A', hash: fragA),
            ApplyNamedPlug(name: 'Fragment B', hash: fragB),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: {7: fragA},
            ownedPlugHashes: {fragA, fragB},
            subclassPlugOwnershipKnown: true,
            unlockedSocketIndexes: {7, 8, 9},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );

      final inserts = plan.subclassPlugs.where((s) => s.shouldCall).toList();
      expect(inserts, hasLength(1));
      expect(inserts.single.plugItemHash, fragB);
      expect(inserts.single.socketIndex, 8);
      final noop =
          plan.subclassPlugs.firstWhere((s) => s.plugItemHash == fragA);
      expect(noop.shouldCall, isFalse);
      expect(noop.socketIndex, 7);
    });

    test('M2: all-empty unlocked fragment sockets still assign', () {
      const subclassHash = 100;
      const fragA = 31;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Fragment A', hash: fragA),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == subclassHash
              ? const ApplyManifestItemDef(
                  hash: subclassHash,
                  name: 'Broodweaver',
                  socketCategories: [
                    ApplyManifestSocketCategory(
                      socketCategoryHash: 271461480,
                      socketIndexes: [7, 8, 9],
                    ),
                  ],
                )
              : null,
          plugDef: (h) => h == fragA
              ? const ApplyManifestPlugDef(
                  hash: fragA,
                  name: 'Fragment A',
                  plugCategoryIdentifier: 'shared.fragments',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: {},
            ownedPlugHashes: {fragA},
            subclassPlugOwnershipKnown: true,
            unlockedSocketIndexes: {7, 8, 9},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final insert = plan.subclassPlugs.singleWhere((s) => s.shouldCall);
      expect(insert.socketIndex, 7);
    });

    test('two mods both fit on one piece → different sockets', () {
      const armorHash = 200;
      const modA = 301;
      const modB = 302;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0, 1],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {modA, modB},
                  1: {modA, modB},
                },
              )
            : null,
        plugDef: (h) {
          if (h == modA) {
            return const ApplyManifestPlugDef(
              hash: modA,
              name: 'Mod A',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 2,
            );
          }
          if (h == modB) {
            return const ApplyManifestPlugDef(
              hash: modB,
              name: 'Mod B',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 2,
            );
          }
          return null;
        },
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Mod A', hash: modA),
            ApplyNamedPlug(name: 'Mod B', hash: modB),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 0,
            ownedPlugHashes: {modA, modB},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {modA, modB},
              1: {modA, modB},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      final inserts = plan.armorMods.where((s) => s.shouldCall).toList();
      expect(inserts, hasLength(2));
      expect(
        inserts.map((s) => s.socketIndex).toSet(),
        {0, 1},
      );
    });

    test('socketDataKnown defaults to false', () {
      const state = ApplyInstanceSocketState(
        instanceId: 'x',
        itemHash: 1,
        bucketHash: subclassBucket,
      );
      expect(state.socketDataKnown, isFalse);
    });

    test('plug-set-only subclass socket accepts unlocked aspect', () {
      const subclassHash = 2849050827; // Voidwalker-shaped fixture
      const currentAspect = 20;
      const wantedAspect = 21;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Voidwalker',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 2047681910,
                    socketIndexes: [5, 6],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  5: {currentAspect, wantedAspect},
                  6: {currentAspect, wantedAspect},
                },
              )
            : null,
        plugDef: (h) => ApplyManifestPlugDef(
          hash: h,
          name: h == wantedAspect ? "Feed the Void" : 'Other Aspect',
          plugCategoryIdentifier: 'warlock.void.aspects',
        ),
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: "Feed the Void", hash: wantedAspect),
          ],
        ),
        manifest: manifest,
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: const {5: currentAspect},
            ownedPlugHashes: const {wantedAspect, currentAspect},
            // Live allowed = plug-set ∩ unlocked (empty 310 collapsed before).
            allowedPlugHashesBySocket: buildApplyAllowedPlugHashesBySocket(
              manifestPlugSetBySocket: const {
                5: {currentAspect, wantedAspect},
                6: {currentAspect, wantedAspect},
              },
              liveReusableBySocket: const {},
              equippedBySocket: const {5: currentAspect},
              unlockedPlugHashes: const {wantedAspect, currentAspect},
            ),
            subclassPlugOwnershipKnown: true,
            unlockedSocketIndexes: const {5, 6},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final aspectStep = plan.subclassPlugs.single;
      expect(aspectStep.skipReason, isNull);
      expect(aspectStep.shouldCall, isTrue);
      expect(aspectStep.plugItemHash, wantedAspect);
      expect(aspectStep.socketIndex, 5);
    });

    test('plug-set-only armor mod socket accepts unlocked mod', () {
      const armorHash = 400;
      const currentMod = 500;
      const wantedMod = 501;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0, 1, 2, 3],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {currentMod, wantedMod},
                },
                emptyPlugHashBySocket: {0: 1},
              )
            : null,
        plugDef: (h) {
          if (h == wantedMod || h == currentMod) {
            return ApplyManifestPlugDef(
              hash: h,
              name: h == wantedMod ? 'Heavy Handed' : 'Other',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 1,
            );
          }
          if (h == 1) {
            return const ApplyManifestPlugDef(
              hash: 1,
              name: 'Empty',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: 0,
            );
          }
          return null;
        },
        resolveUniquePlugHashByName: (_) => null,
      );
      final allowed = buildApplyAllowedPlugHashesBySocket(
        manifestPlugSetBySocket: const {
          0: {currentMod, wantedMod},
        },
        liveReusableBySocket: const {},
        equippedBySocket: const {0: currentMod},
        unlockedPlugHashes: const {wantedMod, currentMod},
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Heavy Handed', hash: wantedMod),
          ],
        ),
        manifest: manifest,
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: const {0: currentMod},
            ownedPlugHashes: const {wantedMod, currentMod},
            allowedPlugHashesBySocket: allowed,
            energyCapacity: 10,
            energyUsed: 1,
            emptyPlugHashBySocket: const {0: 1},
            armorModDataKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );
      final inserts = plan.armorMods.where((s) => s.shouldCall).toList();
      expect(inserts, isNotEmpty);
      expect(
        inserts.any((s) => s.plugItemHash == wantedMod && s.skipReason == null),
        isTrue,
      );
    });

    test('element-variant pick prefers unlocked sibling', () {
      const subclassHash = 100;
      const voidRift = 12;
      const solarRift = 13;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Voidwalker',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 309722977,
                    socketIndexes: [1, 2, 3, 4],
                  ),
                ],
                socketPlugCategoryHint: {
                  1: 'warlock.void.class_abilities',
                },
                allowedPlugHashesBySocket: {
                  1: {voidRift, solarRift},
                },
              )
            : null,
        plugDef: (h) => ApplyManifestPlugDef(
          hash: h,
          name: 'Empowering Rift',
          plugCategoryIdentifier: h == voidRift
              ? 'warlock.void.class_abilities'
              : 'warlock.solar.class_abilities',
        ),
        resolveUniquePlugHashByName: (_) => null,
        resolvePlugHashesByName: (name) {
          if (name.trim().toLowerCase() == 'empowering rift') {
            return const [voidRift, solarRift];
          }
          return const [];
        },
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            // Wrong-element hash in the loadout; ownership picks Void.
            ApplyNamedPlug(name: 'Empowering Rift', hash: solarRift),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            equippedPlugBySocket: {1: 99},
            ownedPlugHashes: {voidRift}, // only Void unlocked
            allowedPlugHashesBySocket: {
              1: {voidRift},
            },
            subclassPlugOwnershipKnown: true,
            unlockedSocketIndexes: {1},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final riftStep = plan.subclassPlugs.single;
      expect(riftStep.skipReason, isNull);
      expect(riftStep.plugItemHash, voidRift);
      expect(riftStep.shouldCall, isTrue);
    });

    test('fragments planned from target aspect capacity beyond live unlock',
        () {
      const subclassHash = 100;
      const aspectA = 21;
      const aspectB = 22;
      const f1 = 31;
      const f2 = 32;
      const f3 = 33;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == subclassHash
            ? const ApplyManifestItemDef(
                hash: subclassHash,
                name: 'Voidwalker',
                socketCategories: [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 2047681910,
                    socketIndexes: [5, 6],
                  ),
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 271461480,
                    socketIndexes: [7, 8, 9],
                  ),
                ],
              )
            : null,
        plugDef: (h) {
          switch (h) {
            case aspectA:
              return const ApplyManifestPlugDef(
                hash: aspectA,
                name: 'Aspect A',
                plugCategoryIdentifier: 'warlock.void.aspects',
                fragmentCapacity: 2,
              );
            case aspectB:
              return const ApplyManifestPlugDef(
                hash: aspectB,
                name: 'Aspect B',
                plugCategoryIdentifier: 'warlock.void.aspects',
                fragmentCapacity: 1,
              );
            default:
              return ApplyManifestPlugDef(
                hash: h,
                name: 'Frag $h',
                plugCategoryIdentifier: 'shared.fragments',
              );
          }
        },
        resolveUniquePlugHashByName: (_) => null,
      );
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          subclassHash: subclassHash,
          subclassPlugs: [
            ApplyNamedPlug(name: 'Aspect A', hash: aspectA),
            ApplyNamedPlug(name: 'Aspect B', hash: aspectB),
            ApplyNamedPlug(name: 'Frag 31', hash: f1),
            ApplyNamedPlug(name: 'Frag 32', hash: f2),
            ApplyNamedPlug(name: 'Frag 33', hash: f3),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'sub-1',
            itemHash: subclassHash,
            bucketHash: subclassBucket,
            characterId: target,
            location: 'equipped',
            // Pre-Apply: only one fragment socket unlocked until aspects land.
            unlockedSocketIndexes: {5, 6, 7},
            ownedPlugHashes: {aspectA, aspectB, f1, f2, f3},
            subclassPlugOwnershipKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [],
      );
      final fragments = plan.subclassPlugs
          .where((s) => s.kind == ApplyPlugKind.fragment)
          .toList();
      final inserts = fragments.where((s) => s.shouldCall).toList();
      final skipped =
          fragments.where((s) => s.skipReason != null).toList();
      // Capacity 2+1=3 → all three fragments plan (not cut at live unlock=1).
      expect(inserts, hasLength(3));
      expect(inserts.map((s) => s.socketIndex).toSet(), {7, 8, 9});
      expect(skipped, isEmpty);
    });

    test('tuning mod resolves and routes via allow-list to tuning socket', () {
      const armorHash = 500;
      const tuningHash = 1510949672;
      const chestBucket = 14239492;
      final allowed = buildApplyAllowedPlugHashesBySocket(
        manifestPlugSetBySocket: const {
          11: {tuningHash},
        },
        liveReusableBySocket: const {},
        equippedBySocket: const {},
        unlockedPlugHashes: const {tuningHash},
      );
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? ApplyManifestItemDef(
                hash: armorHash,
                name: 'Tier 5 Robes',
                socketPlugCategoryHint: const {
                  11: 'core.gear_systems.armor_tiering.plugs.tuning.mods',
                },
                allowedPlugHashesBySocket: allowed,
              )
            : null,
        plugDef: (h) => h == tuningHash
            ? const ApplyManifestPlugDef(
                hash: tuningHash,
                name: '+Class / -Melee',
                plugCategoryIdentifier:
                    'core.gear_systems.armor_tiering.plugs.tuning.mods',
              )
            : null,
        resolveUniquePlugHashByName: (n) =>
            n == '+Class / -Melee' ? tuningHash : null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: '+Class / -Melee', hash: tuningHash),
          ],
        ),
        manifest: manifest,
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'chest-1',
            itemHash: armorHash,
            bucketHash: chestBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: const {tuningHash},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: allowed,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'chest',
            label: 'Robes',
            itemHash: armorHash,
            instanceId: 'chest-1',
            slot: 'chest',
          ),
        ],
      );

      final step = plan.armorMods.single;
      expect(step.socketIndex, 11);
      expect(step.plugItemHash, tuningHash);
      expect(
        step.label,
        'Tuning: +Class / -Melee → Chest (Robes)',
      );
      expect(step.shouldCall, isTrue);
    });

    test('tuning mod skips with Tier 5 reason when no tuning socket', () {
      const armorHash = 501;
      const tuningHash = 1510949673;
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? const ApplyManifestItemDef(
                hash: armorHash,
                name: 'Legendary Helmet',
                socketPlugCategoryHint: {
                  0: 'enhancements.v2_head',
                },
              )
            : null,
        plugDef: (h) => h == tuningHash
            ? const ApplyManifestPlugDef(
                hash: tuningHash,
                name: '+Grenade / -Melee',
                plugCategoryIdentifier:
                    'core.gear_systems.armor_tiering.plugs.tuning.mods',
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: '+Grenade / -Melee', hash: tuningHash),
          ],
        ),
        manifest: manifest,
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {tuningHash},
            armorModDataKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      expect(plan.armorMods.single.skipReason, noTuningSocketMessage());
      expect(plan.armorMods.single.plugItemHash, tuningHash);
      expect(plan.armorMods.single.label, 'Tuning: +Grenade / -Melee');
    });

    test('ornament routes to matching armor slot by name', () {
      const chestHash = 600;
      const legsHash = 601;
      const ornamentHash = 700;
      const chestBucket = 14239492;
      const legsBucket = 20886954;
      final chestAllowed = buildApplyAllowedPlugHashesBySocket(
        manifestPlugSetBySocket: const {
          10: {ornamentHash},
        },
        liveReusableBySocket: const {},
        equippedBySocket: const {},
        unlockedPlugHashes: const {ornamentHash},
      );
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) {
          if (h == chestHash) {
            return ApplyManifestItemDef(
              hash: chestHash,
              name: 'Robes',
              socketPlugCategoryHint: const {
                10: 'armor_skins_warlock_chest',
              },
              allowedPlugHashesBySocket: chestAllowed,
            );
          }
          if (h == legsHash) {
            return const ApplyManifestItemDef(
              hash: legsHash,
              name: 'Boots',
              socketPlugCategoryHint: {
                10: 'armor_skins_warlock_legs',
              },
            );
          }
          return null;
        },
        plugDef: (h) => h == ornamentHash
            ? const ApplyManifestPlugDef(
                hash: ornamentHash,
                name: 'Formal Shadow Robes',
                plugCategoryIdentifier: 'armor_skins_warlock_chest',
              )
            : null,
        resolveUniquePlugHashByName: (n) =>
            n == 'Formal Shadow Robes' ? ornamentHash : null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Formal Shadow Robes', hash: ornamentHash),
          ],
        ),
        manifest: manifest,
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'chest-1',
            itemHash: chestHash,
            bucketHash: chestBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: const {ornamentHash},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: chestAllowed,
            socketDataKnown: true,
          ),
          const ApplyInstanceSocketState(
            instanceId: 'legs-1',
            itemHash: legsHash,
            bucketHash: legsBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {ornamentHash},
            armorModDataKnown: true,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'chest',
            label: 'Robes',
            itemHash: chestHash,
            instanceId: 'chest-1',
            slot: 'chest',
          ),
          ApplyArmorPin(
            id: 'legs',
            label: 'Boots',
            itemHash: legsHash,
            instanceId: 'legs-1',
            slot: 'legs',
          ),
        ],
      );

      final step = plan.armorMods.single;
      expect(step.itemInstanceId, 'chest-1');
      expect(step.socketIndex, 10);
      expect(step.plugItemHash, ornamentHash);
      expect(
        step.label,
        'Ornament: Formal Shadow Robes → Chest (Robes)',
      );
    });

    test('shader applies to a piece and names the target', () {
      const armorHash = 800;
      const shaderHash = 900;
      final allowed = buildApplyAllowedPlugHashesBySocket(
        manifestPlugSetBySocket: const {
          4: {shaderHash},
        },
        liveReusableBySocket: const {},
        equippedBySocket: const {},
        unlockedPlugHashes: const {shaderHash},
      );
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketPlugCategoryHint: const {
                  4: 'shader',
                },
                allowedPlugHashesBySocket: allowed,
              )
            : null,
        plugDef: (h) => h == shaderHash
            ? const ApplyManifestPlugDef(
                hash: shaderHash,
                name: 'Cruelty Song',
                plugCategoryIdentifier: 'shader',
              )
            : null,
        resolveUniquePlugHashByName: (n) =>
            n == 'Cruelty Song' ? shaderHash : null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Cruelty Song', hash: shaderHash),
          ],
        ),
        manifest: manifest,
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: const {shaderHash},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: allowed,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );

      final step = plan.armorMods.single;
      expect(step.socketIndex, 4);
      expect(step.plugItemHash, shaderHash);
      expect(step.label, 'Shader: Cruelty Song → Helmet (Helmet)');
    });

    test('locked cosmetic reports Not unlocked when not in owned or allow', () {
      // Plug is on the socket allow list's *definition* set for routing, but
      // the live allow list (310 ∩ 104/105) does not include it — refuse.
      const armorHash = 801;
      const shaderHash = 901;
      const otherOwned = 999;
      final routingAllow = <int, Set<int>>{
        4: {shaderHash},
      };
      final liveAllow = <int, Set<int>>{
        4: {otherOwned},
      };
      final manifest = ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketPlugCategoryHint: const {
                  4: 'shader',
                },
                allowedPlugHashesBySocket: routingAllow,
              )
            : null,
        plugDef: (h) => h == shaderHash
            ? const ApplyManifestPlugDef(
                hash: shaderHash,
                name: 'Cruelty Song',
                plugCategoryIdentifier: 'shader',
              )
            : null,
        resolveUniquePlugHashByName: (_) => null,
      );

      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Cruelty Song', hash: shaderHash),
          ],
        ),
        manifest: manifest,
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'helm-locked',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: const {otherOwned},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: liveAllow,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Warlock Helm',
            itemHash: armorHash,
            instanceId: 'helm-locked',
            slot: 'helmet',
          ),
        ],
      );

      expect(
        plan.armorMods.single.skipReason,
        notUnlockedPlugMessage('Cruelty Song'),
      );
      expect(
        plan.armorMods.single.label,
        'Shader: Cruelty Song → Helmet (Warlock Helm)',
      );
      expect(plan.armorMods.single.itemInstanceId, 'helm-locked');
      expect(plan.armorMods.single.shouldCall, isFalse);
    });

    test(
      'empty owned + empty live allow fails closed Not unlocked for ornament',
      () {
        // Def allow routes the socket; live allow + owned are empty → refuse.
        const armorHash = 802;
        const ornamentHash = 902;
        final plan = planApplySockets(
          characterId: target,
          build: const ApplyBuildSocketInputs(
            armorMods: [
              ApplyNamedPlug(name: 'Electro-Brass', hash: ornamentHash),
            ],
          ),
          manifest: ApplySocketManifestLookup(
            itemDef: (h) => h == armorHash
                ? const ApplyManifestItemDef(
                    hash: armorHash,
                    name: 'Gauntlets',
                    socketPlugCategoryHint: {
                      10: 'armor_skins_warlock_arms',
                    },
                    allowedPlugHashesBySocket: {
                      10: {ornamentHash},
                    },
                  )
                : null,
            plugDef: (h) => h == ornamentHash
                ? const ApplyManifestPlugDef(
                    hash: ornamentHash,
                    name: 'Electro-Brass',
                    plugCategoryIdentifier: 'armor_skins_warlock_arms',
                  )
                : null,
            resolveUniquePlugHashByName: (_) => null,
          ),
          instances: const [
            ApplyInstanceSocketState(
              instanceId: 'arms-unknown-own',
              itemHash: armorHash,
              bucketHash: 3551918588,
              characterId: target,
              location: 'equipped',
              ownedPlugHashes: {},
              armorModDataKnown: true,
              allowedPlugHashesBySocket: {},
              socketDataKnown: true,
            ),
          ],
          equippedArmor: const [
            ApplyArmorPin(
              id: 'arms',
              label: 'Briarbinds',
              itemHash: armorHash,
              instanceId: 'arms-unknown-own',
              slot: 'arms',
            ),
          ],
        );
        final emptyOwnStep = plan.armorMods.single;
        expect(emptyOwnStep.shouldCall, isFalse);
        expect(emptyOwnStep.plugItemHash, ornamentHash);
        expect(
          emptyOwnStep.skipReason,
          notUnlockedPlugMessage('Electro-Brass'),
        );
        expect(emptyOwnStep.itemInstanceId, 'arms-unknown-own');
      },
    );

    test('null/empty allow list rejects category-hint socket (Does not fit)', () {
      const armorHash = 803;
      const shaderHash = 903;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Hint Only Shader', hash: shaderHash),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == armorHash
              ? const ApplyManifestItemDef(
                  hash: armorHash,
                  name: 'Helmet',
                  socketPlugCategoryHint: {
                    4: 'shader',
                  },
                  // No allowedPlugHashesBySocket — category hint alone must not win.
                )
              : null,
          plugDef: (h) => h == shaderHash
              ? const ApplyManifestPlugDef(
                  hash: shaderHash,
                  name: 'Hint Only Shader',
                  plugCategoryIdentifier: 'shader',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-hint',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: {shaderHash},
            armorModDataKnown: true,
            // Empty live allow list — fail closed.
            allowedPlugHashesBySocket: {},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-hint',
            slot: 'helmet',
          ),
        ],
      );
      final hintStep = plan.armorMods.single;
      expect(
        hintStep.skipReason,
        doesNotFitPlugMessage('Hint Only Shader'),
      );
      expect(hintStep.shouldCall, isFalse);
      expect(hintStep.plugItemHash, shaderHash);
      expect(hintStep.label, contains('Hint Only Shader'));
    });
  });

  group('armor energy: capacity, cost, replace frees, soft-proceed', () {
    ApplySocketManifestLookup _helmManifest({
      required int armorHash,
      required int wanted,
      required int current,
      required int wantedCost,
      required int currentCost,
    }) {
      return ApplySocketManifestLookup(
        itemDef: (h) => h == armorHash
            ? ApplyManifestItemDef(
                hash: armorHash,
                name: 'Helmet',
                socketCategories: const [
                  ApplyManifestSocketCategory(
                    socketCategoryHash: 590099826,
                    socketIndexes: [0],
                  ),
                ],
                allowedPlugHashesBySocket: {
                  0: {wanted, current},
                },
              )
            : null,
        plugDef: (h) {
          if (h == wanted) {
            return ApplyManifestPlugDef(
              hash: wanted,
              name: 'Wanted Mod',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: wantedCost,
            );
          }
          if (h == current) {
            return ApplyManifestPlugDef(
              hash: current,
              name: 'Current Mod',
              plugCategoryIdentifier: 'enhancements.v2_head',
              energyCost: currentCost,
            );
          }
          return null;
        },
        resolveUniquePlugHashByName: (_) => null,
      );
    }

    test('capacity + usage gate: insert passes when projected fits', () {
      const armorHash = 200;
      const wanted = 301;
      const current = 302;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [ApplyNamedPlug(name: 'Wanted Mod', hash: wanted)],
        ),
        manifest: _helmManifest(
          armorHash: armorHash,
          wanted: wanted,
          current: current,
          wantedCost: 3,
          currentCost: 2,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-1',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 8,
            ownedPlugHashes: {wanted, current},
            armorModDataKnown: true,
            equippedPlugBySocket: {0: current},
            allowedPlugHashesBySocket: {
              0: {wanted, current},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-1',
            slot: 'helmet',
          ),
        ],
      );
      // 8 - 2 + 3 = 9 ≤ 10 → pass
      final fitStep = plan.armorMods.single;
      expect(fitStep.shouldCall, isTrue);
      expect(fitStep.skipReason, isNull);
      expect(fitStep.plugItemHash, wanted);
      expect(fitStep.currentPlugHash, current);
      expect(fitStep.itemInstanceId, 'helm-1');
      expect(fitStep.socketIndex, 0);
    });

    test('capacity + usage gate: insert fails when projected exceeds', () {
      const armorHash = 200;
      const wanted = 311;
      const current = 312;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [ApplyNamedPlug(name: 'Wanted Mod', hash: wanted)],
        ),
        manifest: _helmManifest(
          armorHash: armorHash,
          wanted: wanted,
          current: current,
          wantedCost: 5,
          currentCost: 1,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-cap',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 9,
            ownedPlugHashes: {wanted, current},
            armorModDataKnown: true,
            equippedPlugBySocket: {0: current},
            allowedPlugHashesBySocket: {
              0: {wanted, current},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-cap',
            slot: 'helmet',
          ),
        ],
      );
      // 9 - 1 + 5 = 13 > 10 → fail
      final overStep = plan.armorMods.single;
      expect(
        overStep.skipReason,
        notEnoughArmorEnergyMessage('Wanted Mod'),
      );
      expect(overStep.shouldCall, isFalse);
      expect(overStep.itemInstanceId, 'helm-cap');
    });

    test('replacing an existing plug frees its cost for the new plug', () {
      const armorHash = 200;
      const wanted = 321;
      const current = 322;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [ApplyNamedPlug(name: 'Wanted Mod', hash: wanted)],
        ),
        manifest: _helmManifest(
          armorHash: armorHash,
          wanted: wanted,
          current: current,
          wantedCost: 4,
          currentCost: 4,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-free',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 10,
            ownedPlugHashes: {wanted, current},
            armorModDataKnown: true,
            equippedPlugBySocket: {0: current},
            allowedPlugHashesBySocket: {
              0: {wanted, current},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-free',
            slot: 'helmet',
          ),
        ],
      );
      // Without freeing current: 10 + 4 = 14 would fail. With free: 10 - 4 + 4 = 10.
      final freeStep = plan.armorMods.single;
      expect(freeStep.shouldCall, isTrue, reason: 'replace must free current cost');
      expect(freeStep.currentPlugHash, current);
      expect(freeStep.plugItemHash, wanted);
      expect(freeStep.skipReason, isNull);
      expect(freeStep.itemInstanceId, 'helm-free');
    });

    test('null capacity soft-proceeds — Bungie InsertSocketPlugFree judges', () {
      const armorHash = 200;
      const wanted = 331;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [ApplyNamedPlug(name: 'Wanted Mod', hash: wanted)],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (_) => const ApplyManifestItemDef(
            hash: armorHash,
            name: 'Helmet',
            socketCategories: [
              ApplyManifestSocketCategory(
                socketCategoryHash: 590099826,
                socketIndexes: [0],
              ),
            ],
            allowedPlugHashesBySocket: {
              0: {wanted},
            },
          ),
          plugDef: (h) => h == wanted
              ? const ApplyManifestPlugDef(
                  hash: wanted,
                  name: 'Wanted Mod',
                  plugCategoryIdentifier: 'enhancements.v2_head',
                  energyCost: 5,
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-soft',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            // capacity + used null → no local energy gate
            ownedPlugHashes: {wanted},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {wanted},
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-soft',
            slot: 'helmet',
          ),
        ],
      );
      final softStep = plan.armorMods.single;
      expect(softStep.shouldCall, isTrue);
      expect(softStep.skipReason, isNull);
      expect(softStep.itemInstanceId, 'helm-soft');
      expect(softStep.plugItemHash, wanted);
      expect(
        softStep.skipReason,
        isNot(startsWith(kApplyPlugEnergyCostUnknownPrefix)),
      );
      expect(
        softStep.skipReason,
        isNot(startsWith(kApplyPlugNotEnoughEnergyPrefix)),
      );
    });

    // Restores the F4 pin: when capacity/usage are unknown, do not invent
    // clears even if another known-cost mod is equipped and the wanted plug
    // would exceed any real budget — soft-proceed with one insert only.
    test('null capacity: no clears; one insert despite over-budget equipped', () {
      const armorHash = 200;
      const wanted = 341;
      const equipped = 342;
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [ApplyNamedPlug(name: 'Wanted Mod', hash: wanted)],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (_) => const ApplyManifestItemDef(
            hash: armorHash,
            name: 'Helmet',
            socketCategories: [
              ApplyManifestSocketCategory(
                socketCategoryHash: 590099826,
                socketIndexes: [0, 1],
              ),
            ],
            allowedPlugHashesBySocket: {
              0: {wanted},
              1: {equipped},
            },
            emptyPlugHashBySocket: {1: 999},
          ),
          plugDef: (h) {
            if (h == wanted) {
              return const ApplyManifestPlugDef(
                hash: wanted,
                name: 'Wanted Mod',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 10,
              );
            }
            if (h == equipped) {
              return const ApplyManifestPlugDef(
                hash: equipped,
                name: 'Equipped Costly',
                plugCategoryIdentifier: 'enhancements.v2_head',
                energyCost: 5,
              );
            }
            return null;
          },
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'helm-f4',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            // capacity + used null — soft-proceed; never clear for energy
            ownedPlugHashes: {wanted, equipped},
            armorModDataKnown: true,
            equippedPlugBySocket: {1: equipped},
            allowedPlugHashesBySocket: {
              0: {wanted},
              1: {equipped},
            },
            emptyPlugHashBySocket: {1: 999},
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: 'Helmet',
            itemHash: armorHash,
            instanceId: 'helm-f4',
            slot: 'helmet',
          ),
        ],
      );
      final clears = plan.armorMods
          .where((s) => s.kind == ApplyPlugKind.armorModClear)
          .toList();
      final inserts = plan.armorMods
          .where((s) => s.kind == ApplyPlugKind.armorMod && s.shouldCall)
          .toList();
      expect(clears, isEmpty, reason: 'null capacity must not invent clears');
      expect(inserts, hasLength(1));
      expect(inserts.single.plugItemHash, wanted);
      expect(inserts.single.itemInstanceId, 'helm-f4');
      expect(inserts.single.skipReason, isNull);
      expect(inserts.single.socketIndex, 0);
    });
  });

  group('Apply bugs: empty energy / shader dedupe / ownership sources', () {
    test(
      'Empty Mod Socket outgoing (null energyCost) is cost 0 — insert plans',
      () {
        const armorHash = 2100;
        const emptySocket = 481675395; // Empty Mod Socket-style
        const wanted = 2101;
        const legsBucket = 20886954;
        final plan = planApplySockets(
          characterId: target,
          build: const ApplyBuildSocketInputs(
            armorMods: [
              ApplyNamedPlug(name: 'Innervation', hash: wanted),
            ],
          ),
          manifest: ApplySocketManifestLookup(
            itemDef: (h) => h == armorHash
                ? const ApplyManifestItemDef(
                    hash: armorHash,
                    name: 'Boots',
                    socketCategories: [
                      ApplyManifestSocketCategory(
                        socketCategoryHash: 590099826,
                        socketIndexes: [0],
                      ),
                    ],
                    allowedPlugHashesBySocket: {
                      0: {wanted, emptySocket},
                    },
                    emptyPlugHashBySocket: {0: emptySocket},
                  )
                : null,
            plugDef: (h) {
              if (h == wanted) {
                return const ApplyManifestPlugDef(
                  hash: wanted,
                  name: 'Innervation',
                  plugCategoryIdentifier: 'enhancements.v2_legs',
                  energyCost: 1,
                );
              }
              if (h == emptySocket) {
                // Real Empty Mod Socket style: no energyCost on the def.
                return const ApplyManifestPlugDef(
                  hash: emptySocket,
                  name: 'Empty Mod Socket',
                  plugCategoryIdentifier: 'enhancements.multiperk',
                );
              }
              return null;
            },
            resolveUniquePlugHashByName: (_) => null,
          ),
          instances: const [
            ApplyInstanceSocketState(
              instanceId: 'legs-empty',
              itemHash: armorHash,
              bucketHash: legsBucket,
              characterId: target,
              location: 'equipped',
              energyCapacity: 10,
              energyUsed: 0,
              ownedPlugHashes: {wanted, emptySocket},
              armorModDataKnown: true,
              equippedPlugBySocket: {0: emptySocket},
              emptyPlugHashBySocket: {0: emptySocket},
              allowedPlugHashesBySocket: {
                0: {wanted, emptySocket},
              },
              socketDataKnown: true,
            ),
          ],
          equippedArmor: const [
            ApplyArmorPin(
              id: 'legs',
              label: 'Boots',
              itemHash: armorHash,
              instanceId: 'legs-empty',
              slot: 'legs',
            ),
          ],
        );
        final emptyEnergyStep = plan.armorMods.single;
        expect(emptyEnergyStep.shouldCall, isTrue);
        expect(emptyEnergyStep.skipReason, isNull);
        expect(emptyEnergyStep.plugItemHash, wanted);
        expect(emptyEnergyStep.currentPlugHash, emptySocket);
        expect(emptyEnergyStep.itemInstanceId, 'legs-empty');
        expect(
          plan.armorMods.any(
            (s) =>
                s.skipReason ==
                armorEnergyCostUnknownMessage('Empty Mod Socket'),
          ),
          isFalse,
        );
      },
    );

    test(
      'one shader across 5 pieces with 4 ornaments → exactly 5 shader steps',
      () {
        const shaderHash = 2900;
        const ornamentBase = 2910;
        const helmetH = 2800;
        const armsH = 2801;
        const chestH = 2802;
        const legsH = 2803;
        const classH = 2804;
        const armsBucket = 3551918588;
        const chestBucket = 14239492;
        const legsBucket = 20886954;
        const classBucket = 1585787867;
        final pieceHashes = [helmetH, armsH, chestH, legsH, classH];
        final buckets = [
          helmetBucket,
          armsBucket,
          chestBucket,
          legsBucket,
          classBucket,
        ];
        final slots = ['helmet', 'arms', 'chest', 'legs', 'classItem'];
        final ornamentCats = [
          'armor_skins_warlock_head',
          'armor_skins_warlock_arms',
          'armor_skins_warlock_chest',
          'armor_skins_warlock_legs',
        ];
        ApplyManifestItemDef pieceDef(int hash, int i) {
          final allowed = <int, Set<int>>{
            4: {shaderHash},
            if (i < 4) 10: {ornamentBase + i},
          };
          return ApplyManifestItemDef(
            hash: hash,
            name: 'Piece $i',
            socketPlugCategoryHint: {
              4: 'shader',
              if (i < 4) 10: ornamentCats[i],
            },
            allowedPlugHashesBySocket: allowed,
          );
        }

        final manifest = ApplySocketManifestLookup(
          itemDef: (h) {
            final i = pieceHashes.indexOf(h);
            return i >= 0 ? pieceDef(h, i) : null;
          },
          plugDef: (h) {
            if (h == shaderHash) {
              return const ApplyManifestPlugDef(
                hash: shaderHash,
                name: 'Cruelty Song',
                plugCategoryIdentifier: 'shader',
              );
            }
            for (var i = 0; i < 4; i++) {
              if (h == ornamentBase + i) {
                return ApplyManifestPlugDef(
                  hash: ornamentBase + i,
                  name: 'Formal Shadow $i',
                  plugCategoryIdentifier: ornamentCats[i],
                );
              }
            }
            return null;
          },
          resolveUniquePlugHashByName: (_) => null,
        );

        // DIM-style duplicate shader rows + 4 ornaments.
        final armorMods = <ApplyNamedPlug>[
          for (var r = 0; r < 5; r++)
            const ApplyNamedPlug(name: 'Cruelty Song', hash: shaderHash),
          for (var i = 0; i < 4; i++)
            ApplyNamedPlug(
              name: 'Formal Shadow $i',
              hash: ornamentBase + i,
            ),
        ];

        final instances = [
          for (var i = 0; i < 5; i++)
            ApplyInstanceSocketState(
              instanceId: 'piece-$i',
              itemHash: pieceHashes[i],
              bucketHash: buckets[i],
              characterId: target,
              location: 'equipped',
              ownedPlugHashes: {
                shaderHash,
                if (i < 4) ornamentBase + i,
              },
              armorModDataKnown: true,
              allowedPlugHashesBySocket: {
                4: {shaderHash},
                if (i < 4) 10: {ornamentBase + i},
              },
              socketDataKnown: true,
            ),
        ];
        final equipped = [
          for (var i = 0; i < 5; i++)
            ApplyArmorPin(
              id: slots[i],
              label: 'Piece $i',
              itemHash: pieceHashes[i],
              instanceId: 'piece-$i',
              slot: slots[i],
            ),
        ];

        final plan = planApplySockets(
          characterId: target,
          build: ApplyBuildSocketInputs(armorMods: armorMods),
          manifest: manifest,
          instances: instances,
          equippedArmor: equipped,
        );

        final shaderSteps = plan.armorMods
            .where((s) => s.plugItemHash == shaderHash)
            .toList();
        expect(shaderSteps, hasLength(5));
        expect(
          shaderSteps.every((s) => s.skipReason == null),
          isTrue,
          reason: 'no Does not fit on deduped shader steps',
        );
        expect(
          shaderSteps.map((s) => s.itemInstanceId).toSet(),
          {'piece-0', 'piece-1', 'piece-2', 'piece-3', 'piece-4'},
        );
        final ornamentSteps = plan.armorMods
            .where(
              (s) =>
                  s.plugItemHash >= ornamentBase &&
                  s.plugItemHash < ornamentBase + 4,
            )
            .toList();
        expect(ornamentSteps, hasLength(4));
      },
    );

    test('tuning owned via 310 reusable allow list plans insert', () {
      const armorHash = 3000;
      const tuningHash = 3001;
      // 310 reusable only — unlockedPlugHashes empty; live reusable unlocks.
      final allowed = buildApplyAllowedPlugHashesBySocket(
        manifestPlugSetBySocket: const {},
        liveReusableBySocket: const {
          11: {tuningHash},
        },
        equippedBySocket: const {},
        unlockedPlugHashes: const {},
      );
      expect(allowed[11], contains(tuningHash));
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: '+Class / -Melee', hash: tuningHash),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == armorHash
              ? ApplyManifestItemDef(
                  hash: armorHash,
                  name: 'Apostate Hood',
                  socketPlugCategoryHint: const {
                    11: 'core.gear_systems.armor_tiering.plugs.tuning.mods',
                  },
                  allowedPlugHashesBySocket: allowed,
                )
              : null,
          plugDef: (h) => h == tuningHash
              ? const ApplyManifestPlugDef(
                  hash: tuningHash,
                  name: '+Class / -Melee',
                  plugCategoryIdentifier:
                      'core.gear_systems.armor_tiering.plugs.tuning.mods',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'helm-tune',
            itemHash: armorHash,
            bucketHash: helmetBucket,
            characterId: target,
            location: 'equipped',
            // owned empty — unlock comes from live allow (310).
            ownedPlugHashes: const {},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: allowed,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'helmet',
            label: "Apostate's Blade Hood",
            itemHash: armorHash,
            instanceId: 'helm-tune',
            slot: 'helmet',
          ),
        ],
      );
      final tuningOwnedStep = plan.armorMods.single;
      expect(tuningOwnedStep.shouldCall, isTrue);
      expect(tuningOwnedStep.skipReason, isNull);
      expect(tuningOwnedStep.plugItemHash, tuningHash);
      expect(tuningOwnedStep.socketIndex, 11);
    });

    test('ornament owned via plug-set allow list (104/105) plans insert', () {
      const armsHash = 3100;
      const ornamentHash = 3101;
      const armsBucket = 3551918588;
      final allowed = buildApplyAllowedPlugHashesBySocket(
        manifestPlugSetBySocket: const {
          10: {ornamentHash},
        },
        liveReusableBySocket: const {},
        equippedBySocket: const {},
        unlockedPlugHashes: const {ornamentHash},
      );
      expect(allowed[10], contains(ornamentHash));
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Electro-Brass', hash: ornamentHash),
          ],
        ),
        manifest: ApplySocketManifestLookup(
          itemDef: (h) => h == armsHash
              ? ApplyManifestItemDef(
                  hash: armsHash,
                  name: 'Briarbinds',
                  socketPlugCategoryHint: const {
                    10: 'armor_skins_warlock_arms',
                  },
                  allowedPlugHashesBySocket: {
                    10: {ornamentHash},
                  },
                )
              : null,
          plugDef: (h) => h == ornamentHash
              ? const ApplyManifestPlugDef(
                  hash: ornamentHash,
                  name: 'Electro-Brass',
                  plugCategoryIdentifier: 'armor_skins_warlock_arms',
                )
              : null,
          resolveUniquePlugHashByName: (_) => null,
        ),
        instances: [
          ApplyInstanceSocketState(
            instanceId: 'arms-orn',
            itemHash: armsHash,
            bucketHash: armsBucket,
            characterId: target,
            location: 'equipped',
            ownedPlugHashes: const {},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: allowed,
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'arms',
            label: 'Briarbinds',
            itemHash: armsHash,
            instanceId: 'arms-orn',
            slot: 'arms',
          ),
        ],
      );
      final ornamentOwnedStep = plan.armorMods.single;
      expect(ornamentOwnedStep.shouldCall, isTrue);
      expect(ornamentOwnedStep.skipReason, isNull);
      expect(ornamentOwnedStep.plugItemHash, ornamentHash);
      expect(ornamentOwnedStep.label, contains('Ornament: Electro-Brass'));
      expect(ornamentOwnedStep.itemInstanceId, 'arms-orn');
    });

    test(
      'shader already equipped reports Already set, never Does not fit',
      () {
        const armorHash = 3200;
        const shaderHash = 3201;
        final allowed = buildApplyAllowedPlugHashesBySocket(
          manifestPlugSetBySocket: const {
            4: {shaderHash},
          },
          liveReusableBySocket: const {},
          equippedBySocket: const {4: shaderHash},
          unlockedPlugHashes: const {shaderHash},
        );
        final plan = planApplySockets(
          characterId: target,
          build: const ApplyBuildSocketInputs(
            armorMods: [
              ApplyNamedPlug(name: 'Cruelty Song', hash: shaderHash),
              ApplyNamedPlug(name: 'Cruelty Song', hash: shaderHash),
            ],
          ),
          manifest: ApplySocketManifestLookup(
            itemDef: (h) => h == armorHash
                ? ApplyManifestItemDef(
                    hash: armorHash,
                    name: 'Helmet',
                    socketPlugCategoryHint: const {4: 'shader'},
                    allowedPlugHashesBySocket: allowed,
                  )
                : null,
            plugDef: (h) => h == shaderHash
                ? const ApplyManifestPlugDef(
                    hash: shaderHash,
                    name: 'Cruelty Song',
                    plugCategoryIdentifier: 'shader',
                  )
                : null,
            resolveUniquePlugHashByName: (_) => null,
          ),
          instances: [
            ApplyInstanceSocketState(
              instanceId: 'helm-shader',
              itemHash: armorHash,
              bucketHash: helmetBucket,
              characterId: target,
              location: 'equipped',
              ownedPlugHashes: const {shaderHash},
              armorModDataKnown: true,
              equippedPlugBySocket: const {4: shaderHash},
              allowedPlugHashesBySocket: allowed,
              socketDataKnown: true,
            ),
          ],
          equippedArmor: const [
            ApplyArmorPin(
              id: 'helmet',
              label: 'Helmet',
              itemHash: armorHash,
              instanceId: 'helm-shader',
              slot: 'helmet',
            ),
          ],
        );
        final shaderSteps =
            plan.armorMods.where((s) => s.plugItemHash == shaderHash).toList();
        expect(shaderSteps, hasLength(1));
        expect(shaderSteps.single.shouldCall, isFalse);
        expect(shaderSteps.single.skipReason, isNull);
        expect(shaderSteps.single.currentPlugHash, shaderHash);
        expect(
          shaderSteps.any(
            (s) => s.skipReason == doesNotFitPlugMessage('Cruelty Song'),
          ),
          isFalse,
        );
      },
    );

    test(
      'S1: shader empty owned + empty live allow → Not unlocked (continue path)',
      () {
        // Two pieces: shader ownership refuse uses continue (not return), so
        // both pieces get Not unlocked rows.
        const helmHash = 3300;
        const armsHash = 3301;
        const shaderHash = 3302;
        const armsBucket = 3551918588;
        ApplyManifestItemDef pieceDef(int hash, String name) =>
            ApplyManifestItemDef(
              hash: hash,
              name: name,
              socketPlugCategoryHint: const {4: 'shader'},
              allowedPlugHashesBySocket: {
                4: {shaderHash},
              },
            );
        final plan = planApplySockets(
          characterId: target,
          build: const ApplyBuildSocketInputs(
            armorMods: [
              ApplyNamedPlug(name: 'Cruelty Song', hash: shaderHash),
            ],
          ),
          manifest: ApplySocketManifestLookup(
            itemDef: (h) {
              if (h == helmHash) return pieceDef(helmHash, 'Helmet');
              if (h == armsHash) return pieceDef(armsHash, 'Arms');
              return null;
            },
            plugDef: (h) => h == shaderHash
                ? const ApplyManifestPlugDef(
                    hash: shaderHash,
                    name: 'Cruelty Song',
                    plugCategoryIdentifier: 'shader',
                  )
                : null,
            resolveUniquePlugHashByName: (_) => null,
          ),
          instances: const [
            ApplyInstanceSocketState(
              instanceId: 'helm-s1',
              itemHash: helmHash,
              bucketHash: helmetBucket,
              characterId: target,
              location: 'equipped',
              ownedPlugHashes: {},
              armorModDataKnown: true,
              allowedPlugHashesBySocket: {},
              socketDataKnown: true,
            ),
            ApplyInstanceSocketState(
              instanceId: 'arms-s1',
              itemHash: armsHash,
              bucketHash: armsBucket,
              characterId: target,
              location: 'equipped',
              ownedPlugHashes: {},
              armorModDataKnown: true,
              allowedPlugHashesBySocket: {},
              socketDataKnown: true,
            ),
          ],
          equippedArmor: const [
            ApplyArmorPin(
              id: 'helmet',
              label: 'Helmet',
              itemHash: helmHash,
              instanceId: 'helm-s1',
              slot: 'helmet',
            ),
            ApplyArmorPin(
              id: 'arms',
              label: 'Arms',
              itemHash: armsHash,
              instanceId: 'arms-s1',
              slot: 'arms',
            ),
          ],
        );
        final shaderSkipSteps = plan.armorMods
            .where((s) => s.plugItemHash == shaderHash)
            .toList();
        expect(
          shaderSkipSteps,
          hasLength(2),
          reason: 'shader continue path visits every piece',
        );
        expect(
          shaderSkipSteps.every(
            (s) => s.skipReason == notUnlockedPlugMessage('Cruelty Song'),
          ),
          isTrue,
        );
        expect(shaderSkipSteps.every((s) => s.shouldCall == false), isTrue);
        expect(
          shaderSkipSteps.map((s) => s.itemInstanceId).toSet(),
          {'helm-s1', 'arms-s1'},
        );
      },
    );

    test(
      'S2: non-empty outgoing with null energyCost + known capacity → refuse',
      () {
        const armorHash = 3400;
        const currentUnknown = 3401;
        const wanted = 3402;
        final plan = planApplySockets(
          characterId: target,
          build: const ApplyBuildSocketInputs(
            armorMods: [
              ApplyNamedPlug(name: 'Wanted Mod', hash: wanted),
            ],
          ),
          manifest: ApplySocketManifestLookup(
            itemDef: (h) => h == armorHash
                ? const ApplyManifestItemDef(
                    hash: armorHash,
                    name: 'Helmet',
                    socketCategories: [
                      ApplyManifestSocketCategory(
                        socketCategoryHash: 590099826,
                        socketIndexes: [0],
                      ),
                    ],
                    allowedPlugHashesBySocket: {
                      0: {wanted, currentUnknown},
                    },
                    emptyPlugHashBySocket: {0: 999},
                  )
                : null,
            plugDef: (h) {
              if (h == wanted) {
                return const ApplyManifestPlugDef(
                  hash: wanted,
                  name: 'Wanted Mod',
                  plugCategoryIdentifier: 'enhancements.v2_head',
                  energyCost: 2,
                );
              }
              if (h == currentUnknown) {
                return const ApplyManifestPlugDef(
                  hash: currentUnknown,
                  name: 'Mystery Equipped',
                  plugCategoryIdentifier: 'enhancements.v2_head',
                  // energyCost null — not the known empty plug.
                );
              }
              return null;
            },
            resolveUniquePlugHashByName: (_) => null,
          ),
          instances: const [
            ApplyInstanceSocketState(
              instanceId: 'helm-s2',
              itemHash: armorHash,
              bucketHash: helmetBucket,
              characterId: target,
              location: 'equipped',
              energyCapacity: 10,
              energyUsed: 3,
              ownedPlugHashes: {wanted, currentUnknown},
              armorModDataKnown: true,
              equippedPlugBySocket: {0: currentUnknown},
              emptyPlugHashBySocket: {0: 999},
              allowedPlugHashesBySocket: {
                0: {wanted, currentUnknown},
              },
              socketDataKnown: true,
            ),
          ],
          equippedArmor: const [
            ApplyArmorPin(
              id: 'helmet',
              label: 'Helmet',
              itemHash: armorHash,
              instanceId: 'helm-s2',
              slot: 'helmet',
            ),
          ],
        );
        final s2Step = plan.armorMods.single;
        expect(s2Step.shouldCall, isFalse);
        expect(
          s2Step.skipReason,
          armorEnergyCostUnknownMessage('Mystery Equipped'),
        );
        expect(s2Step.currentPlugHash, currentUnknown);
        expect(s2Step.plugItemHash, wanted);
        expect(s2Step.itemInstanceId, 'helm-s2');
      },
    );
  });

  group('FEAT-20261228-013 weapon perk Apply', () {
    const kineticBucket = 1498876634;
    const weaponHash = 9001;
    const instanceId = 'wpn-1';
    const availableDiffer = 111;
    const alreadyPlugged = 222;
    const unavailable = 333;
    const currentOnDifferSocket = 110;

    List<StoredSocketPlug> wantedPlugs() => const [
          StoredSocketPlug(
            socketIndex: 1,
            equippedPlugHash: availableDiffer,
            reusablePlugHashes: [currentOnDifferSocket, availableDiffer],
            columnKind: SocketColumnKind.barrel,
            columnLabel: 'Barrel',
          ),
          StoredSocketPlug(
            socketIndex: 2,
            equippedPlugHash: alreadyPlugged,
            reusablePlugHashes: [alreadyPlugged, 223],
            columnKind: SocketColumnKind.magazine,
            columnLabel: 'Magazine',
          ),
          StoredSocketPlug(
            socketIndex: 3,
            equippedPlugHash: unavailable,
            reusablePlugHashes: [unavailable],
            columnKind: SocketColumnKind.trait,
            columnLabel: 'Trait 1',
          ),
          // Masterwork must never become an Apply perk step.
          StoredSocketPlug(
            socketIndex: 4,
            equippedPlugHash: 444,
            reusablePlugHashes: [444, 445],
            columnKind: SocketColumnKind.masterwork,
            columnLabel: 'Masterwork',
          ),
        ];

    ApplyInstanceSocketState liveWeapon() => const ApplyInstanceSocketState(
          instanceId: instanceId,
          itemHash: weaponHash,
          bucketHash: kineticBucket,
          characterId: target,
          location: 'equipped',
          equippedPlugBySocket: {
            1: currentOnDifferSocket,
            2: alreadyPlugged,
            3: 330,
            4: 444,
          },
          // Live reusable set: availableDiffer is on the roll; unavailable is not.
          allowedPlugHashesBySocket: {
            1: {currentOnDifferSocket, availableDiffer},
            2: {alreadyPlugged, 223},
            3: {330, 331},
            4: {444, 445},
          },
          socketDataKnown: true,
        );

    test(
      'InsertSocketPlugFree for available differ; skip plugged; '
      'unavailable skip continues Apply',
      () async {
        final planned = planWeaponPerkSteps(
          equippedWeapons: const [
            ApplyWeaponPin(
              id: 'weapon',
              label: 'Test Weapon',
              itemHash: weaponHash,
              instanceId: instanceId,
              slot: 'primary',
            ),
          ],
          instances: [liveWeapon()],
          wantedPlugsByInstance: {instanceId: wantedPlugs()},
        );

        expect(planned, isNotEmpty, reason: 'planner must emit weapon perk steps');
        final differ = planned.where(
          (s) =>
              s.socketIndex == 1 &&
              s.plugItemHash == availableDiffer &&
              s.shouldCall,
        );
        expect(differ, hasLength(1));
        final plugged = planned.where(
          (s) =>
              s.socketIndex == 2 &&
              s.plugItemHash == alreadyPlugged &&
              !s.shouldCall &&
              s.skipReason == null,
        );
        expect(plugged, hasLength(1));
        final skipped = planned.where(
          (s) =>
              s.socketIndex == 3 &&
              s.plugItemHash == unavailable &&
              s.skipReason == kApplyPerkNotOnThisRollMessage,
        );
        expect(skipped, hasLength(1));
        expect(
          planned.any((s) => s.socketIndex == 4),
          isFalse,
          reason: 'masterwork must not be planned',
        );

        final plugCalls = <InsertSocketPlugFreeArgs>[];
        final client = createMockWriteClient(
          equipItems: (c, a) async => [
            for (final id in a.itemIds)
              EquipItemResultEntry(
                instanceId: id,
                equipStatus: kPlatformErrorSuccess,
              ),
          ],
          insertSocketPlugFree: (c, a) async => plugCalls.add(a),
        );

        final result = await applyToCharacter(
          writeClient: client,
          ctx: ctx,
          characterId: target,
          items: const [
            ApplyToCharacterItem(
              id: 'weapon',
              label: 'Test Weapon',
              itemHash: weaponHash,
              instanceId: instanceId,
              slot: 'primary',
            ),
          ],
          inventory: const [
            ApplyInventoryItem(
              instanceId: instanceId,
              itemHash: weaponHash,
              location: 'character',
              bucketHash: kineticBucket,
              characterId: target,
            ),
          ],
          socketPlan: ApplySocketPlan(weaponPerks: planned),
          delay: (_) async {},
        );

        expect(
          plugCalls.where(
            (a) =>
                a.itemId == instanceId &&
                a.socketIndex == 1 &&
                a.plugItemHash == availableDiffer,
          ),
          hasLength(1),
          reason: 'available differing perk must InsertSocketPlugFree',
        );
        expect(
          plugCalls.any(
            (a) => a.socketIndex == 2 && a.plugItemHash == alreadyPlugged,
          ),
          isFalse,
          reason: 'already-plugged perk must not call InsertSocketPlugFree',
        );
        expect(
          plugCalls.any((a) => a.plugItemHash == unavailable),
          isFalse,
          reason: 'unavailable perk must not call InsertSocketPlugFree',
        );
        final skipRow = result.items.where(
          (r) => r.reason == kApplyPerkNotOnThisRollMessage,
        );
        expect(skipRow, isNotEmpty);
        final weaponRow = result.items.firstWhere((r) => r.id == 'weapon');
        expect(
          weaponRow.state,
          ApplyItemState.done,
          reason: 'unavailable perk skip must not stop the rest of Apply',
        );
      },
    );
  });

  group('AUDIT-20261231-BUG-01 armor mod reservation and stacked duplicates', () {
    const legBucket = 20886954;
    const armorHash = 9200;
    const modA = 9301;
    const modB = 9302;
    const oldMod = 9399;
    const emptyPlug = 9300;

    ApplySocketManifestLookup buildManifest({
      int modACost = 3,
      int modBCost = 3,
      int oldModCost = 4,
    }) =>
        ApplySocketManifestLookup(
          itemDef: (h) => h == armorHash
              ? const ApplyManifestItemDef(
                  hash: armorHash,
                  name: 'Greaves',
                  socketCategories: [
                    ApplyManifestSocketCategory(
                      socketCategoryHash: 590099826,
                      socketIndexes: [0, 1, 2],
                    ),
                  ],
                  allowedPlugHashesBySocket: {
                    0: {modA, modB, oldMod, emptyPlug},
                    1: {modA, modB, oldMod, emptyPlug},
                    2: {modA, modB, oldMod, emptyPlug},
                  },
                  emptyPlugHashBySocket: {
                    0: emptyPlug,
                    1: emptyPlug,
                    2: emptyPlug,
                  },
                )
              : null,
          plugDef: (h) {
            switch (h) {
              case modA:
                return ApplyManifestPlugDef(
                  hash: modA,
                  name: 'Solar Weapon Surge',
                  plugCategoryIdentifier: 'enhancements.v2_legs',
                  energyCost: modACost,
                );
              case modB:
                return ApplyManifestPlugDef(
                  hash: modB,
                  name: 'Recuperation',
                  plugCategoryIdentifier: 'enhancements.v2_legs',
                  energyCost: modBCost,
                );
              case oldMod:
                return ApplyManifestPlugDef(
                  hash: oldMod,
                  name: 'Old Unwanted Mod',
                  plugCategoryIdentifier: 'enhancements.v2_legs',
                  energyCost: oldModCost,
                );
              case emptyPlug:
                return const ApplyManifestPlugDef(
                  hash: emptyPlug,
                  name: 'Empty Mod Socket',
                  plugCategoryIdentifier: 'enhancements.v2_legs',
                  energyCost: 0,
                );
              default:
                return null;
            }
          },
          resolveUniquePlugHashByName: (_) => null,
        );

    test('does not overwrite a wanted already-equipped mod on another socket', () {
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Solar Weapon Surge', hash: modA),
            ApplyNamedPlug(name: 'Recuperation', hash: modB),
          ],
        ),
        manifest: buildManifest(),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'legs-1',
            itemHash: armorHash,
            bucketHash: legBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 7,
            equippedPlugBySocket: {
              0: modB, // wanted by target #2
              1: oldMod, // unwanted
              2: emptyPlug,
            },
            ownedPlugHashes: {modA, modB},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {modA, modB, oldMod, emptyPlug},
              1: {modA, modB, oldMod, emptyPlug},
              2: {modA, modB, oldMod, emptyPlug},
            },
            emptyPlugHashBySocket: {
              0: emptyPlug,
              1: emptyPlug,
              2: emptyPlug,
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'legs',
            label: 'Greaves',
            itemHash: armorHash,
            instanceId: 'legs-1',
            slot: 'legs',
          ),
        ],
      );

      final modAStep = plan.armorMods.singleWhere(
        (s) => s.kind == ApplyPlugKind.armorMod && s.plugItemHash == modA,
      );
      final modBStep = plan.armorMods.singleWhere(
        (s) => s.kind == ApplyPlugKind.armorMod && s.plugItemHash == modB,
      );

      expect(modBStep.socketIndex, 0);
      expect(modBStep.shouldCall, isFalse);
      expect(
        modAStep.socketIndex,
        isNot(0),
        reason: 'Mod A must not overwrite socket 0 holding wanted Mod B',
      );
      expect(modAStep.shouldCall, isTrue);
    });

    test('does not clear a wanted already-equipped mod to free energy', () {
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Solar Weapon Surge', hash: modA),
            ApplyNamedPlug(name: 'Recuperation', hash: modB),
          ],
        ),
        manifest: buildManifest(modACost: 6, modBCost: 3, oldModCost: 4),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'legs-1',
            itemHash: armorHash,
            bucketHash: legBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 7,
            equippedPlugBySocket: {
              0: emptyPlug, // Mod A picks empty socket 0 (0 cost)
              1: modB, // wanted by target #2 (cost 3)
              2: oldMod, // unwanted (cost 4) — should be cleared instead
            },
            ownedPlugHashes: {modA, modB},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {modA, modB, oldMod, emptyPlug},
              1: {modA, modB, oldMod, emptyPlug},
              2: {modA, modB, oldMod, emptyPlug},
            },
            emptyPlugHashBySocket: {
              0: emptyPlug,
              1: emptyPlug,
              2: emptyPlug,
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'legs',
            label: 'Greaves',
            itemHash: armorHash,
            instanceId: 'legs-1',
            slot: 'legs',
          ),
        ],
      );

      final clears = plan.armorMods
          .where((s) => s.kind == ApplyPlugKind.armorModClear)
          .toList();
      expect(
        clears.map((c) => c.socketIndex),
        isNot(contains(1)),
        reason: 'must never clear socket 1 holding wanted Mod B',
      );
      expect(clears.map((c) => c.socketIndex), contains(2));
      final modBStep = plan.armorMods.singleWhere(
        (s) => s.kind == ApplyPlugKind.armorMod && s.plugItemHash == modB,
      );
      expect(modBStep.socketIndex, 1);
      expect(modBStep.shouldCall, isFalse);
    });

    test('plans second copy of stacked duplicate mod when one copy is equipped', () {
      final plan = planApplySockets(
        characterId: target,
        build: const ApplyBuildSocketInputs(
          armorMods: [
            ApplyNamedPlug(name: 'Solar Weapon Surge', hash: modA),
            ApplyNamedPlug(name: 'Solar Weapon Surge', hash: modA),
          ],
        ),
        manifest: buildManifest(modACost: 3),
        instances: const [
          ApplyInstanceSocketState(
            instanceId: 'legs-1',
            itemHash: armorHash,
            bucketHash: legBucket,
            characterId: target,
            location: 'equipped',
            energyCapacity: 10,
            energyUsed: 3,
            equippedPlugBySocket: {
              0: modA,
              1: emptyPlug,
              2: emptyPlug,
            },
            ownedPlugHashes: {modA},
            armorModDataKnown: true,
            allowedPlugHashesBySocket: {
              0: {modA, emptyPlug},
              1: {modA, emptyPlug},
              2: {modA, emptyPlug},
            },
            emptyPlugHashBySocket: {
              0: emptyPlug,
              1: emptyPlug,
              2: emptyPlug,
            },
            socketDataKnown: true,
          ),
        ],
        equippedArmor: const [
          ApplyArmorPin(
            id: 'legs',
            label: 'Greaves',
            itemHash: armorHash,
            instanceId: 'legs-1',
            slot: 'legs',
          ),
        ],
      );

      final surgeSteps = plan.armorMods
          .where((s) => s.kind == ApplyPlugKind.armorMod && s.plugItemHash == modA)
          .toList();
      expect(surgeSteps, hasLength(2));
      expect(surgeSteps[0].socketIndex, 0);
      expect(surgeSteps[0].shouldCall, isFalse);
      expect(
        surgeSteps[1].socketIndex,
        1,
        reason: 'second stacked copy must be assigned to a distinct socket',
      );
      expect(
        surgeSteps[1].shouldCall,
        isTrue,
        reason: 'second stacked copy must be inserted, not skipped as Already set',
      );
    });
  });
}
