import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/dim_loadouts/dim_loadout_details_panel.dart';
import 'package:flutter_test/flutter_test.dart';

/// FEAT-20261224-027: derived-name dupe maps must not rebuild every frame.
void main() {
  MockBuild synthetic({
    required String id,
    required String name,
    String subclass = 'Strand',
    String exoticArmor = 'Swarmers',
    String exoticWeapon = 'Barrow-Dyad',
  }) {
    return MockBuild(
      id: id,
      name: name,
      subclass: subclass,
      exoticArmor: exoticArmor,
      exoticWeapon: exoticWeapon,
      slots: const [],
      loop: 'loop',
      artifact: const MockArtifact(name: 'Example', season: 'S'),
      setBonuses: const [],
      stats: const [],
    );
  }

  BuildsMockFixture fixtureWith(List<MockBuild> builds) {
    return BuildsMockFixture(
      sets: const [],
      builds: List<MockBuild>.unmodifiable(builds),
      held: const [],
      swaps: const [],
    );
  }

  test('visibleBuilds list identity is stable until filters change', () {
    final controller = BuildsMockController(
      fixture: fixtureWith([
        synthetic(id: 'a', name: 'Alpha'),
        synthetic(id: 'b', name: 'Beta'),
      ]),
    );
    final first = controller.visibleBuilds;
    final second = controller.visibleBuilds;
    expect(identical(first, second), isTrue);
    expect(controller.visibleBuildsEpoch, 0);

    controller.selectBuild('b');
    expect(identical(controller.visibleBuilds, first), isTrue);
    expect(controller.visibleBuildsEpoch, 0);

    controller.setQuery('Alpha');
    final filtered = controller.visibleBuilds;
    expect(identical(filtered, first), isFalse);
    expect(controller.visibleBuildsEpoch, 1);
    expect(filtered, hasLength(1));
    expect(identical(controller.visibleBuilds, filtered), isTrue);
  });

  test('dupe map recomputes only when visibleBuilds epoch changes', () {
    final builds = [
      synthetic(id: 'a', name: 'Twin'),
      synthetic(id: 'b', name: 'Twin'),
    ];
    final controller = BuildsMockController(fixture: fixtureWith(builds));
    final cache = BuildsMockDerivedNameDuplicateIndexCache();
    MockBuild identity(MockBuild b) => b;

    Map<String, int> readDupes() {
      return cache.indicesFor(
        visibleBuildsEpoch: controller.visibleBuildsEpoch,
        dimLoadoutsEpoch: controller.dimLoadoutsEpoch,
        catalogSlotCount: 0,
        manifestBucketCount: 0,
        builds: controller.visibleBuilds,
        enrich: identity,
        loadoutFor: controller.dimLoadoutFor,
      );
    }

    final first = readDupes();
    expect(cache.computeCount, 1);
    expect(first['a'], 1);
    expect(first['b'], 2);

    // Rebuild / selection must not recompute.
    controller.selectBuild('b');
    final second = readDupes();
    expect(cache.computeCount, 1);
    expect(identical(first, second), isTrue);

    controller.setQuery('no-match-zzzz');
    final empty = readDupes();
    expect(cache.computeCount, 2);
    expect(empty, isEmpty);

    controller.setQuery('');
    final restored = readDupes();
    expect(cache.computeCount, 3);
    expect(restored['a'], 1);
    expect(restored['b'], 2);
  });

  test('adoptDimLoadouts bumps dim epoch so dupe map recomputes', () {
    final controller = BuildsMockController(
      fixture: fixtureWith([synthetic(id: 'a', name: 'Only')]),
    );
    final cache = BuildsMockDerivedNameDuplicateIndexCache();
    MockBuild identity(MockBuild b) => b;

    Map<String, int> readDupes() {
      return cache.indicesFor(
        visibleBuildsEpoch: controller.visibleBuildsEpoch,
        dimLoadoutsEpoch: controller.dimLoadoutsEpoch,
        catalogSlotCount: 0,
        manifestBucketCount: 0,
        builds: controller.visibleBuilds,
        enrich: identity,
        loadoutFor: controller.dimLoadoutFor,
      );
    }

    readDupes();
    expect(cache.computeCount, 1);
    expect(controller.dimLoadoutsEpoch, 0);

    controller.adoptDimLoadouts(
      status: DimLoadoutsPanelStatus.loaded,
      loadouts: const [
        CachedDimLoadout(
          shareId: 'synthetic-share',
          name: 'Only',
          classType: 2,
          items: [],
          subclassPlugs: [],
          mods: [],
          artifactPerks: [],
        ),
      ],
    );
    expect(controller.dimLoadoutsEpoch, 1);
    readDupes();
    expect(cache.computeCount, 2);
  });
}
