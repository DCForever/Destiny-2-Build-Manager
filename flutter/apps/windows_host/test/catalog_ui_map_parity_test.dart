/// Fails when destiny2_db / destiny2_manifest catalog types gain fields or
/// enum values that ui_flutter presentation copies + catalog_ui_map omit.
///
/// Ticket: FEAT-20261224-019 follow-up (review). Lives in windows_host so
/// ui_flutter stays free of db/manifest dependencies.
library;

import 'dart:io';

import 'package:destiny2_db/destiny2_db.dart' as db;
import 'package:destiny2_manifest/destiny2_manifest.dart' as m;
import 'package:destiny2_ui_flutter/catalog_presentation.dart' as ui;
import 'package:destiny2_windows_host/catalog/catalog_ui_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Instance `final` field names declared directly on [className] (depth 1).
Set<String> _finalFields(String filePath, String className) {
  final lines = File(filePath).readAsLinesSync();
  var inClass = false;
  var depth = 0;
  final fields = <String>{};
  final classRe = RegExp('class\\s+$className\\b');
  final fieldRe = RegExp(r'^\s*final\s+.+\s+(\w+)\s*;\s*$');
  for (final line in lines) {
    if (!inClass) {
      if (!classRe.hasMatch(line)) continue;
      inClass = true;
      depth += '{'.allMatches(line).length - '}'.allMatches(line).length;
      continue;
    }
    depth += '{'.allMatches(line).length - '}'.allMatches(line).length;
    final match = fieldRe.firstMatch(line);
    if (match != null && depth == 1) {
      final name = match.group(1)!;
      if (!name.startsWith('_')) fields.add(name);
    }
    if (depth <= 0) break;
  }
  if (!inClass) {
    fail('class $className not found in $filePath');
  }
  return fields;
}

void _expectSameFields({
  required String label,
  required String sourcePath,
  required String sourceClass,
  required String uiPath,
  required String uiClass,
}) {
  final source = _finalFields(sourcePath, sourceClass);
  final dest = _finalFields(uiPath, uiClass);
  for (final field in source.difference(dest)) {
    fail('$label: ui.$uiClass missing field "$field" (present on $sourceClass)');
  }
  for (final field in dest.difference(source)) {
    fail(
      '$label: ui.$uiClass has extra field "$field" '
      '(not on $sourceClass — drop or map intentionally)',
    );
  }
}

void _expectEnumBijection<S extends Enum, U extends Enum>({
  required String label,
  required List<S> sourceValues,
  required List<U> uiValues,
  required U Function(S) toUi,
  required S Function(U) toSource,
}) {
  final sourceNames = sourceValues.map((e) => e.name).toSet();
  final uiNames = uiValues.map((e) => e.name).toSet();
  for (final name in sourceNames.difference(uiNames)) {
    fail('$label: ui enum missing value "$name"');
  }
  for (final name in uiNames.difference(sourceNames)) {
    fail('$label: ui enum has extra value "$name"');
  }
  for (final s in sourceValues) {
    final u = toUi(s);
    expect(u.name, s.name, reason: '$label: toUi(${s.name}) name mismatch');
    expect(toSource(u), s, reason: '$label: round-trip ${s.name}');
  }
  for (final u in uiValues) {
    expect(toUi(toSource(u)), u, reason: '$label: reverse round-trip ${u.name}');
  }
}

String _pkg(String relativeFromWindowsHost) =>
    p.normalize(p.join(Directory.current.path, relativeFromWindowsHost));

void main() {
  final manifestCatalogItem = _pkg(
    '../../packages/manifest/lib/src/catalog/catalog_item.dart',
  );
  final manifestFacet = _pkg(
    '../../packages/manifest/lib/src/catalog/facet_filter.dart',
  );
  final manifestGroup = _pkg(
    '../../packages/manifest/lib/src/catalog/group_catalog.dart',
  );
  final manifestFamily = _pkg(
    '../../packages/manifest/lib/src/catalog/weapon_family.dart',
  );
  final dbProjection = _pkg(
    '../../packages/db/lib/src/repos/instance_projection.dart',
  );
  final uiPresentation = _pkg(
    '../../packages/ui_flutter/lib/src/catalog/catalog_presentation.dart',
  );

  group('enum bijection (4 mapped enums)', () {
    test('CatalogScope', () {
      _expectEnumBijection(
        label: 'CatalogScope',
        sourceValues: m.CatalogScope.values,
        uiValues: ui.CatalogScope.values,
        toUi: toUiScope,
        toSource: toManifestScope,
      );
    });

    test('CatalogSortKey', () {
      _expectEnumBijection(
        label: 'CatalogSortKey',
        sourceValues: m.CatalogSortKey.values,
        uiValues: ui.CatalogSortKey.values,
        toUi: toUiSortKey,
        toSource: toManifestSortKey,
      );
    });

    test('CatalogGroupDimension', () {
      _expectEnumBijection(
        label: 'CatalogGroupDimension',
        sourceValues: m.CatalogGroupDimension.values,
        uiValues: ui.CatalogGroupDimension.values,
        toUi: toUiGroupDimension,
        toSource: toManifestGroupDimension,
      );
    });

    test('WeaponVersionKind', () {
      _expectEnumBijection(
        label: 'WeaponVersionKind',
        sourceValues: m.WeaponVersionKind.values,
        uiValues: ui.WeaponVersionKind.values,
        toUi: toUiWeaponVersionKind,
        toSource: (u) => m.WeaponVersionKind.values.byName(u.name),
      );
    });
  });

  group('mirrored type field sets', () {
    test('CatalogItem fields match', () {
      _expectSameFields(
        label: 'CatalogItem',
        sourcePath: manifestCatalogItem,
        sourceClass: 'CatalogItem',
        uiPath: uiPresentation,
        uiClass: 'CatalogItem',
      );
    });

    test('FacetFilter fields match', () {
      _expectSameFields(
        label: 'FacetFilter',
        sourcePath: manifestFacet,
        sourceClass: 'FacetFilter',
        uiPath: uiPresentation,
        uiClass: 'FacetFilter',
      );
    });

    test('ResolvedPlugCard fields match', () {
      _expectSameFields(
        label: 'ResolvedPlugCard',
        sourcePath: dbProjection,
        sourceClass: 'ResolvedPlugCard',
        uiPath: uiPresentation,
        uiClass: 'ResolvedPlugCard',
      );
    });

    test('ArmorBaseStatBoard fields match', () {
      _expectSameFields(
        label: 'ArmorBaseStatBoard',
        sourcePath: dbProjection,
        sourceClass: 'ArmorBaseStatBoard',
        uiPath: uiPresentation,
        uiClass: 'ArmorBaseStatBoard',
      );
    });

    test('CatalogInstanceProjection fields match', () {
      _expectSameFields(
        label: 'CatalogInstanceProjection',
        sourcePath: dbProjection,
        sourceClass: 'CatalogInstanceProjection',
        uiPath: uiPresentation,
        uiClass: 'CatalogInstanceProjection',
      );
    });

    test('WeaponFamilyMember fields match', () {
      _expectSameFields(
        label: 'WeaponFamilyMember',
        sourcePath: manifestFamily,
        sourceClass: 'WeaponFamilyMember',
        uiPath: uiPresentation,
        uiClass: 'WeaponFamilyMember',
      );
    });

    test('CatalogGroupNode fields match', () {
      _expectSameFields(
        label: 'CatalogGroupNode',
        sourcePath: manifestGroup,
        sourceClass: 'CatalogGroupNode',
        uiPath: uiPresentation,
        uiClass: 'CatalogGroupNode',
      );
    });

    test('CatalogFamilyGroupNode fields match', () {
      _expectSameFields(
        label: 'CatalogFamilyGroupNode',
        sourcePath: manifestFamily,
        sourceClass: 'CatalogFamilyGroupNode',
        uiPath: uiPresentation,
        uiClass: 'CatalogFamilyGroupNode',
      );
    });
  });

  group('mapper round-trips (distinct values)', () {
    test('toUiCatalogItem copies every CatalogItem field', () {
      const src = m.CatalogItem(
        hash: 7,
        name: 'Name-A',
        icon: 'icon-a',
        slot: 'Kinetic',
        element: 'Solar',
        ammo: 'Primary',
        itemTypeName: 'Hand Cannon',
        frame: 'Adaptive',
        classType: 'Hunter',
        description: 'desc',
        intrinsicName: 'intrinsic',
        catalystName: 'catalyst',
        catalystDescription: 'cat-desc',
        isExotic: true,
        owned: true,
        ownedCount: 3,
        sourceStore: 'store',
        linkedSynergyIds: ['syn-1'],
      );
      final out = toUiCatalogItem(src);
      expect(out.hash, src.hash);
      expect(out.name, src.name);
      expect(out.icon, src.icon);
      expect(out.slot, src.slot);
      expect(out.element, src.element);
      expect(out.ammo, src.ammo);
      expect(out.itemTypeName, src.itemTypeName);
      expect(out.frame, src.frame);
      expect(out.classType, src.classType);
      expect(out.description, src.description);
      expect(out.intrinsicName, src.intrinsicName);
      expect(out.catalystName, src.catalystName);
      expect(out.catalystDescription, src.catalystDescription);
      expect(out.isExotic, src.isExotic);
      expect(out.owned, src.owned);
      expect(out.ownedCount, src.ownedCount);
      expect(out.sourceStore, src.sourceStore);
      expect(out.linkedSynergyIds, src.linkedSynergyIds);
    });

    test('toUiInstance copies every CatalogInstanceProjection field', () {
      const src = db.CatalogInstanceProjection(
        instanceId: 'inst-1',
        itemHash: 99,
        bucket: 'Kinetic',
        location: 'Vault',
        characterId: 'char-1',
        power: 1800,
        isMasterwork: true,
        isCrafted: true,
        plugHashes: [1, 2],
        rollTags: ['god'],
        statValues: {'Range': 80},
        gearTier: 5,
        specialLabel: 'Adept',
        socketPlugs: [
          {'equippedPlugHash': 1, 'columnKind': 'trait'},
        ],
        plugCards: [
          db.ResolvedPlugCard(
            hash: 1,
            displayName: 'Plug',
            resolved: true,
            columnKind: 'trait',
            columnLabel: 'Trait',
            isTrait: true,
          ),
        ],
        armorStats: db.ArmorBaseStatBoard(
          stats: {'Health': 10},
          total: 10,
          incomplete: false,
        ),
        syncedAt: '2026-01-01T00:00:00Z',
      );
      final out = toUiInstance(src);
      expect(out.instanceId, src.instanceId);
      expect(out.itemHash, src.itemHash);
      expect(out.bucket, src.bucket);
      expect(out.location, src.location);
      expect(out.characterId, src.characterId);
      expect(out.power, src.power);
      expect(out.isMasterwork, src.isMasterwork);
      expect(out.isCrafted, src.isCrafted);
      expect(out.plugHashes, src.plugHashes);
      expect(out.rollTags, src.rollTags);
      expect(out.statValues, src.statValues);
      expect(out.gearTier, src.gearTier);
      expect(out.specialLabel, src.specialLabel);
      expect(out.socketPlugs, src.socketPlugs);
      expect(out.plugCards.single.displayName, 'Plug');
      expect(out.armorStats?.total, 10);
      expect(out.syncedAt, src.syncedAt);
    });

    test('toUiFacet copies include/exclude', () {
      const src = m.FacetFilter(
        include: ['Solar'],
        exclude: ['Void'],
      );
      final out = toUiFacet(src);
      expect(out.include, src.include);
      expect(out.exclude, src.exclude);
    });
  });
}
