/// Local Widgetbook helpers for family grouping — presentation types only.
///
/// Mirrors host/manifest grouping enough for catalog use cases. Does not
/// depend on destiny2_manifest or destiny2_db.
library;

import 'package:destiny2_ui_flutter/catalog_presentation.dart';

/// Path separator used by catalog group keys (`Energy · Arc`).
const String catalogGroupPathSeparator = ' · ';

int facetActiveCount(FacetFilter f) => f.include.length + f.exclude.length;

/// Ancestor path keys of [pathKey] (root-first), excluding [pathKey] itself.
List<String> catalogGroupAncestorKeys(String pathKey) {
  if (pathKey.isEmpty || pathKey == '__all__') return const [];
  final parts = pathKey.split(catalogGroupPathSeparator);
  if (parts.length <= 1) return const [];
  final out = <String>[];
  for (var i = 1; i < parts.length; i++) {
    out.add(parts.sublist(0, i).join(catalogGroupPathSeparator));
  }
  return out;
}

/// True when [pathKey] and all ancestors are not in [collapsedKeys].
bool isCatalogGroupPathFullyOpen(String pathKey, Set<String> collapsedKeys) {
  if (collapsedKeys.contains(pathKey)) return false;
  for (final a in catalogGroupAncestorKeys(pathKey)) {
    if (collapsedKeys.contains(a)) return false;
  }
  return true;
}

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

String stripWeaponVersionSuffix(String name) {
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

String weaponFamilyKey(CatalogItem item) {
  final baseName = stripWeaponVersionSuffix(item.name).toLowerCase();
  final slot = (item.slot ?? '').trim().toLowerCase();
  final element = (item.element ?? '').trim().toLowerCase();
  final type = (item.itemTypeName ?? item.frame ?? '').trim().toLowerCase();
  return '$baseName|$slot|$element|$type';
}

List<WeaponFamily> groupWeaponFamilies(Iterable<CatalogItem> items) {
  final buckets = <String, List<WeaponFamilyMember>>{};
  final order = <String>[];
  for (final item in items) {
    final key = weaponFamilyKey(item);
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
  String pick(String? raw) {
    final v = raw?.trim();
    return (v == null || v.isEmpty) ? 'Unknown' : v;
  }

  switch (dim) {
    case CatalogGroupDimension.element:
      return pick(item.element);
    case CatalogGroupDimension.ammo:
      return pick(item.ammo);
    case CatalogGroupDimension.archetype:
      return pick(item.itemTypeName);
    case CatalogGroupDimension.frame:
      return pick(item.frame);
    case CatalogGroupDimension.slot:
      return pick(item.slot);
    case CatalogGroupDimension.classType:
      return pick(item.classType);
  }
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
  return _partitionFamilyNested(families, dimensions, const []);
}

List<CatalogFamilyGroupNode> _partitionFamilyNested(
  List<WeaponFamily> families,
  List<CatalogGroupDimension> dimensions,
  List<String> pathPrefix,
) {
  final dim = dimensions.first;
  final rest = dimensions.sublist(1);
  final buckets = <String, List<WeaponFamily>>{};
  for (final family in families) {
    final segment = _dimensionValue(family.cardItem, dim);
    (buckets[segment] ??= <WeaponFamily>[]).add(family);
  }
  final segments = buckets.keys.toList()..sort();
  return [
    for (final segment in segments)
      _familyNodeForBucket(
        segment: segment,
        bucket: buckets[segment]!,
        pathPrefix: pathPrefix,
        rest: rest,
      ),
  ];
}

CatalogFamilyGroupNode _familyNodeForBucket({
  required String segment,
  required List<WeaponFamily> bucket,
  required List<String> pathPrefix,
  required List<CatalogGroupDimension> rest,
}) {
  final path = [...pathPrefix, segment];
  final key = path.join(' · ');
  if (rest.isEmpty) {
    return CatalogFamilyGroupNode(
      key: key,
      label: segment,
      count: bucket.length,
      families: List<WeaponFamily>.from(bucket),
    );
  }
  final children = _partitionFamilyNested(bucket, rest, path);
  final count = children.fold<int>(0, (n, c) => n + c.count);
  return CatalogFamilyGroupNode(
    key: key,
    label: segment,
    count: count,
    children: children,
  );
}

List<({CatalogFamilyGroupNode node, int depth})> flattenAllFamilyGroupNodes(
  Iterable<CatalogFamilyGroupNode> roots,
) {
  final out = <({CatalogFamilyGroupNode node, int depth})>[];
  void walk(CatalogFamilyGroupNode node, int depth) {
    out.add((node: node, depth: depth));
    for (final c in node.children) {
      walk(c, depth + 1);
    }
  }

  for (final r in roots) {
    walk(r, 0);
  }
  return out;
}
