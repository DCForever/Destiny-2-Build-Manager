/// BUG-20261218-022: synced Optimize pool stats = base + tuning.
///
/// Daniel, Dec 19, 2026 2:50 PM ET: "Work back to base stats, then add tuning".
library;

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_synced_stats.dart';
import 'package:flutter_test/flutter_test.dart';

const _grenade = 1735777505;
const _superStat = 144602215;
const _health = 392767087;
const _melee = 4244567218;
const _classStat = 1943323491;
const _weapons = 2996146975;

/// Synthetic plug defs: base roll + general mod + masterwork + tuning.
Map<int, PlugStatSource> _plugDefs() => {
      1: const PlugStatSource(
        plugCategoryIdentifier: 'armor_stats',
        investmentStats: [
          PlugInvestmentStat(statTypeHash: _weapons, value: 20),
        ],
      ),
      2: const PlugStatSource(
        plugCategoryIdentifier: 'armor_stats',
        investmentStats: [
          PlugInvestmentStat(statTypeHash: _health, value: 15),
        ],
      ),
      3: const PlugStatSource(
        plugCategoryIdentifier: 'armor_stats',
        investmentStats: [
          PlugInvestmentStat(statTypeHash: _classStat, value: 10),
        ],
      ),
      4: const PlugStatSource(
        plugCategoryIdentifier: 'enhancements.v2_general',
        investmentStats: [
          PlugInvestmentStat(statTypeHash: _weapons, value: 10),
        ],
      ),
      5: const PlugStatSource(
        plugCategoryIdentifier: 'v460.plugs.armor.masterworks',
        investmentStats: [
          PlugInvestmentStat(
            statTypeHash: _melee,
            value: 5,
            isConditionallyActive: true,
          ),
        ],
      ),
      6: const PlugStatSource(
        plugCategoryIdentifier:
            'core.gear_systems.armor_tiering.plugs.tuning.mods',
        investmentStats: [
          PlugInvestmentStat(statTypeHash: _grenade, value: 5),
          PlugInvestmentStat(statTypeHash: _superStat, value: -5),
        ],
      ),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final resolve = plugStatResolverFromMap(_plugDefs());
  const plugHashes = <int>[1, 2, 3, 4, 5, 6];

  // Live ItemStats = base + mod + MW + tuning.
  const current = <String, Object?>{
    'Weapons': 30, // 20 base + 10 mod
    'Health': 15,
    'Class': 10,
    'Grenade': 5, // 0 base + 5 tuning
    'Super': -5, // 0 base - 5 tuning
    'Melee': 5, // 0 base + 5 MW
  };

  test(
      'synced pool stats equal base plus tuning when plug contributions resolve',
      () {
    final pool = syncedArmorPoolStatValues(
      currentStatValues: current,
      plugHashes: plugHashes,
      isMasterwork: true,
      resolvePlug: resolve,
    );

    expect(
      pool[ArmorStatName.weapons],
      20,
      reason:
          'BUG-022: Weapons must be base (20), not current with mod (30)',
    );
    expect(
      pool[ArmorStatName.health],
      15,
      reason: 'BUG-022: Health base unchanged (no tuning on Health)',
    );
    expect(
      pool[ArmorStatName.classStat],
      10,
      reason: 'BUG-022: Class base unchanged',
    );
    expect(
      pool[ArmorStatName.grenade],
      5,
      reason: 'BUG-022: Grenade = base 0 + tuning +5',
    );
    expect(
      pool[ArmorStatName.superStat],
      -5,
      reason: 'BUG-022: Super = base 0 + tuning -5',
    );
    expect(
      pool[ArmorStatName.melee],
      0,
      reason:
          'BUG-022: Melee must drop masterwork (+5); pool is base + tuning only',
    );
  });

  test(
      'without plug resolver, synced pool keeps current stats (cannot back out)',
      () {
    final pool = syncedArmorPoolStatValues(
      currentStatValues: current,
      plugHashes: plugHashes,
      isMasterwork: true,
      resolvePlug: null,
    );

    expect(
      pool[ArmorStatName.weapons],
      30,
      reason:
          'BUG-022 gap: plugHashes alone have no investment amounts; '
          'without a local DestinyInventoryItemDefinition resolver do not guess',
    );
    expect(pool[ArmorStatName.melee], 5);
    expect(pool[ArmorStatName.grenade], 5);
  });
}
