/// Shared synthetic DIM-link fixture set → every registered consumer.
///
/// Validation-only: proves detail/grid, Fill In dry-run, Apply fingerprint,
/// Optimize, armor-pool/gap, and domain extract resolve consistently across
/// fixtures (a)–(f). Malformed (g) must surface an explicit error. No lib/
/// product changes.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_gear_tables.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page_place_mods.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_presentation.dart'
    hide placeDimMods, armorSlotWireFromModSlotCategory;
import 'package:destiny2_windows_host/dim_loadouts/dim_loadout_details_panel.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_build_mapper.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_cache_loader.dart';
import 'package:destiny2_windows_host/fill_in/fill_in_plan_one.dart';
import 'package:destiny2_windows_host/new_ui/apply/saved_build_fingerprint.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_build_card.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_armor_pool_tab.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_gap_report_tab.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_subclass_tab.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_weapons_tab.dart';
import 'package:destiny2_windows_host/new_ui/detail/subclass_plug_presentation.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/optimize/weapon_optimize_apply.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _repoFixture(String name) {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final candidate = File('${dir.path}/test/fixtures/dim-link/$name');
    if (candidate.existsSync()) return candidate.path;
    final marker = File('${dir.path}/scripts/ci/check-dim-link-raw-keys.mjs');
    if (marker.existsSync()) {
      final f = File('${dir.path}/test/fixtures/dim-link/$name');
      if (f.existsSync()) return f.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  fail(
    'missing fixture test/fixtures/dim-link/$name '
    '(cwd=${Directory.current.path})',
  );
}

Map<int, String> _catalogSlots() {
  final raw =
      jsonDecode(File(_repoFixture('catalog-slots.json')).readAsStringSync())
          as Map<String, Object?>;
  final map = raw['catalogSlotByHash'] as Map<String, Object?>;
  return {
    for (final e in map.entries) int.parse(e.key): e.value as String,
  };
}

CachedDimLoadout _loadoutFromFixture(String name) {
  final parsed = parseCachedDimLoadouts(
    File(_repoFixture(name)).readAsStringSync(),
  );
  if (!parsed.isOk || parsed.loadouts.isEmpty) {
    fail('$name must parse: ${parsed.detail}');
  }
  return parsed.loadouts.first;
}

MockBuild _matrixShell(CachedDimLoadout loadout) {
  return MockBuild(
    id: 'matrix_${loadout.shareId}',
    name: loadout.name,
    subclass: loadout.subclass?.name ?? '',
    exoticArmor: loadout.exotic?.name ?? '',
    exoticWeapon: '',
    slots: const [],
    loop: '${loadout.name} · synthetic',
    artifact: const MockArtifact(name: '—', season: '—'),
    setBonuses: const [],
    stats: const [],
    dimLink: 'https://dim.gg/${loadout.shareId}/Syn',
  );
}

/// Expected resolved snapshot — string literals only (never echo loadout).
class _Expected {
  const _Expected({
    required this.weapons,
    required this.armor,
    required this.mods,
    required this.subclass,
    required this.aspects,
    required this.fragments,
    this.fillInNoWeaponSlots = const {},
  });

  final Map<String, String> weapons;
  final Map<String, String> armor;
  final List<String> mods;
  final String subclass;
  final List<String> aspects;
  final List<String> fragments;

  /// Weapon wires that Fill In must report as `No weapon in DIM link`.
  final Set<String> fillInNoWeaponSlots;
}

const _expectedByFixture = <String, _Expected>{
  'a-full-build.json': _Expected(
    weapons: {
      'primary': 'Mint Retrograde',
      'special': 'Coldheart',
      'heavy': 'Refurbished A499',
    },
    armor: {
      'helmet': 'Cenotaph Mask',
      'arms': 'Syn Gauntlets',
      'chest': 'Syn Chest',
      'legs': 'Syn Legs',
      'class_item': 'Syn Bond',
    },
    mods: [
      'Harmonic Siphon',
      'Bolstering Detonation',
      'Powerful Attraction',
    ],
    subclass: 'Strand',
    aspects: ["Weaver's Trance", 'Mindspun Invocation'],
    fragments: [
      'Thread of Generation',
      'Thread of Warding',
      'Thread of Continuity',
    ],
  ),
  'b-exotic-weapon.json': _Expected(
    weapons: {'primary': 'Osteo Striga'},
    armor: {'helmet': 'Syn Helm'},
    mods: [],
    subclass: 'Void',
    aspects: [],
    fragments: [],
    fillInNoWeaponSlots: {'special', 'heavy'},
  ),
  'c-missing-weapon-slot.json': _Expected(
    weapons: {
      'primary': 'Mint Retrograde',
      'heavy': 'Refurbished A499',
    },
    armor: {'helmet': 'Syn Helm'},
    mods: [],
    subclass: 'Solar',
    aspects: [],
    fragments: [],
    fillInNoWeaponSlots: {'special'},
  ),
  'd-unknown-item-hash.json': _Expected(
    weapons: {},
    armor: {'helmet': 'Syn Helm'},
    mods: [],
    subclass: 'Arc',
    aspects: [],
    fragments: [],
    fillInNoWeaponSlots: {'primary', 'special', 'heavy'},
  ),
  'e-armor-only.json': _Expected(
    weapons: {},
    armor: {
      'arms': 'Osmiomancy Gloves',
      'helmet': 'Syn Helm',
      'chest': 'Syn Chest',
      'legs': 'Syn Legs',
      'class_item': 'Syn Bond',
    },
    mods: ['Ashes to Assets'],
    subclass: 'Stasis',
    aspects: [],
    fragments: [],
    fillInNoWeaponSlots: {'primary', 'special', 'heavy'},
  ),
  'f-subclass-no-fragments.json': _Expected(
    weapons: {},
    armor: {'helmet': 'Syn Helm'},
    mods: [],
    subclass: 'Prismatic',
    aspects: ['Hellion', 'Feed the Void'],
    fragments: [],
    fillInNoWeaponSlots: {'primary', 'special', 'heavy'},
  ),
};

Map<String, String> _weaponSnap(MockBuild enriched) {
  const weaponWire = {
    'Kinetic': 'primary',
    'Energy': 'special',
    'Power': 'heavy',
  };
  return {
    for (final r in buildsMockWeaponRows(build: enriched))
      if (r.itemName != 'Not in DIM link') weaponWire[r.slotLabel]!: r.itemName,
  };
}

Map<String, String> _armorSnap(MockBuild enriched) {
  const armorWire = {
    'Helmet': 'helmet',
    'Gauntlets': 'arms',
    'Chest': 'chest',
    'Legs': 'legs',
    'Class Item': 'class_item',
  };
  return {
    for (final r in buildsMockArmorRows(build: enriched))
      if (r.itemName != 'Missing') armorWire[r.slotLabel]!: r.itemName,
  };
}

List<FillInInventoryItem> _heldInventory(
  CachedDimLoadout loadout,
  Map<int, String> catalog,
) {
  final pieces = extractFillInPiecesFromDimLoadout(
    loadout,
    slotByItemHash: dimLoadoutSlotByItemHash(
      loadout,
      catalogSlotByHash: catalog,
    ),
  );
  return [
    for (final e in pieces.armorBySlot.entries)
      FillInInventoryItem(
        instanceId: 'a-${e.key.wireName}',
        itemHash: e.value.hash,
        name: e.value.name,
        slot: e.key,
        isExotic: e.value.isExotic,
        guardianClass: GuardianClass.warlock,
      ),
    for (final e in pieces.weaponsBySlot.entries)
      FillInInventoryItem(
        instanceId: 'w-${e.key.wireName}',
        itemHash: e.value.hash,
        name: e.value.name,
        slot: e.key,
        isExotic: e.value.isExotic,
        guardianClass: null,
      ),
    // Filler weapons so missing DIM slots still plan substitutes.
    const FillInInventoryItem(
      instanceId: 'w-fill-k',
      itemHash: 9101,
      name: "Randy's Throwing Knife",
      slot: EquipmentSlot.primary,
      isExotic: false,
      guardianClass: null,
      weaponType: 'Scout Rifle',
      damageType: 'Kinetic',
    ),
    const FillInInventoryItem(
      instanceId: 'w-fill-e',
      itemHash: 9102,
      name: 'Tatara Gaze',
      slot: EquipmentSlot.special,
      isExotic: false,
      guardianClass: null,
      weaponType: 'Sniper Rifle',
      damageType: 'Solar',
    ),
    const FillInInventoryItem(
      instanceId: 'w-fill-p',
      itemHash: 9103,
      name: "Temptation's Hook",
      slot: EquipmentSlot.heavy,
      isExotic: false,
      guardianClass: null,
      weaponType: 'Sword',
      damageType: 'Arc',
    ),
  ];
}

/// Real [analyzeBuildGaps] against a synthetic vault that omits the exotic.
BuildGapReport _gapFromFixture({
  required CachedDimLoadout loadout,
  required Map<int, String> catalog,
}) {
  final pieces = extractFillInPiecesFromDimLoadout(
    loadout,
    slotByItemHash: dimLoadoutSlotByItemHash(
      loadout,
      catalogSlotByHash: catalog,
    ),
  );
  final exoticName = (pieces.exoticArmorName ?? '').trim();
  final exoticHash = pieces.exoticArmorHash;
  if (exoticName.isEmpty || exoticHash == null) {
    return const BuildGapReport(
      ideal: BuildGapIdealRequirements(),
      gaps: [],
    );
  }

  // Legendaries only — exotic absent so the gap analyzer reports missingExotic.
  final candidates = <CandidatePiece>[
    for (final slot in EquipmentSlot.armorSlots)
      CandidatePiece(
        slot: slot,
        itemHash: 800000 + slot.index,
        instanceId: 'gap-leg-${slot.wireName}',
        itemName: 'Syn Legendary ${slot.wireName}',
        isExotic: false,
        setBonusKey: 'SynSet',
        statValues: const {
          ArmorStatName.health: 20,
          ArmorStatName.melee: 10,
          ArmorStatName.grenade: 10,
          ArmorStatName.superStat: 10,
          ArmorStatName.classStat: 10,
          ArmorStatName.weapons: 10,
        },
      ),
  ];
  return analyzeBuildGaps(
    BuildGapAnalysisInput(
      candidates: candidates,
      constraints: KitConstraints(
        lockedExoticItemHash: exoticHash,
        lockedExoticEquivalentHashes: {exoticHash},
      ),
      lockedExoticName: exoticName,
    ),
  );
}

List<FillInInventoryItem> _armorPoolFromFixture(
  CachedDimLoadout loadout,
  Map<int, String> catalog,
) {
  final pieces = extractFillInPiecesFromDimLoadout(
    loadout,
    slotByItemHash: dimLoadoutSlotByItemHash(
      loadout,
      catalogSlotByHash: catalog,
    ),
  );
  return [
    for (final e in pieces.armorBySlot.entries)
      FillInInventoryItem(
        instanceId: 'pool-${e.key.wireName}',
        itemHash: e.value.hash,
        name: e.value.name,
        slot: e.key,
        isExotic: e.value.isExotic,
        guardianClass: GuardianClass.warlock,
        armorSetHash: e.value.isExotic ? null : 501,
        location: 'vault',
        statValues: const {
          ArmorStatName.health: 20,
          ArmorStatName.weapons: 10,
        },
      ),
    // Pad remaining slots so coverage / pool UI has a full synthetic set.
    for (final slot in EquipmentSlot.armorSlots)
      if (!pieces.armorBySlot.containsKey(slot))
        FillInInventoryItem(
          instanceId: 'pool-pad-${slot.wireName}',
          itemHash: 810000 + slot.index,
          name: 'Syn Pad ${slot.wireName}',
          slot: slot,
          isExotic: false,
          guardianClass: GuardianClass.warlock,
          armorSetHash: 501,
          location: 'vault',
          statValues: const {
            ArmorStatName.health: 18,
            ArmorStatName.weapons: 8,
          },
        ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = _catalogSlots();

  group('fixture set parse', () {
    test('(a)–(f) parse ok with literal loadout counts', () {
      final okByFixture = <String, int>{};
      for (final name in _expectedByFixture.keys) {
        final parsed = parseCachedDimLoadouts(
          File(_repoFixture(name)).readAsStringSync(),
        );
        if (!parsed.isOk) {
          fail('$name must parse: ${parsed.detail}');
        }
        okByFixture[name] = parsed.loadouts.length;
      }
      expect(
        okByFixture,
        equals({
          for (final name in _expectedByFixture.keys) name: 1,
        }),
      );
    });

    test('(g) malformed → explicit unreadable, never empty build', () {
      final malformed = parseCachedDimLoadouts(
        File(_repoFixture('g-malformed-truncated.json')).readAsStringSync(),
      );
      expect(malformed.status, CachedDimLoadoutsParseStatus.unreadable);
      expect(malformed.catalog, isNull);
      expect(malformed.loadouts, isEmpty);
      final detail = malformed.detail?.trim() ?? '';
      if (detail.isEmpty) {
        fail('malformed fixture must surface a non-empty parse detail');
      }
      expect(detail.toLowerCase(), contains('json'));
    });
  });

  group('consumer-level malformed link', () {
    testWidgets('unreadable panel shows visible error, not empty build',
        (tester) async {
      final base = buildFlapTheme(brightness: Brightness.dark);
      await tester.pumpWidget(
        MaterialApp(
          theme: base.copyWith(
            extensions: <ThemeExtension<dynamic>>[
              base.extension<FlapPalette>()!,
            ],
          ),
          home: const Scaffold(
            body: DimLoadoutDetailsPanel(
              status: DimLoadoutsPanelStatus.unreadable,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('dim_loadout_details_unreadable')), findsOneWidget);
      expect(find.text('DIM link details unreadable'), findsOneWidget);
      expect(find.text('DIM LINK DETAILS'), findsNothing);
    });
  });

  for (final entry in _expectedByFixture.entries) {
    final fixtureName = entry.key;
    final expected = entry.value;

    group('consumers · $fixtureName', () {
      late CachedDimLoadout loadout;
      late MockBuild enriched;
      late ({List<String> abilities, List<String> aspects, List<String> fragments})
          plugs;

      setUp(() {
        loadout = _loadoutFromFixture(fixtureName);
        enriched = enrichMockBuildFromDimLoadout(
          _matrixShell(loadout),
          loadout: loadout,
          catalogSlotByHash: catalog,
        );
        plugs = splitSubclassPlugs(loadout.subclassPlugs);
      });

      test('domain-resolve + detail-grid agree on literal snap', () {
        final pieces = extractFillInPiecesFromDimLoadout(
          loadout,
          slotByItemHash: dimLoadoutSlotByItemHash(
            loadout,
            catalogSlotByHash: catalog,
          ),
        );
        expect(
          {
            for (final e in pieces.weaponsBySlot.entries)
              e.key.wireName: e.value.name,
          },
          expected.weapons,
        );
        expect(
          {
            for (final e in pieces.armorBySlot.entries)
              e.key.wireName: e.value.name,
          },
          expected.armor,
        );
        expect(_weaponSnap(enriched), expected.weapons);
        expect(_armorSnap(enriched), expected.armor);
        expect(enriched.subclass, expected.subclass);
        expect(plugs.aspects, expected.aspects);
        expect(plugs.fragments, expected.fragments);
        expect(
          [
            for (final m in loadout.mods)
              if (m.name.trim().isNotEmpty) m.name.trim(),
          ],
          expected.mods,
        );
      });

      test('match driver binds unique shareId', () {
        const shareByFixture = {
          'a-full-build.json': 'syn-dim-a-full',
          'b-exotic-weapon.json': 'syn-dim-b-exotic-weapon',
          'c-missing-weapon-slot.json': 'syn-dim-c-missing-weapon',
          'd-unknown-item-hash.json': 'syn-dim-d-unknown-hash',
          'e-armor-only.json': 'syn-dim-e-armor-only',
          'f-subclass-no-fragments.json': 'syn-dim-f-no-fragments',
        };
        const nameByFixture = {
          'a-full-build.json': 'Synthetic Full Build',
          'b-exotic-weapon.json': 'Synthetic Exotic Weapon',
          'c-missing-weapon-slot.json': 'Synthetic Missing Energy',
          'd-unknown-item-hash.json': 'Synthetic Unknown Hash',
          'e-armor-only.json': 'Synthetic Armor Only',
          'f-subclass-no-fragments.json': 'Synthetic No Fragments',
        };
        final shareId = shareByFixture[fixtureName]!;
        final match = matchCachedDimLoadout(
          dimLink: 'https://dim.gg/$shareId/Syn',
          loadouts: [loadout],
        );
        expect(match.kind, CachedDimLoadoutMatchKind.matched);
        expect(match.loadout?.shareId, shareId);
        expect(match.loadout?.name, nameByFixture[fixtureName]);
      });

      test('fill-in-dry-run weapons match literals / No weapon slots', () async {
        final planned = await planFillInForBuild(
          build: _matrixShell(loadout),
          loadCaches: () async =>
              FillInCacheLoadResult.ok(_heldInventory(loadout, catalog)),
          dimLoadout: loadout,
          catalogSlotByHash: catalog,
          random: Random(0),
        );
        if (planned == null) {
          fail('planFillInForBuild returned null for $fixtureName');
        }
        final weaponDiffs = [
          for (final d in planned.diffs)
            if (EquipmentSlot.weaponSlots.contains(d.slot)) d,
        ];
        final labels = {
          for (final d in weaponDiffs) d.slot.wireName: d.currentLabel,
        };
        for (final e in expected.weapons.entries) {
          expect(labels[e.key], e.value, reason: '$fixtureName ${e.key}');
        }
        for (final wire in expected.fillInNoWeaponSlots) {
          expect(
            labels[wire],
            kFillInNoWeaponInDimLink,
            reason: '$fixtureName missing $wire',
          );
        }
        if (fixtureName == 'a-full-build.json') {
          expect(
            weaponDiffs.every((d) => d.currentLabel != kFillInNoWeaponInDimLink),
            isTrue,
          );
          expect(
            weaponDiffs.every((d) => d.isHeld && !d.wouldSubstitute),
            isTrue,
          );
        }
      });

      test('apply-dry-run fingerprint matches literal weapons/armor/subclass', () {
        final worn = wornLoadoutFromSavedBuild(
          build: enriched,
          dimLoadout: loadout,
          catalogSlotByHash: catalog,
        );
        if (worn == null) {
          fail('wornLoadoutFromSavedBuild null for $fixtureName');
        }
        const wornWeapon = {
          'primary': 'kinetic',
          'special': 'energy',
          'heavy': 'power',
        };
        expect(
          {
            for (final e in worn.weapons.entries)
              if ((e.value.name ?? '').trim().isNotEmpty)
                e.key: e.value.name!.trim(),
          },
          {
            for (final e in expected.weapons.entries)
              wornWeapon[e.key]!: e.value,
          },
        );
        expect(
          {
            for (final e in worn.armor.entries)
              if ((e.value.name ?? '').trim().isNotEmpty)
                e.key: e.value.name!.trim(),
          },
          expected.armor,
        );
        expect(worn.subclass.name?.trim() ?? '', expected.subclass);
      });

      test('optimize consumer keywords + slots from enrichment', () {
        final keywords = weaponOptimizeKeywordsForBuild(enriched);
        if (expected.subclass.isNotEmpty) {
          expect(keywords, contains(expected.subclass));
        }
        expect(
          {
            for (final s in enriched.slots)
              if (s.slot == 'primary' ||
                  s.slot == 'special' ||
                  s.slot == 'heavy')
                s.slot: s.pieceName,
          },
          expected.weapons,
        );
      });

      test('armor-pool-gap: placeDimMods + analyzeBuildGaps + pool coverage',
          () async {
        final placed = placeDimMods(mods: loadout.mods, build: enriched);
        final armorRows = buildsMockArmorRows(
          build: enriched,
          modsBySlot: placed.bySlot,
        );
        expect(
          {
            for (final r in armorRows)
              if (r.itemName != 'Missing')
                {
                  'Helmet': 'helmet',
                  'Gauntlets': 'arms',
                  'Chest': 'chest',
                  'Legs': 'legs',
                  'Class Item': 'class_item',
                }[r.slotLabel]!: r.itemName,
          },
          expected.armor,
        );
        for (final mod in expected.mods) {
          final placedNames = [
            for (final list in placed.bySlot.values) ...list,
          ];
          expect(
            placedNames.any((n) => n.contains(mod)),
            isTrue,
            reason: 'mod $mod for $fixtureName',
          );
        }

        final gap = _gapFromFixture(loadout: loadout, catalog: catalog);
        if (fixtureName == 'a-full-build.json') {
          expect(
            [
              for (final g in gap.gaps) (g.kind, g.exoticName),
            ],
            equals([(BuildGapKind.missingExotic, 'Cenotaph Mask')]),
          );
          expect(gap.gaps.single.summary, contains('Cenotaph Mask'));
        } else if (fixtureName == 'e-armor-only.json') {
          expect(
            [
              for (final g in gap.gaps) (g.kind, g.exoticName),
            ],
            equals([(BuildGapKind.missingExotic, 'Osmiomancy Gloves')]),
          );
        } else {
          expect(gap.gaps, isEmpty);
        }

        final pool = _armorPoolFromFixture(loadout, catalog);
        final optimize = BuildsOptimizeController(
          loadArmorItems: () async => pool,
          knownSetKeys: const {'set:501'},
        );
        await optimize.refreshArmorCsv();
        expect(optimize.disabledReason, isNull);
        expect(optimize.armorItems, isNotEmpty);
        final coverage = optimize.coverageForClass(GuardianClass.warlock);
        if (coverage == null) {
          fail('coverageForClass null with synthetic armor pool');
        }
        expect(coverage.setUniverseCount, greaterThanOrEqualTo(1));
        for (final name in expected.armor.values) {
          expect(
            optimize.armorItems.any((i) => i.name == name),
            isTrue,
            reason: 'armor pool missing $name',
          );
        }
      });

      testWidgets('detail/grid widgets show literal gear', (tester) async {
        String? exoticWeapon;
        for (final name in expected.weapons.values) {
          if (name == 'Coldheart' || name == 'Osteo Striga') {
            exoticWeapon = name;
            break;
          }
        }
        final exoticArmorLabel = expected.armor['helmet'] == 'Cenotaph Mask'
            ? 'Cenotaph Mask'
            : (expected.armor['arms'] == 'Osmiomancy Gloves'
                ? 'Osmiomancy Gloves'
                : '—');
        final derived = BuildsMockDerivedName(
          classLabel: 'Warlock',
          elementLabel:
              enriched.subclass.trim().isEmpty ? '—' : enriched.subclass,
          superLabel: null,
          exoticArmor: exoticArmorLabel,
          exoticWeapon: exoticWeapon ?? '—',
          synergy: null,
          duplicateSuffix: null,
          sourceName: loadout.name,
        );
        final gap = _gapFromFixture(loadout: loadout, catalog: catalog);
        final pool = _armorPoolFromFixture(loadout, catalog);
        final optimize = BuildsOptimizeController(
          loadArmorItems: () async => pool,
          knownSetKeys: const {'set:501'},
        );
        await optimize.refreshArmorCsv();
        // Consumer-path inputs (resolved), not expected.* literals.
        final placedMods = placeDimMods(
          mods: loadout.mods,
          build: enriched,
        );

        final base = buildFlapTheme(brightness: Brightness.dark);
        await tester.pumpWidget(
          MaterialApp(
            theme: base.copyWith(
              extensions: <ThemeExtension<dynamic>>[
                base.extension<FlapPalette>()!,
                NewUiTokens.dark,
              ],
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    SizedBox(
                      width: 360,
                      height: 280,
                      child: NewUiBuildCard(
                        loadout: enriched,
                        derivedName: derived,
                      ),
                    ),
                    SizedBox(
                      height: 420,
                      child: NewUiWeaponsTab(
                        loadout: enriched,
                        rankBySynergy: false,
                        onSynergyChanged: (_) {},
                      ),
                    ),
                    BuildsMockArmorTable(
                      rows: buildsMockArmorRows(build: enriched),
                    ),
                    SizedBox(
                      height: 720,
                      child: NewUiSubclassTab(
                        subclass: enriched.subclass,
                        abilities: subclassPlugsFromNames(plugs.abilities),
                        aspects: subclassPlugsFromNames(plugs.aspects),
                        fragments: subclassPlugsFromNames(plugs.fragments),
                        rankBySynergy: false,
                        onSynergyChanged: (_) {},
                        armorModsBySlot: placedMods.bySlot,
                        artifactPerks: const [],
                      ),
                    ),
                    if (gap.hasGaps) ...[
                      SizedBox(
                        height: 640,
                        child: NewUiGapReportTab(report: gap),
                      ),
                    ] else
                      SizedBox(
                        height: 120,
                        child: NewUiGapReportTab(report: gap),
                      ),
                    SizedBox(
                      height: 360,
                      child: NewUiArmorPoolTab(
                        controller: optimize,
                        guardianClass: GuardianClass.warlock,
                        onUseResult: (_) async {},
                        onCancel: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final missingWeapons = [
          for (final name in expected.weapons.values)
            if (find.text(name).evaluate().isEmpty) name,
        ];
        if (missingWeapons.isNotEmpty) {
          fail('weapon widgets missing for $fixtureName: $missingWeapons');
        }
        if (expected.weapons.length == 3) {
          expect(find.text('Not in DIM link'), findsNothing);
        }
        final missingArmor = [
          for (final name in expected.armor.values)
            if (find.text(name).evaluate().isEmpty) name,
        ];
        if (missingArmor.isNotEmpty) {
          fail('armor widgets missing for $fixtureName: $missingArmor');
        }
        if (expected.subclass.isNotEmpty) {
          expect(
            find.textContaining(expected.subclass),
            findsWidgets,
            reason: 'subclass $fixtureName',
          );
        }
        final missingAspects = [
          for (final a in expected.aspects)
            if (find.text(a).evaluate().isEmpty) a,
        ];
        if (missingAspects.isNotEmpty) {
          fail('aspect widgets missing for $fixtureName: $missingAspects');
        }
        final missingFragments = [
          for (final f in expected.fragments)
            if (find.text(f).evaluate().isEmpty) f,
        ];
        if (missingFragments.isNotEmpty) {
          fail('fragment widgets missing for $fixtureName: $missingFragments');
        }
        final missingMods = [
          for (final m in expected.mods)
            if (find.textContaining(m).evaluate().isEmpty) m,
        ];
        if (missingMods.isNotEmpty) {
          fail('mod widgets missing for $fixtureName: $missingMods');
        }
        if (gap.gaps.isNotEmpty) {
          expect(
            find.textContaining('Exotic'),
            findsWidgets,
            reason: 'gap copy $fixtureName',
          );
          expect(
            find.byKey(const Key('new_ui_detail_gap')),
            findsOneWidget,
          );
        } else {
          expect(
            find.byKey(const Key('new_ui_detail_gap_empty')),
            findsOneWidget,
          );
        }
        expect(
          find.byKey(const Key('new_ui_detail_armor_pool')),
          findsOneWidget,
        );
      });
    });
  }
}
