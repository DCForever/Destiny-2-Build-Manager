/// Thin host mappers: destiny2_manifest / destiny2_db → ui_flutter presentation.
///
/// Keeps catalog logic on system types; widgets only see presentation DTOs.
library;

import 'package:destiny2_db/destiny2_db.dart' as db;
import 'package:destiny2_manifest/destiny2_manifest.dart' as m;
import 'package:destiny2_ui_flutter/catalog_presentation.dart' as ui;

ui.CatalogItem toUiCatalogItem(m.CatalogItem item) {
  return ui.CatalogItem(
    hash: item.hash,
    name: item.name,
    icon: item.icon,
    slot: item.slot,
    element: item.element,
    ammo: item.ammo,
    itemTypeName: item.itemTypeName,
    frame: item.frame,
    classType: item.classType,
    description: item.description,
    intrinsicName: item.intrinsicName,
    catalystName: item.catalystName,
    catalystDescription: item.catalystDescription,
    isExotic: item.isExotic,
    owned: item.owned,
    ownedCount: item.ownedCount,
    sourceStore: item.sourceStore,
    linkedSynergyIds: item.linkedSynergyIds,
  );
}

List<ui.CatalogItem> toUiCatalogItems(Iterable<m.CatalogItem> items) =>
    [for (final i in items) toUiCatalogItem(i)];

ui.ResolvedPlugCard toUiPlugCard(db.ResolvedPlugCard card) {
  return ui.ResolvedPlugCard(
    hash: card.hash,
    displayName: card.displayName,
    resolved: card.resolved,
    columnKind: card.columnKind,
    columnLabel: card.columnLabel,
    isTrait: card.isTrait,
  );
}

ui.ArmorBaseStatBoard? toUiArmorBoard(db.ArmorBaseStatBoard? board) {
  if (board == null) return null;
  return ui.ArmorBaseStatBoard(
    stats: Map<String, int>.from(board.stats),
    total: board.total,
    incomplete: board.incomplete,
  );
}

ui.CatalogInstanceProjection toUiInstance(db.CatalogInstanceProjection inst) {
  return ui.CatalogInstanceProjection(
    instanceId: inst.instanceId,
    itemHash: inst.itemHash,
    bucket: inst.bucket,
    location: inst.location,
    characterId: inst.characterId,
    power: inst.power,
    isMasterwork: inst.isMasterwork,
    isCrafted: inst.isCrafted,
    plugHashes: List<int>.from(inst.plugHashes),
    rollTags: List<String>.from(inst.rollTags),
    statValues: inst.statValues == null
        ? null
        : Map<String, Object?>.from(inst.statValues!),
    gearTier: inst.gearTier,
    specialLabel: inst.specialLabel,
    socketPlugs: inst.socketPlugs == null
        ? null
        : [
            for (final row in inst.socketPlugs!)
              Map<String, Object?>.from(row),
          ],
    plugCards: [for (final c in inst.plugCards) toUiPlugCard(c)],
    armorStats: toUiArmorBoard(inst.armorStats),
    syncedAt: inst.syncedAt,
  );
}

List<ui.CatalogInstanceProjection> toUiInstances(
  Iterable<db.CatalogInstanceProjection> instances,
) =>
    [for (final i in instances) toUiInstance(i)];

ui.WeaponVersionKind toUiWeaponVersionKind(m.WeaponVersionKind kind) {
  return ui.WeaponVersionKind.values.byName(kind.name);
}

ui.WeaponFamilyMember toUiFamilyMember(m.WeaponFamilyMember member) {
  return ui.WeaponFamilyMember(
    item: toUiCatalogItem(member.item),
    kind: toUiWeaponVersionKind(member.kind),
  );
}

ui.WeaponFamily toUiWeaponFamily(m.WeaponFamily family) {
  return ui.WeaponFamily(
    key: family.key,
    members: [for (final m in family.members) toUiFamilyMember(m)],
    cardItem: toUiCatalogItem(family.cardItem),
    ownedVersionChipMembers: [
      for (final m in family.ownedVersionChipMembers) toUiFamilyMember(m),
    ],
    ownedTotal: family.ownedTotal,
  );
}

List<ui.WeaponFamily> toUiWeaponFamilies(Iterable<m.WeaponFamily> families) =>
    [for (final f in families) toUiWeaponFamily(f)];

ui.CatalogGroupDimension toUiGroupDimension(m.CatalogGroupDimension dim) {
  return ui.CatalogGroupDimension.values.byName(dim.name);
}

List<ui.CatalogGroupDimension> toUiGroupDimensions(
  Iterable<m.CatalogGroupDimension> dims,
) =>
    [for (final d in dims) toUiGroupDimension(d)];

m.CatalogGroupDimension toManifestGroupDimension(ui.CatalogGroupDimension dim) {
  return m.CatalogGroupDimension.values.byName(dim.name);
}

List<m.CatalogGroupDimension> toManifestGroupDimensions(
  Iterable<ui.CatalogGroupDimension> dims,
) =>
    [for (final d in dims) toManifestGroupDimension(d)];

ui.CatalogSortKey toUiSortKey(m.CatalogSortKey key) {
  return ui.CatalogSortKey.values.byName(key.name);
}

List<ui.CatalogSortKey> toUiSortKeys(Iterable<m.CatalogSortKey> keys) =>
    [for (final k in keys) toUiSortKey(k)];

m.CatalogSortKey toManifestSortKey(ui.CatalogSortKey key) {
  return m.CatalogSortKey.values.byName(key.name);
}

List<m.CatalogSortKey> toManifestSortKeys(Iterable<ui.CatalogSortKey> keys) =>
    [for (final k in keys) toManifestSortKey(k)];

ui.CatalogScope toUiScope(m.CatalogScope scope) {
  return ui.CatalogScope.values.byName(scope.name);
}

m.CatalogScope toManifestScope(ui.CatalogScope scope) {
  return m.CatalogScope.values.byName(scope.name);
}

ui.FacetFilter toUiFacet(m.FacetFilter facet) {
  return ui.FacetFilter(
    include: List<String>.from(facet.include),
    exclude: List<String>.from(facet.exclude),
  );
}

ui.CatalogGroupNode toUiGroupNode(m.CatalogGroupNode node) {
  return ui.CatalogGroupNode(
    key: node.key,
    label: node.label,
    count: node.count,
    children: [for (final c in node.children) toUiGroupNode(c)],
    items: toUiCatalogItems(node.items),
  );
}

List<ui.CatalogGroupNode> toUiGroupNodes(Iterable<m.CatalogGroupNode> nodes) =>
    [for (final n in nodes) toUiGroupNode(n)];

ui.CatalogFamilyGroupNode toUiFamilyGroupNode(m.CatalogFamilyGroupNode node) {
  return ui.CatalogFamilyGroupNode(
    key: node.key,
    label: node.label,
    count: node.count,
    children: [for (final c in node.children) toUiFamilyGroupNode(c)],
    families: toUiWeaponFamilies(node.families),
  );
}

List<ui.CatalogFamilyGroupNode> toUiFamilyGroupNodes(
  Iterable<m.CatalogFamilyGroupNode> nodes,
) =>
    [for (final n in nodes) toUiFamilyGroupNode(n)];

List<({ui.CatalogGroupDimension id, String label})> toUiGroupDimensionOptions(
  Iterable<({m.CatalogGroupDimension id, String label})> options,
) =>
    [
      for (final o in options)
        (id: toUiGroupDimension(o.id), label: o.label),
    ];
