import 'dart:typed_data';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';

import '../builds_mock/builds_mock_models.dart';
import '../fill_in/bulk_fill_in_engine.dart'
    show encodeMockBuildSnapshot, decodeMockBuildSnapshot;
import 'builds_optimize_apply.dart';
import 'builds_optimize_controller.dart';

/// Progress while applying bulk Optimize.
typedef BulkOptimizeProgress = void Function({
  required int completed,
  required int total,
  required String buildId,
  required BulkOptimizeOutcome outcome,
  String? detail,
});

/// Live build lookup (matrix rows can reshuffle).
typedef BulkOptimizeLiveBuildResolver = MockBuild? Function(String buildId);

/// Injected probe — production never constructs or invokes this.
class BulkOptimizeNetworkProbe {
  var sent = 0;

  Future<Never> send() async {
    sent++;
    throw StateError('Bulk Optimize must never call Bungie');
  }
}

/// Cancellation between builds during Apply.
class BulkOptimizeCancelToken {
  var _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// Per-build dry-run / apply outcome.
enum BulkOptimizeOutcome {
  /// Top Optimize result available; Apply will write app copies only.
  wouldOptimize,

  /// No kit / CSV / error — listed and flagged, not written.
  none,
}

/// One dry-run row (every library build gets one).
class BulkOptimizeRow {
  const BulkOptimizeRow({
    required this.buildId,
    required this.name,
    required this.outcome,
    this.detail,
    this.flagged,
    this.topCombination,
  });

  final String buildId;
  final String name;
  final BulkOptimizeOutcome outcome;
  final String? detail;
  final String? flagged;
  final ArmorCombination? topCombination;
}

/// Dry-run package — nothing written until Confirm Apply.
class BulkOptimizeDryRun {
  const BulkOptimizeDryRun({
    required this.rows,
    required this.buildsById,
  });

  final List<BulkOptimizeRow> rows;
  final Map<String, MockBuild> buildsById;

  int get wouldOptimize => rows
      .where((r) => r.outcome == BulkOptimizeOutcome.wouldOptimize)
      .length;

  int get noneCount =>
      rows.where((r) => r.outcome == BulkOptimizeOutcome.none).length;
}

/// Summary after Confirm Apply (possibly cancelled mid-pass).
class BulkOptimizeApplySummary {
  const BulkOptimizeApplySummary({
    required this.optimized,
    required this.cancelled,
    required this.appliedBuildIds,
  });

  final int optimized;
  final bool cancelled;
  final List<String> appliedBuildIds;
}

/// App-store-only Bulk Optimize (no Bungie client).
///
/// Dry-run lists every build via [BuildsOptimizeController.runOptimize]
/// (panel mode). Confirm Apply reuses [applySelectedResult]. Undo restores
/// every applied build's prior app copy + Optimize / Fill In store entries.
class BulkOptimizeEngine {
  BulkOptimizeEngine({
    required this.optimizeController,
    this.networkProbe,
  });

  final BuildsOptimizeController optimizeController;

  /// Optional probe — never called by this engine.
  final BulkOptimizeNetworkProbe? networkProbe;

  final List<String> _undoableBuildIds = [];
  final Map<String, Uint8List> _undoBuildBlobs = {};
  final Map<String, OptimizedBuildRecord?> _priorOptimize = {};
  final Map<String, bool> _priorOptimizeCaptured = {};
  final Map<String, FillInSavedBuildPlan?> _priorFillIn = {};
  final Map<String, bool> _priorFillInCaptured = {};
  final Map<String, String> _undoExpectedNames = {};
  var _captureSucceededThisRun = false;

  bool get captureSucceededThisRun => _captureSucceededThisRun;

  /// Plan every build. Does not write Optimize / Fill In stores or builds.
  Future<BulkOptimizeDryRun> dryRun({
    required List<MockBuild> builds,
    Map<String, FillInSavedBuildPlan>? existingPlans,
  }) async {
    final rows = <BulkOptimizeRow>[];
    final buildsById = <String, MockBuild>{
      for (final b in builds) b.id: snapshotMockBuild(b),
    };

    for (final build in builds) {
      final id = build.id;
      final flag = build.solipsismNotPrismatic
          ? 'Solipsism flag: exotic on non-Prismatic'
          : null;
      if (optimizeController.disabledReason != null ||
          optimizeController.armorItems.isEmpty) {
        rows.add(
          BulkOptimizeRow(
            buildId: id,
            name: build.name,
            outcome: BulkOptimizeOutcome.none,
            detail: optimizeController.disabledReason ??
                kBuildsOptimizeNoCsvReason,
            flagged: flag,
          ),
        );
        continue;
      }

      await optimizeController.runOptimize(
        build: build,
        mode: BuildsOptimizeMode.panel,
        fillInPlan: existingPlans?[id],
      );
      final combos = optimizeController.combinations;
      final err = optimizeController.error;
      optimizeController.closePanel();

      if (combos.isEmpty) {
        rows.add(
          BulkOptimizeRow(
            buildId: id,
            name: build.name,
            outcome: BulkOptimizeOutcome.none,
            detail: err ?? 'No kits found',
            flagged: flag,
          ),
        );
        continue;
      }

      final top = combos.first;
      rows.add(
        BulkOptimizeRow(
          buildId: id,
          name: build.name,
          outcome: BulkOptimizeOutcome.wouldOptimize,
          detail:
              'Top result score ${top.score.toStringAsFixed(0)} · ${top.pieces.length} pieces',
          flagged: flag,
          topCombination: top,
        ),
      );
    }

    return BulkOptimizeDryRun(
      rows: List<BulkOptimizeRow>.unmodifiable(rows),
      buildsById: Map<String, MockBuild>.unmodifiable(buildsById),
    );
  }

  /// Snapshot then apply every would-optimize build via [applySelectedResult].
  Future<BulkOptimizeApplySummary> apply({
    required BulkOptimizeDryRun dryRun,
    required void Function(MockBuild updated) onBuildUpdated,
    BulkOptimizeLiveBuildResolver? resolveLiveBuild,
    BulkOptimizeCancelToken? cancel,
    BulkOptimizeProgress? onProgress,
    Map<String, FillInSavedBuildPlan>? existingPlans,
    Future<void> Function()? yieldBetweenBuilds,
  }) async {
    _undoableBuildIds.clear();
    _undoBuildBlobs.clear();
    _priorOptimize.clear();
    _priorOptimizeCaptured.clear();
    _priorFillIn.clear();
    _priorFillInCaptured.clear();
    _undoExpectedNames.clear();
    _captureSucceededThisRun = false;

    final wouldIds = [
      for (final row in dryRun.rows)
        if (row.outcome == BulkOptimizeOutcome.wouldOptimize) row.buildId,
    ];

    final optStore = optimizeController.optimizeStore;
    final fiStore = optimizeController.fillInStore;

    for (final id in wouldIds) {
      final build = dryRun.buildsById[id];
      if (build == null) continue;
      _undoBuildBlobs[id] = encodeMockBuildSnapshot(build);
      _undoExpectedNames[id] = build.name;
      if (optStore != null) {
        _priorOptimize[id] = await optStore.loadForBuild(id);
        _priorOptimizeCaptured[id] = true;
      }
      if (fiStore != null) {
        _priorFillIn[id] = existingPlans?[id] ?? await fiStore.loadForBuild(id);
        _priorFillInCaptured[id] = true;
      }
    }
    _captureSucceededThisRun = true;

    var completed = 0;
    var optimized = 0;
    var cancelled = false;
    final appliedIds = <String>[];

    for (final id in wouldIds) {
      if (cancel?.isCancelled == true) {
        cancelled = true;
        break;
      }
      final expected = dryRun.buildsById[id];
      if (expected == null) continue;
      final live = resolveLiveBuild?.call(id) ?? expected;
      if (live.id.trim() != expected.id.trim() || live.name != expected.name) {
        completed++;
        onProgress?.call(
          completed: completed,
          total: wouldIds.length,
          buildId: id,
          outcome: BulkOptimizeOutcome.none,
          detail: 'skipped — live id/name mismatch vs dry-run',
        );
        await _yield(yieldBetweenBuilds);
        continue;
      }

      await optimizeController.runOptimize(
        build: live,
        mode: BuildsOptimizeMode.panel,
        fillInPlan: existingPlans?[id] ?? _priorFillIn[id],
      );
      final updated = await optimizeController.applySelectedResult(
        build: live,
        index: 0,
      );
      optimizeController.closePanel();

      if (updated == null) {
        completed++;
        onProgress?.call(
          completed: completed,
          total: wouldIds.length,
          buildId: id,
          outcome: BulkOptimizeOutcome.none,
          detail: optimizeController.error ?? 'Apply failed',
        );
        await _yield(yieldBetweenBuilds);
        continue;
      }

      onBuildUpdated(updated);
      appliedIds.add(id);
      _undoableBuildIds.add(id);
      optimized++;
      completed++;
      onProgress?.call(
        completed: completed,
        total: wouldIds.length,
        buildId: id,
        outcome: BulkOptimizeOutcome.wouldOptimize,
        detail: 'optimized (result #1)',
      );
      await _yield(yieldBetweenBuilds);
    }

    return BulkOptimizeApplySummary(
      optimized: optimized,
      cancelled: cancelled,
      appliedBuildIds: List<String>.unmodifiable(appliedIds),
    );
  }

  /// Restore every build applied by the last [apply] (one-step Undo).
  Future<void> undo({
    required void Function(MockBuild restored) onBuildRestored,
    BulkOptimizeLiveBuildResolver? resolveLiveBuild,
  }) async {
    if (_undoableBuildIds.isEmpty || !_captureSucceededThisRun) return;

    final optStore = optimizeController.optimizeStore;
    final fiStore = optimizeController.fillInStore;

    for (final id in List<String>.from(_undoableBuildIds)) {
      final expectedName = _undoExpectedNames[id];
      final live = resolveLiveBuild?.call(id);
      if (expectedName != null &&
          live != null &&
          (live.id.trim() != id || live.name != expectedName)) {
        continue;
      }

      final blob = _undoBuildBlobs[id];
      if (blob == null) continue;
      final restored = decodeMockBuildSnapshot(blob);
      onBuildRestored(restored);

      if (optStore != null && _priorOptimizeCaptured[id] == true) {
        final prior = _priorOptimize[id];
        if (prior != null) {
          await optStore.saveBuildRecord(prior);
        } else {
          await optStore.clearBuild(id);
        }
      }
      if (fiStore != null && _priorFillInCaptured[id] == true) {
        final prior = _priorFillIn[id];
        if (prior != null) {
          await fiStore.saveBuildPlan(prior);
        } else {
          await fiStore.clearBuild(id);
        }
      }
    }

    _undoableBuildIds.clear();
    _undoBuildBlobs.clear();
    _priorOptimize.clear();
    _priorOptimizeCaptured.clear();
    _priorFillIn.clear();
    _priorFillInCaptured.clear();
    _undoExpectedNames.clear();
    _captureSucceededThisRun = false;
  }

  Future<void> _yield(Future<void> Function()? yieldBetweenBuilds) async {
    if (yieldBetweenBuilds != null) {
      await yieldBetweenBuilds();
    } else {
      await Future<void>.delayed(Duration.zero);
    }
  }
}
