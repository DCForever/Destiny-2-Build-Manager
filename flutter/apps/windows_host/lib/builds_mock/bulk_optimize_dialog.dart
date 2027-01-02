import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:flutter/material.dart';

import '../optimize/bulk_optimize_engine.dart';
import '../optimize/builds_optimize_controller.dart';
import 'builds_mock_controller.dart';
import 'builds_mock_models.dart';

/// Opens Bulk Optimize: dry-run (all builds) → Confirm Apply → Undo.
Future<void> showBulkOptimizeDialog({
  required BuildContext context,
  required BuildsMockController controller,
  required BuildsOptimizeController optimizeController,
  Map<String, FillInSavedBuildPlan>? existingPlans,
  VoidCallback? onPlansChanged,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return BulkOptimizeDialog(
        controller: controller,
        optimizeController: optimizeController,
        existingPlans: existingPlans,
        onPlansChanged: onPlansChanged,
      );
    },
  );
}

/// Bulk Optimize dialog (dry-run → Confirm Apply → progress / Undo).
class BulkOptimizeDialog extends StatefulWidget {
  const BulkOptimizeDialog({
    super.key,
    required this.controller,
    required this.optimizeController,
    this.existingPlans,
    this.onPlansChanged,
  });

  final BuildsMockController controller;
  final BuildsOptimizeController optimizeController;
  final Map<String, FillInSavedBuildPlan>? existingPlans;
  final VoidCallback? onPlansChanged;

  @override
  State<BulkOptimizeDialog> createState() => _BulkOptimizeDialogState();
}

enum _BulkOptimizePhase { loading, dryRun, applying, done }

class _BulkOptimizeDialogState extends State<BulkOptimizeDialog> {
  late final BulkOptimizeEngine _engine;
  _BulkOptimizePhase _phase = _BulkOptimizePhase.loading;
  String? _error;
  BulkOptimizeDryRun? _dryRun;
  final _cancel = BulkOptimizeCancelToken();
  final _rowsScrollController = ScrollController();
  var _completed = 0;
  var _applyTotal = 0;
  String? _progressDetail;
  BulkOptimizeApplySummary? _summary;
  var _hasUndo = false;

  @override
  void initState() {
    super.initState();
    _engine = BulkOptimizeEngine(
      optimizeController: widget.optimizeController,
    );
    _runDryRun();
  }

  @override
  void dispose() {
    _rowsScrollController.dispose();
    super.dispose();
  }

  MockBuild? _liveBuild(String buildId) {
    for (final b in widget.controller.fixture.builds) {
      if (b.id == buildId) return b;
    }
    return null;
  }

  bool get _canUndoThisRun => _engine.captureSucceededThisRun;

  Future<void> _runDryRun() async {
    setState(() {
      _phase = _BulkOptimizePhase.loading;
      _error = null;
    });
    try {
      // All library builds — search/filters must not shrink this set.
      final builds = List<MockBuild>.from(widget.controller.fixture.builds);
      final dry = await _engine.dryRun(
        builds: builds,
        existingPlans: widget.existingPlans,
      );
      if (!mounted) return;
      setState(() {
        _dryRun = dry;
        _phase = _BulkOptimizePhase.dryRun;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _phase = _BulkOptimizePhase.dryRun;
      });
    }
  }

  Future<void> _confirm() async {
    final dry = _dryRun;
    if (dry == null || dry.wouldOptimize == 0) return;
    setState(() {
      _phase = _BulkOptimizePhase.applying;
      _error = null;
      _completed = 0;
      _applyTotal = dry.wouldOptimize;
      _progressDetail = null;
      _summary = null;
      _hasUndo = false;
    });
    try {
      final summary = await _engine.apply(
        dryRun: dry,
        onBuildUpdated: widget.controller.replaceBuild,
        resolveLiveBuild: _liveBuild,
        cancel: _cancel,
        existingPlans: widget.existingPlans,
        onProgress: ({
          required int completed,
          required int total,
          required String buildId,
          required BulkOptimizeOutcome outcome,
          String? detail,
        }) {
          if (!mounted) return;
          setState(() {
            _completed = completed;
            _applyTotal = total;
            _progressDetail = '$buildId · ${detail ?? outcome.name}';
          });
        },
      );
      if (!mounted) return;
      widget.onPlansChanged?.call();
      setState(() {
        _summary = summary;
        _hasUndo = _canUndoThisRun && summary.appliedBuildIds.isNotEmpty;
        _phase = _BulkOptimizePhase.done;
      });
    } catch (e) {
      if (!mounted) return;
      widget.onPlansChanged?.call();
      final canUndo = _canUndoThisRun;
      setState(() {
        _error = '$e';
        _hasUndo = canUndo;
        _phase = _BulkOptimizePhase.done;
        _progressDetail = 'Apply failed — Close available'
            '${canUndo ? '; Undo restores the pre-bulk snapshot.' : '.'}';
      });
    }
  }

  Future<void> _undo() async {
    try {
      await _engine.undo(
        onBuildRestored: widget.controller.replaceBuild,
        resolveLiveBuild: _liveBuild,
      );
      if (!mounted) return;
      widget.onPlansChanged?.call();
      setState(() {
        _error = null;
        _hasUndo = false;
        _summary = null;
        _progressDetail =
            'Undo bulk Optimize restored every changed build in one step.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _phase = _BulkOptimizePhase.done;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.controller.fixture.builds.length;
    return AlertDialog(
      key: const Key('bulk_optimize_dialog'),
      title: Text('Optimize all $total builds'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: _buildBody(context),
      ),
      actions: _buildActions(context),
    );
  }

  List<Widget> _buildActions(BuildContext context) {
    switch (_phase) {
      case _BulkOptimizePhase.loading:
        return [
          TextButton(
            key: const Key('bulk_optimize_close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ];
      case _BulkOptimizePhase.dryRun:
        final would = _dryRun?.wouldOptimize ?? 0;
        return [
          TextButton(
            key: const Key('bulk_optimize_cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('bulk_optimize_confirm'),
            onPressed: would == 0 ? null : _confirm,
            child: Text('Confirm Apply ($would)'),
          ),
        ];
      case _BulkOptimizePhase.applying:
        return [
          TextButton(
            key: const Key('bulk_optimize_cancel_apply'),
            onPressed: _cancel.cancel,
            child: const Text('Cancel'),
          ),
        ];
      case _BulkOptimizePhase.done:
        return [
          if (_hasUndo)
            TextButton(
              key: const Key('bulk_optimize_undo'),
              onPressed: _undo,
              child: const Text('Undo bulk Optimize'),
            ),
          TextButton(
            key: const Key('bulk_optimize_close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ];
    }
  }

  Widget _buildBody(BuildContext context) {
    if (_phase == _BulkOptimizePhase.loading) {
      return const Center(
        child: CircularProgressIndicator(key: Key('bulk_optimize_loading')),
      );
    }
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_error!, key: const Key('bulk_optimize_error')),
          if (_progressDetail != null) ...[
            const SizedBox(height: 12),
            Text(
              _progressDetail!,
              key: const Key('bulk_optimize_progress_detail'),
            ),
          ],
        ],
      );
    }
    if (_phase == _BulkOptimizePhase.applying ||
        _phase == _BulkOptimizePhase.done) {
      return _progressBody(context);
    }
    return _dryRunBody(context);
  }

  Widget _dryRunBody(BuildContext context) {
    final dry = _dryRun;
    if (dry == null) {
      return const Text('No dry-run report.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Dry-run on all ${dry.rows.length} library builds (filters ignored). '
          'Nothing written until Confirm Apply.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            Chip(label: Text('${dry.wouldOptimize} Would optimize')),
            Chip(label: Text('${dry.noneCount} None')),
            Chip(label: Text('${dry.rows.length} In scope')),
          ],
        ),
        const SizedBox(height: 8),
        // Scrollable column keeps rows legible at full size for 50-100+ builds
        // while keeping every row built in the tree.
        Expanded(
          child: Scrollbar(
            controller: _rowsScrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _rowsScrollController,
              child: Column(
                key: const Key('bulk_optimize_rows'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in dry.rows)
                    Padding(
                      key: Key('bulk_optimize_row_${row.buildId}'),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        [
                          row.name,
                          row.buildId,
                          row.outcome.name,
                          if (row.detail != null) row.detail!,
                          if (row.flagged != null) row.flagged!,
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Text(
          'Confirm Apply writes app Optimize / Fill In copies only. '
          'Never calls Bungie. One Undo restores every changed build.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _progressBody(BuildContext context) {
    final total = _applyTotal == 0 ? 1 : _applyTotal;
    final value = _completed / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _phase == _BulkOptimizePhase.applying
              ? 'Writing Optimize results for the library. Cancel stops; '
                  'completed rows stay until Undo bulk Optimize.'
              : (_summary?.cancelled == true
                  ? 'Cancelled after ${_summary!.optimized} optimize(s). '
                      'Completed rows kept until Undo.'
                  : 'Done — ${_summary?.optimized ?? 0} build(s) optimized.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        Text(
          key: const Key('bulk_optimize_progress_label'),
          'Applying · $_completed / $_applyTotal',
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          key: const Key('bulk_optimize_progress_bar'),
          value: _phase == _BulkOptimizePhase.applying ? value : 1,
        ),
        const SizedBox(height: 12),
        if (_progressDetail != null)
          Text(
            _progressDetail!,
            key: const Key('bulk_optimize_progress_detail'),
          ),
        const Spacer(),
        Text(
          'App copies only — never moves or equips Destiny items. '
          'Undo restores every changed build in one step.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
