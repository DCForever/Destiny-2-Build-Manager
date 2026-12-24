import 'dart:math';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../builds_mock/builds_mock_models.dart';
import 'fill_in_build_mapper.dart';
import 'fill_in_cache_loader.dart';
import 'fill_in_labels.dart';
import 'fill_in_plan_stabilize.dart';

/// Injectable clipboard writer (tests capture text without OS clipboard).
typedef FillInClipboardWriter = Future<void> Function(String text);

/// Injectable missing-list saver (tests avoid real StorageRoot IO).
typedef FillInMissingListSaver = Future<void> Function(FillInSavedBuildPlan plan);

/// Called after Apply to build / Undo updates the app build copy.
typedef FillInBuildMutator = void Function(MockBuild updated);

Future<void> defaultFillInClipboardWriter(String text) async {
  await Clipboard.setData(ClipboardData(text: text));
}

/// Opens the Fill In pop-up for [build].
///
/// Loads DIM armor + weapons caches, runs [matchFillIn], shows held / missing /
/// substitute diffs. **Apply to build** writes all total-fill slots into the
/// app copy; missing list stays saved. Never writes Bungie inventory.
///
/// When [dimLoadout] is set (matched compiled DIM link), exotic armor + items
/// enrich the build the same way the details panel reads EXOTIC.
///
/// Pass [catalogSlotByHash] / [manifestBucketByHash] so weapon categories in
/// compiled DIM resolve like Builds detail (shared [dimLoadoutSlotByItemHash]).
Future<void> showFillInDialog({
  required BuildContext context,
  required MockBuild build,
  required FillInCacheLoader loadCaches,
  FillInClipboardWriter? clipboardWriter,
  FillInMissingListSaver? saveMissingList,
  VoidCallback? onMissingListSaved,
  FillInBuildMutator? onBuildUpdated,
  FillInSavedBuildPlan? existingPlan,
  GuardianClass guardianClass = GuardianClass.warlock,
  CachedDimLoadout? dimLoadout,
  /// Injectable RNG for deterministic tests; production leaves null (fresh).
  Random? random,
  Map<int, String> catalogSlotByHash = const {},
  Map<int, int> manifestBucketByHash = const {},
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return FillInDialog(
        build: build,
        loadCaches: loadCaches,
        clipboardWriter: clipboardWriter ?? defaultFillInClipboardWriter,
        saveMissingList: saveMissingList,
        onMissingListSaved: onMissingListSaved,
        onBuildUpdated: onBuildUpdated,
        existingPlan: existingPlan,
        guardianClass: guardianClass,
        dimLoadout: dimLoadout,
        random: random,
        catalogSlotByHash: catalogSlotByHash,
        manifestBucketByHash: manifestBucketByHash,
      );
    },
  );
}

/// Fill In results dialog with Apply to build / Undo fill in.
class FillInDialog extends StatefulWidget {
  const FillInDialog({
    super.key,
    required this.build,
    required this.loadCaches,
    this.clipboardWriter = defaultFillInClipboardWriter,
    this.saveMissingList,
    this.onMissingListSaved,
    this.onBuildUpdated,
    this.existingPlan,
    this.guardianClass = GuardianClass.warlock,
    this.dimLoadout,
    this.random,
    this.catalogSlotByHash = const {},
    this.manifestBucketByHash = const {},
  });

  final MockBuild build;
  final FillInCacheLoader loadCaches;
  final FillInClipboardWriter clipboardWriter;
  final FillInMissingListSaver? saveMissingList;
  final VoidCallback? onMissingListSaved;
  final FillInBuildMutator? onBuildUpdated;
  final FillInSavedBuildPlan? existingPlan;
  final GuardianClass guardianClass;
  final CachedDimLoadout? dimLoadout;

  /// When set, used for every [planFillInSubstitutes] call (tests).
  final Random? random;

  /// Catalog Kinetic/Energy/Power labels by item hash (Builds detail parity).
  final Map<int, String> catalogSlotByHash;

  /// Manifest equipment bucket type hashes (prefer over catalog when set).
  final Map<int, int> manifestBucketByHash;

  @override
  State<FillInDialog> createState() => _FillInDialogState();
}

class _FillInDialogState extends State<FillInDialog> {
  var _loading = true;
  var _saving = false;
  var _applying = false;
  String? _error;
  String? _saveMessage;
  FillInBuildResult? _result;
  List<FillInSlotMatch> _missing = const [];
  List<FillInSlotDiff> _diffs = const [];
  late MockBuild _build;
  FillInSavedBuildPlan? _plan;

  /// Exact pre-Apply build snapshot for Undo (exotic weapon + slot + rows).
  /// Never reconstruct Undo from per-slot [FillInAppliedSlot.originalLabel]s.
  MockBuild? _undoBaseline;

  @override
  void initState() {
    super.initState();
    _build = enrichMockBuildFromDimLoadout(
      widget.build,
      loadout: widget.dimLoadout,
      catalogSlotByHash: widget.catalogSlotByHash,
      manifestBucketByHash: widget.manifestBucketByHash,
    );
    _plan = widget.existingPlan;
    _runMatch();
  }

  Future<void> _runMatch() async {
    try {
    final loaded = await widget.loadCaches();
    if (!mounted) return;
    if (!loaded.isOk) {
      setState(() {
        _loading = false;
        _error = loaded.errorMessage;
        _result = null;
        _missing = const [];
        _diffs = const [];
      });
      return;
    }

    final mapped = mapMockBuildForFillIn(
      build: _build,
      inventory: loaded.items,
      guardianClass: widget.guardianClass,
      dimLoadout: widget.dimLoadout,
      catalogSlotByHash: widget.catalogSlotByHash,
      manifestBucketByHash: widget.manifestBucketByHash,
    );
    // Keep the dialog build in sync with DIM enrichment (exotic armor name).
    _build = enrichMockBuildFromDimLoadout(
      _build,
      loadout: widget.dimLoadout,
      catalogSlotByHash: widget.catalogSlotByHash,
      manifestBucketByHash: widget.manifestBucketByHash,
    );
    final report = matchFillIn(
      inventory: mapped.inventory,
      builds: [mapped.requirement],
    );
    final result = report.builds.single;
    final missing = [
      for (final slot in result.slots)
        if (!slot.isHeld) slot,
    ];

    // Exotic weapon need attrs (damage/type) for that slot's similar pick.
    FillInWeaponNeed? weaponNeed;
    final exoticWeaponNeed = fillInWeaponNeedForBuild(
      build: _build,
      inventory: loaded.items,
    );
    if (exoticWeaponNeed != null &&
        missing.any((m) => m.slot == exoticWeaponNeed.slot)) {
      weaponNeed = exoticWeaponNeed;
    }

    final currentLabels = _currentLabelsForBuild(
      build: _build,
      dimLoadout: widget.dimLoadout,
      catalogSlotByHash: widget.catalogSlotByHash,
      manifestBucketByHash: widget.manifestBucketByHash,
    );

    var diffs = planFillInSubstitutes(
      match: result,
      requirement: mapped.requirement,
      inventory: mapped.inventory,
      currentLabels: currentLabels,
      weaponNeed: weaponNeed,
      // Fresh RNG each open → re-roll when there is no saved/applied plan.
      random: widget.random ?? Random(),
    );
    // Saved / applied picks stay stable until the user re-runs Fill In.
    diffs = stabilizeFillInDiffsFromPlan(
      diffs: diffs,
      plan: _plan,
      inventory: mapped.inventory,
    );
    // Stabilize can re-introduce a second exotic weapon from a saved pick
    // while a fresh roll still proposed another exotic — cap again.
    // Prefer labels already named on the saved plan when demoting extras.
    final preferExoticLabels = <String>{
      if (_plan != null)
        for (final r in _plan!.rows)
          if ((r.state == 'proposed' || r.state == 'filled') &&
              r.itemName.trim().isNotEmpty)
            r.itemName.trim().toLowerCase(),
      if (_plan != null)
        for (final a in _plan!.applied)
          if (a.label.trim().isNotEmpty) a.label.trim().toLowerCase(),
    };
    final exoticWeaponNeedSlots = {
      for (final s in mapped.requirement.slots)
        if (s.isExotic && _isWeaponSlot(s.slot)) s.slot,
    };
    diffs = enforceAtMostOneExoticWeapon(
      diffs: diffs,
      inventory: mapped.inventory,
      preferLabels: preferExoticLabels,
      exoticWeaponNeedSlots: exoticWeaponNeedSlots,
    );

    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = null;
      _result = result;
      _missing = missing;
      _diffs = diffs;
    });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not run Fill In: $e';
        _result = null;
        _missing = const [];
        _diffs = const [];
      });
    }
  }

  Future<void> _copyMissing() async {
    if (_missing.isEmpty) return;
    final exoticSlots = {
      for (final d in _diffs)
        if (d.isExotic) d.slot,
    };
    final exoticName = _build.exoticArmor.trim();
    final lines = <String>[
      for (final slot in _missing)
        fillInMissingSlotLabel(
          slot: slot.slot,
          isExotic: exoticSlots.contains(slot.slot),
          exoticArmorName: exoticName,
        ),
    ];
    await widget.clipboardWriter(lines.join('\n'));
  }

  Future<void> _saveMissing() async {
    final save = widget.saveMissingList;
    if (save == null || _saving) return;
    setState(() {
      _saving = true;
      _saveMessage = null;
    });
    try {
      final exoticSlots = {
        for (final d in _diffs)
          if (d.isExotic) d.slot,
      };
      final exoticName = _build.exoticArmor.trim();
      // Substitutes are filled picks — omit them from the flat missing list.
      final missingLabels = [
        for (final slot in _missing)
          if (!_diffs.any(
            (d) =>
                d.slot == slot.slot && (d.wouldSubstitute || d.isHeld),
          ))
            fillInMissingSlotLabel(
              slot: slot.slot,
              isExotic: exoticSlots.contains(slot.slot),
              exoticArmorName: exoticName,
            ),
      ].where((s) => s.trim().isNotEmpty).toList();
      // Only Apply pins count as filled; wouldSubstitute rows stay proposed.
      final filledWires = {
        for (final a in (_plan?.applied ?? const <FillInAppliedSlot>[]))
          if (a.label.trim().isNotEmpty) a.slotWire,
      };
      final plan = FillInSavedBuildPlan(
        buildId: _build.id,
        missing: missingLabels,
        applied: [
          for (final a in (_plan?.applied ?? const <FillInAppliedSlot>[]))
            if (a.label.trim().isNotEmpty ||
                (a.instanceId != null && a.instanceId!.trim().isNotEmpty))
              a,
        ],
        rows: buildFillInSavedSlotRows(
          diffs: _diffs,
          exoticArmorName: exoticName,
          filledSlotWires: filledWires,
        ),
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      );
      await save(plan);
      widget.onMissingListSaved?.call();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _plan = plan;
        _saveMessage = 'Missing list saved on this build.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveMessage = 'Could not save missing list: $e';
      });
    }
  }

  Future<void> _applyToBuild() async {
    if (_applying) return;
    if (_diffs.isEmpty) {
      setState(() => _saveMessage = 'Nothing to apply.');
      return;
    }
    setState(() {
      _applying = true;
      _saveMessage = null;
    });

    // Snapshot exact pre-Apply build for Undo (weapon + slot + full row list).
    final baseline = _snapshotBuild(_build);

    var next = _build;
    final applied = <FillInAppliedSlot>[];
    final slotByWire = <String, MockSlotAssignment>{
      for (final s in next.slots) s.slot: s,
    };

    for (final diff in _diffs) {
      final label = diff.applyLabel;
      final original = diff.currentLabel;
      final instanceId = diff.applyInstanceId;
      final itemHash = diff.applyItemHash;
      final filled = diff.isHeld || diff.wouldSubstitute;
      final realLabel = _isRealItemLabel(label);
      final realOriginal = _isRealItemLabel(original);

      // Never persist wire placeholders, "No weapon in DIM link", or blank
      // names in the store. Keep equip pins that still have an instance id.
      if (realLabel ||
          (instanceId != null && instanceId.trim().isNotEmpty)) {
        applied.add(
          FillInAppliedSlot(
            slotWire: diff.slot.wireName,
            label: realLabel ? label.trim() : '',
            originalLabel: realOriginal ? original.trim() : '',
            instanceId: instanceId,
            itemHash: itemHash,
          ),
        );
      }

      if (_isWeaponSlot(diff.slot)) {
        final existingWeapon = slotByWire[diff.slot.wireName];
        // Mirror armor Apply: keep exotic once known (diff or prior slot).
        final isExotic = diff.isExotic ||
            (existingWeapon?.isExoticSlot ?? false);
        if (realLabel &&
            isExotic &&
            (diff.wouldSubstitute || next.exoticWeapon.trim().isEmpty)) {
          next = next.copyWith(
            exoticWeapon: label,
            exoticWeaponSlot: diff.slot.wireName,
          );
        }
        final pieceName = realLabel
            ? label.trim()
            : (existingWeapon?.pieceName ?? '').trim();
        // Never mark filled-in with an empty/whitespace name.
        final markFilled = filled && pieceName.isNotEmpty;
        slotByWire[diff.slot.wireName] = MockSlotAssignment(
          slot: diff.slot.wireName,
          setId: existingWeapon?.setId ??
              (isExotic ? 'exotic_weapon' : 'weapon'),
          pieceName: pieceName,
          isExoticSlot: isExotic,
          statTotal: existingWeapon?.statTotal,
          filledIn: markFilled,
        );
        continue;
      }

      if (diff.slot == EquipmentSlot.exoticArmor) {
        // Slot-unknown exotic row is missing-list only — no combat pieceName.
        if (realLabel) {
          next = next.copyWith(exoticArmor: label);
        }
        continue;
      }

      final existing = slotByWire[diff.slot.wireName];
      final isExotic = diff.isExotic ||
          (existing?.isExoticSlot ?? false) ||
          (realLabel &&
              next.exoticArmor.trim().isNotEmpty &&
              label.trim().toLowerCase() ==
                  next.exoticArmor.trim().toLowerCase());
      final pieceName =
          realLabel ? label.trim() : (existing?.pieceName ?? '').trim();
      final markFilled = filled && pieceName.isNotEmpty;
      slotByWire[diff.slot.wireName] = MockSlotAssignment(
        slot: diff.slot.wireName,
        setId: existing?.setId ?? (isExotic ? 'exotic' : 'fill_in'),
        pieceName: pieceName,
        isExoticSlot: isExotic,
        statTotal: existing?.statTotal,
        filledIn: markFilled,
      );

      if (isExotic && realLabel) {
        next = next.copyWith(exoticArmor: label);
      }
    }

    next = next.copyWith(
      slots: List<MockSlotAssignment>.unmodifiable(slotByWire.values),
    );

    final exoticName = next.exoticArmor.trim();
    final missingLabels = [
      for (final slot in _missing)
        if (!_diffs.any(
          (d) => d.slot == slot.slot && (d.wouldSubstitute || d.isHeld),
        ))
          fillInMissingSlotLabel(
            slot: slot.slot,
            isExotic: _diffs.any((d) => d.slot == slot.slot && d.isExotic),
            exoticArmorName: exoticName,
          ),
    ].where((s) => s.trim().isNotEmpty).toList();

    final filledWires = {
      for (final a in applied)
        if (a.label.trim().isNotEmpty) a.slotWire,
    };
    final plan = FillInSavedBuildPlan(
      buildId: next.id,
      missing: missingLabels,
      applied: List<FillInAppliedSlot>.unmodifiable(applied),
      rows: buildFillInSavedSlotRows(
        diffs: _diffs,
        exoticArmorName: exoticName,
        filledSlotWires: filledWires,
      ),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );

    final save = widget.saveMissingList;
    try {
      if (save != null) await save(plan);
      widget.onBuildUpdated?.call(next);
      widget.onMissingListSaved?.call();
      if (!mounted) return;
      setState(() {
        _applying = false;
        _build = next;
        _plan = plan;
        _undoBaseline = baseline;
        _saveMessage = 'Applied to build.';
      });
      await _runMatch();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _saveMessage = 'Could not apply to build: $e';
      });
    }
  }

  Future<void> _undoFillIn() async {
    final plan = _plan;
    final baseline = _undoBaseline;
    if (plan == null || !plan.hasAppliedSubstitutes || _applying) return;
    if (baseline == null) {
      setState(() => _saveMessage = 'Nothing to undo.');
      return;
    }
    setState(() {
      _applying = true;
      _saveMessage = null;
    });

    // Exact restore — do not reconstruct from per-slot originalLabel entries.
    final next = _snapshotBuild(baseline);

    // Keep pre-Apply picks: demote filled → proposed (and fold applied labels
    // into proposed rows) so _runMatch / reopen stabilize instead of re-roll.
    var restored = plan.copyWith(
      clearApplied: true,
      rows: _proposedRowsAfterUndo(plan),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    final save = widget.saveMissingList;
    try {
      if (save != null) await save(restored);
      widget.onBuildUpdated?.call(next);
      widget.onMissingListSaved?.call();
      if (!mounted) return;
      setState(() {
        _applying = false;
        _build = next;
        _plan = restored;
        _undoBaseline = null;
        _saveMessage = 'Fill in undone.';
      });
      await _runMatch();
      // Persist structured rows for the restored (pre-Apply) state.
      if (mounted && widget.saveMissingList != null) {
        restored = restored.copyWith(
          rows: buildFillInSavedSlotRows(
            diffs: _diffs,
            exoticArmorName: _build.exoticArmor,
          ),
          missing: [
            for (final slot in _missing)
              fillInMissingSlotLabel(
                slot: slot.slot,
                isExotic: _diffs.any((d) => d.slot == slot.slot && d.isExotic),
                exoticArmorName: _build.exoticArmor,
              ),
          ].where((s) => s.trim().isNotEmpty).toList(),
        );
        await widget.saveMissingList!(restored);
        widget.onMissingListSaved?.call();
        if (mounted) setState(() => _plan = restored);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _saveMessage = 'Could not undo: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final build = _build;
    final hasApplied =
        (_plan?.hasAppliedSubstitutes ?? false) && _undoBaseline != null;
    final canApply = _diffs.isNotEmpty;
    return AlertDialog(
      key: Key('fill_in_dialog_${build.id}'),
      title: Text('Fill In — ${build.name}'),
      content: SizedBox(
        width: 440,
        child: _buildBody(context),
      ),
      actions: [
        if (hasApplied)
          TextButton(
            key: const Key('fill_in_undo'),
            onPressed: _applying ? null : _undoFillIn,
            child: const Text('Undo fill in'),
          ),
        if (canApply && widget.onBuildUpdated != null)
          FilledButton(
            key: const Key('fill_in_apply_to_build'),
            onPressed: (_applying || _loading) ? null : _applyToBuild,
            child: Text(_applying ? 'Applying…' : 'Apply to build'),
          ),
        if (_missing.isNotEmpty && widget.saveMissingList != null)
          TextButton(
            key: const Key('fill_in_save_missing'),
            onPressed: _saving ? null : _saveMissing,
            child: Text(_saving ? 'Saving…' : 'Save missing list'),
          ),
        if (_missing.isNotEmpty)
          TextButton(
            key: const Key('fill_in_copy_missing'),
            onPressed: _copyMissing,
            child: const Text('Copy missing list'),
          ),
        TextButton(
          key: const Key('fill_in_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_error != null) {
      return Text(
        _error!,
        key: const Key('fill_in_cache_error'),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    final result = _result;
    if (result == null) {
      return const Text('No Fill In result.', key: Key('fill_in_empty'));
    }
    final armorDiffs = [
      for (final slot in kFillInArmorSectionOrder)
        ..._diffs.where((d) => d.slot == slot),
      ..._diffs.where((d) => d.slot == EquipmentSlot.exoticArmor),
    ];
    final weaponDiffs = [
      for (final slot in kFillInWeaponSectionOrder)
        ..._diffs.where((d) => d.slot == slot),
    ];

    Widget diffRows(List<FillInSlotDiff> diffs) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final diff in diffs) ...[
            _DiffRow(
              diff: diff,
              match: _matchForSlot(result.slots, diff.slot),
              exoticArmorName: _build.exoticArmor,
              filledIn: _build.slots.any(
                (s) =>
                    s.filledIn &&
                    (_slotFromMockWire(s.slot) == diff.slot ||
                        s.slot == diff.slot.wireName),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (result.hasSolipsismWarning) ...[
            Text(
              result.exoticArmorUnknown
                  ? "Exotic armor unknown: can't confirm Solipsism/Prismatic."
                  : result.solipsismNeedsReview
                      ? 'Solipsism is flagged: subclass unknown — review before use.'
                      : 'Solipsism is flagged: subclass is not Prismatic.',
              key: const Key('fill_in_solipsism_flag'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ],
          if (_diffs.isNotEmpty) ...[
            Text(
              'Armor',
              key: const Key('fill_in_section_armor'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            diffRows(armorDiffs),
            const SizedBox(height: 4),
            Text(
              'Weapons',
              key: const Key('fill_in_section_weapons'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            diffRows(weaponDiffs),
          ],
          if (_diffs.isEmpty)
            for (final slot in result.slots) ...[
              _SlotRow(match: slot),
              const SizedBox(height: 8),
            ],
          if (_saveMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _saveMessage!,
              key: const Key('fill_in_save_status'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (result.slots.isEmpty)
            const Text(
              'This build has no armor or exotic weapon slots to check.',
              key: Key('fill_in_no_slots'),
            ),
        ],
      ),
    );
  }
}

class _DiffRow extends StatelessWidget {
  const _DiffRow({
    required this.diff,
    required this.filledIn,
    this.match,
    this.exoticArmorName,
  });

  final FillInSlotDiff diff;
  final bool filledIn;
  final FillInSlotMatch? match;
  final String? exoticArmorName;

  @override
  Widget build(BuildContext context) {
    final slotLabel = fillInMissingSlotLabel(
      slot: diff.slot,
      isExotic: diff.isExotic,
      exoticArmorName: exoticArmorName,
    );
    final overCap = match?.exceedsCap ?? false;
    final right = diff.wouldSubstitute
        ? diff.substituteLabel!
        : (diff.isHeld ? 'held' : 'missing');
    final chipState = overCap
        ? 'over cap'
        : (diff.isHeld
            ? 'held'
            : (diff.wouldSubstitute ? 'substitute' : 'missing'));
    final showSimilarPick = _isWeaponSlot(diff.slot) &&
        diff.wouldSubstitute &&
        (diff.substituteLabel?.trim().isNotEmpty ?? false);
    return Row(
      key: Key('fill_in_diff_${diff.slot.wireName}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(slotLabel, style: Theme.of(context).textTheme.bodyMedium),
              Text(
                '${diff.currentLabel} → $right',
                key: Key('fill_in_diff_text_${diff.slot.wireName}'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (showSimilarPick)
                Text(
                  'Similar pick: ${diff.substituteLabel}',
                  key: Key('fill_in_similar_pick_${diff.slot.wireName}'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (diff.note != null && diff.note!.trim().isNotEmpty)
                Text(
                  diff.note!,
                  key: Key('fill_in_note_${diff.slot.wireName}'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
        if (match != null && !_isWeaponSlot(diff.slot) && match!.isHeld)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              '${match!.poolHeldCount}/${match!.cap}',
              key: Key('fill_in_held_count_${diff.slot.wireName}'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (match?.overCapLabel != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              match!.overCapLabel!,
              key: Key('fill_in_over_cap_${diff.slot.wireName}'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
            ),
          ),
        if (filledIn)
          _FillInStatusChip(
            chipKey: Key('fill_in_filled_badge_${diff.slot.wireName}'),
            label: 'Filled in',
            emphasized: true,
          )
        else
          _FillInStatusChip(
            chipKey: Key('fill_in_chip_${diff.slot.wireName}_$chipState'),
            label: chipState,
            emphasized: false,
            error: overCap,
          ),
      ],
    );
  }
}

class _SlotRow extends StatelessWidget {
  const _SlotRow({required this.match});

  final FillInSlotMatch match;

  @override
  Widget build(BuildContext context) {
    final state = _stateLabel(match);
    final chipColor = _chipColor(context, match);
    return Row(
      key: Key('fill_in_slot_${match.slot.wireName}'),
      children: [
        Expanded(
          child: Text(
            fillInSlotLabel(match.slot),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        if (!_isWeaponMatch(match) &&
            match.slot != EquipmentSlot.exoticArmor &&
            match.isHeld)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              '${match.poolHeldCount}/${match.cap}',
              key: Key('fill_in_held_count_${match.slot.wireName}'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (match.overCapLabel != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              match.overCapLabel!,
              key: Key('fill_in_over_cap_${match.slot.wireName}'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
            ),
          ),
        _FillInStatusChip(
          chipKey: Key('fill_in_chip_${match.slot.wireName}_$state'),
          label: state,
          emphasized: match.isHeld && !match.exceedsCap,
          error: match.exceedsCap,
          backgroundColor: chipColor,
        ),
      ],
    );
  }
}

/// Per-row status chip with theme foreground that contrasts the fill.
///
/// Avoids undefined ColorScheme container roles (secondaryContainer /
/// errorContainer default to black on this host theme) which made "Filled in"
/// unreadable. Uses chipTheme / onSurface / error ink instead.
class _FillInStatusChip extends StatelessWidget {
  const _FillInStatusChip({
    required this.chipKey,
    required this.label,
    this.emphasized = false,
    this.error = false,
    this.backgroundColor,
  });

  final Key chipKey;
  final String label;
  final bool emphasized;
  final bool error;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chipTheme = theme.chipTheme;
    final Color bg;
    final Color fg;
    if (error) {
      bg = backgroundColor ?? scheme.error.withValues(alpha: 0.14);
      fg = scheme.error;
    } else if (emphasized) {
      bg = backgroundColor ??
          chipTheme.selectedColor ??
          scheme.primary.withValues(alpha: 0.18);
      fg = chipTheme.labelStyle?.color ?? scheme.onSurface;
    } else {
      bg = backgroundColor ??
          chipTheme.backgroundColor ??
          scheme.surface;
      fg = chipTheme.labelStyle?.color ?? scheme.onSurface;
    }
    // Explicit fg/bg (not unset ColorScheme containers) so the label stays
    // readable for both the emphasized "Filled in" state and plain status chips.
    return Chip(
      key: chipKey,
      label: Text(
        label,
        style: TextStyle(color: fg),
      ),
      visualDensity: VisualDensity.compact,
      backgroundColor: bg,
      side: chipTheme.side,
      labelStyle: TextStyle(color: fg),
    );
  }
}

FillInSlotMatch? _matchForSlot(
  List<FillInSlotMatch> slots,
  EquipmentSlot slot,
) {
  for (final match in slots) {
    if (match.slot == slot) return match;
  }
  return null;
}

bool _isWeaponMatch(FillInSlotMatch match) {
  return _isWeaponSlot(match.slot);
}

bool _isWeaponSlot(EquipmentSlot slot) {
  return EquipmentSlot.weaponSlots.contains(slot) ||
      slot == EquipmentSlot.exoticWeapon;
}

/// Build per-slot current labels from DIM buckets + assignments.
///
/// Never invent Class Item = exotic armor, never park the exotic weapon on
/// Energy when its bucket is unknown, and never use wire placeholders as names.
/// Category weapon `itemType` rows use shared [dimLoadoutSlotByItemHash].
Map<EquipmentSlot, String> _currentLabelsForBuild({
  required MockBuild build,
  CachedDimLoadout? dimLoadout,
  Map<int, String> catalogSlotByHash = const {},
  Map<int, int> manifestBucketByHash = const {},
}) {
  final labels = <EquipmentSlot, String>{};

  FillInDimLoadoutPieces? dimPieces;
  if (dimLoadout != null) {
    dimPieces = extractFillInPiecesFromDimLoadout(
      dimLoadout,
      slotByItemHash: dimLoadoutSlotByItemHash(
        dimLoadout,
        catalogSlotByHash: catalogSlotByHash,
        manifestBucketByHash: manifestBucketByHash,
      ),
    );
    for (final entry in dimPieces.armorBySlot.entries) {
      labels[entry.key] = entry.value.name;
    }
    for (final entry in dimPieces.weaponsBySlot.entries) {
      labels[entry.key] = entry.value.name;
    }
  }

  for (final assignment in build.slots) {
    final slot = EquipmentSlot.tryParse(assignment.slot) ??
        _slotFromMockWire(assignment.slot);
    if (slot == null) continue;
    final name = assignment.pieceName.trim();
    if (name.isEmpty) continue;
    if (_isWeaponSlot(slot) && _isWirePlaceholderName(name)) continue;
    labels.putIfAbsent(slot, () => name);
  }

  // Exotic armor label only on its real assignment slot — never class_item.
  final exoticArmor = build.exoticArmor.trim();
  if (exoticArmor.isNotEmpty) {
    var placedOnCombatSlot = false;
    for (final assignment in build.slots) {
      if (!assignment.isExoticSlot) continue;
      final slot = _slotFromMockWire(assignment.slot);
      if (slot != null && EquipmentSlot.armorSlots.contains(slot)) {
        labels.putIfAbsent(slot, () => exoticArmor);
        placedOnCombatSlot = true;
      }
    }
    if (!placedOnCombatSlot && dimPieces?.exoticArmorSlot != null) {
      labels.putIfAbsent(dimPieces!.exoticArmorSlot!, () => exoticArmor);
      placedOnCombatSlot = true;
    }
    if (!placedOnCombatSlot) {
      labels.putIfAbsent(EquipmentSlot.exoticArmor, () => exoticArmor);
    }
  }

  // Exotic weapon only when we know the combat bucket (DIM / inventory / meta).
  final exoticWeapon = build.exoticWeapon.trim();
  if (exoticWeapon.isNotEmpty && !_isWirePlaceholderName(exoticWeapon)) {
    final weaponSlot = build.exoticWeaponSlot == null
        ? null
        : EquipmentSlot.tryParse(build.exoticWeaponSlot!);
    if (weaponSlot != null && _isWeaponSlot(weaponSlot)) {
      labels.putIfAbsent(weaponSlot, () => exoticWeapon);
    }
  }

  return labels;
}

bool _isWirePlaceholderName(String name) {
  final lower = name.trim().toLowerCase();
  for (final slot in EquipmentSlot.values) {
    if (slot.wireName == lower) return true;
  }
  return false;
}

/// Convert post-Apply rows back to proposed, folding applied labels so Undo
/// rematch / reopen keep the same substitute names (no re-roll).
List<FillInSavedSlotRow> _proposedRowsAfterUndo(FillInSavedBuildPlan plan) {
  final byWire = <String, FillInSavedSlotRow>{};
  for (final row in plan.rows) {
    final name = row.itemName.trim();
    final state = row.state == 'filled' ? 'proposed' : row.state;
    if (state != 'proposed' &&
        state != 'held' &&
        state != 'missing') {
      byWire[row.slotWire] = row;
      continue;
    }
    if (state != 'missing' && name.isEmpty) continue;
    byWire[row.slotWire] = FillInSavedSlotRow(
      slotWire: row.slotWire,
      slotLabel: row.slotLabel,
      state: state,
      itemName: name,
    );
  }
  for (final applied in plan.applied) {
    final name = applied.label.trim();
    if (name.isEmpty) continue;
    final existing = byWire[applied.slotWire];
    byWire[applied.slotWire] = FillInSavedSlotRow(
      slotWire: applied.slotWire,
      slotLabel: existing?.slotLabel.isNotEmpty == true
          ? existing!.slotLabel
          : applied.slotWire,
      state: 'proposed',
      itemName: name,
    );
  }
  return List<FillInSavedSlotRow>.unmodifiable(byWire.values);
}

/// Drop extra exotic weapon substitutes so a saved exotic + a fresh exotic
/// roll never leave two exotics after [stabilizeFillInDiffsFromPlan].
///
/// When several exotic substitutes remain and none are held, keep one whose
/// label is in [preferLabels] (saved plan) when possible.
///
/// [exoticWeaponNeedSlots] is the build's exotic weapon needs (from
/// [FillInSlotRequirement.isExotic]). Cleared extras keep
/// [FillInSlotDiff.isExotic] only when that slot's need is exotic so
/// copy/save labels stay "Exotic Kinetic"; opportunistic exotic picks on
/// legendary needs clear the flag ("Kinetic").
///
/// Public for unit tests.
List<FillInSlotDiff> enforceAtMostOneExoticWeapon({
  required List<FillInSlotDiff> diffs,
  required List<FillInInventoryItem> inventory,
  Set<String> preferLabels = const {},
  Set<EquipmentSlot> exoticWeaponNeedSlots = const {},
}) {
  final exoticByHash = <int, bool>{
    for (final item in inventory)
      if (_isWeaponSlot(item.slot) && item.isExotic) item.itemHash: true,
  };
  final exoticByName = <String, bool>{
    for (final item in inventory)
      if (_isWeaponSlot(item.slot) && item.isExotic)
        (item.name ?? '').trim().toLowerCase(): true,
  };

  bool isExoticWeaponDiff(FillInSlotDiff d) {
    if (!_isWeaponSlot(d.slot)) return false;
    if (d.isHeld) {
      final hash = d.heldItemHash;
      if (hash != null && exoticByHash[hash] == true) return true;
      final name = d.currentLabel.trim().toLowerCase();
      if (name.isNotEmpty && exoticByName[name] == true) return true;
      return d.isExotic;
    }
    if (!d.wouldSubstitute) return false;
    final hash = d.substituteItemHash;
    if (hash != null && exoticByHash[hash] == true) return true;
    final name = (d.substituteLabel ?? '').trim().toLowerCase();
    if (name.isNotEmpty && exoticByName[name] == true) return true;
    return false;
  }

  var usedExotic = false;
  for (final d in diffs) {
    if (d.isHeld && isExoticWeaponDiff(d)) {
      usedExotic = true;
      break;
    }
  }

  EquipmentSlot? keepSlot;
  if (!usedExotic) {
    for (final d in diffs) {
      if (!d.wouldSubstitute || !isExoticWeaponDiff(d)) continue;
      final label = (d.substituteLabel ?? '').trim().toLowerCase();
      if (preferLabels.contains(label)) {
        keepSlot = d.slot;
        break;
      }
    }
    keepSlot ??= () {
      for (final d in diffs) {
        if (d.wouldSubstitute && isExoticWeaponDiff(d)) return d.slot;
      }
      return null;
    }();
  }

  final out = <FillInSlotDiff>[];
  for (final d in diffs) {
    if (!_isWeaponSlot(d.slot) || d.isHeld || !d.wouldSubstitute) {
      out.add(d);
      continue;
    }
    if (!isExoticWeaponDiff(d)) {
      out.add(d);
      continue;
    }
    if (usedExotic || (keepSlot != null && d.slot != keepSlot)) {
      // Cleared exotic substitute → missing row. Keep isExotic only when
      // the slot's recorded need is exotic (not opportunistic pick).
      out.add(
        FillInSlotDiff(
          slot: d.slot,
          currentLabel: d.currentLabel,
          isHeld: false,
          isExotic: exoticWeaponNeedSlots.contains(d.slot),
          note: d.note,
        ),
      );
      continue;
    }
    usedExotic = true;
    out.add(d);
  }
  return List<FillInSlotDiff>.unmodifiable(out);
}

/// Deep-ish copy used for Apply/Undo baselines (exact row list restore).
MockBuild _snapshotBuild(MockBuild build) {
  return MockBuild(
    id: build.id,
    name: build.name,
    subclass: build.subclass,
    exoticArmor: build.exoticArmor,
    exoticWeapon: build.exoticWeapon,
    slots: List<MockSlotAssignment>.unmodifiable([
      for (final s in build.slots) s.copyWith(),
    ]),
    loop: build.loop,
    artifact: build.artifact,
    setBonuses: build.setBonuses,
    stats: build.stats,
    splitWhy: build.splitWhy,
    creator: build.creator,
    dimLink: build.dimLink,
    exoticWeaponType: build.exoticWeaponType,
    exoticWeaponDamageType: build.exoticWeaponDamageType,
    exoticWeaponSlot: build.exoticWeaponSlot,
  );
}

/// True when [label] is a real item name, not an equipment wire placeholder
/// such as `heavy` / `primary` / `helmet`, and not the empty-weapon display.
bool _isRealItemLabel(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed == kFillInNoWeaponInDimLink) return false;
  final lower = trimmed.toLowerCase();
  for (final slot in EquipmentSlot.values) {
    if (slot.wireName == lower) return false;
  }
  return true;
}

EquipmentSlot? _slotFromMockWire(String wire) {
  switch (wire) {
    case 'helmet':
      return EquipmentSlot.helmet;
    case 'arms':
      return EquipmentSlot.arms;
    case 'chest':
      return EquipmentSlot.chest;
    case 'legs':
      return EquipmentSlot.legs;
    case 'class_item':
      return EquipmentSlot.classItem;
    default:
      return EquipmentSlot.tryParse(wire);
  }
}

String _stateLabel(FillInSlotMatch match) {
  if (match.exceedsCap) return 'over cap';
  if (match.isHeld) return 'held';
  return 'missing';
}

Color? _chipColor(BuildContext context, FillInSlotMatch match) {
  final scheme = Theme.of(context).colorScheme;
  final chipTheme = Theme.of(context).chipTheme;
  // Do not use secondaryContainer / errorContainer / surfaceContainerHighest —
  // this host ColorScheme leaves them unset (black), which hides label text.
  if (match.exceedsCap) return scheme.error.withValues(alpha: 0.14);
  if (match.isHeld) return chipTheme.selectedColor;
  return chipTheme.backgroundColor;
}
