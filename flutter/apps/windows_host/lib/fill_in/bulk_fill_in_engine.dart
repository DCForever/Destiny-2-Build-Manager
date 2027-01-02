import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';

import '../builds_mock/builds_mock_models.dart';
import '../optimize/builds_optimize_apply.dart' show snapshotMockBuild;
import 'fill_in_apply_build.dart';
import 'fill_in_cache_loader.dart';
import 'fill_in_plan_one.dart';

/// Progress callback while applying bulk Fill In.
typedef BulkFillInProgress = void Function({
  required int completed,
  required int total,
  required String buildId,
  required BulkFillInOutcome outcome,
  String? detail,
});

/// Looks up the live in-memory build by id (matrix rows can reshuffle).
typedef BulkFillInLiveBuildResolver = MockBuild? Function(String buildId);

/// Injected Bungie probe — any call increments [sent] then throws.
///
/// Production never constructs or invokes this. Tests inject one so a real
/// network path would be observable (`sent > 0`) instead of a hollow counter.
class BulkFillInNetworkProbe {
  var sent = 0;

  Future<Never> send() async {
    sent++;
    throw StateError('Bulk Fill In must never call Bungie');
  }
}

/// Cancellation token checked between builds.
class BulkFillInCancelToken {
  var _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// One planned build ready to apply (complete-fill only).
class BulkFillInPlannedApply {
  const BulkFillInPlannedApply({
    required this.row,
    required this.planResult,
  });

  final BulkFillInRow row;
  final FillInPlanOneResult planResult;
}

/// Dry-run package: report + per-id plans for Confirm.
class BulkFillInDryRun {
  const BulkFillInDryRun({
    required this.report,
    required this.planned,
    required this.buildsById,
    required this.filtered,
  });

  final BulkFillInDryRunReport report;
  final Map<String, BulkFillInPlannedApply> planned;
  final Map<String, MockBuild> buildsById;
  final bool filtered;
}

/// App-store-only Bulk Fill In engine (no Bungie client).
class BulkFillInEngine {
  BulkFillInEngine({
    required this.loadCaches,
    required this.fillInStore,
    required this.undoSnapshot,
    this.random,
    this.networkProbe,
  });

  final FillInCacheLoader loadCaches;
  final FillInMissingListStore fillInStore;
  final BulkFillInUndoSnapshotStore undoSnapshot;
  final Random? random;

  /// Optional probe — never called by this engine. Tests inject to prove
  /// absence of network (`probe.sent == 0`) while [BulkFillInNetworkProbe.send]
  /// would increment if a network path existed.
  final BulkFillInNetworkProbe? networkProbe;

  /// Ids actually written by the last successful [apply] (for scoped Undo).
  final List<String> _undoableBuildIds = [];

  /// Dry-run names for [_undoableBuildIds] — Undo skips live id/name drift.
  final Map<String, String> _undoExpectedNames = {};

  /// True only after [capture] returned in the current [apply] (gates Undo UI).
  var _captureSucceededThisRun = false;

  /// Whether Confirm's capture completed this run (not merely disk hasSnapshot).
  bool get captureSucceededThisRun => _captureSucceededThisRun;

  /// Plan every frozen [buildIds] id. Does not write.
  Future<BulkFillInDryRun> dryRun({
    required List<String> buildIds,
    required Map<String, MockBuild> buildsById,
    required bool filtered,
    Map<String, FillInSavedBuildPlan>? existingPlans,
    Map<String, CachedDimLoadout?>? dimByBuild,
    GuardianClass guardianClass = GuardianClass.warlock,
    Map<int, String> catalogSlotByHash = const {},
    Map<int, int> manifestBucketByHash = const {},
  }) async {
    final rowsById = <String, BulkFillInRow>{};
    final planned = <String, BulkFillInPlannedApply>{};
    final trimmedOrder = <String>[];

    for (final rawId in buildIds) {
      final id = rawId.trim();
      trimmedOrder.add(id);
      if (!isBulkFillInSafeBuildId(id)) {
        rowsById[id] = BulkFillInRow(
          buildId: id,
          name: id,
          outcome: BulkFillInOutcome.skipped,
          slotsFilled: const [],
          reason: 'Unsafe build id — refused for snapshot path',
        );
        continue;
      }
      final build = buildsById[id] ?? buildsById[rawId];
      if (build == null) {
        rowsById[id] = BulkFillInRow(
          buildId: id,
          name: id,
          outcome: BulkFillInOutcome.skipped,
          slotsFilled: const [],
          reason: 'Build not found in library',
        );
        continue;
      }
      final plan = await planFillInForBuild(
        build: build,
        loadCaches: loadCaches,
        existingPlan: existingPlans?[id] ?? existingPlans?[rawId],
        dimLoadout: dimByBuild?[id] ?? dimByBuild?[rawId],
        guardianClass: guardianClass,
        random: random,
        catalogSlotByHash: catalogSlotByHash,
        manifestBucketByHash: manifestBucketByHash,
      );
      if (plan == null) {
        rowsById[id] = BulkFillInRow(
          buildId: id,
          name: build.name,
          outcome: BulkFillInOutcome.skipped,
          slotsFilled: const [],
          reason: 'DIM Armor/Weapons cache unavailable',
        );
        continue;
      }
      final row = classifyBulkFillInBuild(
        buildId: id,
        name: build.name,
        match: plan.match,
        diffs: plan.diffs,
      );
      rowsById[id] = row;
      if (row.outcome == BulkFillInOutcome.wouldFill) {
        planned[id] = BulkFillInPlannedApply(row: row, planResult: plan);
      }
    }

    final report = assembleBulkFillInReport(
      buildIds: trimmedOrder,
      rowsById: rowsById,
      filtered: filtered,
    );
    final buildsTrimmed = <String, MockBuild>{
      for (final e in buildsById.entries) e.key.trim(): e.value,
    };
    return BulkFillInDryRun(
      report: report,
      planned: Map<String, BulkFillInPlannedApply>.unmodifiable(planned),
      buildsById: Map<String, MockBuild>.unmodifiable(buildsTrimmed),
      filtered: filtered,
    );
  }

  /// Snapshot then apply every would-fill build in [dryRun] order.
  ///
  /// Invalidates any prior undo snapshot before capture so a failed Confirm
  /// cannot offer Undo of an earlier run. Before each write, [resolveLiveBuild]
  /// must still match the dry-run id and name.
  Future<BulkFillInApplySummary> apply({
    required BulkFillInDryRun dryRun,
    required void Function(MockBuild updated) onBuildUpdated,
    BulkFillInLiveBuildResolver? resolveLiveBuild,
    BulkFillInCancelToken? cancel,
    BulkFillInProgress? onProgress,
    Future<void> Function()? yieldBetweenBuilds,
  }) async {
    // App store only — never invoke [networkProbe].
    _undoableBuildIds.clear();
    _undoExpectedNames.clear();
    _captureSucceededThisRun = false;

    // N1: drop any earlier run's snapshot before this Confirm's capture.
    await undoSnapshot.invalidate();

    final scopeIds = <String>[
      for (final row in dryRun.report.rows)
        if (isBulkFillInSafeBuildId(row.buildId.trim())) row.buildId.trim(),
    ];
    final blobs = <String, Uint8List>{
      for (final id in scopeIds)
        if (dryRun.buildsById[id] != null)
          id: encodeMockBuildSnapshot(
            snapshotMockBuild(dryRun.buildsById[id]!),
          ),
    };
    final priorPlans = <String, Uint8List?>{};
    for (final id in scopeIds) {
      final plan = await fillInStore.loadForBuild(id);
      priorPlans[id] =
          plan == null ? null : encodeFillInPlanSnapshot(plan);
    }
    await undoSnapshot.capture(
      buildBlobs: blobs,
      priorPlanBlobs: priorPlans,
    );
    _captureSucceededThisRun = true;

    final wouldFillIds = [
      for (final row in dryRun.report.rows)
        if (row.outcome == BulkFillInOutcome.wouldFill) row.buildId.trim(),
    ];
    var completed = 0;
    var filled = 0;
    var cancelled = false;
    final appliedIds = <String>[];
    final skippedStale = <String>[];

    for (final id in wouldFillIds) {
      if (cancel?.isCancelled == true) {
        cancelled = true;
        break;
      }
      final planned = dryRun.planned[id];
      if (planned == null) continue;

      final expected = dryRun.buildsById[id];
      if (expected == null) continue;
      final live = resolveLiveBuild?.call(id);
      if (live != null &&
          (live.id.trim() != expected.id.trim() ||
              live.name != expected.name)) {
        skippedStale.add(id);
        completed++;
        onProgress?.call(
          completed: completed,
          total: wouldFillIds.length,
          buildId: id,
          outcome: BulkFillInOutcome.skipped,
          detail:
              'skipped — live id/name mismatch vs dry-run (matrix row moved)',
        );
        if (yieldBetweenBuilds != null) {
          await yieldBetweenBuilds();
        } else {
          await Future<void>.delayed(Duration.zero);
        }
        continue;
      }

      final applied = applyFillInDiffsToBuild(
        build: planned.planResult.build,
        diffs: planned.planResult.diffs,
        missing: planned.planResult.missing,
      );
      await fillInStore.saveBuildPlan(applied.plan);
      onBuildUpdated(applied.build);
      appliedIds.add(id);
      _undoableBuildIds.add(id);
      _undoExpectedNames[id] = expected.name;
      filled++;
      completed++;
      onProgress?.call(
        completed: completed,
        total: wouldFillIds.length,
        buildId: id,
        outcome: BulkFillInOutcome.wouldFill,
        detail: 'filled completely (${planned.row.slotsFilled.length} slots)',
      );
      if (yieldBetweenBuilds != null) {
        await yieldBetweenBuilds();
      } else {
        await Future<void>.delayed(Duration.zero);
      }
    }

    return BulkFillInApplySummary(
      filled: filled,
      cancelled: cancelled,
      appliedBuildIds: List<String>.unmodifiable(appliedIds),
      scopeBuildIds: List<String>.unmodifiable(scopeIds),
      skippedStaleBuildIds: List<String>.unmodifiable(skippedStale),
    );
  }

  /// Restore only builds actually applied by the last [apply].
  ///
  /// No-op when nothing was applied this run (never loads a prior-run manifest).
  /// Skips an id whose live id/name no longer matches the dry-run expectation.
  Future<void> undo({
    required void Function(MockBuild restored) onBuildRestored,
    BulkFillInLiveBuildResolver? resolveLiveBuild,
  }) async {
    if (_undoableBuildIds.isEmpty) {
      return;
    }

    final restoreIds = <String>{};
    for (final id in _undoableBuildIds) {
      final expectedName = _undoExpectedNames[id];
      final live = resolveLiveBuild?.call(id);
      if (expectedName != null &&
          live != null &&
          (live.id.trim() != id || live.name != expectedName)) {
        continue;
      }
      restoreIds.add(id);
    }
    if (restoreIds.isEmpty) {
      return;
    }

    final blobs = await undoSnapshot.restorePlansAndBuilds(
      fillInStore: fillInStore,
      onlyIds: restoreIds,
    );
    for (final entry in blobs.entries) {
      onBuildRestored(decodeMockBuildSnapshot(entry.value));
    }
    _undoableBuildIds.clear();
    _undoExpectedNames.clear();
    _captureSucceededThisRun = false;
  }
}

/// Summary after Confirm apply (possibly cancelled mid-pass).
class BulkFillInApplySummary {
  const BulkFillInApplySummary({
    required this.filled,
    required this.cancelled,
    required this.appliedBuildIds,
    required this.scopeBuildIds,
    this.skippedStaleBuildIds = const [],
  });

  final int filled;
  final bool cancelled;
  final List<String> appliedBuildIds;
  final List<String> scopeBuildIds;
  final List<String> skippedStaleBuildIds;
}

/// Encode a [MockBuild] to stable UTF-8 JSON bytes for bulk undo snapshots.
Uint8List encodeMockBuildSnapshot(MockBuild build) {
  final map = <String, dynamic>{
    'id': build.id,
    'name': build.name,
    'subclass': build.subclass,
    'exoticArmor': build.exoticArmor,
    'exoticWeapon': build.exoticWeapon,
    'slots': [
      for (final s in build.slots)
        <String, dynamic>{
          'slot': s.slot,
          'setId': s.setId,
          'pieceName': s.pieceName,
          'heldCopies': s.heldCopies,
          'isExoticSlot': s.isExoticSlot,
          if (s.statTotal != null) 'statTotal': s.statTotal,
          'filledIn': s.filledIn,
          'isSubstitute': s.isSubstitute,
        },
    ],
    'loop': build.loop,
    'artifact': <String, dynamic>{
      'name': build.artifact.name,
      'season': build.artifact.season,
      'perks': List<String>.from(build.artifact.perks),
    },
    'setBonuses': [
      for (final b in build.setBonuses)
        <String, dynamic>{
          'setId': b.setId,
          'setName': b.setName,
          'pieces': b.pieces,
          'tier': b.tier,
          'text': b.text,
        },
    ],
    'stats': [
      for (final s in build.stats)
        <String, dynamic>{
          'id': s.id.name,
          'value': s.value,
        },
    ],
    if (build.buildId != null) 'buildId': build.buildId,
    if (build.possibleReplacementFor != null)
      'possibleReplacementFor': build.possibleReplacementFor,
    if (build.splitWhy != null) 'splitWhy': build.splitWhy,
    if (build.creator != null) 'creator': build.creator,
    if (build.dimLink != null) 'dimLink': build.dimLink,
    if (build.exoticWeaponType != null)
      'exoticWeaponType': build.exoticWeaponType,
    if (build.exoticWeaponDamageType != null)
      'exoticWeaponDamageType': build.exoticWeaponDamageType,
    if (build.exoticWeaponSlot != null)
      'exoticWeaponSlot': build.exoticWeaponSlot,
    if (build.armorSetProposal != null)
      'armorSetProposal': build.armorSetProposal,
    if (build.setBonusUnresolvedNote != null)
      'setBonusUnresolvedNote': build.setBonusUnresolvedNote,
    if (build.does != null) 'does': build.does,
    if (build.note != null) 'note': build.note,
    if (build.usesWeaponNames.isNotEmpty)
      'usesWeaponNames': List<String>.from(build.usesWeaponNames),
    if (build.aspectNames.isNotEmpty)
      'aspectNames': List<String>.from(build.aspectNames),
    if (build.fragmentNames.isNotEmpty)
      'fragmentNames': List<String>.from(build.fragmentNames),
    if (build.modNames.isNotEmpty)
      'modNames': List<String>.from(build.modNames),
    if (build.creatorClaims.isNotEmpty)
      'creatorClaims': [
        for (final c in build.creatorClaims)
          <String, dynamic>{
            'text': c.text,
            'date': c.date,
            'activity': c.activity,
            'metricType': c.metricType,
            'value': c.value,
            'unit': c.unit,
            'quote': c.quote,
            'videoUrl': c.videoUrl,
          },
      ],
    'isOptimized': build.isOptimized,
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(map)));
}

/// Decode bytes produced by [encodeMockBuildSnapshot].
MockBuild decodeMockBuildSnapshot(Uint8List bytes) {
  final map = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  return MockBuild(
    id: map['id'] as String? ?? '',
    name: map['name'] as String? ?? '',
    subclass: map['subclass'] as String? ?? '',
    exoticArmor: map['exoticArmor'] as String? ?? '',
    exoticWeapon: map['exoticWeapon'] as String? ?? '',
    slots: [
      for (final raw in (map['slots'] as List? ?? const []))
        if (raw is Map)
          MockSlotAssignment(
            slot: raw['slot'] as String? ?? '',
            setId: raw['setId'] as String? ?? '',
            pieceName: raw['pieceName'] as String? ?? '',
            heldCopies: raw['heldCopies'] as int? ?? 1,
            isExoticSlot: raw['isExoticSlot'] as bool? ?? false,
            statTotal: raw['statTotal'] as int?,
            filledIn: raw['filledIn'] as bool? ?? false,
            isSubstitute: raw['isSubstitute'] as bool? ?? false,
          ),
    ],
    loop: map['loop'] as String? ?? '',
    artifact: () {
      final a = map['artifact'];
      if (a is Map) {
        return MockArtifact(
          name: a['name'] as String? ?? '',
          season: a['season'] as String? ?? '',
          perks: [
            for (final p in (a['perks'] as List? ?? const []))
              if (p is String) p,
          ],
        );
      }
      return const MockArtifact(name: '', season: '');
    }(),
    setBonuses: [
      for (final raw in (map['setBonuses'] as List? ?? const []))
        if (raw is Map)
          MockSetBonus(
            setId: raw['setId'] as String? ?? '',
            setName: raw['setName'] as String? ?? '',
            pieces: raw['pieces'] as int? ?? 0,
            tier: raw['tier'] as String? ?? '',
            text: raw['text'] as String? ?? '',
          ),
    ],
    stats: [
      for (final raw in (map['stats'] as List? ?? const []))
        if (raw is Map)
          MockStatTotal(
            id: _statIdFromName(raw['id'] as String? ?? ''),
            value: raw['value'] as int? ?? 0,
          ),
    ],
    buildId: map['buildId'] as String?,
    possibleReplacementFor: map['possibleReplacementFor'] as String?,
    splitWhy: map['splitWhy'] as String?,
    creator: map['creator'] as String?,
    dimLink: map['dimLink'] as String?,
    exoticWeaponType: map['exoticWeaponType'] as String?,
    exoticWeaponDamageType: map['exoticWeaponDamageType'] as String?,
    exoticWeaponSlot: map['exoticWeaponSlot'] as String?,
    armorSetProposal: map['armorSetProposal'] as String?,
    setBonusUnresolvedNote: map['setBonusUnresolvedNote'] as String?,
    does: map['does'] as String?,
    note: map['note'] as String?,
    usesWeaponNames: [
      for (final s in (map['usesWeaponNames'] as List? ?? const []))
        if (s is String) s,
    ],
    aspectNames: [
      for (final s in (map['aspectNames'] as List? ?? const []))
        if (s is String) s,
    ],
    fragmentNames: [
      for (final s in (map['fragmentNames'] as List? ?? const []))
        if (s is String) s,
    ],
    modNames: [
      for (final s in (map['modNames'] as List? ?? const []))
        if (s is String) s,
    ],
    creatorClaims: [
      for (final raw in (map['creatorClaims'] as List? ?? const []))
        if (raw is Map)
          CreatorClaim(
            text: raw['text'] as String? ?? '',
            date: raw['date'] as String? ?? '',
            activity: raw['activity'] as String? ?? '',
            metricType: raw['metricType'] as String? ?? '',
            value: raw['value'] as String? ?? '',
            unit: raw['unit'] as String? ?? '',
            quote: raw['quote'] as String? ?? '',
            videoUrl: raw['videoUrl'] as String? ?? '',
          ),
    ],
    isOptimized: map['isOptimized'] as bool? ?? false,
  );
}

MockStatId _statIdFromName(String name) {
  for (final id in MockStatId.values) {
    if (id.name == name) return id;
  }
  return MockStatId.health;
}
