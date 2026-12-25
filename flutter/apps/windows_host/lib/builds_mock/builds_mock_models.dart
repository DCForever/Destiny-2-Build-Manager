/// Fake-data models for the Builds mock-up screen (no persistence / network).
library;

import 'package:destiny2_domain/destiny2_domain.dart';

const List<String> kMockArmorSlots = [
  'helmet',
  'arms',
  'chest',
  'legs',
  'class_item',
];

const Map<String, String> kMockArmorSlotLabels = {
  'helmet': 'Helmet',
  'arms': 'Gauntlets',
  'chest': 'Chest',
  'legs': 'Legs',
  'class_item': 'Class Item',
};

/// Default physical inventory cap (copies of each set piece per slot).
const int kMockDefaultInventoryCap = 2;
const int kMockMinInventoryCap = 1;
const int kMockMaxInventoryCap = 4;

/// Builds required before a set is Ready for re-optimize.
const int kMockReadyBuildCount = 10;

/// Per-slot uses required across those builds.
const int kMockReadySlotUses = 3;

/// EoF armor stats shown on the hybrid loadout card.
enum MockStatId { health, melee, grenade, superAbility, classAbility, weapons }

const List<MockStatId> kMockStatOrder = [
  MockStatId.health,
  MockStatId.melee,
  MockStatId.grenade,
  MockStatId.superAbility,
  MockStatId.classAbility,
  MockStatId.weapons,
];

String mockStatLabel(MockStatId id) {
  switch (id) {
    case MockStatId.health:
      return 'Health';
    case MockStatId.melee:
      return 'Melee';
    case MockStatId.grenade:
      return 'Grenade';
    case MockStatId.superAbility:
      return 'Super';
    case MockStatId.classAbility:
      return 'Class';
    case MockStatId.weapons:
      return 'Weapons';
  }
}

class MockArmorSet {
  const MockArmorSet({required this.id, required this.name});

  final String id;
  final String name;
}

class MockSlotAssignment {
  const MockSlotAssignment({
    required this.slot,
    required this.setId,
    required this.pieceName,
    this.heldCopies = 1,
    this.isExoticSlot = false,
    this.statTotal,
    this.filledIn = false,
    this.isSubstitute = false,
  });

  final String slot;
  final String setId;
  final String pieceName;
  final int heldCopies;
  final bool isExoticSlot;

  /// Sum of the six armor stats on this piece when known.
  ///
  /// Null when inventory / DIM data has no per-piece totals — never invent a
  /// placeholder (the old default of 64 was a fake fixture value).
  final int? statTotal;

  /// True when Fill In Apply to build substituted this slot.
  final bool filledIn;

  /// True when this weapon came from a no-CSV substitute kit (not optimized).
  final bool isSubstitute;

  MockSlotAssignment copyWith({
    String? slot,
    String? setId,
    String? pieceName,
    int? heldCopies,
    bool? isExoticSlot,
    int? statTotal,
    bool? filledIn,
    bool? isSubstitute,
  }) {
    return MockSlotAssignment(
      slot: slot ?? this.slot,
      setId: setId ?? this.setId,
      pieceName: pieceName ?? this.pieceName,
      heldCopies: heldCopies ?? this.heldCopies,
      isExoticSlot: isExoticSlot ?? this.isExoticSlot,
      statTotal: statTotal ?? this.statTotal,
      filledIn: filledIn ?? this.filledIn,
      isSubstitute: isSubstitute ?? this.isSubstitute,
    );
  }
}

class MockSetBonus {
  const MockSetBonus({
    required this.setId,
    required this.setName,
    required this.pieces,
    required this.tier,
    required this.text,
  });

  final String setId;
  final String setName;
  final int pieces;
  final String tier;
  final String text;
}

class MockArtifact {
  const MockArtifact({
    required this.name,
    required this.season,
    this.perks = const [],
  });

  final String name;
  final String season;
  final List<String> perks;
}

class MockStatTotal {
  const MockStatTotal({
    required this.id,
    required this.value,
  });

  final MockStatId id;
  final int value;

  String get label => mockStatLabel(id);
}

class MockBuild {
  const MockBuild({
    required this.id,
    required this.name,
    required this.subclass,
    required this.exoticArmor,
    required this.exoticWeapon,
    required this.slots,
    required this.loop,
    required this.artifact,
    required this.setBonuses,
    required this.stats,
    this.buildId,
    this.possibleReplacementFor,
    this.splitWhy,
    this.creator,
    this.dimLink,
    this.exoticWeaponType,
    this.exoticWeaponDamageType,
    this.exoticWeaponSlot,
    this.armorSetProposal,
    this.setBonusUnresolvedNote,
    this.does,
    this.note,
    this.usesWeaponNames = const [],
    this.aspectNames = const [],
    this.fragmentNames = const [],
    this.modNames = const [],
    this.creatorClaims = const [],
    this.isOptimized = false,
  });

  final String id;
  final String name;
  final String subclass;
  final String exoticArmor;
  final String exoticWeapon;
  final List<MockSlotAssignment> slots;

  /// One-line build loop / description (hybrid card top).
  final String loop;

  final MockArtifact artifact;
  final List<MockSetBonus> setBonuses;
  final List<MockStatTotal> stats;

  /// Source matrix identifier. Display/link metadata only; [id] is storage key.
  final String? buildId;

  /// Source matrix identifier this row may replace.
  final String? possibleReplacementFor;

  final String? splitWhy;
  final String? creator;

  /// Optional dim.gg share URL (`dim.gg/<shareId>` or `dim.gg/<shareId>/…`).
  final String? dimLink;

  /// DIM `Type` for [exoticWeapon] when known from build data (similar suggest).
  final String? exoticWeaponType;

  /// DIM `Element` for [exoticWeapon] when known from build data.
  final String? exoticWeaponDamageType;

  /// Weapon slot wire name (`primary` / `special` / `heavy`) when known.
  final String? exoticWeaponSlot;

  /// Raw Mario `armor_set_proposal` from the matrix (default set constraint).
  final String? armorSetProposal;

  /// Visible reason when Mario's proposal did not map to catalog goals.
  final String? setBonusUnresolvedNote;

  /// Mario `does` / summary text when present (synergy peer matching).
  final String? does;

  /// Mario `note` / DIM notes when present (synergy peer matching + Uses).
  final String? note;

  /// Non-exotic weapon names parsed from Uses: notes (read-only corpus).
  final List<String> usesWeaponNames;

  /// Aspect display names from DIM subclass plugs (read-only corpus).
  final List<String> aspectNames;

  /// Fragment display names from DIM subclass plugs (read-only corpus).
  final List<String> fragmentNames;

  /// Armor mod display names from DIM loadout mods (read-only corpus).
  final List<String> modNames;

  /// Matrix `creator_claims` carried for a later Overview UI (no display here).
  final List<CreatorClaim> creatorClaims;

  /// Optimize readiness hook — set when a confirmed Optimize result is applied.
  final bool isOptimized;

  bool get usesSolipsism =>
      exoticArmor.toLowerCase().contains('solipsism') ||
      slots.any((s) => s.pieceName.toLowerCase().contains('solipsism'));

  /// Shared Solipsism → Prismatic three-way (domain [resolveSolipsismPrismatic]).
  SolipsismPrismaticStatus get solipsismPrismaticStatus {
    if (!usesSolipsism) return SolipsismPrismaticStatus.ok;
    final name = exoticArmor.trim().isNotEmpty
        ? exoticArmor
        : slots
            .map((s) => s.pieceName)
            .firstWhere(
              (n) => n.toLowerCase().contains('solipsism'),
              orElse: () => solipsismExoticName,
            );
    return resolveSolipsismPrismatic(
      exoticName: name,
      subclassKey: subclass,
    );
  }

  /// True when Solipsism is flagged (known-wrong or unknown/empty subclass).
  bool get solipsismNotPrismatic => solipsismPrismaticStatus.isFlagged;

  Set<String> get setIds => {
        for (final s in slots)
          if (!s.isExoticSlot) s.setId,
      };

  MockBuild copyWith({
    String? id,
    String? name,
    String? subclass,
    String? exoticArmor,
    String? exoticWeapon,
    List<MockSlotAssignment>? slots,
    String? loop,
    MockArtifact? artifact,
    List<MockSetBonus>? setBonuses,
    List<MockStatTotal>? stats,
    String? buildId,
    String? possibleReplacementFor,
    String? splitWhy,
    String? creator,
    String? dimLink,
    String? exoticWeaponType,
    String? exoticWeaponDamageType,
    String? exoticWeaponSlot,
    String? armorSetProposal,
    String? setBonusUnresolvedNote,
    String? does,
    String? note,
    List<String>? usesWeaponNames,
    List<String>? aspectNames,
    List<String>? fragmentNames,
    List<String>? modNames,
    List<CreatorClaim>? creatorClaims,
    bool? isOptimized,
  }) {
    return MockBuild(
      id: id ?? this.id,
      name: name ?? this.name,
      subclass: subclass ?? this.subclass,
      exoticArmor: exoticArmor ?? this.exoticArmor,
      exoticWeapon: exoticWeapon ?? this.exoticWeapon,
      slots: slots ?? this.slots,
      loop: loop ?? this.loop,
      artifact: artifact ?? this.artifact,
      setBonuses: setBonuses ?? this.setBonuses,
      stats: stats ?? this.stats,
      buildId: buildId ?? this.buildId,
      possibleReplacementFor:
          possibleReplacementFor ?? this.possibleReplacementFor,
      splitWhy: splitWhy ?? this.splitWhy,
      creator: creator ?? this.creator,
      dimLink: dimLink ?? this.dimLink,
      exoticWeaponType: exoticWeaponType ?? this.exoticWeaponType,
      exoticWeaponDamageType:
          exoticWeaponDamageType ?? this.exoticWeaponDamageType,
      exoticWeaponSlot: exoticWeaponSlot ?? this.exoticWeaponSlot,
      armorSetProposal: armorSetProposal ?? this.armorSetProposal,
      setBonusUnresolvedNote:
          setBonusUnresolvedNote ?? this.setBonusUnresolvedNote,
      does: does ?? this.does,
      note: note ?? this.note,
      usesWeaponNames: usesWeaponNames ?? this.usesWeaponNames,
      aspectNames: aspectNames ?? this.aspectNames,
      fragmentNames: fragmentNames ?? this.fragmentNames,
      modNames: modNames ?? this.modNames,
      creatorClaims: creatorClaims ?? this.creatorClaims,
      isOptimized: isOptimized ?? this.isOptimized,
    );
  }
}

class MockHeldCell {
  const MockHeldCell({
    required this.setId,
    required this.slot,
    required this.held,
  });

  final String setId;
  final String slot;
  final int held;
}

class MockSwapProposal {
  const MockSwapProposal({
    required this.id,
    required this.buildId,
    required this.buildName,
    required this.summary,
    required this.changesSplit,
  });

  final String id;
  final String buildId;
  final String buildName;
  final String summary;
  final bool changesSplit;
}

enum MockSwapDecision { pending, accepted, rejected }

/// Browse readiness filter values.
///
/// [ready] / [notReady] are set-level armor readiness (build count + slot uses).
/// [filledIn] matches builds with Fill In activity (see filter docs).
/// [optimized] matches builds with [MockBuild.isOptimized] after Optimize apply.
enum MockReadiness { ready, notReady, filledIn, optimized }

/// Browse layout for the Builds main pane (Detail is a separate screen).
enum BuildsMockCardLayout { grid, list }

/// In-memory browse sort for the New UI Builds library (after filters).
///
/// [defaultOrder] keeps filter/fixture order so nothing changes until chosen.
/// [subclass] groups by existing [MockBuild.subclass] (no new fields).
enum BuildsMockSort { defaultOrder, nameAsc, nameDesc, subclass }

/// One display-only stat priority row for compact browse cards / list rows.
class BuildsMockStatPriority {
  const BuildsMockStatPriority({
    required this.label,
    this.inferred = false,
  });

  final String label;
  final bool inferred;
}

class MockSetReadiness {
  const MockSetReadiness({
    required this.setId,
    required this.setName,
    required this.buildCount,
    required this.slotUses,
    required this.status,
  });

  final String setId;
  final String setName;
  final int buildCount;
  final Map<String, int> slotUses;
  final MockReadiness status;
}

class BuildsMockFixture {
  const BuildsMockFixture({
    required this.sets,
    required this.builds,
    required this.held,
    required this.swaps,
  });

  final List<MockArmorSet> sets;
  final List<MockBuild> builds;
  final List<MockHeldCell> held;
  final List<MockSwapProposal> swaps;

  MockArmorSet? setById(String id) {
    for (final s in sets) {
      if (s.id == id) return s;
    }
    return null;
  }

  int heldFor({required String setId, required String slot}) {
    for (final h in held) {
      if (h.setId == setId && h.slot == slot) return h.held;
    }
    return 0;
  }
}
