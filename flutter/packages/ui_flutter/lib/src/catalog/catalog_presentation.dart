/// Presentation DTOs for catalog widgets — no destiny2_db / destiny2_manifest.
///
/// Hosts map system records → these types at the call site (thin field copy).
library;

// ---------------------------------------------------------------------------
// Enums + facet helpers (UI-owned copies of former manifest presentation types)
// ---------------------------------------------------------------------------

/// Catalog browse ownership scope.
enum CatalogScope {
  all,
  owned,
}

/// Ordered sort keys for weapons browse sheet.
enum CatalogSortKey {
  slot,
  exotic,
  ammo,
  archetype,
  name,
}

/// Default sort priority (brief lock).
const List<CatalogSortKey> kDefaultWeaponSortKeys = [
  CatalogSortKey.slot,
  CatalogSortKey.exotic,
  CatalogSortKey.ammo,
  CatalogSortKey.archetype,
  CatalogSortKey.name,
];

/// Human labels for sort/group progressive sheet.
const Map<CatalogSortKey, String> kCatalogSortKeyLabels = {
  CatalogSortKey.slot: 'Slot',
  CatalogSortKey.exotic: 'Exotic first',
  CatalogSortKey.ammo: 'Ammo',
  CatalogSortKey.archetype: 'Archetype / frame',
  CatalogSortKey.name: 'Name',
};

/// Dimensions that may partition catalog browse results.
enum CatalogGroupDimension {
  element,
  ammo,
  archetype,
  frame,
  slot,
  classType,
}

/// Dimension at [depth] for icon resolution (null when out of range).
CatalogGroupDimension? catalogGroupDimensionAt(
  List<CatalogGroupDimension> dimensions,
  int depth,
) {
  if (depth < 0 || depth >= dimensions.length) return null;
  return dimensions[depth];
}

/// Human labels for host group-by chips (weapons-oriented set).
const List<({CatalogGroupDimension id, String label})> weaponGroupDimensions = [
  (id: CatalogGroupDimension.element, label: 'Element'),
  (id: CatalogGroupDimension.ammo, label: 'Ammo'),
  (id: CatalogGroupDimension.archetype, label: 'Archetype'),
  (id: CatalogGroupDimension.frame, label: 'Frame'),
  (id: CatalogGroupDimension.slot, label: 'Slot'),
];

/// Human labels for host group-by chips (armor-oriented set).
const List<({CatalogGroupDimension id, String label})> armorGroupDimensions = [
  (id: CatalogGroupDimension.classType, label: 'Class'),
  (id: CatalogGroupDimension.slot, label: 'Slot'),
  (id: CatalogGroupDimension.frame, label: 'Archetype'),
];

/// All group dimensions offered in mixed MVP catalog hosts.
const List<({CatalogGroupDimension id, String label})> catalogGroupDimensions = [
  (id: CatalogGroupDimension.element, label: 'Element'),
  (id: CatalogGroupDimension.ammo, label: 'Ammo'),
  (id: CatalogGroupDimension.archetype, label: 'Archetype'),
  (id: CatalogGroupDimension.frame, label: 'Frame'),
  (id: CatalogGroupDimension.slot, label: 'Slot'),
  (id: CatalogGroupDimension.classType, label: 'Class'),
];

/// Armor class facet values (presentation order).
const List<String> catalogClassNames = ['Titan', 'Hunter', 'Warlock'];

/// Armor slot facet values (presentation order).
const List<String> catalogArmorSlots = [
  'Helmet',
  'Gauntlets',
  'Chest Armor',
  'Leg Armor',
  'Class Item',
];

/// Facet chip visual state.
enum FacetChipState { off, include, exclude }

/// DIM-informed facet: include (OR within) / exclude (any match drops).
class FacetFilter {
  const FacetFilter({
    this.include = const [],
    this.exclude = const [],
  });

  final List<String> include;
  final List<String> exclude;

  FacetFilter copyWith({
    List<String>? include,
    List<String>? exclude,
  }) {
    return FacetFilter(
      include: include ?? this.include,
      exclude: exclude ?? this.exclude,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FacetFilter) return false;
    return _stringListEq(include, other.include) &&
        _stringListEq(exclude, other.exclude);
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(include), Object.hashAll(exclude));
}

bool _stringListEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

FacetFilter emptyFacet() => const FacetFilter();

bool isFacetEmpty(FacetFilter? f) {
  if (f == null) return true;
  return f.include.isEmpty && f.exclude.isEmpty;
}

/// Chip cycle: off → include → exclude → off.
FacetFilter cycleFacetValue(FacetFilter facet, String value) {
  final inInc = facet.include.contains(value);
  final inExc = facet.exclude.contains(value);
  if (!inInc && !inExc) {
    return FacetFilter(
      include: [...facet.include, value],
      exclude: facet.exclude,
    );
  }
  if (inInc) {
    return FacetFilter(
      include: facet.include.where((v) => v != value).toList(),
      exclude: [...facet.exclude, value],
    );
  }
  return FacetFilter(
    include: facet.include,
    exclude: facet.exclude.where((v) => v != value).toList(),
  );
}

FacetChipState facetChipState(FacetFilter facet, String value) {
  if (facet.include.contains(value)) return FacetChipState.include;
  if (facet.exclude.contains(value)) return FacetChipState.exclude;
  return FacetChipState.off;
}

// ---------------------------------------------------------------------------
// Item / instance / plug cards
// ---------------------------------------------------------------------------

/// Browse-row presentation for catalog grids and detail chrome.
class CatalogItem {
  const CatalogItem({
    required this.hash,
    required this.name,
    this.icon,
    this.slot,
    this.element,
    this.ammo,
    this.itemTypeName,
    this.frame,
    this.classType,
    this.description,
    this.intrinsicName,
    this.catalystName,
    this.catalystDescription,
    required this.isExotic,
    this.owned = false,
    this.ownedCount = 0,
    this.sourceStore,
    this.linkedSynergyIds = const [],
  });

  final int hash;
  final String name;
  final String? icon;
  final String? slot;
  final String? element;
  final String? ammo;
  final String? itemTypeName;
  final String? frame;
  final String? classType;
  final String? description;
  final bool isExotic;
  final String? intrinsicName;
  final String? catalystName;
  final String? catalystDescription;
  final bool owned;
  final int ownedCount;
  final String? sourceStore;
  final List<String> linkedSynergyIds;

  CatalogItem copyWith({
    int? hash,
    String? name,
    String? icon,
    String? slot,
    String? element,
    String? ammo,
    String? itemTypeName,
    String? frame,
    String? classType,
    String? description,
    String? intrinsicName,
    String? catalystName,
    String? catalystDescription,
    bool? isExotic,
    bool? owned,
    int? ownedCount,
    String? sourceStore,
    List<String>? linkedSynergyIds,
  }) {
    return CatalogItem(
      hash: hash ?? this.hash,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      slot: slot ?? this.slot,
      element: element ?? this.element,
      ammo: ammo ?? this.ammo,
      itemTypeName: itemTypeName ?? this.itemTypeName,
      frame: frame ?? this.frame,
      classType: classType ?? this.classType,
      description: description ?? this.description,
      intrinsicName: intrinsicName ?? this.intrinsicName,
      catalystName: catalystName ?? this.catalystName,
      catalystDescription: catalystDescription ?? this.catalystDescription,
      isExotic: isExotic ?? this.isExotic,
      owned: owned ?? this.owned,
      ownedCount: ownedCount ?? this.ownedCount,
      sourceStore: sourceStore ?? this.sourceStore,
      linkedSynergyIds: linkedSynergyIds ?? this.linkedSynergyIds,
    );
  }

  @override
  String toString() => 'CatalogItem($hash, $name)';
}

/// One human-readable plug/perk card for owned instance detail.
class ResolvedPlugCard {
  const ResolvedPlugCard({
    required this.hash,
    required this.displayName,
    this.resolved = false,
    this.columnKind,
    this.columnLabel,
    this.isTrait = false,
  });

  final int hash;
  final String displayName;
  final bool resolved;
  final String? columnKind;
  final String? columnLabel;
  final bool isTrait;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ResolvedPlugCard &&
        other.hash == hash &&
        other.displayName == displayName &&
        other.resolved == resolved &&
        other.columnKind == columnKind &&
        other.columnLabel == columnLabel &&
        other.isTrait == isTrait;
  }

  @override
  int get hashCode =>
      Object.hash(hash, displayName, resolved, columnKind, columnLabel, isTrait);
}

/// Armor base-stat board for richness / detail presentation.
class ArmorBaseStatBoard {
  const ArmorBaseStatBoard({
    required this.stats,
    this.total,
    this.incomplete = false,
  });

  final Map<String, int> stats;
  final int? total;
  final bool incomplete;

  bool get hasAny => stats.isNotEmpty;
}

/// Canonical armor stat display order (EoF six-stat board labels).
const armorBaseStatKeys = <String>[
  'Health',
  'Melee',
  'Grenade',
  'Super',
  'Class',
  'Weapons',
];

/// Owned-copy projection for weapon detail / richness.
class CatalogInstanceProjection {
  const CatalogInstanceProjection({
    required this.instanceId,
    required this.itemHash,
    required this.bucket,
    required this.location,
    this.characterId,
    required this.power,
    this.isMasterwork = false,
    this.isCrafted = false,
    this.plugHashes = const [],
    this.rollTags = const [],
    this.statValues,
    this.gearTier,
    this.specialLabel,
    this.socketPlugs,
    this.plugCards = const [],
    this.armorStats,
    required this.syncedAt,
  });

  final String instanceId;
  final int itemHash;
  final String bucket;
  final String location;
  final String? characterId;
  final int power;
  final bool isMasterwork;
  final bool isCrafted;
  final List<int> plugHashes;
  final List<String> rollTags;
  final Map<String, Object?>? statValues;
  final int? gearTier;
  final String? specialLabel;
  final List<Map<String, Object?>>? socketPlugs;
  final List<ResolvedPlugCard> plugCards;
  final ArmorBaseStatBoard? armorStats;
  final String syncedAt;

  @override
  String toString() =>
      'CatalogInstanceProjection($instanceId, hash=$itemHash, power=$power)';
}

// ---------------------------------------------------------------------------
// Weapon family + group trees
// ---------------------------------------------------------------------------

/// Version kind derived from display name (Adept / Holofoil / base).
enum WeaponVersionKind {
  base,
  adept,
  holofoil,
}

String weaponVersionLabel(WeaponVersionKind kind) {
  switch (kind) {
    case WeaponVersionKind.base:
      return 'Base';
    case WeaponVersionKind.adept:
      return 'Adept';
    case WeaponVersionKind.holofoil:
      return 'Holofoil';
  }
}

/// Detail version-switch label for [m] within [members].
String weaponVersionSwitchLabel(
  WeaponFamilyMember m,
  List<WeaponFamilyMember> members,
) {
  final sameKind = <WeaponFamilyMember>[
    for (final other in members)
      if (other.kind == m.kind) other,
  ];
  final kindCount = sameKind.length;
  final ownedSuffix = m.ownedCount > 0 ? ' ×${m.ownedCount}' : '';

  if (m.kind == WeaponVersionKind.base) {
    if (kindCount <= 1) {
      return m.ownedCount > 0 ? '×${m.ownedCount}' : 'Default';
    }
    final index = sameKind.indexWhere((o) => o.hash == m.hash) + 1;
    return '#$index$ownedSuffix';
  }

  final kindLabel = m.label;
  if (kindCount <= 1) return '$kindLabel$ownedSuffix';
  final index = sameKind.indexWhere((o) => o.hash == m.hash) + 1;
  return '$kindLabel #$index$ownedSuffix';
}

/// One definition member of a weapon family.
class WeaponFamilyMember {
  const WeaponFamilyMember({
    required this.item,
    required this.kind,
  });

  final CatalogItem item;
  final WeaponVersionKind kind;

  int get hash => item.hash;
  String get label => weaponVersionLabel(kind);
  bool get owned => item.owned || item.ownedCount > 0;
  int get ownedCount => item.ownedCount;
}

/// Collapsed browse identity for family grid cards.
class WeaponFamily {
  WeaponFamily({
    required this.key,
    required List<WeaponFamilyMember> members,
    CatalogItem? cardItem,
    List<WeaponFamilyMember>? ownedVersionChipMembers,
    int? ownedTotal,
  })  : members = List<WeaponFamilyMember>.unmodifiable(members),
        _cardItemOverride = cardItem,
        _ownedChipsOverride = ownedVersionChipMembers,
        _ownedTotalOverride = ownedTotal;

  final String key;
  final List<WeaponFamilyMember> members;
  final CatalogItem? _cardItemOverride;
  final List<WeaponFamilyMember>? _ownedChipsOverride;
  final int? _ownedTotalOverride;

  WeaponFamilyMember get primaryMember {
    for (final m in members) {
      if (m.kind == WeaponVersionKind.base) return m;
    }
    return members.first;
  }

  String get displayName {
    final name = primaryMember.item.name.trim();
    var s = name;
    s = s.replaceAll(
      RegExp(r'\s*\((adept|holofoil)\)\s*$', caseSensitive: false),
      '',
    );
    s = s.replaceAll(
      RegExp(r'\s+(adept|holofoil)\s*$', caseSensitive: false),
      '',
    );
    return s.trim().isEmpty ? name : s.trim();
  }

  CatalogItem get cardItem {
    if (_cardItemOverride != null) return _cardItemOverride;
    final p = primaryMember.item;
    final clean = displayName;
    if (p.name == clean) return p;
    return p.copyWith(name: clean);
  }

  int get ownedTotal {
    if (_ownedTotalOverride != null) return _ownedTotalOverride;
    var n = 0;
    for (final m in members) {
      n += m.ownedCount;
    }
    return n;
  }

  List<WeaponFamilyMember> get ownedVersionChipMembers {
    if (_ownedChipsOverride != null) return _ownedChipsOverride;
    final seen = <WeaponVersionKind>{};
    final out = <WeaponFamilyMember>[];
    for (final m in members) {
      if (m.ownedCount <= 0) continue;
      if (!seen.add(m.kind)) continue;
      out.add(m);
    }
    return out;
  }

  WeaponFamilyMember? memberByHash(int hash) {
    for (final m in members) {
      if (m.hash == hash) return m;
    }
    return null;
  }
}

/// Nested item group-by tree node.
class CatalogGroupNode {
  const CatalogGroupNode({
    required this.key,
    required this.label,
    required this.count,
    this.children = const [],
    this.items = const [],
  });

  final String key;
  final String label;
  final int count;
  final List<CatalogGroupNode> children;
  final List<CatalogItem> items;

  bool get isExpandable => children.isNotEmpty;
}

/// Nested family group-by tree node.
class CatalogFamilyGroupNode {
  const CatalogFamilyGroupNode({
    required this.key,
    required this.label,
    required this.count,
    this.children = const [],
    this.families = const [],
  });

  final String key;
  final String label;
  final int count;
  final List<CatalogFamilyGroupNode> children;
  final List<WeaponFamily> families;

  bool get isExpandable => children.isNotEmpty;
}
