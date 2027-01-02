import 'dart:math';

import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:flutter/foundation.dart';

import '../builds_mock/builds_mock_models.dart';
import '../builds_mock/builds_mock_proposed_sets.dart';
import '../optimizer/optimizer_controller.dart' show OptimizeRunner;
import '../optimizer/optimizer_format.dart';
import '../synergy/synergy_ranking_host.dart';
import 'builds_optimize_apply.dart';
import 'builds_optimize_dim_stat_targets.dart';
import 'builds_optimize_inventory_pool.dart';
import 'builds_optimize_preferred_stats.dart';
import 'weapon_optimize_apply.dart';

/// How Optimize was invoked from Builds detail.
enum BuildsOptimizeMode {
  /// Show results panel; wait for Use this result.
  panel,

  /// Auto-apply combination #1 (Fill In shortcut).
  autoApplyFirst,
}

/// In-process Optimize runner for Builds detail (CSV pool → isolate → confirm).
class BuildsOptimizeController extends ChangeNotifier {
  BuildsOptimizeController({
    this.optimizeRunner,
    this.loadArmorItems,
    this.loadWeaponItems,
    this.optimizeStore,
    this.fillInStore,
    this.guardianClass = GuardianClass.warlock,
    this.setBonusKeyByItemHash = const <int, String>{},
    this.knownSetKeys = const <String>{},
    this.statTargets = const SoftStatTargets(),
    SynergyRankingHost? synergyRankingHost,
  }) : _synergyHost = synergyRankingHost ?? SynergyRankingHost();

  /// Defaults to [optimizeArmorInIsolate].
  final OptimizeRunner? optimizeRunner;

  final SynergyRankingHost _synergyHost;

  /// Load DIM armor CSV cache items (armor only). Null → no CSV.
  final Future<List<FillInInventoryItem>?> Function()? loadArmorItems;

  /// Load DIM weapons CSV cache items (weapons only). Null / empty → substitute.
  final Future<List<FillInInventoryItem>?> Function()? loadWeaponItems;

  final OptimizeBuildStore? optimizeStore;
  final FillInMissingListStore? fillInStore;

  GuardianClass guardianClass;
  Map<int, String> setBonusKeyByItemHash;
  Set<String> knownSetKeys;
  SoftStatTargets statTargets;

  bool _running = false;
  bool _disposed = false;
  bool _applying = false;
  String? _error;
  String? _disabledReason;
  ArmorOptimizeResponse? _response;
  bool _showAll = false;
  int _selectedIndex = 0;
  bool _panelOpen = false;
  /// Session-only: Solipsism exotic with a non-Prismatic subclass (BUG-021).
  bool _solipsismFlagged = false;
  int _runEpoch = 0;
  String? _responseBuildId;

  MockBuild? _undoBaseline;
  int? _appliedResultIndex;

  /// Prior Fill In plan for this build at apply time (null = absent).
  FillInSavedBuildPlan? _priorFillInPlan;
  bool _priorFillInCaptured = false;

  /// Prior Optimize overlay for this build at apply time (null = absent).
  OptimizedBuildRecord? _priorOptimizeRecord;
  bool _priorOptimizeCaptured = false;

  List<FillInInventoryItem> _armorItems = const [];
  DateTime? _csvImportedAt;
  bool _armorPoolFromLiveInventory = false;

  /// Local app DB root used to prefer synced inventory over the DIM Armor CSV.
  ///
  /// Set by BuildsMockPage when [storageRoot] is available (including for
  /// injected controllers). Null → CSV-only path (tests without a sync).
  StorageRoot? storageRoot;

  /// Host [AppDatabase] for live inventory pool reads (FEAT-20261224-033).
  ///
  /// Set by BuildsMockPage from [AppServices.db] (or tests). Lifetime stays
  /// with the host — this controller never closes it. Null → CSV-only path.
  AppDatabase? appDatabase;

  /// Optional offline catalog by item hash for class / name / exotic annotate.
  Map<int, CatalogItem>? armorPoolCatalogByHash;

  /// Optional local-manifest plug resolver for base+tuning pool stats (BUG-022).
  ///
  /// Null → synced current stats are left as-is (cannot back out contributions).
  PlugStatSource? Function(int hash)? armorPoolPlugResolver;

  List<FillInInventoryItem> _weaponItems = const [];
  bool _hasWeaponsCsv = false;
  String? _weaponsCsvReason;
  WeaponOptimizeResponse? _weaponResponse;
  bool _weaponPanelOpen = false;
  int _weaponSelectedIndex = 0;
  MockBuild? _armorAppliedBuild;
  FillInSavedBuildPlan? _planAfterArmor;

  /// Session-only Rank by synergy (armor + weapons). Default OFF.
  bool _rankBySynergy = false;
  String? _synergyUnavailableNote;
  String? _synergySetReason;
  /// Optional override keyword; when empty, uses build name token.
  String _synergyKeyword = '';
  List<WeaponPeerCorpusEntry> _weaponPeerCorpus = const [];
  WeaponRecommendResult? _weaponRecommendations;
  List<PlugPeerCorpusEntry> _plugPeerCorpus = const [];
  PlugRecommendResult? _plugRecommendations;

  bool get running => _running;
  bool get applying => _applying;
  String? get error => _error;
  String? get disabledReason => _disabledReason;
  bool get panelOpen => _panelOpen;
  /// True when the last Optimize run was for Solipsism off Prismatic.
  bool get solipsismFlagged => _solipsismFlagged;
  bool get showAll => _showAll;
  int get selectedIndex => _selectedIndex;
  ArmorOptimizeResponse? get response => _response;
  String? get responseBuildId => _responseBuildId;
  List<FillInInventoryItem> get armorItems => _armorItems;
  DateTime? get csvImportedAt => _csvImportedAt;

  /// True when the current armor pool came from the local inventory sync.
  bool get armorPoolFromLiveInventory => _armorPoolFromLiveInventory;
  int? get appliedResultIndex => _appliedResultIndex;
  bool get canUndo => _undoBaseline != null;

  List<ArmorCombination> get combinations =>
      _response?.combinations ?? const [];

  bool get hasArmorCsv =>
      _disabledReason == null && _armorItems.isNotEmpty;

  List<FillInInventoryItem> get weaponItems => _weaponItems;
  bool get hasWeaponsCsv => _hasWeaponsCsv;
  String? get weaponsCsvReason => _weaponsCsvReason;
  bool get weaponPanelOpen => _weaponPanelOpen;
  int get weaponSelectedIndex => _weaponSelectedIndex;
  List<WeaponOptimizeCombination> get weaponCombinations =>
      _weaponResponse?.combinations ?? const [];
  MockBuild? get armorAppliedBuild => _armorAppliedBuild;
  bool get rankBySynergy => _rankBySynergy;
  String? get synergyUnavailableNote => _synergyUnavailableNote;
  String? get synergySetReason => _synergySetReason;
  String get synergyKeyword => _synergyKeyword;
  WeaponRecommendResult? get weaponRecommendations => _weaponRecommendations;
  PlugRecommendResult? get plugRecommendations => _plugRecommendations;

  void setRankBySynergy(bool value) {
    if (_rankBySynergy == value) return;
    _rankBySynergy = value;
    if (!_rankBySynergy) {
      _synergyUnavailableNote = null;
      _synergySetReason = null;
      _weaponRecommendations = null;
      _plugRecommendations = null;
    } else {
      _refreshSynergyRecommendationsIfReady();
    }
    notifyListeners();
  }

  void _refreshSynergyRecommendationsIfReady() {
    final build = _armorAppliedBuild;
    if (!_rankBySynergy || build == null) return;
    final keyword = _synergyKeyword.trim().isNotEmpty
        ? _synergyKeyword.trim()
        : keywordFromCreatorName(build.name);
    final exotic = build.exoticArmor.isNotEmpty
        ? build.exoticArmor
        : build.exoticWeapon;

    if (_weaponResponse != null) {
      final inventory = _weaponItems.isNotEmpty
          ? _weaponItems
          : const <FillInInventoryItem>[];
      if (inventory.isEmpty) {
        _weaponRecommendations = null;
      } else {
        final empty = emptyUnpinnedWeaponSlots(
          build: build,
          plan: _planAfterArmor,
        );
        // Only empty/unpinned slots — never fall back to all weapon slots.
        _weaponRecommendations = recommendWeaponsFromSpec(
          exoticName: exotic,
          subclassKey: build.subclass,
          keyword: keyword,
          emptySlots: empty,
          inventory: inventory,
          corpus: _weaponPeerCorpus,
          excludeIds: {build.id},
        );
      }
    }

    final candidates = <PlugCandidate>[
      for (final row in _plugPeerCorpus) ...[
        for (final n in row.aspectNames)
          PlugCandidate(name: n, kind: PlugRecommendKind.aspect),
        for (final n in row.fragmentNames)
          PlugCandidate(name: n, kind: PlugRecommendKind.fragment),
        for (final n in row.modNames)
          PlugCandidate(name: n, kind: PlugRecommendKind.armorMod),
      ],
    ];
    _plugRecommendations = recommendPlugsFromSpec(
      exoticName: exotic,
      subclassKey: build.subclass,
      keyword: keyword,
      corpus: _plugPeerCorpus,
      candidates: candidates,
      emptyKinds: {
        if (build.aspectNames.isEmpty) PlugRecommendKind.aspect,
        if (build.fragmentNames.isEmpty) PlugRecommendKind.fragment,
        if (build.modNames.isEmpty) PlugRecommendKind.armorMod,
      },
      excludeIds: {build.id},
    );
  }

  void setSynergyKeyword(String value) {
    if (_synergyKeyword == value) return;
    _synergyKeyword = value;
    if (_rankBySynergy) {
      _refreshSynergyRecommendationsIfReady();
    }
    notifyListeners();
  }

  /// Inject read-only matrix/mock corpus for set derivation.
  void setArmorSetCorpus(List<ArmorSetCorpusEntry> corpus) {
    _synergyHost.setArmorSetCorpus(corpus);
  }

  /// Inject read-only peer Uses corpus for weapon recommendations.
  void setWeaponPeerCorpus(List<WeaponPeerCorpusEntry> corpus) {
    _weaponPeerCorpus = List<WeaponPeerCorpusEntry>.unmodifiable(corpus);
  }

  /// Inject read-only peer aspect/fragment/mod corpus.
  void setPlugPeerCorpus(List<PlugPeerCorpusEntry> corpus) {
    _plugPeerCorpus = List<PlugPeerCorpusEntry>.unmodifiable(corpus);
  }

  ArmorPoolCoverageReport? coverageForClass(GuardianClass cls) {
    if (_armorItems.isEmpty) return null;
    return computeArmorPoolSetCoverage(
      items: _armorItems,
      guardianClass: cls,
      knownSetKeys: knownSetKeys,
      setKeyByItemHash: setBonusKeyByItemHash,
    );
  }

  Future<void> refreshArmorCsv() async {
    _error = null;

    // BUG-022: when a local inventory sync has armor rows, they replace the CSV.
    // FEAT-033: reuse the host AppDatabase — never open a second connection.
    final db = appDatabase;
    if (db != null) {
      try {
        final live = await loadSyncedArmorPoolItems(
          db: db,
          catalogByHash: armorPoolCatalogByHash,
          keepClass: guardianClass,
          resolvePlug: armorPoolPlugResolver,
        );
        if (live != null && live.isNotEmpty) {
          _armorItems = List<FillInInventoryItem>.unmodifiable(live);
          _disabledReason = null;
          _csvImportedAt = DateTime.now();
          _armorPoolFromLiveInventory = true;
          notifyListeners();
          return;
        }
      } catch (e) {
        // Fall through to CSV — do not leave Optimize stuck on a sync read error.
        _error = e.toString();
      }
    }

    _armorPoolFromLiveInventory = false;
    final loader = loadArmorItems;
    if (loader == null) {
      _armorItems = const [];
      _disabledReason = kBuildsOptimizeNoCsvReason;
      _csvImportedAt = null;
      notifyListeners();
      return;
    }
    try {
      final items = await loader();
      if (items == null || items.isEmpty) {
        _armorItems = const [];
        _disabledReason = kBuildsOptimizeNoCsvReason;
        _csvImportedAt = null;
      } else {
        _armorItems = List<FillInInventoryItem>.unmodifiable(items);
        _disabledReason = null;
        _csvImportedAt = DateTime.now();
      }
    } catch (e) {
      _armorItems = const [];
      _disabledReason = kBuildsOptimizeNoCsvReason;
      _csvImportedAt = null;
      _error = e.toString();
    }
    notifyListeners();
  }

  /// Refresh Weapons CSV cache (offline only). Empty → substitute path.
  Future<void> refreshWeaponsCsv() async {
    final loader = loadWeaponItems;
    if (loader == null) {
      _weaponItems = const [];
      _hasWeaponsCsv = false;
      _weaponsCsvReason = kWeaponOptimizeNoCsvReason;
      notifyListeners();
      return;
    }
    try {
      final items = await loader();
      if (items == null || items.isEmpty) {
        _weaponItems = const [];
        _hasWeaponsCsv = false;
        _weaponsCsvReason = kWeaponOptimizeNoCsvReason;
      } else {
        _weaponItems = List<FillInInventoryItem>.unmodifiable(items);
        _hasWeaponsCsv = true;
        _weaponsCsvReason = null;
      }
    } catch (e) {
      _weaponItems = const [];
      _hasWeaponsCsv = false;
      _weaponsCsvReason = kWeaponOptimizeNoCsvReason;
      _error = e.toString();
    }
    notifyListeners();
  }

  void setShowAll(bool value) {
    if (_showAll == value) return;
    _showAll = value;
    notifyListeners();
  }

  void selectResult(int index) {
    if (index < 0 || index >= combinations.length) return;
    if (_selectedIndex == index) return;
    _selectedIndex = index;
    notifyListeners();
  }

  void selectWeaponResult(int index) {
    if (index < 0 || index >= weaponCombinations.length) return;
    if (_weaponSelectedIndex == index) return;
    _weaponSelectedIndex = index;
    notifyListeners();
  }

  void closePanel() {
    if (!_panelOpen &&
        !_running &&
        _response == null &&
        !_solipsismFlagged &&
        _responseBuildId == null) {
      return;
    }
    _runEpoch += 1;
    _running = false;
    _panelOpen = false;
    _response = null;
    _responseBuildId = null;
    _selectedIndex = 0;
    _showAll = false;
    _error = null;
    _solipsismFlagged = false;
    notifyListeners();
  }

  void closeWeaponPanel() {
    if (!_weaponPanelOpen && _weaponResponse == null) return;
    _weaponPanelOpen = false;
    _weaponResponse = null;
    _weaponSelectedIndex = 0;
    _armorAppliedBuild = null;
    _planAfterArmor = null;
    notifyListeners();
  }

  /// Run optimizer for [build]. Panel mode shows results; auto mode applies #1.
  ///
  /// [fillInPlan] supplies Fill In `proposed`/`filled` armor rows when the
  /// build has no [MockBuild.setBonuses] yet (proposed-set goals).
  ///
  /// [dimStatConstraints] — matched DIM loadout constraints. Used only when
  /// controller [statTargets] and [preferredStatTargetsFromBuild] are empty
  /// (BUG-018). `minStat` → soft thresholds; `maxStat` → one-sided re-rank.
  Future<MockBuild?> runOptimize({
    required MockBuild build,
    required BuildsOptimizeMode mode,
    FillInSavedBuildPlan? fillInPlan,
    List<CachedDimStatConstraint>? dimStatConstraints,
  }) async {
    if (_running || _applying) return null;
    if (_disabledReason != null || _armorItems.isEmpty) {
      _error = _disabledReason ?? kBuildsOptimizeNoCsvReason;
      notifyListeners();
      return null;
    }

    final epoch = ++_runEpoch;
    final runBuildId = build.id;
    _running = true;
    _error = null;
    _response = null;
    _responseBuildId = null;
    _panelOpen = mode == BuildsOptimizeMode.panel;
    // Shared Solipsism → Prismatic rule (invalid or needsReview → flag).
    _solipsismFlagged = build.solipsismPrismaticStatus.isFlagged;
    notifyListeners();

    try {
      final candidates = candidatesFromDimArmorItems(
        items: _armorItems,
        guardianClass: guardianClass,
        setBonusKeyByItemHash: setBonusKeyByItemHash,
      );
      // Proposed sets (4pc or 2+2) → hard KitConstraints.setBonusGoals.
      final setGoals = proposedSetBonusGoalsFor(
        build: build,
        plan: fillInPlan,
        armorItems: _armorItems,
        setBonusKeyByItemHash: setBonusKeyByItemHash,
      );
      // Preferred / inferred stats from the build detail row (soft closeness).
      // Controller [statTargets] remain a manual override when non-empty.
      final preferred = statTargets.values.isNotEmpty
          ? BuildsOptimizePreferredStats(
              targets: {
                for (final e in statTargets.values.entries)
                  if (e.value > 0) e.key: e.value,
              },
              priorities: [
                for (final e in statTargets.values.entries)
                  if (e.value > 0) e.key,
              ],
            )
          : preferredStatTargetsFromBuild(build);
      // BUG-018: when the build has no preferred targets, use matched DIM
      // minStat/maxStat. Keyword-inferred priorities are not constraints.
      final dimBounds = preferred.isEmpty
          ? dimOptimizeStatBoundsFromConstraints(dimStatConstraints)
          : DimOptimizeStatBounds.empty;
      // Domain maximize only for high preferred targets (prune hint). Low
      // targets (Health 30, Melee 20) stay closeness-only so they are not
      // pushed up before the absolute-distance re-rank below. High DIM
      // minimums get the same prune hint; low mins stay threshold + re-rank.
      const highPriorityFloor = 70;
      final maximizePriorities = <ArmorStatName>[
        if (preferred.targets.isNotEmpty)
          for (final p in preferred.priorities)
            if ((preferred.targets[p] ?? 0) >= highPriorityFloor) p
        else
          for (final e in dimBounds.minimums.entries)
            if (e.value >= highPriorityFloor) e.key,
      ];
      var rankingMode = ArmorOptimizeRankingMode.standard;
      var synergyTagWeights = const <String, int>{};
      var synergyItemTagsByHash = const <int, List<String>>{};
      var synergyPreferred = const <SetBonusCoverageGoal>[];
      var synergyPreferredAlt = const <SetBonusCoverageGoal>[];
      _synergyUnavailableNote = null;
      _synergySetReason = null;
      if (_rankBySynergy) {
        rankingMode = ArmorOptimizeRankingMode.synergy;
        final loaded = await _synergyHost.ensureLoaded();
        if (!loaded) {
          _synergyUnavailableNote = kSynergyDataUnavailableNote;
        } else {
          final ctx = _synergyHost.contextForBuild(
            build: build,
            itemHashes: candidates.map((c) => c.itemHash),
            itemNamesByHash: {
              for (final c in candidates)
                if (c.itemName != null) c.itemHash: c.itemName,
            },
          );
          if (ctx == null || ctx.isEmpty) {
            _synergyUnavailableNote = kSynergyDataUnavailableNote;
          } else {
            synergyTagWeights = ctx.tagWeights;
            synergyItemTagsByHash = ctx.itemTagsByHash;
          }
        }
        // Soft set-first: existing goals / proposal, else derive from partial spec.
        if (setGoals.isNotEmpty) {
          synergyPreferred = List<SetBonusCoverageGoal>.from(setGoals);
          _synergySetReason = 'Using proposed set goals';
        } else {
          final proposal = build.armorSetProposal?.trim();
          if (proposal != null && proposal.isNotEmpty) {
            final parsed = parseArmorSetProposalPrimaryAndAlt(proposal);
            synergyPreferred = [
              for (final p in parsed.primary.pieces)
                SetBonusCoverageGoal(
                  setBonusKey: p.familyName,
                  minPieces: p.pieces,
                ),
            ];
            synergyPreferredAlt = [
              for (final p in parsed.alt?.pieces ?? const <ParsedArmorSetPiece>[])
                SetBonusCoverageGoal(
                  setBonusKey: p.familyName,
                  minPieces: p.pieces,
                ),
            ];
            _synergySetReason = 'From build armor_set_proposal';
          } else {
            final keyword = _synergyKeyword.trim().isNotEmpty
                ? _synergyKeyword.trim()
                : keywordFromCreatorName(build.name);
            final derived = _synergyHost.deriveSetTarget(
              exoticName: build.exoticArmor,
              subclassKey: build.subclass,
              keyword: keyword,
            );
            synergyPreferred = [
              for (final p in derived.primaryGoals)
                SetBonusCoverageGoal(
                  setBonusKey: p.familyName,
                  minPieces: p.pieces,
                ),
            ];
            synergyPreferredAlt = [
              for (final p in derived.altGoals)
                SetBonusCoverageGoal(
                  setBonusKey: p.familyName,
                  minPieces: p.pieces,
                ),
            ];
            _synergySetReason = derived.reason;
          }
        }
      }
      // Lock the build's exotic when that piece exists in the armor CSV pool
      // (BUG-017). Absent from pool → no lock (same as before; never crash).
      final lockedExoticHash = lockedExoticItemHashFromArmorPool(
        exoticArmorName: build.exoticArmor,
        armorItems: _armorItems,
        guardianClass: guardianClass,
      );
      final request = ArmorOptimizeRequest(
        candidates: candidates,
        constraints: KitConstraints(
          lockedExoticItemHash: lockedExoticHash,
          setBonusGoals: setGoals.isEmpty ? null : setGoals,
        ),
        statPriorities: maximizePriorities,
        // Soft guidance only — closeness / DIM re-rank below; never hard-filter.
        // Preferred targets when present; else DIM minStat values (BUG-018).
        statThresholds: preferred.targets.isNotEmpty
            ? preferred.targets
            : (dimBounds.minimums.isEmpty ? null : dimBounds.minimums),
        requireThresholds: false,
        preferReuse: true,
        rankingMode: rankingMode,
        synergyTagWeights: synergyTagWeights,
        synergyItemTagsByHash: synergyItemTagsByHash,
        synergyPreferredSetGoals: synergyPreferred,
        synergyPreferredAltSetGoals: synergyPreferredAlt,
        synergySetReason: _synergySetReason,
        maxResults: kOptimizerDefaultMaxResults,
        classType: guardianClass.wireName,
        hasInventory: candidates.isNotEmpty,
      );
      final runner = optimizeRunner ?? optimizeArmorInIsolate;
      var response = await runner(request);
      if (_disposed || epoch != _runEpoch) return null;
      // Existing domain order: setBonusGoals already constrained kits; then
      // lexicographic maximize on priorities. Re-rank by absolute distance to
      // every preferred target (high and low) so overshooting Melee 20 / Health
      // 30 counts against a kit; higher targets weigh more.
      // DIM path (only when preferred empty): one-sided min/max — undershoot
      // of minStat and overshoot of maxStat hurt; meeting a min or staying
      // under a max does not (Daniel Dec 19 2026: minimum and maximum).
      if (preferred.targets.isNotEmpty && response.combinations.length > 1) {
        final ranked = rankCombinationsByPreferredStatCloseness(
          combinations: response.combinations,
          targets: preferred.targets,
        );
        response = ArmorOptimizeResponse(
          combinations: ranked,
          truncated: response.truncated,
          evaluatedCount: response.evaluatedCount,
          emptyReason: response.emptyReason,
          seed: response.seed,
        );
      } else if (!dimBounds.isEmpty && response.combinations.length > 1) {
        final ranked = rankCombinationsByDimStatConstraints(
          combinations: response.combinations,
          minimums: dimBounds.minimums,
          maximums: dimBounds.maximums,
        );
        response = ArmorOptimizeResponse(
          combinations: ranked,
          truncated: response.truncated,
          evaluatedCount: response.evaluatedCount,
          emptyReason: response.emptyReason,
          seed: response.seed,
        );
      }
      _response = response;
      _responseBuildId = runBuildId;
      _running = false;

      if (response.combinations.isEmpty) {
        _error = response.emptyReason != null
            ? formatOptimizerEmptyReason(response.emptyReason!)
            : 'No kits found';
        notifyListeners();
        return null;
      }

      _selectedIndex = 0;
      notifyListeners();

      if (mode == BuildsOptimizeMode.autoApplyFirst) {
        return applySelectedResult(build: build, index: 0);
      }
      return null;
    } catch (e) {
      if (_disposed || epoch != _runEpoch) return null;
      _running = false;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Confirm Use this result / auto-apply. Returns updated build or null.
  Future<MockBuild?> applySelectedResult({
    required MockBuild build,
    int? index,
  }) async {
    if (_responseBuildId != null && _responseBuildId != build.id) {
      _error = 'Optimize results belong to another build';
      if (!_disposed) notifyListeners();
      return null;
    }
    final i = index ?? _selectedIndex;
    final combos = combinations;
    if (i < 0 || i >= combos.length) {
      _error = 'Invalid suggestion index';
      notifyListeners();
      return null;
    }
    if (_applying) return null;
    _applying = true;
    _error = null;
    notifyListeners();

    try {
      final combo = combos[i];
      final next = applyOptimizeCombinationToBuild(
        build: build,
        combination: combo,
        resultIndexOneBased: i + 1,
      );

      final optStore = optimizeStore;
      final fiStore = fillInStore;

      // Snapshot prior file records BEFORE any write (Undo restores files).
      // Load both into locals first: if the second load fails, an earlier
      // undoable apply's priors + baseline stay intact (never half-updated).
      // Assign all four fields + baseline + applied index together only after
      // both loads succeed — a failed apply must not highlight the result.
      final loadedFillIn =
          fiStore == null ? null : await fiStore.loadForBuild(build.id);
      final loadedOptimize =
          optStore == null ? null : await optStore.loadForBuild(build.id);
      _priorFillInPlan = loadedFillIn;
      _priorFillInCaptured = fiStore != null;
      _priorOptimizeRecord = loadedOptimize;
      _priorOptimizeCaptured = optStore != null;
      _undoBaseline = snapshotMockBuild(build);
      _appliedResultIndex = i + 1;

      if (optStore != null) {
        await optStore.saveBuildRecord(
          optimizedRecordFromBuild(
            build: next,
            resultIndexOneBased: i + 1,
          ),
        );
      }
      final mergedPlan = fillInPlanFromCombination(
        buildId: build.id,
        combination: combo,
        existing: _priorFillInPlan,
      );
      if (fiStore != null) {
        await fiStore.saveBuildPlan(mergedPlan);
      }

      _applying = false;
      _panelOpen = false;
      _armorAppliedBuild = next;
      _planAfterArmor = mergedPlan;
      _weaponRecommendations = null;
      _plugRecommendations = null;
      if (_rankBySynergy) {
        _refreshSynergyRecommendationsIfReady();
      }
      notifyListeners();
      return next;
    } catch (e) {
      _applying = false;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Rank weapons after armor confirm/apply. Opens the weapons results panel.
  ///
  /// When Weapons CSV is missing, returns a single substitute combination
  /// (never labeled optimized) from [cachedInventory] when provided.
  Future<WeaponOptimizeResponse?> prepareWeaponResults({
    required MockBuild build,
    FillInSavedBuildPlan? existingPlan,
    List<FillInInventoryItem>? cachedInventory,
    Random? random,
    bool openPanel = true,
  }) async {
    if (_weaponItems.isEmpty && loadWeaponItems != null) {
      await refreshWeaponsCsv();
    }
    var inventory = List<FillInInventoryItem>.from(_weaponItems);
    final hasCsv = _hasWeaponsCsv && inventory.isNotEmpty;
    if (!hasCsv && cachedInventory != null) {
      // No Weapons CSV import — substitute from offline cached inventory only.
      inventory = [
        for (final item in cachedInventory)
          if (item.slot == EquipmentSlot.primary ||
              item.slot == EquipmentSlot.special ||
              item.slot == EquipmentSlot.heavy)
            item,
      ];
    }
    final plan = existingPlan ?? _planAfterArmor;
    var rankingMode = WeaponOptimizeRankingMode.standard;
    var synergyTagWeights = const <String, int>{};
    var synergyItemTagsByHash = const <int, List<String>>{};
    if (_rankBySynergy) {
      rankingMode = WeaponOptimizeRankingMode.synergy;
      final loaded = await _synergyHost.ensureLoaded();
      if (!loaded) {
        _synergyUnavailableNote = kSynergyDataUnavailableNote;
      } else {
        final ctx = _synergyHost.contextForBuild(
          build: build,
          itemHashes: inventory.map((i) => i.itemHash),
          itemNamesByHash: {
            for (final i in inventory)
              if (i.name != null) i.itemHash: i.name,
          },
        );
        if (ctx == null || ctx.isEmpty) {
          _synergyUnavailableNote = kSynergyDataUnavailableNote;
        } else {
          synergyTagWeights = ctx.tagWeights;
          synergyItemTagsByHash = ctx.itemTagsByHash;
        }
      }
    }
    final response = runWeaponOptimizeForBuild(
      build: build,
      weaponInventory: inventory,
      hasWeaponsCsv: hasCsv,
      plan: plan,
      random: random,
      rankingMode: rankingMode,
      synergyTagWeights: synergyTagWeights,
      synergyItemTagsByHash: synergyItemTagsByHash,
    );
    _weaponResponse = response;
    _weaponRecommendations = null;
    _plugRecommendations = null;
    _weaponSelectedIndex = 0;
    _armorAppliedBuild = build;
    _planAfterArmor = plan;
    if (_rankBySynergy) {
      _refreshSynergyRecommendationsIfReady();
    }
    if (response.combinations.isEmpty && !hasCsv) {
      // Never leave blank weapon slots silently when the substitute pool is empty.
      _weaponsCsvReason = kWeaponOptimizeEmptySubstitutePoolReason;
      _error = kWeaponOptimizeEmptySubstitutePoolReason;
    }
    _weaponPanelOpen =
        openPanel && response.combinations.isNotEmpty;
    notifyListeners();
    return response;
  }

  /// Apply the selected weapons result (same Undo baseline as armor).
  ///
  /// Substitute kits persist as Fill In proposed pins — never as optimized.
  Future<MockBuild?> applySelectedWeaponResult({
    required MockBuild build,
    int? index,
    FillInSavedBuildPlan? existingPlan,
  }) async {
    final i = index ?? _weaponSelectedIndex;
    final combos = weaponCombinations;
    if (i < 0 || i >= combos.length) {
      _error = 'Invalid weapon suggestion index';
      notifyListeners();
      return null;
    }
    if (_applying) return null;
    _applying = true;
    _error = null;
    notifyListeners();

    try {
      final combo = combos[i];
      // Never persist a substitute as optimized.
      if (combo.isSubstitute && combo.isOptimized) {
        _applying = false;
        _error = 'Substitute kit cannot be marked optimized';
        notifyListeners();
        return null;
      }
      final merged = applyWeaponOptimizeCombination(
        build: build,
        combination: combo,
        existingPlan: existingPlan ?? _planAfterArmor,
      );
      final persistOk = await persistMergedFillInPlan(merged.plan);
      if (!persistOk) {
        _applying = false;
        notifyListeners();
        return null;
      }
      _weaponPanelOpen = false;
      _weaponResponse = null;
      _weaponRecommendations = null;
      _plugRecommendations = null;
      _weaponSelectedIndex = 0;
      _applying = false;
      notifyListeners();
      return merged.build;
    } catch (e) {
      _applying = false;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Persist a Fill In plan merged after weapon Fill In (same Undo snapshot).
  ///
  /// Does not refresh the Undo baseline — Undo still restores the pre-Optimize
  /// Fill In + optimize file snapshots captured in [applySelectedResult].
  ///
  /// Returns false when save fails; sets [error] so the host can show a toast
  /// instead of an uncaught async error.
  Future<bool> persistMergedFillInPlan(FillInSavedBuildPlan plan) async {
    final fiStore = fillInStore;
    if (fiStore == null) return true;
    try {
      await fiStore.saveBuildPlan(plan);
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Undo last Optimize apply. Restores memory + both store files.
  Future<MockBuild?> undoLastApply() async {
    final baseline = _undoBaseline;
    if (baseline == null) return null;
    if (_applying) return null;
    _applying = true;
    notifyListeners();
    try {
      final restored = undoOptimizeOnBuild(baseline);

      final optStore = optimizeStore;
      if (optStore != null && _priorOptimizeCaptured) {
        final prior = _priorOptimizeRecord;
        if (prior != null) {
          // Restore earlier Optimize record — never clear it away.
          await optStore.saveBuildRecord(prior);
        } else {
          await optStore.clearBuild(baseline.id);
        }
      }

      final fiStore = fillInStore;
      if (fiStore != null && _priorFillInCaptured) {
        final prior = _priorFillInPlan;
        if (prior != null) {
          await fiStore.saveBuildPlan(prior);
        } else {
          await fiStore.clearBuild(baseline.id);
        }
      }

      _undoBaseline = null;
      _appliedResultIndex = null;
      _priorFillInPlan = null;
      _priorFillInCaptured = false;
      _priorOptimizeRecord = null;
      _priorOptimizeCaptured = false;
      _weaponPanelOpen = false;
      _weaponResponse = null;
      _weaponRecommendations = null;
      _plugRecommendations = null;
      _weaponSelectedIndex = 0;
      _armorAppliedBuild = null;
      _planAfterArmor = null;
      _applying = false;
      notifyListeners();
      return restored;
    } catch (e) {
      _applying = false;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  void _safeNotify() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void notifyListeners() => _safeNotify();

  @override
  void dispose() {
    _disposed = true;
    _runEpoch += 1;
    super.dispose();
  }
}

/// Resolve [exoticArmorName] to an exotic armor [itemHash] in [armorItems].
///
/// Returns null when the name is empty or no matching exotic armor piece is
/// in the pool for [guardianClass] (caller leaves the lock unset).
int? lockedExoticItemHashFromArmorPool({
  required String exoticArmorName,
  required List<FillInInventoryItem> armorItems,
  required GuardianClass guardianClass,
}) {
  final want = exoticArmorName.trim().toLowerCase();
  if (want.isEmpty) return null;
  for (final item in armorItems) {
    if (!item.isExotic) continue;
    if (item.guardianClass != guardianClass) continue;
    if (!EquipmentSlot.armorSlots.contains(item.slot)) continue;
    if ((item.name ?? '').trim().toLowerCase() == want) {
      return item.itemHash;
    }
  }
  return null;
}

/// Whether Optimize should be enabled given CSV state.
bool buildsOptimizeEnabled(BuildsOptimizeController controller) =>
    controller.disabledReason == null && controller.armorItems.isNotEmpty;

/// Reason string for disabled Optimize (or null when enabled).
String? buildsOptimizeDisabledReason(BuildsOptimizeController controller) =>
    buildsOptimizeEnabled(controller)
        ? null
        : (controller.disabledReason ?? kBuildsOptimizeNoCsvReason);
