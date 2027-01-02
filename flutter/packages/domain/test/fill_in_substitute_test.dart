import 'dart:math';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

void main() {
  group('planFillInSubstitutes', () {
    test('held slot pins instance without substitute change', () {
      final inventory = [
        const FillInInventoryItem(
          instanceId: 'h1',
          itemHash: 10,
          name: 'Helmet A',
          slot: EquipmentSlot.helmet,
          isExotic: false,
          guardianClass: GuardianClass.warlock,
          armorSetHash: 100,
        ),
      ];
      final requirement = FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'prismatic',
        slots: const [
          FillInSlotRequirement(
            slot: EquipmentSlot.helmet,
            isExotic: false,
            armorSetHash: 100,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;

      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: inventory,
        currentLabels: const {EquipmentSlot.helmet: 'Helmet A'},
      );

      expect(diffs, hasLength(1));
      expect(diffs.single.isHeld, isTrue);
      expect(diffs.single.wouldSubstitute, isFalse);
      expect(diffs.single.heldInstanceId, 'h1');
      expect(diffs.single.applyInstanceId, 'h1');
    });

    test('missing weapon proposes similar substitute', () {
      final inventory = [
        const FillInInventoryItem(
          instanceId: 'w1',
          itemHash: 99,
          name: "Zaouli's Bane",
          slot: EquipmentSlot.special,
          isExotic: true,
          guardianClass: null,
          weaponType: 'Hand Cannon',
          damageType: 'Solar',
        ),
      ];
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'solar',
        slots: [
          FillInSlotRequirement(
            slot: EquipmentSlot.special,
            isExotic: true,
            exoticItemHash: 1,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;
      expect(match.slots.single.isHeld, isFalse);

      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: inventory,
        currentLabels: const {EquipmentSlot.special: 'Sunshot'},
        weaponNeed: const FillInWeaponNeed(
          name: 'Sunshot',
          slot: EquipmentSlot.special,
          weaponType: 'Hand Cannon',
          damageType: 'Solar',
        ),
      );

      expect(diffs.single.wouldSubstitute, isTrue);
      expect(diffs.single.substituteLabel, "Zaouli's Bane");
      expect(diffs.single.substituteInstanceId, 'w1');
      expect(diffs.single.isExotic, isTrue);
    });

    test('empty weapon current label is No weapon in DIM link not wire name', () {
      final inventory = <FillInInventoryItem>[];
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'strand',
        slots: [
          FillInSlotRequirement(
            slot: EquipmentSlot.primary,
            isExotic: true,
            exoticItemHash: 1,
          ),
          FillInSlotRequirement(
            slot: EquipmentSlot.heavy,
            isExotic: false,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;

      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: inventory,
        currentLabels: const {},
      );

      expect(diffs, hasLength(2));
      expect(
        diffs.map((d) => d.currentLabel).toSet(),
        {kFillInNoWeaponInDimLink},
      );
      expect(
        diffs.every((d) => !const {'primary', 'special', 'heavy'}
            .contains(d.currentLabel.toLowerCase())),
        isTrue,
      );
    });

    test('no held weapon in energy bucket stays missing (not wrong-bucket)', () {
      final inventory = [
        const FillInInventoryItem(
          instanceId: 'w1',
          itemHash: 99,
          name: 'Qua Nilus II',
          slot: EquipmentSlot.primary,
          isExotic: false,
          guardianClass: null,
          weaponType: 'Sidearm',
          damageType: 'Strand',
        ),
      ];
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'strand',
        slots: [
          FillInSlotRequirement(
            slot: EquipmentSlot.primary,
            isExotic: true,
            exoticItemHash: 8001,
          ),
          FillInSlotRequirement(
            slot: EquipmentSlot.special,
            isExotic: false,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;

      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: inventory,
        currentLabels: const {
          EquipmentSlot.primary: 'Barrow-Dyad',
        },
        weaponNeed: const FillInWeaponNeed(
          name: 'Barrow-Dyad',
          slot: EquipmentSlot.primary,
          weaponType: 'Sidearm',
          damageType: 'Strand',
        ),
      );

      final primary = diffs.singleWhere((d) => d.slot == EquipmentSlot.primary);
      final energy = diffs.singleWhere((d) => d.slot == EquipmentSlot.special);
      expect(primary.substituteLabel, 'Qua Nilus II');
      // Kinetic-only inventory must never fill Energy from the wrong bucket.
      expect(energy.substituteLabel, isNull);
      expect(energy.currentLabel, kFillInNoWeaponInDimLink);
    });

    test(
      'held kinetic exotic + empty energy/power get same-bucket substitutes',
      () {
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'kin-held',
            itemHash: 8001,
            name: 'Barrow-Dyad',
            slot: EquipmentSlot.primary,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'ene-1',
            itemHash: 9001,
            name: 'Funnelweb',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Void',
          ),
          const FillInInventoryItem(
            instanceId: 'pow-1',
            itemHash: 9002,
            name: 'Cataclysmic',
            slot: EquipmentSlot.heavy,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Linear Fusion Rifle',
            damageType: 'Solar',
          ),
          // Exotic energy — must NOT be picked while Kinetic already has exotic.
          const FillInInventoryItem(
            instanceId: 'ene-ex',
            itemHash: 9003,
            name: 'Riskrunner',
            slot: EquipmentSlot.special,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Arc',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'strand',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.primary,
              isExotic: true,
              exoticItemHash: 8001,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.heavy,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {
            EquipmentSlot.primary: 'Barrow-Dyad',
          },
        );

        final kinetic =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.primary);
        final energy =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.special);
        final power = diffs.singleWhere((d) => d.slot == EquipmentSlot.heavy);

        expect(kinetic.isHeld, isTrue);
        expect(kinetic.wouldSubstitute, isFalse);
        expect(energy.wouldSubstitute, isTrue);
        expect(energy.substituteLabel, 'Funnelweb');
        expect(energy.substituteLabel, isNot('Riskrunner'));
        expect(power.wouldSubstitute, isTrue);
        expect(power.substituteLabel, 'Cataclysmic');
        // Labels are for their own slot — never re-attribute kinetic exotic.
        expect(energy.currentLabel, kFillInNoWeaponInDimLink);
        expect(power.currentLabel, kFillInNoWeaponInDimLink);
      },
    );

    test('empty armor current label is blank not helmet wire name', () {
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'strand',
        slots: [
          FillInSlotRequirement(
            slot: EquipmentSlot.helmet,
            isExotic: false,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: const [],
        builds: [requirement],
      ).builds.single;
      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: const [],
        currentLabels: const {},
      );
      expect(diffs.single.currentLabel, isEmpty);
      expect(diffs.single.currentLabel.toLowerCase(), isNot('helmet'));
    });

    test(
      'no exotic on build: at most one exotic weapon substitute across slots',
      () {
        // Skeptic: empty exoticWeaponSlots used to leave excludeExotic=false
        // for every bucket, so held exotics could fill Kinetic+Energy+Power.
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'ex-kin',
            itemHash: 501,
            name: 'Qua Nilus II',
            slot: EquipmentSlot.primary,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'ex-ene',
            itemHash: 502,
            name: 'Riskrunner',
            slot: EquipmentSlot.special,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Arc',
          ),
          const FillInInventoryItem(
            instanceId: 'leg-pow',
            itemHash: 503,
            name: 'Cataclysmic',
            slot: EquipmentSlot.heavy,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Linear Fusion Rifle',
            damageType: 'Solar',
          ),
          const FillInInventoryItem(
            instanceId: 'ex-pow',
            itemHash: 504,
            name: 'Parasite',
            slot: EquipmentSlot.heavy,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Grenade Launcher',
            damageType: 'Solar',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'strand',
          slots: [
            // No isExotic weapon need — build has no exotic weapon.
            FillInSlotRequirement(
              slot: EquipmentSlot.primary,
              isExotic: false,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.heavy,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {},
        );

        final exoticSubs = [
          for (final d in diffs)
            if (d.wouldSubstitute &&
                (d.substituteLabel == 'Qua Nilus II' ||
                    d.substituteLabel == 'Riskrunner' ||
                    d.substituteLabel == 'Parasite'))
              d.substituteLabel,
        ];
        expect(
          exoticSubs,
          hasLength(1),
          reason: 'at most one exotic weapon pick when build has none',
        );
        final exoticDiff = diffs.singleWhere(
          (d) => d.substituteLabel == exoticSubs.single,
        );
        expect(
          exoticDiff.isExotic,
          isTrue,
          reason:
              'opportunistic exotic pick must stamp isExotic so Apply can '
              'fill EXOTIC WEAPON / gold styling',
        );
        final power = diffs.singleWhere((d) => d.slot == EquipmentSlot.heavy);
        expect(power.substituteLabel, 'Cataclysmic');
        expect(power.substituteLabel, isNot('Parasite'));
        expect(power.isExotic, isFalse);
      },
    );

    test(
      'Gjallarhorn into legendary Power stamps isExotic on the substitute',
      () {
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'ghorn',
            itemHash: 2214409820,
            name: 'Gjallarhorn',
            slot: EquipmentSlot.heavy,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Rocket Launcher',
            damageType: 'Solar',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'solar',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.heavy,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;
        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {},
        );
        final heavy = diffs.singleWhere((d) => d.slot == EquipmentSlot.heavy);
        expect(heavy.substituteLabel, 'Gjallarhorn');
        expect(
          heavy.isExotic,
          isTrue,
          reason: 'item.isExotic must ride on the diff, not only need.isExotic',
        );
      },
    );

    test(
      'pre-scan treats held inventory exotic as used even when need is not',
      () {
        // Skeptic: a legendary weapon need can still resolve a held exotic
        // via exoticItemHash (name→hash stamp). need.isExotic alone misses
        // that — a second exotic must not slip into Energy.
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'kin-ex',
            itemHash: 501,
            name: 'Riskrunner',
            slot: EquipmentSlot.primary,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Arc',
          ),
          const FillInInventoryItem(
            instanceId: 'ene-ex',
            itemHash: 502,
            name: 'Qua Nilus II',
            slot: EquipmentSlot.special,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'ene-leg',
            itemHash: 503,
            name: 'Funnelweb',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Void',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'arc',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.primary,
              isExotic: false,
              exoticItemHash: 501,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {
            EquipmentSlot.primary: 'Riskrunner',
          },
        );

        final kinetic =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.primary);
        final energy =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.special);
        expect(kinetic.isHeld, isTrue);
        expect(energy.wouldSubstitute, isTrue);
        expect(energy.substituteLabel, 'Funnelweb');
        expect(energy.substituteLabel, isNot('Qua Nilus II'));
      },
    );

    test(
      'pre-scan: held exotic in Power + empty Kinetic → Kinetic not exotic',
      () {
        // Held exotic in Power (later bucket) must still count as the one
        // exotic in use so empty Kinetic cannot pick another exotic.
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'kin-ex',
            itemHash: 501,
            name: 'Qua Nilus II',
            slot: EquipmentSlot.primary,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'kin-leg',
            itemHash: 502,
            name: 'Funnelweb',
            slot: EquipmentSlot.primary,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Void',
          ),
          const FillInInventoryItem(
            instanceId: 'pow-ex',
            itemHash: 504,
            name: 'Parasite',
            slot: EquipmentSlot.heavy,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Grenade Launcher',
            damageType: 'Solar',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'solar',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.primary,
              isExotic: false,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.heavy,
              isExotic: false,
              exoticItemHash: 504,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {
            EquipmentSlot.heavy: 'Parasite',
          },
        );

        final exoticSubs = [
          for (final d in diffs)
            if (d.wouldSubstitute &&
                (d.substituteLabel == 'Qua Nilus II' ||
                    d.substituteLabel == 'Parasite'))
              d.substituteLabel,
        ];
        expect(
          exoticSubs,
          isEmpty,
          reason: 'at most one exotic weapon; Power already holds Parasite',
        );
        final power =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.heavy);
        expect(power.isHeld, isTrue);
        expect(power.heldInstanceId, 'pow-ex');
        final kinetic =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.primary);
        expect(kinetic.wouldSubstitute, isTrue);
        expect(kinetic.substituteLabel, 'Funnelweb');
        expect(kinetic.substituteLabel, isNot('Qua Nilus II'));
      },
    );

    test('exotic armor never substitutes a legendary cover', () {
      final inventory = [
        const FillInInventoryItem(
          instanceId: 'legs-leg',
          itemHash: 9999,
          name: 'Per Audacia Boots',
          slot: EquipmentSlot.legs,
          isExotic: false,
          guardianClass: GuardianClass.warlock,
          armorSetHash: 1,
        ),
      ];
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'strand',
        exoticArmorName: 'Swarmers',
        slots: [
          FillInSlotRequirement(
            slot: EquipmentSlot.legs,
            isExotic: true,
            exoticItemHash: 7001,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;
      expect(match.slots.single.isHeld, isFalse);

      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: inventory,
        currentLabels: const {EquipmentSlot.legs: 'Swarmers'},
      );
      expect(diffs.single.substituteLabel, isNull);
      expect(diffs.single.wouldSubstitute, isFalse);
    });

    test('missing armor proposes same-slot held substitute', () {
      final inventory = [
        const FillInInventoryItem(
          instanceId: 'a1',
          itemHash: 5,
          name: 'Spare Arms',
          slot: EquipmentSlot.arms,
          isExotic: false,
          guardianClass: GuardianClass.warlock,
          armorSetHash: 200,
        ),
      ];
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'void',
        slots: [
          FillInSlotRequirement(
            slot: EquipmentSlot.arms,
            isExotic: false,
            armorSetHash: 100,
          ),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;

      final diffs = planFillInSubstitutes(
        match: match,
        requirement: requirement,
        inventory: inventory,
        currentLabels: const {EquipmentSlot.arms: 'Needed Arms'},
        random: Random(1),
      );

      expect(diffs.single.wouldSubstitute, isTrue);
      expect(diffs.single.substituteLabel, 'Spare Arms');
      expect(diffs.single.substituteInstanceId, 'a1');
    });

    test(
      'weapon substitutes filter by subclass element and note on fallback',
      () {
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'solar-hc',
            itemHash: 1,
            name: 'Zaouli\'s Bane',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Hand Cannon',
            damageType: 'Solar',
          ),
          const FillInInventoryItem(
            instanceId: 'void-smg',
            itemHash: 2,
            name: 'Funnelweb',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Void',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'solar',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {},
          random: Random(7),
        );
        expect(diffs.single.substituteLabel, "Zaouli's Bane");
        expect(diffs.single.note, isNull);

        final voidOnly = [
          inventory[1],
        ];
        final fallback = planFillInSubstitutes(
          match: matchFillIn(inventory: voidOnly, builds: [requirement])
              .builds
              .single,
          requirement: requirement,
          inventory: voidOnly,
          currentLabels: const {},
          random: Random(7),
        );
        expect(fallback.single.substituteLabel, 'Funnelweb');
        expect(fallback.single.note, kFillInWeaponElementFallbackNote);
      },
    );

    test(
      'weapon substitutes prefer opposite range and never share exotic type',
      () {
        // Exotic is short-range Sidearm → prefer long-range in Energy.
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'ex',
            itemHash: 8001,
            name: 'Barrow-Dyad',
            slot: EquipmentSlot.primary,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'short',
            itemHash: 9001,
            name: 'Funnelweb',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Submachine Gun',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'long',
            itemHash: 9002,
            name: 'Zaouli\'s Bane',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Hand Cannon',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'same-type',
            itemHash: 9003,
            name: 'Drang',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'strand',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.primary,
              isExotic: true,
              exoticItemHash: 8001,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        // Many seeds — always Hand Cannon (long), never Sidearm / SMG.
        for (var seed = 0; seed < 20; seed++) {
          final diffs = planFillInSubstitutes(
            match: match,
            requirement: requirement,
            inventory: inventory,
            currentLabels: const {EquipmentSlot.primary: 'Barrow-Dyad'},
            weaponNeed: const FillInWeaponNeed(
              name: 'Barrow-Dyad',
              slot: EquipmentSlot.primary,
              weaponType: 'Sidearm',
              damageType: 'Strand',
            ),
            random: Random(seed),
          );
          final energy =
              diffs.singleWhere((d) => d.slot == EquipmentSlot.special);
          expect(energy.substituteLabel, "Zaouli's Bane");
        }
      },
    );

    test(
      'armor substitutes form 2+2 among four free legendary slots',
      () {
        FillInInventoryItem piece({
          required String id,
          required EquipmentSlot slot,
          required int setHash,
        }) {
          return FillInInventoryItem(
            instanceId: id,
            itemHash: setHash + slot.index,
            name: 'P-$id',
            slot: slot,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: setHash,
          );
        }

        const setA = 100;
        const setB = 200;
        final inventory = [
          piece(id: 'a-h', slot: EquipmentSlot.helmet, setHash: setA),
          piece(id: 'b-h', slot: EquipmentSlot.helmet, setHash: setB),
          piece(id: 'a-a', slot: EquipmentSlot.arms, setHash: setA),
          piece(id: 'b-a', slot: EquipmentSlot.arms, setHash: setB),
          piece(id: 'a-c', slot: EquipmentSlot.chest, setHash: setA),
          piece(id: 'b-c', slot: EquipmentSlot.chest, setHash: setB),
          piece(id: 'a-l', slot: EquipmentSlot.legs, setHash: setA),
          piece(id: 'b-l', slot: EquipmentSlot.legs, setHash: setB),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'void',
          slots: [
            FillInSlotRequirement(slot: EquipmentSlot.helmet, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.arms, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.chest, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.legs, isExotic: false),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {},
          random: Random(3),
        );
        final hashes = <int?>[
          for (final slot in kFillInTwoPlusTwoSlotOrder)
            inventory
                .firstWhere(
                  (i) =>
                      i.instanceId ==
                      diffs
                          .singleWhere((d) => d.slot == slot)
                          .substituteInstanceId,
                )
                .armorSetHash,
        ];
        final counts = <int, int>{};
        for (final h in hashes) {
          if (h == null) continue;
          counts[h] = (counts[h] ?? 0) + 1;
        }
        // Either one 4-piece or two 2-piece sets.
        final values = counts.values.toList()..sort();
        expect(
          values,
          anyOf(equals([4]), equals([2, 2])),
          reason: 'armor set counts were $counts',
        );
      },
    );

    test(
      'duplicate weapon type after distinct-type relax sets row note',
      () {
        // Exotic Sidearm held; only Sidearm left in Energy → must pick Sidearm
        // and note the distinct-type relaxation.
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'ex',
            itemHash: 1,
            name: 'Barrow-Dyad',
            slot: EquipmentSlot.primary,
            isExotic: true,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          const FillInInventoryItem(
            instanceId: 'ene-side',
            itemHash: 2,
            name: 'Drang',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
        ];
        final requirement = const FillInBuildRequirement(
          buildId: 'b1',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'strand',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.primary,
              isExotic: true,
              exoticItemHash: 1,
            ),
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
            ),
          ],
        );
        final match = matchFillIn(
          inventory: inventory,
          builds: [requirement],
        ).builds.single;
        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {EquipmentSlot.primary: 'Barrow-Dyad'},
          weaponNeed: const FillInWeaponNeed(
            name: 'Barrow-Dyad',
            slot: EquipmentSlot.primary,
            weaponType: 'Sidearm',
            damageType: 'Strand',
          ),
          random: Random(0),
        );
        final energy =
            diffs.singleWhere((d) => d.slot == EquipmentSlot.special);
        expect(energy.substituteLabel, 'Drang');
        expect(energy.note, contains(kFillInWeaponTypeDuplicateNote));
      },
    );

    test('seeded Random is deterministic across calls', () {
      final inventory = [
        const FillInInventoryItem(
          instanceId: 'a',
          itemHash: 1,
          name: 'Alpha HC',
          slot: EquipmentSlot.special,
          isExotic: false,
          guardianClass: null,
          weaponType: 'Hand Cannon',
          damageType: 'Solar',
        ),
        const FillInInventoryItem(
          instanceId: 'b',
          itemHash: 2,
          name: 'Beta Pulse',
          slot: EquipmentSlot.special,
          isExotic: false,
          guardianClass: null,
          weaponType: 'Pulse Rifle',
          damageType: 'Solar',
        ),
      ];
      final requirement = const FillInBuildRequirement(
        buildId: 'b1',
        guardianClass: GuardianClass.warlock,
        subclassKey: 'solar',
        slots: [
          FillInSlotRequirement(slot: EquipmentSlot.special, isExotic: false),
        ],
      );
      final match = matchFillIn(
        inventory: inventory,
        builds: [requirement],
      ).builds.single;

      String pick(int seed) => planFillInSubstitutes(
            match: match,
            requirement: requirement,
            inventory: inventory,
            currentLabels: const {},
            random: Random(seed),
          ).single.substituteLabel!;

      expect(pick(11), pick(11));
      final labels = {for (var s = 0; s < 40; s++) pick(s)};
      expect(labels.length, greaterThan(1), reason: 'seeds should re-roll');
    });

    test(
      'AUDIT-20261231-BUG-38 accepts same-name reissue substitute and classifies as wouldFill',
      () {
        const diff = FillInSlotDiff(
          slot: EquipmentSlot.primary,
          currentLabel: 'Blast Furnace',
          isHeld: false,
          isExotic: false,
          substituteLabel: 'Blast Furnace',
          substituteInstanceId: 'reissue-1',
          substituteItemHash: 2002,
        );
        expect(diff.wouldSubstitute, isTrue);
        expect(diff.applyInstanceId, 'reissue-1');
        expect(diff.applyItemHash, 2002);

        const match = FillInBuildResult(
          buildId: 'b-reissue',
          solipsismFlag: FillInSolipsismFlag.none,
          slots: [
            FillInSlotMatch(
              slot: EquipmentSlot.primary,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
          ],
        );
        final row = classifyBulkFillInBuild(
          buildId: 'b-reissue',
          name: 'Reissue Build',
          match: match,
          diffs: const [diff],
        );
        expect(row.outcome, BulkFillInOutcome.wouldFill);
        expect(row.slotsFilled, [EquipmentSlot.primary]);
      },
    );

    test(
      'AUDIT-20261231-BUG-38 pre-scans held weapon types in later slots so earlier missing slot avoids duplicate type',
      () {
        final inventory = [
          const FillInInventoryItem(
            instanceId: 'prim-fusion',
            itemHash: 101,
            name: 'Riptide',
            slot: EquipmentSlot.primary,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Fusion Rifle',
            damageType: 'Stasis',
          ),
          const FillInInventoryItem(
            instanceId: 'prim-hc',
            itemHash: 102,
            name: 'Eyasluna',
            slot: EquipmentSlot.primary,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Hand Cannon',
            damageType: 'Stasis',
          ),
          const FillInInventoryItem(
            instanceId: 'spec-fusion',
            itemHash: 201,
            name: 'Cartesian Coordinate',
            slot: EquipmentSlot.special,
            isExotic: false,
            guardianClass: null,
            weaponType: 'Fusion Rifle',
            damageType: 'Solar',
          ),
        ];
        const requirement = FillInBuildRequirement(
          buildId: 'b-prescan',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'stasis',
          slots: [
            FillInSlotRequirement(slot: EquipmentSlot.primary, isExotic: false),
            FillInSlotRequirement(
              slot: EquipmentSlot.special,
              isExotic: false,
              exoticItemHash: null,
            ),
          ],
        );
        const match = FillInBuildResult(
          buildId: 'b-prescan',
          solipsismFlag: FillInSolipsismFlag.none,
          slots: [
            FillInSlotMatch(
              slot: EquipmentSlot.primary,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.special,
              isHeld: true,
              poolHeldCount: 1,
              cap: 1,
              exceedsCap: false,
            ),
          ],
        );

        for (var seed = 0; seed < 20; seed++) {
          final diffs = planFillInSubstitutes(
            match: match,
            requirement: requirement,
            inventory: inventory,
            currentLabels: const {
              EquipmentSlot.special: 'Cartesian Coordinate',
            },
            random: Random(seed),
          );
          final primary =
              diffs.singleWhere((d) => d.slot == EquipmentSlot.primary);
          expect(
            primary.substituteLabel,
            'Eyasluna',
            reason: 'must avoid Fusion Rifle already held in Special (seed $seed)',
          );
        }
      },
    );

    test(
      'AUDIT-20261231-BUG-38 _assignWithExotic forms 2pc set even when 0 legendaries are held',
      () {
        final inventory = <FillInInventoryItem>[
          const FillInInventoryItem(
            instanceId: 'exo-helm',
            itemHash: 9999,
            name: 'Crown of Tempests',
            slot: EquipmentSlot.helmet,
            isExotic: true,
            guardianClass: GuardianClass.warlock,
          ),
          // Set 900 available in arms + chest.
          const FillInInventoryItem(
            instanceId: 's900-arms',
            itemHash: 901,
            name: 'Set900 Arms',
            slot: EquipmentSlot.arms,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 900,
          ),
          const FillInInventoryItem(
            instanceId: 's900-chest',
            itemHash: 902,
            name: 'Set900 Chest',
            slot: EquipmentSlot.chest,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 900,
          ),
          // Unrelated noise legendaries across arms/chest/legs.
          for (var i = 0; i < 6; i++) ...[
            FillInInventoryItem(
              instanceId: 'noise-a-$i',
              itemHash: 1000 + i,
              name: 'Noise Arms $i',
              slot: EquipmentSlot.arms,
              isExotic: false,
              guardianClass: GuardianClass.warlock,
              armorSetHash: 100 + i,
            ),
            FillInInventoryItem(
              instanceId: 'noise-c-$i',
              itemHash: 2000 + i,
              name: 'Noise Chest $i',
              slot: EquipmentSlot.chest,
              isExotic: false,
              guardianClass: GuardianClass.warlock,
              armorSetHash: 200 + i,
            ),
            FillInInventoryItem(
              instanceId: 'noise-l-$i',
              itemHash: 3000 + i,
              name: 'Noise Legs $i',
              slot: EquipmentSlot.legs,
              isExotic: false,
              guardianClass: GuardianClass.warlock,
              armorSetHash: 300 + i,
            ),
          ],
        ];

        const requirement = FillInBuildRequirement(
          buildId: 'b-exo-set',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'arc',
          exoticArmorName: 'Crown of Tempests',
          slots: [
            FillInSlotRequirement(
              slot: EquipmentSlot.helmet,
              isExotic: true,
              exoticItemHash: 9999,
            ),
            FillInSlotRequirement(slot: EquipmentSlot.arms, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.chest, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.legs, isExotic: false),
          ],
        );
        const match = FillInBuildResult(
          buildId: 'b-exo-set',
          solipsismFlag: FillInSolipsismFlag.none,
          slots: [
            FillInSlotMatch(
              slot: EquipmentSlot.helmet,
              isHeld: true,
              poolHeldCount: 1,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.arms,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.chest,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.legs,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
          ],
        );

        for (var seed = 0; seed < 15; seed++) {
          final diffs = planFillInSubstitutes(
            match: match,
            requirement: requirement,
            inventory: inventory,
            currentLabels: const {EquipmentSlot.helmet: 'Crown of Tempests'},
            random: Random(seed),
          );
          final pickedIds = {
            for (final d in diffs)
              if (d.wouldSubstitute) d.substituteInstanceId,
          };
          expect(
            pickedIds.containsAll({'s900-arms', 's900-chest'}),
            isTrue,
            reason: 'must form 2pc Set 900 with 0 held legendaries (seed $seed)',
          );
        }
      },
    );

    test(
      'AUDIT-20261231-BUG-38 _assignFourPieceOrTwoPlusTwo picks feasible 2+2 sets rather than smallest-hash singletons',
      () {
        final inventory = <FillInInventoryItem>[
          // Low-hash singletons (hashes 1 and 2) that CANNOT reach 2pc!
          const FillInInventoryItem(
            instanceId: 'low1-h',
            itemHash: 11,
            name: 'Singleton1 Helm',
            slot: EquipmentSlot.helmet,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 1,
          ),
          const FillInInventoryItem(
            instanceId: 'low2-a',
            itemHash: 12,
            name: 'Singleton2 Arms',
            slot: EquipmentSlot.arms,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 2,
          ),
          // Higher-hash feasible 2+2: Set 500 on Helmet+Chest, Set 600 on Arms+Legs.
          const FillInInventoryItem(
            instanceId: 's500-h',
            itemHash: 501,
            name: 'Set500 Helm',
            slot: EquipmentSlot.helmet,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 500,
          ),
          const FillInInventoryItem(
            instanceId: 's500-c',
            itemHash: 502,
            name: 'Set500 Chest',
            slot: EquipmentSlot.chest,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 500,
          ),
          const FillInInventoryItem(
            instanceId: 's600-a',
            itemHash: 601,
            name: 'Set600 Arms',
            slot: EquipmentSlot.arms,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 600,
          ),
          const FillInInventoryItem(
            instanceId: 's600-l',
            itemHash: 602,
            name: 'Set600 Legs',
            slot: EquipmentSlot.legs,
            isExotic: false,
            guardianClass: GuardianClass.warlock,
            armorSetHash: 600,
          ),
        ];

        const requirement = FillInBuildRequirement(
          buildId: 'b-2p2',
          guardianClass: GuardianClass.warlock,
          subclassKey: 'solar',
          slots: [
            FillInSlotRequirement(slot: EquipmentSlot.helmet, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.arms, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.chest, isExotic: false),
            FillInSlotRequirement(slot: EquipmentSlot.legs, isExotic: false),
          ],
        );
        const match = FillInBuildResult(
          buildId: 'b-2p2',
          solipsismFlag: FillInSolipsismFlag.none,
          slots: [
            FillInSlotMatch(
              slot: EquipmentSlot.helmet,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.arms,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.chest,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
            FillInSlotMatch(
              slot: EquipmentSlot.legs,
              isHeld: false,
              poolHeldCount: 0,
              cap: 1,
              exceedsCap: false,
            ),
          ],
        );

        final diffs = planFillInSubstitutes(
          match: match,
          requirement: requirement,
          inventory: inventory,
          currentLabels: const {},
          random: Random(0),
        );
        final pickedIds = {
          for (final d in diffs) d.substituteInstanceId,
        };
        expect(
          pickedIds,
          {'s500-h', 's500-c', 's600-a', 's600-l'},
        );
      },
    );
  });
}
