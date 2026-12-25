/// Test-only family / group builders for presentation [CatalogItem] fixtures.
///
/// Mirrors manifest grouping shape without importing destiny2_manifest.
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_ui_flutter/catalog_presentation.dart';

WeaponVersionKind weaponVersionKindFromName(String name) {
  final n = name.trim().toLowerCase();
  if (RegExp(r'\bholofoil\b').hasMatch(n) ||
      n.endsWith('(holofoil)') ||
      n.contains(' holofoil')) {
    return WeaponVersionKind.holofoil;
  }
  if (RegExp(r'\badept\b').hasMatch(n) ||
      n.endsWith('(adept)') ||
      n.contains(' adept')) {
    return WeaponVersionKind.adept;
  }
  return WeaponVersionKind.base;
}

String _stripVersionSuffix(String name) {
  var s = name.trim();
  s = s.replaceAll(
    RegExp(r'\s*\((adept|holofoil)\)\s*$', caseSensitive: false),
    '',
  );
  s = s.replaceAll(
    RegExp(r'\s+(adept|holofoil)\s*$', caseSensitive: false),
    '',
  );
  return s.trim().isEmpty ? name.trim() : s.trim();
}

String _familyKey(CatalogItem item) {
  final baseName = _stripVersionSuffix(item.name).toLowerCase();
  final slot = (item.slot ?? '').trim().toLowerCase();
  final element = (item.element ?? '').trim().toLowerCase();
  final type = (item.itemTypeName ?? item.frame ?? '').trim().toLowerCase();
  return '$baseName|$slot|$element|$type';
}

/// Merge fixture items into families (one card per family).
List<WeaponFamily> groupWeaponFamilies(Iterable<CatalogItem> items) {
  final buckets = <String, List<WeaponFamilyMember>>{};
  final order = <String>[];
  for (final item in items) {
    final key = _familyKey(item);
    if (!buckets.containsKey(key)) {
      order.add(key);
      buckets[key] = <WeaponFamilyMember>[];
    }
    buckets[key]!.add(
      WeaponFamilyMember(
        item: item,
        kind: weaponVersionKindFromName(item.name),
      ),
    );
  }
  return [
    for (final key in order) WeaponFamily(key: key, members: buckets[key]!),
  ];
}

String _dimensionValue(CatalogItem item, CatalogGroupDimension dim) {
  switch (dim) {
    case CatalogGroupDimension.element:
      return (item.element ?? '').trim().isEmpty
          ? 'Unknown element'
          : item.element!.trim();
    case CatalogGroupDimension.ammo:
      return (item.ammo ?? '').trim().isEmpty
          ? 'Unknown ammo'
          : item.ammo!.trim();
    case CatalogGroupDimension.archetype:
      final v = (item.itemTypeName ?? item.frame ?? '').trim();
      return v.isEmpty ? 'Unknown type' : v;
    case CatalogGroupDimension.frame:
      return (item.frame ?? '').trim().isEmpty
          ? 'Unknown frame'
          : item.frame!.trim();
    case CatalogGroupDimension.slot:
      return (item.slot ?? '').trim().isEmpty
          ? 'Unknown slot'
          : item.slot!.trim();
    case CatalogGroupDimension.classType:
      return (item.classType ?? '').trim().isEmpty
          ? 'Unknown class'
          : item.classType!.trim();
  }
}

/// Flat family groups for grid [familyGroups] fixtures.
List<({String key, String label, List<WeaponFamily> families})>
    groupWeaponFamilyBrowse(
  List<WeaponFamily> families,
  List<CatalogGroupDimension> dimensions,
) {
  if (dimensions.isEmpty) {
    return [
      (
        key: '__all__',
        label: 'All results',
        families: List<WeaponFamily>.from(families),
      ),
    ];
  }
  final buckets = <String, List<WeaponFamily>>{};
  for (final family in families) {
    final parts =
        dimensions.map((d) => _dimensionValue(family.cardItem, d)).toList();
    final key = parts.join(' · ');
    (buckets[key] ??= <WeaponFamily>[]).add(family);
  }
  final groups = buckets.entries
      .map((e) => (key: e.key, label: e.key, families: e.value))
      .toList();
  groups.sort((a, b) => a.key.compareTo(b.key));
  return groups;
}

List<CatalogFamilyGroupNode> groupWeaponFamilyBrowseNested(
  List<WeaponFamily> families,
  List<CatalogGroupDimension> dimensions,
) {
  if (dimensions.isEmpty) {
    return [
      CatalogFamilyGroupNode(
        key: '__all__',
        label: 'All results',
        count: families.length,
        families: List<WeaponFamily>.from(families),
      ),
    ];
  }
  return _nestFamilies(families, dimensions, pathPrefix: const []);
}

List<CatalogFamilyGroupNode> _nestFamilies(
  List<WeaponFamily> families,
  List<CatalogGroupDimension> dimensions, {
  required List<String> pathPrefix,
}) {
  final dim = dimensions.first;
  final rest = dimensions.sublist(1);
  final buckets = <String, List<WeaponFamily>>{};
  final order = <String>[];
  for (final family in families) {
    final label = _dimensionValue(family.cardItem, dim);
    if (!buckets.containsKey(label)) {
      order.add(label);
      buckets[label] = <WeaponFamily>[];
    }
    buckets[label]!.add(family);
  }
  final out = <CatalogFamilyGroupNode>[];
  for (final label in order) {
    final bucket = buckets[label]!;
    final path = [...pathPrefix, label];
    final key = path.join(' · ');
    if (rest.isEmpty) {
      out.add(
        CatalogFamilyGroupNode(
          key: key,
          label: label,
          count: bucket.length,
          families: bucket,
        ),
      );
    } else {
      final children = _nestFamilies(bucket, rest, pathPrefix: path);
      final count = children.fold<int>(0, (n, c) => n + c.count);
      out.add(
        CatalogFamilyGroupNode(
          key: key,
          label: label,
          count: count,
          children: children,
        ),
      );
    }
  }
  return out;
}
