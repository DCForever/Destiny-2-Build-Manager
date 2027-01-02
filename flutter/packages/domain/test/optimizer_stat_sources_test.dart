/// BUG-20261218-019 regression: Optimize stat totals use base armor only.
///
/// Daniel, Dec 19, 2026 2:25 PM ET: "CSV values are base plus tuning deltas".
/// So an Optimize piece counts as its DIM "(Base)" stats plus the tuning
/// deltas of the tuning mod socketed on that piece. The tuning mod shows up in
/// the CSV "Perks N" columns ("'+Weapons / -Health*"). The tuned columns
/// (Weapons, Health, ...) also include stat mods and masterwork, so they are
/// NOT the target.
///
/// Synthetic rows only; ids are fake 19-digit values.
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

const _header =
    'Name,Hash,Id,Tag,Rarity,Tier,Type,Source,Equippable,Power,Energy Capacity,'
    'Archetype,Tertiary Stat,Tuning Stat,Masterwork Tier,Owner,Locked,Equipped,'
    'Holofoil,Year,Season,Event,Weapons,Health,Class,Grenade,Super,Melee,Total,'
    'Weapons (Base),Health (Base),Class (Base),Grenade (Base),Super (Base),'
    'Melee (Base),Total (Base),Seasonal Mod,Loadouts,Notes,Perks 0,Perks 1,'
    'Perks 2,Perks 3,Perks 4,Perks 5,Perks 6,Perks 7,Perks 8';

const _headerNoPerks =
    'Name,Hash,Id,Tag,Rarity,Tier,Type,Source,Equippable,Power,'
    'Energy Capacity,Archetype,Tertiary Stat,Tuning Stat,Masterwork Tier,'
    'Owner,Locked,Equipped,Holofoil,Year,Season,Event,Weapons,Health,Class,'
    'Grenade,Super,Melee,Total,Weapons (Base),Health (Base),Class (Base),'
    'Grenade (Base),Super (Base),Melee (Base),Total (Base),Seasonal Mod,'
    'Loadouts,Notes';

/// One armor row. [tuned] and [base] are Weapons,Health,Class,Grenade,Super,Melee.
String _row(
  String name,
  int hash,
  String id,
  String type, {
  required List<int> tuned,
  required List<int> base,
  String tuningStat = '',
  List<String> perks = const [],
  bool includePerks = true,
}) {
  final tunedTotal = tuned.fold<int>(0, (a, b) => a + b);
  final baseTotal = base.fold<int>(0, (a, b) => a + b);
  final core = '$name,$hash,"""$id""",,Legendary,5,$type,legendaryengram,Warlock,'
      '2000,11,,,$tuningStat,5,Vault,false,false,,,,,'
      '${tuned.join(',')},$tunedTotal,${base.join(',')},$baseTotal,,,';
  if (!includePerks) return core;
  final perkCells = [
    for (var i = 0; i < 9; i++) i < perks.length ? '"${perks[i]}"' : '',
  ];
  return '$core,${perkCells.join(',')}';
}

List<FillInInventoryItem> _mustParseArmorCsv(String csv) {
  final parsed = parseDimArmorCsv(csv);
  expect(parsed.isOk, isTrue, reason: parsed.error);
  return parsed.items!;
}

Map<ArmorStatName, int> _optimizeCsv(
  List<String> rows, {
  String header = _header,
}) {
  final items = _mustParseArmorCsv([header, ...rows].join('\n'));
  expect(items, hasLength(5));
  final candidates = candidatesFromDimArmorItems(
    items: items,
    guardianClass: GuardianClass.warlock,
  );
  final response = optimizeArmorCore(ArmorOptimizeRequest(
    candidates: candidates,
    maxResults: 50,
  ));
  expect(response.combinations, hasLength(1));
  return response.combinations.single.estimatedStats;
}

const _slots = <(String, String)>[
  ('Techsec Helmet', 'Helmet'),
  ('Techsec Gauntlets', 'Gauntlets'),
  ('Techsec Chest', 'Chest Armor'),
  ('Techsec Legs', 'Leg Armor'),
  ('Techsec Bond', 'Warlock Bond'),
];

List<String> _fiveRows({
  required List<int> tuned,
  required List<int> base,
  String tuningStat = '',
  List<String> perks = const [],
  bool includePerks = true,
}) {
  return [
    for (var i = 0; i < _slots.length; i++)
      _row(
        _slots[i].$1,
        111001 + i,
        '200000000000000000${i + 1}',
        _slots[i].$2,
        tuned: tuned,
        base: base,
        tuningStat: tuningStat,
        perks: perks,
        includePerks: includePerks,
      ),
  ];
}

void main() {
  test('Optimize piece stats are CSV base plus the socketed tuning deltas', () {
    // Base:  Weapons 25, Health 20, Class 15, Grenade 10, Super 6, Melee 6.
    // Tuned: Weapons 32, Health 22, Class 18, Grenade 10, Super 8, Melee 6.
    // Tuned - base = +7, +2, +3, 0, +2, 0: stat mods / masterwork plus the
    // directional tuning "'+Weapons / -Health*" (+5 Weapons, -5 Health).
    // Expected per piece = base + tuning: Weapons 30, Health 15, Class 15,
    // Grenade 10, Super 6, Melee 6.
    final stats = _optimizeCsv(
      _fiveRows(
        tuned: const [32, 22, 18, 10, 8, 6],
        base: const [25, 20, 15, 10, 6, 6],
        tuningStat: 'Weapons',
        perks: const ["'Super Mod*", "'+Weapons / -Health*"],
      ),
    );
    expect(
      stats[ArmorStatName.weapons],
      5 * 30,
      reason:
          'BUG-019: Weapons should be base 25 plus the +5 tuning delta = 30 per piece',
    );
    expect(
      stats[ArmorStatName.health],
      5 * 15,
      reason:
          'BUG-019: Health should be base 20 plus the -5 tuning delta = 15 per piece, not the tuned column 22',
    );
    expect(
      stats[ArmorStatName.classStat],
      5 * 15,
      reason:
          'BUG-019: Class has no tuning delta, so it stays at base 15, not the tuned column 18',
    );
  });

  test('Optimize piece stats stay at CSV base when no tuning mod is socketed',
      () {
    // Tuned Weapons 30 / Health 25, base Weapons 25 / Health 20, no tuning
    // perk in Perks.
    final stats = _optimizeCsv(
      _fiveRows(
        tuned: const [30, 25, 20, 10, 8, 6],
        base: const [25, 20, 15, 10, 6, 6],
      ),
    );
    expect(
      stats[ArmorStatName.weapons],
      5 * 25,
      reason:
          'BUG-019: with no tuning mod, Weapons stays at base 25; the tuned column (mods/masterwork) does not count',
    );
    expect(stats[ArmorStatName.health], 5 * 20,
        reason: 'BUG-019: with no tuning mod, Health stays at base 20');
  });

  test('Optimize applies +Health / -Super; CSV without Perks stays at base', () {
    final tunedHealth = _optimizeCsv(
      _fiveRows(
        tuned: const [30, 28, 18, 10, 4, 6],
        base: const [25, 20, 15, 10, 6, 6],
        perks: const ["'+Health / -Super*"],
      ),
    );
    expect(tunedHealth[ArmorStatName.health], equals(5 * 25),
        reason: 'BUG-019: Health base 20 +5 tuning');
    expect(tunedHealth[ArmorStatName.superStat], equals(5 * 1),
        reason: 'BUG-019: Super base 6 -5 tuning');
    expect(tunedHealth[ArmorStatName.weapons], equals(5 * 25),
        reason: 'BUG-019: untuned Weapons stays at base, not tuned 30');

    final noPerksCols = _optimizeCsv(
      _fiveRows(
        tuned: const [30, 25, 20, 10, 8, 6],
        base: const [25, 20, 15, 10, 6, 6],
        includePerks: false,
      ),
      header: _headerNoPerks,
    );
    expect(noPerksCols[ArmorStatName.grenade], equals(5 * 10),
        reason: 'BUG-019: CSV without Perks N stays on base grenade');
  });

  test('Fill In keeps base stats; Balanced Tuning invents no deltas', () {
    final item = _mustParseArmorCsv(
      [
        _header,
        ..._fiveRows(
          tuned: const [32, 22, 18, 10, 8, 6],
          base: const [25, 20, 15, 10, 6, 6],
          perks: const ["'+Weapons / -Health*"],
        ),
      ].join('\n'),
    ).first;
    expect(item.statValues[ArmorStatName.weapons], equals(25),
        reason: 'Fill In / build detail read base, not base+tuning');
    expect(item.statValues[ArmorStatName.health], equals(20),
        reason: 'Fill In health stays at CSV base');
    expect(item.perkTags, isNotEmpty);
    final cand = candidatesFromDimArmorItems(
      items: [item],
      guardianClass: GuardianClass.warlock,
    ).single;
    expect(cand.statValues[ArmorStatName.weapons], equals(30),
        reason: 'Optimize candidate applies +5 Weapons tuning');
    expect(cand.statValues[ArmorStatName.health], equals(15),
        reason: 'Optimize candidate applies -5 Health tuning');

    expect(
      directionalTuningDeltasFromPerkTags(
        const ['Balanced Tuning*', 'Balanced Tuning'],
      ),
      isEmpty,
      reason: 'BUG-019: Balanced Tuning has no fixed CSV-name deltas',
    );
  });

  group('AUDIT-20261231-BUG-40', () {
    const headerNoBase =
        'Name,Hash,Id,Tag,Rarity,Tier,Type,Source,Equippable,Power,'
        'Energy Capacity,Archetype,Tertiary Stat,Tuning Stat,Masterwork Tier,'
        'Owner,Locked,Equipped,Holofoil,Year,Season,Event,Weapons,Health,'
        'Class,Grenade,Super,Melee,Total,Seasonal Mod,Loadouts,Notes,'
        'Perks 0,Perks 1,Perks 2,Perks 3,Perks 4,Perks 5,Perks 6,Perks 7,'
        'Perks 8';

    String rowNoBase(
      String name,
      int hash,
      String id,
      String type, {
      required List<int> tuned,
      List<String> perks = const [],
    }) {
      final tunedTotal = tuned.fold<int>(0, (a, b) => a + b);
      final perkCells = [
        for (var i = 0; i < 9; i++) i < perks.length ? '"${perks[i]}"' : '',
      ];
      return '$name,$hash,"""$id""",,Legendary,5,$type,legendaryengram,Warlock,'
          '2000,11,,,,5,Vault,false,false,,,,,'
          '${tuned.join(',')},$tunedTotal,,,,${perkCells.join(',')}';
    }

    test('does not double-count tuning deltas when (Base) columns are absent',
        () {
      // Tuned stats already include +5 Weapons / -5 Health (30 / 15).
      final items = _mustParseArmorCsv(
        [
          headerNoBase,
          rowNoBase(
            'Techsec Helmet',
            111001,
            '3000000000000000001',
            'Helmet',
            tuned: const [30, 15, 15, 10, 6, 6],
            perks: const ["'+Weapons / -Health*"],
          ),
        ].join('\n'),
      );
      final cand = candidatesFromDimArmorItems(
        items: items,
        guardianClass: GuardianClass.warlock,
      ).single;
      expect(cand.statValues[ArmorStatName.weapons], equals(30));
      expect(cand.statValues[ArmorStatName.health], equals(15));
    });

    test('ignores unequipped Tier 5 directional tuning plugs without * marker',
        () {
      final itemsWithEquippedSecond = _mustParseArmorCsv(
        [
          _header,
          _row(
            'Techsec Helmet',
            111001,
            '3000000000000000002',
            'Helmet',
            tuned: const [30, 15, 15, 10, 6, 6],
            base: const [25, 20, 15, 10, 6, 6],
            perks: const ["'+Class / -Melee", "'+Weapons / -Health*"],
          ),
        ].join('\n'),
      );
      final candSecond = candidatesFromDimArmorItems(
        items: itemsWithEquippedSecond,
        guardianClass: GuardianClass.warlock,
      ).single;
      expect(candSecond.statValues[ArmorStatName.weapons], equals(30));
      expect(candSecond.statValues[ArmorStatName.health], equals(15));
      expect(candSecond.statValues[ArmorStatName.classStat], equals(15));
      expect(candSecond.statValues[ArmorStatName.melee], equals(6));

      final itemsBalancedEquipped = _mustParseArmorCsv(
        [
          _header,
          _row(
            'Techsec Gauntlets',
            111002,
            '3000000000000000003',
            'Gauntlets',
            tuned: const [25, 20, 15, 10, 6, 6],
            base: const [25, 20, 15, 10, 6, 6],
            perks: const ["'+Class / -Melee", 'Balanced Tuning*'],
          ),
        ].join('\n'),
      );
      final candBalanced = candidatesFromDimArmorItems(
        items: itemsBalancedEquipped,
        guardianClass: GuardianClass.warlock,
      ).single;
      expect(candBalanced.statValues[ArmorStatName.classStat], equals(15));
      expect(candBalanced.statValues[ArmorStatName.melee], equals(6));
    });

    test('clamps armorStatsBasePlusTuningDeltas to >= 0', () {
      final merged = armorStatsBasePlusTuningDeltas(
        const <ArmorStatName, int>{
          ArmorStatName.weapons: 25,
          ArmorStatName.health: 2,
          ArmorStatName.superStat: 0,
        },
        const <ArmorStatName, int>{
          ArmorStatName.weapons: 5,
          ArmorStatName.health: -5,
          ArmorStatName.superStat: -5,
          ArmorStatName.melee: -5,
        },
      );
      expect(merged[ArmorStatName.weapons], equals(30));
      expect(merged[ArmorStatName.health], equals(0));
      expect(merged[ArmorStatName.superStat], equals(0));
      expect(merged[ArmorStatName.melee], equals(0));
    });
  });
}
