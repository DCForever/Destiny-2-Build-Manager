import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';

import '../auth/windows_oauth_session.dart';
import '../host_bootstrap.dart';
import 'builds_mock_models.dart';

/// Visible reason when a planned instance is absent from the live profile.
const String kApplyLiveInventoryMissingReason =
    'Not in current inventory - re-import DIM CSV';

/// Visible reason when the live inventory read fails or is empty (fail closed).
const String kApplyLiveInventoryReadFailedReason =
    'Could not read live inventory - try again';

/// Host-side Apply to character for the Builds mock page.
///
/// Kept out of the dim_loadouts read-only guard's builds_mock caller list so
/// those files never mention write-client types. Reuses existing oauth +
/// [BungieWriteClient] — no new scopes or auth flows.
class BuildsMockApplyPorts {
  const BuildsMockApplyPorts({
    this.services,
    this.writeClient,
    this.oauthSession,
    this.profileClient,
    this.exoticItemHashes,
    this.socketManifest,
    this.wantedWeaponPlugsByInstance,
    this.equipmentBucketLookup,
    this.equipmentBucketLookupBuilder,
  });

  final AppServices? services;
  final BungieWriteClient? writeClient;
  final WindowsOAuthSession? oauthSession;
  final BungieProfileClient? profileClient;

  /// Optional itemHash set known exotic (definition tierType / catalog).
  /// Merged with OfflineCatalog.isExotic when [services] is present.
  final Set<int>? exoticItemHashes;

  /// Optional manifest/plug lookup for subclass + mod InsertSocketPlugFree.
  final ApplySocketManifestLookup? socketManifest;

  /// Optional build-stored weapon plugs by instance (tests / overrides).
  ///
  /// Production loads these from inventory `socket_plugs` when available.
  final Map<String, List<StoredSocketPlug>>? wantedWeaponPlugsByInstance;

  /// Explicit itemHash → equipment bucketHash (tests / overrides).
  final Map<int, int>? equipmentBucketLookup;

  /// Same builder inventory sync uses (raw defs / catalog slots).
  final EquipmentBucketLookupBuilder? equipmentBucketLookupBuilder;

  BungieWriteClient? get resolvedWriteClient =>
      writeClient ?? services?.writeClient;

  WindowsOAuthSession? get resolvedOauth =>
      oauthSession ?? services?.oauthSession;

  BungieProfileClient? get resolvedProfile =>
      profileClient ?? services?.profileClient;

  Map<int, int>? get resolvedEquipmentBucketLookup =>
      equipmentBucketLookup ?? services?.inventorySync.equipmentBucketLookup;

  EquipmentBucketLookupBuilder? get resolvedEquipmentBucketLookupBuilder =>
      equipmentBucketLookupBuilder ??
      services?.inventorySync.equipmentBucketLookupBuilder;
}

/// One resolved Apply target: membership + character (label and equip share it).
class BuildsMockApplyTarget {
  const BuildsMockApplyTarget({
    required this.membership,
    required this.character,
  });

  final DestinyMembership membership;
  final CharacterSummary character;

  String get characterId => character.characterId;
}

/// Outcome of resolving the Apply target (ok, needs choice, or unavailable).
///
/// DBR-EQP-005: when more than one class-matching character exists, Apply must
/// not auto-pick — [needsChoice] carries the candidates for a picker.
class BuildsMockApplyTargetResolution {
  const BuildsMockApplyTargetResolution.ok(BuildsMockApplyTarget this.target)
      : reason = null,
        candidates = const [];

  /// Multiple class-matching characters — caller must show a picker.
  const BuildsMockApplyTargetResolution.needsChoice(this.candidates)
      : target = null,
        reason = null;

  const BuildsMockApplyTargetResolution.unavailable(String this.reason)
      : target = null,
        candidates = const [];

  final BuildsMockApplyTarget? target;
  final String? reason;

  /// Class-matching Apply targets when the user must choose (length ≥ 2).
  final List<BuildsMockApplyTarget> candidates;

  bool get hasTarget => target != null;

  /// True when Apply must block until the user picks among [candidates].
  bool get needsChoice => candidates.length > 1;
}

/// Result of starting / finishing an apply run (UI owns setState).
class BuildsMockApplyOutcome {
  const BuildsMockApplyOutcome({
    this.progress,
    this.error,
    this.finished = false,
  });

  final ApplyToCharacterProgress? progress;
  final String? error;
  final bool finished;
}

/// Display label for an Apply target character.
///
/// Example: `Warlock 2010 · …4821` (class + light + last 4 of character id).
/// Apply itself cannot be undone — only Fill In has Undo (app build copy).
String formatBuildsMockApplyTargetLabel(CharacterSummary character) {
  final id = character.characterId;
  final suffix = id.length <= 4 ? id : id.substring(id.length - 4);
  return '${character.classType} ${character.light} · …$suffix';
}

/// Class type Builds Apply matches today (Warlock matrix page).
const String kBuildsMockApplyClassType = 'warlock';

/// Resolve the Apply target: class-matching characters on `memberships.first`.
///
/// - Exactly one match → [BuildsMockApplyTargetResolution.ok]
/// - Two or more → [BuildsMockApplyTargetResolution.needsChoice] (DBR-EQP-005)
/// - None / signed out / missing ports → unavailable with a short reason
Future<BuildsMockApplyTargetResolution> resolveBuildsMockApplyTarget(
  BuildsMockApplyPorts ports, {
  String classType = kBuildsMockApplyClassType,
}) async {
  final oauth = ports.resolvedOauth;
  final profile = ports.resolvedProfile;
  if (oauth == null || profile == null) {
    return const BuildsMockApplyTargetResolution.unavailable(
      'Apply needs host services (sign-in + profile).',
    );
  }
  if (!oauth.isSignedIn || oauth.tokens == null) {
    return const BuildsMockApplyTargetResolution.unavailable(
      'Sign in from Settings to apply.',
    );
  }
  try {
    final token = oauth.tokens!.accessToken;
    final memberships = await profile.getMemberships(token);
    if (memberships.isEmpty) {
      return const BuildsMockApplyTargetResolution.unavailable(
        'No Destiny membership found.',
      );
    }
    final membership = memberships.first;
    final characters = await profile.getCharacters(token, membership);
    final want = classType.trim().toLowerCase();
    final matches = <BuildsMockApplyTarget>[
      for (final c in characters)
        if (c.classType.toLowerCase() == want)
          BuildsMockApplyTarget(membership: membership, character: c),
    ];
    if (matches.isEmpty) {
      final label = want.isEmpty
          ? 'matching'
          : '${want[0].toUpperCase()}${want.substring(1)}';
      return BuildsMockApplyTargetResolution.unavailable(
        'No $label character on this account.',
      );
    }
    if (matches.length == 1) {
      return BuildsMockApplyTargetResolution.ok(matches.first);
    }
    return BuildsMockApplyTargetResolution.needsChoice(matches);
  } catch (_) {
    return const BuildsMockApplyTargetResolution.unavailable(
      'Could not load characters for Apply.',
    );
  }
}

/// Runs DIM-style move + bulk equip for [build] using saved Fill In pins.
///
/// [target] must be the same resolved character shown in the Applies-to label.
/// Apply itself is the confirmation — moves run immediately with inline
/// progress. Returns a final outcome (never throws for expected sign-in /
/// empty-plan cases).
Future<BuildsMockApplyOutcome> runBuildsMockApplyToCharacter({
  required MockBuild build,
  required FillInSavedBuildPlan? plan,
  required BuildsMockApplyPorts ports,
  required BuildsMockApplyTarget target,
  required bool Function() isMounted,
  required void Function(ApplyToCharacterProgress progress) onProgress,
  CachedDimLoadout? loadout,
  ApplySocketPlan? socketPlan,
}) async {
  final writeClient = ports.resolvedWriteClient;
  final oauth = ports.resolvedOauth;

  if (writeClient == null || oauth == null) {
    return const BuildsMockApplyOutcome(
      error:
          'Apply to character needs host services (sign-in + write client).',
      finished: true,
    );
  }
  if (!oauth.isSignedIn || oauth.tokens == null) {
    return const BuildsMockApplyOutcome(
      error: 'Sign in from Settings to apply this build to a character.',
      finished: true,
    );
  }

  final items = itemsForBuildsMockApply(build, plan);
  if (items.isEmpty) {
    return const BuildsMockApplyOutcome(
      error:
          'No equippable items. Run Fill In → Apply to build first '
          '(needs inventory instance ids).',
      finished: true,
    );
  }

  final rows = <ApplyItemProgress>[
    for (final item in items)
      ApplyItemProgress(
        id: item.id,
        label: item.label,
        state: ApplyItemState.waiting,
        itemHash: item.itemHash,
        instanceId: item.instanceId,
        slot: item.slot,
      ),
  ];
  final initial = ApplyToCharacterProgress(
    items: List<ApplyItemProgress>.unmodifiable(rows),
    currentIndex: 0,
    total: items.length,
    running: true,
  );
  onProgress(initial);

  try {
    final token = oauth.tokens!.accessToken;
    if (!isMounted()) {
      return const BuildsMockApplyOutcome(finished: true);
    }

    final gated = await _gateApplyItemsAgainstLiveInventory(
      ports: ports,
      accessToken: token,
      membership: target.membership,
      characterId: target.characterId,
      items: items,
      rows: rows,
      onProgress: onProgress,
      isMounted: isMounted,
    );
    if (!isMounted()) {
      return const BuildsMockApplyOutcome(finished: true);
    }
    if (gated == null) {
      return BuildsMockApplyOutcome(
        progress: _finishedProgress(rows),
        finished: true,
      );
    }
    if (gated.items.isEmpty) {
      return BuildsMockApplyOutcome(
        progress: _finishedProgress(rows),
        finished: true,
      );
    }

    ApplySocketManifestLookup? resolvedManifest = ports.socketManifest;
    if (resolvedManifest == null && loadout != null) {
      final subclassHashes = <int>{
        if (loadout.subclass != null) loadout.subclass!.hash,
        for (final row in gated.inventory)
          if (row.bucketHash == kSubclassBucketHash) row.itemHash,
      };
      final armorHashes = <int>{
        for (final row in gated.inventory)
          if (isArmorBucketHash(row.bucketHash)) row.itemHash,
      };
      // Hydrate energyCost for loadout mods + currently equipped plugs so the
      // planner can subtract the plug being replaced (ModRecord dedupe may omit
      // alternate hashes that are still sitting on armor).
      final extraPlugHashes = <int>{
        for (final m in loadout.mods) m.hash,
        ...equippedPlugHashesFromLiveItems(gated.liveItems),
      };
      resolvedManifest = await _buildSocketManifestLookup(
        ports,
        subclassItemHashes: subclassHashes,
        armorItemHashes: armorHashes,
        extraPlugHashes: extraPlugHashes,
      );
    }
    if (!isMounted()) {
      return const BuildsMockApplyOutcome(finished: true);
    }

    final wantedWeaponPlugs = await _resolveWantedWeaponPlugs(
      ports: ports,
      items: gated.items,
    );
    if (!isMounted()) {
      return const BuildsMockApplyOutcome(finished: true);
    }

    // Always plan from successfully equipped items. A prebuilt [socketPlan]
    // is filtered the same way so it cannot bypass that gate.
    final result = await applyToCharacter(
      writeClient: writeClient,
      ctx: WriteClientContext(
        accessToken: token,
        membershipType: target.membership.membershipType,
      ),
      characterId: target.characterId,
      items: gated.items,
      inventory: gated.inventory,
      characterClassById: gated.characterClassById,
      socketPlanBuilder: (equipped) {
        if (socketPlan != null) {
          return filterApplySocketPlanToEquipped(
            socketPlan,
            equipped.map((e) => e.instanceId),
          );
        }
        return socketPlanForApplySync(
          loadout: loadout,
          characterId: target.characterId,
          inventory: gated.inventory,
          liveItems: gated.liveItems,
          successfullyEquipped: equipped,
          manifest: resolvedManifest,
          unlockedPlugSetPlugHashes: gated.unlockedPlugSetPlugHashes,
          wantedWeaponPlugsByInstance: wantedWeaponPlugs,
        );
      },
      onProgress: (progress) {
        if (!isMounted()) return;
        onProgress(_mergeApplyProgress(rows, progress));
      },
    );
    if (!isMounted()) {
      return const BuildsMockApplyOutcome(finished: true);
    }
    final merged = _mergeApplyProgress(rows, result);
    return BuildsMockApplyOutcome(progress: merged, finished: true);
  } catch (e) {
    if (!isMounted()) {
      return const BuildsMockApplyOutcome(finished: true);
    }
    return const BuildsMockApplyOutcome(
      error: kGenericApplyFailureMessage,
      finished: true,
    );
  }
}

/// Present pins + live inventory snapshot for move planning.
class _GatedApplyItems {
  const _GatedApplyItems({
    required this.items,
    required this.inventory,
    this.liveItems = const [],
    this.unlockedPlugSetPlugHashes = const {},
    this.characterClassById = const {},
  });

  final List<ApplyToCharacterItem> items;
  final List<ApplyInventoryItem> inventory;

  /// Raw profile rows (plugHashes) for socket planning.
  final List<RawInventoryItem> liveItems;

  /// Profile (104) + character (105) plug-set hashes (read-only ownership).
  final Set<int> unlockedPlugSetPlugHashes;

  /// characterId → Titan|Hunter|Warlock for dequip replacement class checks.
  final Map<String, String> characterClassById;
}

/// Reads live inventory once. Returns present items + snapshot, or `null` when
/// the read failed / was empty (fail closed — caller must not write).
///
/// Missing instances are marked failed on [rows] with
/// [kApplyLiveInventoryMissingReason]; read failures mark every row with
/// [kApplyLiveInventoryReadFailedReason].
Future<_GatedApplyItems?> _gateApplyItemsAgainstLiveInventory({
  required BuildsMockApplyPorts ports,
  required String accessToken,
  required DestinyMembership membership,
  required String characterId,
  required List<ApplyToCharacterItem> items,
  required List<ApplyItemProgress> rows,
  required void Function(ApplyToCharacterProgress progress) onProgress,
  required bool Function() isMounted,
}) async {
  final profile = ports.resolvedProfile;
  FullInventoryParseResult? parsed;
  if (profile != null) {
    try {
      // Diagnostics distinguish partial profiles (missing component `data`)
      // from a complete read where some instances are simply absent.
      final tierTypeByItemHash = <int, int>{
        for (final h in _exoticHashesForApply(ports)) h: kDestinyExoticTier,
      };
      parsed = await profile.getFullInventoryWithDiagnostics(
        accessToken,
        membership,
        tierTypeByItemHash:
            tierTypeByItemHash.isEmpty ? null : tierTypeByItemHash,
      );
    } catch (_) {
      parsed = null;
    }
  }

  if (!isMounted()) {
    return const _GatedApplyItems(
      items: [],
      inventory: [],
      liveItems: [],
      unlockedPlugSetPlugHashes: {},
    );
  }

  final inventoryIncomplete = parsed == null ||
      !parsed.diagnostics.inventorySectionsComplete ||
      parsed.items.isEmpty;
  if (inventoryIncomplete) {
    for (var i = 0; i < rows.length; i++) {
      rows[i] = rows[i].copyWith(
        state: ApplyItemState.failed,
        reason: kApplyLiveInventoryReadFailedReason,
      );
    }
    onProgress(_finishedProgress(rows));
    return null;
  }

  // Same vault/postmaster → equipment bucket resolution as inventory sync so
  // Apply make-room counts the real character slot, not Vault General.
  final inventory = await _resolveApplyLiveInventoryBuckets(
    parsed.items,
    ports,
  );
  final liveItems = List<RawInventoryItem>.from(inventory);
  final liveIds = <String>{
    for (final item in inventory)
      if (item.instanceId.isNotEmpty) item.instanceId,
  };
  final exoticHashes = _exoticHashesForApply(ports);
  final nameByHash = _catalogNamesByHash(ports);
  final classByHash = _catalogClassByHash(ports);
  final characterClassById = await _characterClassById(
    ports: ports,
    accessToken: accessToken,
    membership: membership,
  );
  if (!isMounted()) {
    return const _GatedApplyItems(
      items: [],
      inventory: [],
      liveItems: [],
      unlockedPlugSetPlugHashes: {},
    );
  }
  final snapshot = <ApplyInventoryItem>[
    for (final item in inventory)
      if (item.instanceId.isNotEmpty)
        ApplyInventoryItem(
          instanceId: item.instanceId,
          itemHash: item.itemHash,
          location: item.bucketHash == kPostmasterBucketHash
              ? 'postmaster'
              : item.location,
          bucketHash: item.bucketHash,
          characterId: item.characterId,
          isExotic: item.isExotic || exoticHashes.contains(item.itemHash),
          power: item.power,
          name: nameByHash[item.itemHash] ?? '',
          isLocked: item.isLocked,
          isTransferable: item.isTransferable,
          classType: classByHash[item.itemHash],
        ),
  ];
  final liveByInstance = <String, ApplyInventoryItem>{
    for (final row in snapshot) row.instanceId: row,
  };
  final present = <ApplyToCharacterItem>[];
  for (var i = 0; i < items.length; i++) {
    if (liveIds.contains(items[i].instanceId)) {
      final live = liveByInstance[items[i].instanceId];
      final isExotic = items[i].isExotic || (live?.isExotic ?? false);
      // Raw name only — applyToCharacter formats once. Prefer catalog/live name
      // over Fill In placeholders like "Exotic weapon".
      final label = _rawApplyItemLabel(
        plannedLabel: items[i].label,
        catalogOrLiveName: nameByHash[items[i].itemHash] ?? live?.name,
      );
      present.add(
        ApplyToCharacterItem(
          id: items[i].id,
          label: label,
          itemHash: items[i].itemHash,
          instanceId: items[i].instanceId,
          slot: items[i].slot,
          isExotic: isExotic,
        ),
      );
      rows[i] = ApplyItemProgress(
        id: items[i].id,
        label: label,
        state: rows[i].state,
        reason: rows[i].reason,
        itemHash: items[i].itemHash,
        instanceId: items[i].instanceId,
        slot: items[i].slot,
      );
    } else {
      rows[i] = rows[i].copyWith(
        state: ApplyItemState.failed,
        reason: kApplyLiveInventoryMissingReason,
      );
    }
  }
  onProgress(
    ApplyToCharacterProgress(
      items: List<ApplyItemProgress>.unmodifiable(rows),
      currentIndex: 0,
      total: rows.length,
      running: present.isNotEmpty,
      appliedCount: 0,
      failedCount: rows.where((r) => r.state == ApplyItemState.failed).length,
      summary: present.isEmpty ? _summaryForRows(rows) : null,
    ),
  );
  return _GatedApplyItems(
    items: present,
    inventory: snapshot,
    liveItems: liveItems,
    // 105 limited to the Apply character (Skeptic should-fix).
    unlockedPlugSetPlugHashes:
        parsed.unlockedPlugSetPlugHashesForCharacter(characterId),
    characterClassById: characterClassById,
  );
}

/// True when live socket capture is present for armor mod planning.
///
/// Energy capacity/usage is optional: when missing, the planner soft-proceeds
/// and lets Bungie `InsertSocketPlugFree` judge. Plug-set sockets may have an
/// empty 310 list after PR70 — capture presence is enough.
bool isArmorModDataKnown(RawInventoryItem? live) {
  if (live == null) return false;
  final capture = live.socketCapture;
  return capture != null && capture.isNotEmpty;
}

/// Armor energy capacity from instance 300, else tier fallback (Armor 3.0).
///
/// Null when neither the energy block nor gearTier is available.
int? resolveApplyArmorEnergyCapacity(RawInventoryItem? live) {
  if (live == null) return null;
  if (live.energyCapacity != null) return live.energyCapacity;
  if (live.gearTier != null) return armorEnergyCapacity(live.gearTier);
  return null;
}

/// Equipped plug hashes from live socket capture (for energy-cost hydration).
Set<int> equippedPlugHashesFromLiveItems(Iterable<RawInventoryItem> liveItems) {
  final out = <int>{};
  for (final row in liveItems) {
    final capture = row.socketCapture;
    if (capture == null) continue;
    for (final sock in capture) {
      if (sock.equippedPlugHash != 0) out.add(sock.equippedPlugHash);
    }
  }
  return out;
}

/// Builds an [ApplySocketPlan] from items that actually equipped this run.
///
/// Armor mods enable only when [isArmorModDataKnown] is true for every equipped
/// armor piece (socket capture 305/310 + instance energy). Subclass ownership
/// uses reusable plugs (310) plus optional profile/character plug sets
/// (104/105); unknown ownership still SKIPs. Weapon perks use build-stored
/// [wantedWeaponPlugsByInstance] vs live reusable plugs (DIM-style free only).
/// Host → planner bridge (exported for the fragment path test).
ApplySocketPlan? socketPlanForApplySync({
  required CachedDimLoadout? loadout,
  required String characterId,
  required List<ApplyInventoryItem> inventory,
  required List<RawInventoryItem> liveItems,
  required List<ApplyToCharacterItem> successfullyEquipped,
  required ApplySocketManifestLookup? manifest,
  Set<int> unlockedPlugSetPlugHashes = const {},
  Map<String, List<StoredSocketPlug>> wantedWeaponPlugsByInstance = const {},
}) {
  final hasWeaponPerks =
      wantedWeaponPlugsByInstance.values.any((plugs) => plugs.isNotEmpty);
  if (loadout == null && !hasWeaponPerks) return null;
  final hasPlugs = loadout != null &&
      (loadout.subclassPlugs.isNotEmpty || loadout.mods.isNotEmpty);
  final hasSubclass = loadout?.subclass != null;
  if (!hasPlugs && !hasSubclass && !hasWeaponPerks) return null;

  final byId = <String, RawInventoryItem>{
    for (final row in liveItems)
      if (row.instanceId.isNotEmpty) row.instanceId: row,
  };

  final resolved = manifest ??
      ApplySocketManifestLookup(
        itemDef: (hash) {
          final subclass = loadout?.subclass;
          final name = subclass?.hash == hash
              ? (subclass?.name ?? 'Subclass')
              : 'Item';
          // No hard-coded subclass layout — empty categories → planner skip.
          if (subclass?.hash == hash) {
            return ApplyManifestItemDef(
              hash: hash,
              name: name,
            );
          }
          return conventionalArmorItemDef(hash: hash, name: name);
        },
        plugDef: (_) => null,
        resolveUniquePlugHashByName: (_) => null,
      );

  final instances = <ApplyInstanceSocketState>[
    for (final row in inventory)
      () {
        final live = byId[row.instanceId];
        final keyed = _equippedPlugsKeyedBySocket(live);
        final fromCapture = _ownedPlugsFromCapture(live);
        final isSubclass = isSubclassBucketHash(row.bucketHash);
        final isArmor = isArmorBucketHash(row.bucketHash);
        final itemDef = resolved.itemDef(row.itemHash);
        // M1: empty plugs ONLY from manifest singleInitialItemHash.
        final emptyPlugs = itemDef?.emptyPlugHashBySocket ?? const {};
        final unlocked = unlockedSocketIndexesFromCapture(live);
        final allowed = buildAllowedPlugsForApplyInstance(
          live: live,
          itemDef: itemDef,
          unlockedPlugSetPlugHashes: unlockedPlugSetPlugHashes,
        );
        // Ownership: 310 reusable + 104/105 + per-socket allow lists (plug-set
        // ∩ unlocked). Tuning/ornaments often appear only via allow lists.
        final owned = <int>{
          if (fromCapture != null) ...fromCapture,
          if (isSubclass || isArmor) ...unlockedPlugSetPlugHashes,
          for (final set in allowed.values) ...set,
        };
        final ownershipKnown = (isSubclass || isArmor)
            ? owned.isNotEmpty
            : (fromCapture != null && fromCapture.isNotEmpty);
        final capturePresent =
            live?.socketCapture != null && live!.socketCapture!.isNotEmpty;
        return ApplyInstanceSocketState(
          instanceId: row.instanceId,
          itemHash: row.itemHash,
          bucketHash: row.bucketHash,
          characterId: row.characterId,
          location: row.location,
          equippedPlugBySocket: keyed ?? const {},
          ownedPlugHashes: owned,
          energyCapacity: resolveApplyArmorEnergyCapacity(live),
          energyUsed: live?.energyUsed,
          emptyPlugHashBySocket: emptyPlugs,
          allowedPlugHashesBySocket: allowed,
          armorModDataKnown: isArmorModDataKnown(live),
          subclassPlugOwnershipKnown: ownershipKnown,
          unlockedSocketIndexes: unlocked,
          socketDataKnown: capturePresent,
        );
      }(),
  ];

  final armorPins = <ApplyArmorPin>[
    for (final item in successfullyEquipped)
      if (_isArmorSlotWire(item.slot))
        () {
          final live = byId[item.instanceId];
          final invBucket = () {
            for (final row in inventory) {
              if (row.instanceId == item.instanceId) return row.bucketHash;
            }
            return null;
          }();
          final resolvedSlot = resolveArmorSlot(
            wireSlot: item.slot,
            bucketHash: live?.bucketHash ?? invBucket,
          );
          return ApplyArmorPin(
            id: item.id,
            label: item.label,
            itemHash: item.itemHash,
            instanceId: item.instanceId,
            slot: resolvedSlot == null
                ? item.slot
                : armorSlotToWire(resolvedSlot),
          );
        }(),
  ];

  final weaponPins = <ApplyWeaponPin>[
    for (final item in successfullyEquipped)
      if (_isWeaponSlotWire(item.slot) ||
          isWeaponBucketHash(byId[item.instanceId]?.bucketHash ??
              _inventoryBucketFor(inventory, item.instanceId)))
        ApplyWeaponPin(
          id: item.id,
          label: item.label,
          itemHash: item.itemHash,
          instanceId: item.instanceId,
          slot: item.slot,
        ),
  ];

  final base = planApplySockets(
    characterId: characterId,
    build: ApplyBuildSocketInputs(
      subclassHash: loadout?.subclass?.hash,
      subclassName: loadout?.subclass?.name ?? '',
      subclassPlugs: [
        for (final p in loadout?.subclassPlugs ?? const <CachedDimNamedHash>[])
          ApplyNamedPlug(name: p.name, hash: p.hash),
      ],
      armorMods: [
        for (final p in loadout?.mods ?? const <CachedDimNamedHash>[])
          ApplyNamedPlug(name: p.name, hash: p.hash),
      ],
    ),
    manifest: resolved,
    instances: instances,
    equippedArmor: armorPins,
  );

  final weaponSteps = planWeaponPerkSteps(
    equippedWeapons: weaponPins,
    instances: instances,
    wantedPlugsByInstance: wantedWeaponPlugsByInstance,
  );
  if (weaponSteps.isEmpty) return base;
  return ApplySocketPlan(
    subclass: base.subclass,
    subclassAlreadyEquipped: base.subclassAlreadyEquipped,
    subclassMissingReason: base.subclassMissingReason,
    subclassPlugs: base.subclassPlugs,
    armorMods: base.armorMods,
    weaponPerks: weaponSteps,
  );
}

int _inventoryBucketFor(List<ApplyInventoryItem> inventory, String instanceId) {
  for (final row in inventory) {
    if (row.instanceId == instanceId) return row.bucketHash;
  }
  return 0;
}

bool _isWeaponSlotWire(String? slot) {
  switch ((slot ?? '').trim().toLowerCase()) {
    case 'primary':
    case 'special':
    case 'heavy':
    case 'kinetic':
    case 'energy':
    case 'power':
    case 'exotic_weapon':
      return true;
    default:
      return false;
  }
}

/// Load build-stored weapon plugs (inventory `socket_plugs`) for Apply pins.
Future<Map<String, List<StoredSocketPlug>>> _resolveWantedWeaponPlugs({
  required BuildsMockApplyPorts ports,
  required List<ApplyToCharacterItem> items,
}) async {
  final injected = ports.wantedWeaponPlugsByInstance;
  if (injected != null) return injected;

  final weaponIds = <String>[
    for (final item in items)
      if (_isWeaponSlotWire(item.slot) && item.instanceId.isNotEmpty)
        item.instanceId,
  ];
  if (weaponIds.isEmpty) return const {};

  final services = ports.services;
  final userId = services?.inventorySync.localUserId;
  if (services == null || userId == null) return const {};

  try {
    final rows = await queryInventoryByInstanceIds(
      services.db,
      userId,
      weaponIds,
    );
    final out = <String, List<StoredSocketPlug>>{};
    for (final row in rows) {
      final plugs = <StoredSocketPlug>[];
      for (final raw in row.socketPlugs ?? const <Map<String, Object?>>[]) {
        final parsed = StoredSocketPlug.tryFromJsonMap(raw);
        if (parsed != null) plugs.add(parsed);
      }
      if (plugs.isNotEmpty) out[row.instanceId] = plugs;
    }
    return out;
  } catch (_) {
    return const {};
  }
}

bool _isArmorSlotWire(String? slot) {
  switch ((slot ?? '').trim().toLowerCase()) {
    case 'helmet':
    case 'arms':
    case 'gauntlets':
    case 'chest':
    case 'legs':
    case 'class_item':
    case 'classitem':
    case 'exotic_armor':
      return true;
    default:
      return false;
  }
}

/// Equipped plugs keyed by socketCapture indexes only (nonzero hashes).
///
/// Returns null when capture is missing/empty — never assumes plugHashes[i]
/// maps to socket i (disabled sockets break that alignment).
Map<int, int>? _equippedPlugsKeyedBySocket(RawInventoryItem? live) {
  if (live == null) return null;
  final capture = live.socketCapture;
  if (capture == null || capture.isEmpty) return null;
  final fromCapture = <int, int>{};
  for (final sock in capture) {
    if (sock.equippedPlugHash != 0) {
      fromCapture[sock.socketIndex] = sock.equippedPlugHash;
    }
  }
  return fromCapture.isEmpty ? null : fromCapture;
}

/// Unlocked socket indexes from 305 enabled+visible only.
///
/// Plug-set sockets (subclass abilities, armor mods) often have an empty 310
/// list; requiring reusable plugs previously locked those sockets. Occupied ≠
/// unlocked — do not derive this from nonzero equippedPlugHash alone. A 310
/// list alone must not unlock a 305-disabled socket.
Set<int>? unlockedSocketIndexesFromCapture(RawInventoryItem? live) {
  final capture = live?.socketCapture;
  if (capture == null || capture.isEmpty) return null;
  final out = <int>{};
  for (final sock in capture) {
    if (sock.isEnabled && sock.isVisible) out.add(sock.socketIndex);
  }
  return out.isEmpty ? null : out;
}

/// Unlocked/reusable plugs from socketCapture when present (existing read data).
///
/// Component 310 reusable plugs require explicit canInsert == true and
/// enabled == true at parse — missing flags are unknown and excluded.
Set<int>? _ownedPlugsFromCapture(RawInventoryItem? live) {
  final capture = live?.socketCapture;
  if (capture == null || capture.isEmpty) return null;
  final owned = <int>{};
  for (final sock in capture) {
    if (sock.equippedPlugHash != 0) owned.add(sock.equippedPlugHash);
    owned.addAll(sock.reusablePlugHashes.where((h) => h != 0));
  }
  return owned.isEmpty ? null : owned;
}

/// Per-socket allowed inserts: definition plug-set ∩ unlocked (104/105/310).
Map<int, Set<int>> buildAllowedPlugsForApplyInstance({
  required RawInventoryItem? live,
  required ApplyManifestItemDef? itemDef,
  required Set<int> unlockedPlugSetPlugHashes,
}) {
  final capture = live?.socketCapture;
  final liveReusable = <int, Set<int>>{};
  final equipped = <int, int>{};
  if (capture != null) {
    for (final sock in capture) {
      final reusable = sock.reusablePlugHashes.where((h) => h != 0).toSet();
      if (reusable.isNotEmpty) liveReusable[sock.socketIndex] = reusable;
      if (sock.equippedPlugHash != 0) {
        equipped[sock.socketIndex] = sock.equippedPlugHash;
      }
    }
  }
  return buildApplyAllowedPlugHashesBySocket(
    manifestPlugSetBySocket: itemDef?.allowedPlugHashesBySocket ?? const {},
    liveReusableBySocket: liveReusable,
    equippedBySocket: equipped,
    unlockedPlugHashes: unlockedPlugSetPlugHashes,
  );
}

/// Armor item def fallback. Socket indexes come from [socketIndexes] when the
/// caller resolved them from DestinyInventoryItemDefinition socketCategories —
/// never invent 0–4 here (fail closed with empty categories).
ApplyManifestItemDef conventionalArmorItemDef({
  required int hash,
  required String name,
  Map<int, int> emptyPlugHashBySocket = const {},
  List<int> socketIndexes = const [],
}) {
  return ApplyManifestItemDef(
    hash: hash,
    name: name,
    socketCategories: socketIndexes.isEmpty
        ? const []
        : [
            ApplyManifestSocketCategory(
              socketCategoryHash: 590099826,
              socketIndexes: socketIndexes,
            ),
          ],
    emptyPlugHashBySocket: emptyPlugHashBySocket,
  );
}

Future<ApplySocketManifestLookup?> _buildSocketManifestLookup(
  BuildsMockApplyPorts ports, {
  Set<int> subclassItemHashes = const {},
  Set<int> armorItemHashes = const {},
  Set<int> extraPlugHashes = const {},
}) async {
  final services = ports.services;
  if (services == null) return null;
  try {
    final refresh = services.manifestRefresh;
    if (refresh is! WindowsManifestRefresh) return null;
    final version = await refresh.service.readCurrentVersion();
    if (version == null || version.isEmpty) return null;
    final cache = FileEntityCache(
      storageRoot: services.storageRoot,
      version: version,
    );
    final abilities =
        await cache.getStore<AbilityRecord>(MvpStoreName.abilities);
    final aspects = await cache.getStore<AspectRecord>(MvpStoreName.aspects);
    final fragments =
        await cache.getStore<FragmentRecord>(MvpStoreName.fragments);
    final mods = await cache.getStore<ModRecord>(MvpStoreName.mods);

    final plugsByHash = <int, ApplyManifestPlugDef>{};
    final hashesByName = <String, List<int>>{};

    void addPlug(ApplyManifestPlugDef def) {
      plugsByHash[def.hash] = def;
      final key = def.name.trim().toLowerCase();
      if (key.isEmpty) return;
      hashesByName.putIfAbsent(key, () => <int>[]).add(def.hash);
    }

    for (final a in abilities) {
      addPlug(
        ApplyManifestPlugDef(
          hash: a.hash,
          name: a.name,
          plugCategoryIdentifier: _abilityCategoryId(a.kind),
        ),
      );
    }
    for (final a in aspects) {
      addPlug(
        ApplyManifestPlugDef(
          hash: a.hash,
          name: a.name,
          plugCategoryIdentifier: 'warlock.shared.aspects',
          fragmentCapacity: a.fragmentCapacity,
        ),
      );
    }
    for (final f in fragments) {
      addPlug(
        ApplyManifestPlugDef(
          hash: f.hash,
          name: f.name,
          plugCategoryIdentifier: 'shared.fragments',
        ),
      );
    }
    for (final m in mods) {
      addPlug(
        ApplyManifestPlugDef(
          hash: m.hash,
          name: m.name,
          plugCategoryIdentifier: _modCategoryId(m.slotCategory),
          // Keep nullable — never coerce missing cost to 0 (M1).
          energyCost: m.energyCost,
        ),
      );
    }

    final catalogNames = <int, String>{};
    for (final item in services.offlineCatalog.baseItems) {
      final name = item.name.trim();
      if (name.isNotEmpty) catalogNames[item.hash] = name;
    }

    // F2: subclass/armor socket indexes from DestinyInventoryItemDefinition.
    // Plug-set sockets: reusable/randomized plug-set hashes → allowed whitelist.
    // Extra plugs (loadout tuning/shaders/ornaments + currently equipped +
    // empty sockets): hydrate plug.energyCost.energyCost from raw when the
    // ModRecord store omitted them or dropped alternate hashes.
    final subclassDefs = <int, ApplyManifestItemDef>{};
    final armorDefs = <int, ApplyManifestItemDef>{};
    final needDefs = {...subclassItemHashes, ...armorItemHashes};
    final hydrateHashes = <int>{...extraPlugHashes};
    if (needDefs.isNotEmpty || hydrateHashes.isNotEmpty) {
      try {
        final table = await refresh.service.loadRawTable(
          version,
          'DestinyInventoryItemDefinition',
        );
        RawTable plugSets = const {};
        try {
          plugSets = await refresh.service.loadRawTable(
            version,
            'DestinyPlugSetDefinition',
          );
        } catch (_) {
          // Without plug sets, allowed lists stay empty → 310-only fallback.
        }

        void hydratePlugFromRaw(int hash) {
          if (hash == 0) return;
          final existing = plugsByHash[hash];
          if (existing != null && existing.energyCost != null) return;
          final raw = table['$hash'];
          if (raw is! Map) return;
          final cat = _plugCategoryFromRawMap(raw) ??
              existing?.plugCategoryIdentifier;
          final nameRaw = (raw['displayProperties'] as Map?)?['name'];
          final name = nameRaw is String && nameRaw.trim().isNotEmpty
              ? nameRaw.trim()
              : (existing?.name ?? catalogNames[hash] ?? '');
          if (cat == null || cat.isEmpty || name.isEmpty) return;
          final costRaw =
              ((raw['plug'] as Map?)?['energyCost'] as Map?)?['energyCost'];
          addPlug(
            ApplyManifestPlugDef(
              hash: hash,
              name: name,
              plugCategoryIdentifier: cat,
              energyCost:
                  costRaw is num ? costRaw.toInt() : existing?.energyCost,
              fragmentCapacity: existing?.fragmentCapacity,
            ),
          );
        }

        for (final hash in hydrateHashes) {
          hydratePlugFromRaw(hash);
        }

        String? plugCat(int plugHash) {
          final known = plugsByHash[plugHash]?.plugCategoryIdentifier;
          if (known != null) return known;
          return _plugCategoryFromRawMap(table['$plugHash']);
        }

        Set<int> plugsFromSet(int? setHash) {
          if (setHash == null || setHash == 0) return const {};
          return _plugHashesFromPlugSetRaw(plugSets['$setHash']);
        }

        for (final hash in subclassItemHashes) {
          final raw = table['$hash'];
          final def = _itemDefFromRawMap(
            hash: hash,
            name: catalogNames[hash] ?? 'Subclass',
            raw: raw,
            plugCategoryByHash: plugCat,
            plugsFromSet: plugsFromSet,
          );
          if (def != null) subclassDefs[hash] = def;
        }
        for (final hash in armorItemHashes) {
          final raw = table['$hash'];
          final empties = _emptyPlugHashesFromItemDefRaw(raw);
          for (final emptyHash in empties.values) {
            hydratePlugFromRaw(emptyHash);
          }
          final name = catalogNames[hash] ?? 'Item';
          // Socket indexes from DestinyInventoryItemDefinition categories —
          // never hard-code 0–4 (fail closed when categories missing).
          armorDefs[hash] = _itemDefFromRawMap(
                hash: hash,
                name: name,
                raw: raw,
                plugCategoryByHash: plugCat,
                emptyPlugHashBySocket: empties,
                plugsFromSet: plugsFromSet,
              ) ??
              conventionalArmorItemDef(
                hash: hash,
                name: name,
                emptyPlugHashBySocket: empties,
              );
        }
      } catch (_) {
        // Leave defs empty → planner skips with fixed text.
      }
    }

    return ApplySocketManifestLookup(
      itemDef: (hash) {
        final name = catalogNames[hash] ?? '';
        if (subclassItemHashes.contains(hash)) {
          return subclassDefs[hash] ??
              ApplyManifestItemDef(
                hash: hash,
                name: name.isNotEmpty ? name : 'Subclass',
              );
        }
        if (armorDefs.containsKey(hash)) return armorDefs[hash];
        return conventionalArmorItemDef(
          hash: hash,
          name: name.isNotEmpty ? name : 'Item',
        );
      },
      plugDef: (hash) => plugsByHash[hash],
      resolveUniquePlugHashByName: (name) {
        final list = hashesByName[name.trim().toLowerCase()] ?? const [];
        if (list.length == 1) return list.first;
        return null;
      },
      resolvePlugHashesByName: (name) =>
          List<int>.from(hashesByName[name.trim().toLowerCase()] ?? const []),
    );
  } catch (_) {
    return null;
  }
}

/// Plug item hashes from a DestinyPlugSetDefinition raw map.
Set<int> _plugHashesFromPlugSetRaw(Object? raw) {
  if (raw is! Map) return const {};
  final list = raw['reusablePlugItems'];
  if (list is! List) return const {};
  final out = <int>{};
  for (final e in list) {
    if (e is! Map) continue;
    final hash = e['plugItemHash'];
    if (hash is num && hash.toInt() != 0) out.add(hash.toInt());
  }
  return out;
}

/// Empty/clear plug hashes from DestinyInventoryItemDefinition socketEntries
/// `singleInitialItemHash` only (M1 — never invent from 310 cost).
Map<int, int> _emptyPlugHashesFromItemDefRaw(Object? raw) {
  if (raw is! Map) return const {};
  final sockets = raw['sockets'];
  if (sockets is! Map) return const {};
  final entriesRaw = sockets['socketEntries'];
  if (entriesRaw is! List) return const {};
  final out = <int, int>{};
  for (var i = 0; i < entriesRaw.length; i++) {
    final entry = entriesRaw[i];
    if (entry is! Map) continue;
    final initial = entry['singleInitialItemHash'];
    if (initial is! num) continue;
    final hash = initial.toInt();
    if (hash == 0) continue;
    out[i] = hash;
  }
  return out;
}

/// Builds an [ApplyManifestItemDef] from a raw DestinyInventoryItemDefinition
/// map (subclass or armor). Returns null when socket categories cannot be
/// resolved — callers must fail closed (no invented indexes).
ApplyManifestItemDef? _itemDefFromRawMap({
  required int hash,
  required String name,
  required Object? raw,
  required String? Function(int plugHash) plugCategoryByHash,
  Map<int, int> emptyPlugHashBySocket = const {},
  Set<int> Function(int? setHash)? plugsFromSet,
}) {
  if (raw is! Map) return null;
  final sockets = raw['sockets'];
  if (sockets is! Map) return null;
  final catsRaw = sockets['socketCategories'];
  if (catsRaw is! List || catsRaw.isEmpty) return null;

  final categories = <ApplyManifestSocketCategory>[];
  for (final entry in catsRaw) {
    if (entry is! Map) continue;
    final catHash = entry['socketCategoryHash'];
    final indexesRaw = entry['socketIndexes'];
    if (catHash is! num || indexesRaw is! List) continue;
    final indexes = <int>[
      for (final i in indexesRaw)
        if (i is num) i.toInt(),
    ];
    if (indexes.isEmpty) continue;
    categories.add(
      ApplyManifestSocketCategory(
        socketCategoryHash: catHash.toInt(),
        socketIndexes: indexes,
      ),
    );
  }
  if (categories.isEmpty) return null;

  final hints = <int, String>{};
  final allowedBySocket = <int, Set<int>>{};
  final entriesRaw = sockets['socketEntries'];
  if (entriesRaw is List) {
    for (var i = 0; i < entriesRaw.length; i++) {
      final entry = entriesRaw[i];
      if (entry is! Map) continue;
      final initial = entry['singleInitialItemHash'];
      if (initial is num && initial.toInt() != 0) {
        final cat = plugCategoryByHash(initial.toInt());
        if (cat != null && cat.isNotEmpty) hints[i] = cat;
      }
      if (plugsFromSet != null) {
        final reusable = (entry['reusablePlugSetHash'] as num?)?.toInt();
        final randomized = (entry['randomizedPlugSetHash'] as num?)?.toInt();
        final plugs = <int>{
          ...plugsFromSet(reusable),
          ...plugsFromSet(randomized),
        };
        if (plugs.isNotEmpty) allowedBySocket[i] = plugs;
      }
    }
  }

  return ApplyManifestItemDef(
    hash: hash,
    name: name,
    socketCategories: categories,
    socketPlugCategoryHint: hints,
    emptyPlugHashBySocket: emptyPlugHashBySocket,
    allowedPlugHashesBySocket: allowedBySocket,
  );
}

String? _plugCategoryFromRawMap(Object? raw) {
  if (raw is! Map) return null;
  final plug = raw['plug'];
  if (plug is! Map) return null;
  final cat = plug['plugCategoryIdentifier'];
  return cat is String && cat.isNotEmpty ? cat : null;
}

String _abilityCategoryId(AbilityKind kind) {
  switch (kind) {
    case AbilityKind.superAbility:
      return 'warlock.shared.supers';
    case AbilityKind.classAbility:
      return 'warlock.shared.class_abilities';
    case AbilityKind.movement:
      return 'warlock.shared.movement';
    case AbilityKind.melee:
      return 'warlock.shared.melee';
    case AbilityKind.grenade:
      return 'warlock.shared.grenades';
  }
}

String _modCategoryId(ModSlotCategory slot) {
  switch (slot) {
    case ModSlotCategory.helmet:
      return 'enhancements.v2_head';
    case ModSlotCategory.arms:
      return 'enhancements.v2_arms';
    case ModSlotCategory.chest:
      return 'enhancements.v2_chest';
    case ModSlotCategory.legs:
      return 'enhancements.v2_legs';
    case ModSlotCategory.classItem:
      return 'enhancements.v2_class';
    case ModSlotCategory.general:
      return 'enhancements.v2_general';
    case ModSlotCategory.tuning:
      return 'enhancements.tuning';
  }
}

ApplyToCharacterProgress _mergeApplyProgress(
  List<ApplyItemProgress> rows,
  ApplyToCharacterProgress partial,
) {
  final byId = <String, ApplyItemProgress>{
    for (final row in partial.items) row.id: row,
  };
  for (var i = 0; i < rows.length; i++) {
    final updated = byId[rows[i].id];
    if (updated != null) {
      rows[i] = updated;
    }
  }
  final knownIds = {for (final row in rows) row.id};
  for (final row in partial.items) {
    if (!knownIds.contains(row.id)) {
      rows.add(row);
      knownIds.add(row.id);
    }
  }
  final applied = _countNonAuxiliary(rows, ApplyItemState.done);
  final failed = _countNonAuxiliary(rows, ApplyItemState.failed);
  var currentIndex = 0;
  if (!partial.running) {
    currentIndex = rows.isEmpty ? 0 : rows.length - 1;
  } else if (partial.items.isNotEmpty) {
    final activeId = partial.items[partial.currentIndex.clamp(
      0,
      partial.items.length - 1,
    )].id;
    final idx = rows.indexWhere((r) => r.id == activeId);
    if (idx >= 0) currentIndex = idx;
  }
  return ApplyToCharacterProgress(
    items: List<ApplyItemProgress>.unmodifiable(rows),
    currentIndex: currentIndex,
    total: rows.where((r) => !isAuxiliaryApplyRow(r)).length,
    running: partial.running,
    appliedCount: applied,
    failedCount: failed,
    summary: partial.running ? null : _summaryForRows(rows),
  );
}

int _countNonAuxiliary(List<ApplyItemProgress> rows, ApplyItemState state) {
  var n = 0;
  for (final row in rows) {
    if (isAuxiliaryApplyRow(row)) continue;
    if (row.state == state) n += 1;
  }
  return n;
}

ApplyToCharacterProgress _finishedProgress(List<ApplyItemProgress> rows) {
  return ApplyToCharacterProgress(
    items: List<ApplyItemProgress>.unmodifiable(rows),
    currentIndex: rows.isEmpty ? 0 : rows.length - 1,
    total: rows.where((r) => !isAuxiliaryApplyRow(r)).length,
    running: false,
    appliedCount: _countNonAuxiliary(rows, ApplyItemState.done),
    failedCount: _countNonAuxiliary(rows, ApplyItemState.failed),
    summary: _summaryForRows(rows),
  );
}

String _summaryForRows(List<ApplyItemProgress> rows) {
  final applied = _countNonAuxiliary(rows, ApplyItemState.done);
  final failed = _countNonAuxiliary(rows, ApplyItemState.failed);
  return '$applied applied, $failed failed';
}

List<ApplyToCharacterItem> itemsForBuildsMockApply(
  MockBuild build,
  FillInSavedBuildPlan? plan,
) {
  final applied = plan?.applied ?? const <FillInAppliedSlot>[];
  if (applied.isEmpty) return const [];
  final exoticSlots = <String>{};
  for (final s in build.slots) {
    if (s.isExoticSlot) exoticSlots.add(s.slot);
  }
  // Pass raw Fill In labels; applyToCharacter formats the outcome once.
  return [
    for (final slot in applied)
      if (slot.instanceId != null &&
          slot.instanceId!.isNotEmpty &&
          slot.itemHash != null)
        ApplyToCharacterItem(
          id: '${build.id}-${slot.slotWire}',
          label: slot.label,
          itemHash: slot.itemHash!,
          instanceId: slot.instanceId!,
          slot: slot.slotWire,
          isExotic: exoticSlots.contains(slot.slotWire) ||
              _slotWireLooksExotic(slot.slotWire),
        ),
  ];
}

/// Prefer a real item name over Fill In / slot placeholders.
String _rawApplyItemLabel({
  required String plannedLabel,
  String? catalogOrLiveName,
}) {
  final fromCatalog = (catalogOrLiveName ?? '').trim();
  if (fromCatalog.isNotEmpty) return fromCatalog;
  return plannedLabel.trim();
}

/// Resolve vault/postmaster bucket hashes via the same lookup sync uses.
Future<List<RawInventoryItem>> _resolveApplyLiveInventoryBuckets(
  List<RawInventoryItem> items,
  BuildsMockApplyPorts ports,
) async {
  final transferHashes = <int>[
    for (final item in items)
      if (needsEquipmentBucketResolution(item.bucketHash)) item.itemHash,
  ];
  if (transferHashes.isEmpty) return items;

  var lookup = await resolveEquipmentBucketLookup(
    transferHashes: transferHashes,
    equipmentBucketLookup: ports.resolvedEquipmentBucketLookup,
    equipmentBucketLookupBuilder: ports.resolvedEquipmentBucketLookupBuilder,
  );
  if (lookup.isEmpty) {
    lookup = _catalogEquipmentBucketLookup(ports, transferHashes);
  }
  if (lookup.isEmpty) return items;

  final resolved = resolveTransferContainerBuckets(items, lookup);
  return resolved.items;
}

Map<int, int> _catalogEquipmentBucketLookup(
  BuildsMockApplyPorts ports,
  List<int> transferHashes,
) {
  final catalog = ports.services?.offlineCatalog;
  if (catalog == null || catalog.baseItems.isEmpty) return const {};
  final slots = <int, String>{
    for (final item in catalog.baseItems)
      if (item.slot != null && item.slot!.isNotEmpty) item.hash: item.slot!,
  };
  return buildEquipmentBucketLookupFromSlots(
    slots,
    onlyHashes: transferHashes,
  );
}

bool _slotWireLooksExotic(String slotWire) {
  final wire = slotWire.trim().toLowerCase();
  return wire == 'exotic_weapon' || wire == 'exotic_armor';
}

/// Exotic hashes from inject + OfflineCatalog (definition isExotic / tierType).
Set<int> _exoticHashesForApply(BuildsMockApplyPorts ports) {
  final hashes = <int>{...?ports.exoticItemHashes};
  final catalog = ports.services?.offlineCatalog;
  if (catalog != null) {
    for (final item in catalog.baseItems) {
      if (item.isExotic) hashes.add(item.hash);
    }
  }
  return hashes;
}

Map<int, String> _catalogNamesByHash(BuildsMockApplyPorts ports) {
  final out = <int, String>{};
  final catalog = ports.services?.offlineCatalog;
  if (catalog == null) return out;
  for (final item in catalog.baseItems) {
    final name = item.name.trim();
    if (name.isNotEmpty) out[item.hash] = name;
  }
  return out;
}

Map<int, String> _catalogClassByHash(BuildsMockApplyPorts ports) {
  final out = <int, String>{};
  final catalog = ports.services?.offlineCatalog;
  if (catalog == null) return out;
  for (final item in catalog.baseItems) {
    final classType = item.classType?.trim() ?? '';
    if (classType.isNotEmpty) out[item.hash] = classType;
  }
  return out;
}

Future<Map<String, String>> _characterClassById({
  required BuildsMockApplyPorts ports,
  required String accessToken,
  required DestinyMembership membership,
}) async {
  final profile = ports.resolvedProfile;
  if (profile == null) return const {};
  try {
    final characters = await profile.getCharacters(accessToken, membership);
    return {
      for (final c in characters)
        if (c.characterId.isNotEmpty && c.classType.trim().isNotEmpty)
          c.characterId: c.classType,
    };
  } catch (_) {
    return const {};
  }
}
