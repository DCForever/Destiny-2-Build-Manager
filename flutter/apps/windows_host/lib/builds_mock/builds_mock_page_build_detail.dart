part of 'builds_mock_page.dart';

extension _BuildsMockBuildDetail on _BuildsMockPageState {
  Widget _buildBuildDetail(BuildContext context) {
    final build = _controller.selected;
    if (build == null) {
      return const Center(
        child: Text(
          'Select a build',
          key: Key('builds_mock_detail_empty'),
        ),
      );
    }
    final binding = _controller.dimBindingFor(build);
    final loadout = binding.loadout;
    final displayBuild = _enrichBuild(build, loadout);
    final dupes = _derivedNameDupes(_controller.visibleBuilds);
    final derived = deriveBuildsMockName(
      build: displayBuild,
      loadout: loadout,
      duplicateIndexWithinClass: dupes[build.id] ?? 1,
    );
    final icons = _segmentIcons(build: displayBuild, loadout: loadout);
    final plan = _savedFillInPlans[build.id];
    final dimPlugs = loadout?.subclassPlugs ?? const <CachedDimNamedHash>[];
    final plugs = splitSubclassPlugs(dimPlugs);
    final subclassAbilities = resolveSubclassPlugPresentations(
      names: plugs.abilities,
      dimPlugs: dimPlugs,
      catalogItems: _catalogItems,
      preferStore: MvpStoreName.abilities.fileStem,
    );
    final subclassAspects = resolveSubclassPlugPresentations(
      names: plugs.aspects,
      dimPlugs: dimPlugs,
      catalogItems: _catalogItems,
      preferStore: MvpStoreName.aspects.fileStem,
    );
    final subclassFragments = resolveSubclassPlugPresentations(
      names: plugs.fragments,
      dimPlugs: dimPlugs,
      catalogItems: _catalogItems,
      preferStore: MvpStoreName.fragments.fileStem,
    );
    final placed = placeDimMods(
      mods: loadout?.mods ?? const [],
      build: displayBuild,
      slotCategoryByModHash: _modSlotCategoryByHash,
      slotCategoryByModName: _modSlotCategoryByName,
    );
    final statsResolution = resolveBuildsMockStats(
      build: displayBuild,
      armorItems: _optimize.armorItems,
      fillInPlan: plan,
    );
    final displayWithStats = statsResolution.isAvailable
        ? displayBuild.copyWith(stats: statsResolution.stats)
        : displayBuild;
    final applyProgress = _applyProgressByBuild[build.id];
    // Prefer DIM artifact perk names; fall back to mock artifact.perks.
    final perkNames = (loadout?.artifactPerks.isNotEmpty ?? false)
        ? [
            for (final p in loadout!.artifactPerks)
              if (p.name.trim().isNotEmpty) p.name.trim(),
          ]
        : artifactPerksFromBuild(displayBuild);

    final optimizeEnabled = buildsOptimizeEnabled(_optimize);
    final optimizeDisabledReason = buildsOptimizeDisabledReason(_optimize);

    final buildIdLinks = MockBuildIdLinks.fromBuilds(
      _controller.fixture.builds,
    );
    return NewUiBuildDetailPage(
      build: displayWithStats,
      derivedName: derived,
      buildIdLinks: buildIdLinks,
      onOpenBuild: _controller.openBuildDetail,
      fillInPlan: plan,
      armorItems: _optimize.armorItems,
      setBonusKeyByItemHash: _optimize.setBonusKeyByItemHash,
      setBonusDescriptionsBySetAndPieces:
          _setBonusDescriptionsBySetAndPieces,
      setBonusPerkNamesByLowerKey: _setBonusPerkNamesByLowerKey,
      computeFillInPreview: () => _computeFillInPreviewDiffs(build),
      readinessRows: _controller.readiness,
      statTargets: _newUiStatTargets(),
      statsUnavailableReason: statsResolution.unavailableReason,
      exoticArmorIconPath: icons.exoticArmorIconPath,
      subclassAbilities: subclassAbilities,
      subclassAspects: subclassAspects,
      subclassFragments: subclassFragments,
      gapReport: widget.gapReportsByBuildId?[build.id],
      optimizeController: _optimize,
      applying: _applyingBuildId == build.id,
      applyEnabled: _isApplyButtonEnabled,
      applyTargetLabel: _applyTargetLabel == null
          ? null
          : 'Applies to: $_applyTargetLabel',
      applyDisabledReason: _applyDisabledReason,
      applyError: _applyErrorByBuild[build.id],
      applyProgress: applyProgress == null
          ? null
          : _ApplyProgressPanel(
              buildId: build.id,
              progress: applyProgress,
            ),
      // Caption stays when CSV is missing; button stays tappable so the
      // Armor pool tab can show the import message (not a dead control).
      optimizeDisabledReason:
          !optimizeEnabled ? optimizeDisabledReason : null,
      fillInEnabled: !_optimize.running && !_optimize.applying,
      optimizeEnabled: !_optimize.running && !_optimize.applying,
      onFillInApply: () => _applyFillInFromDrawer(build),
      onFillInSaveMissing: () => _saveFillInMissingList(build),
      onFillInUndo: _fillInUndoBaselines.containsKey(build.id)
          ? () => _undoFillInFromDrawer(build)
          : (_optimize.canUndo
              ? () => _undoFillInOptimize(build)
              : null),
      onOptimize: () => _runOptimizePanel(context, build),
      onApply: () => _applyToCharacter(build),
      onUseOptimizeResult: (index) =>
          _useOptimizeResult(context, build, index),
      onCancelOptimize: () => _optimize.closePanel(),
      artifactPerks: perkNames,
      armorModsBySlot: placed.bySlot,
      weaponRecommendations:
          _newUiWeaponRecommendations(_optimize.weaponRecommendations),
      onAddWeaponToBuild: (rec) {
        final live = _controller.selected;
        if (live == null) return;
        _addWeaponRecommendationToDraft(live, rec);
      },
      onFindInCatalog: widget.onOpenCatalog,
      onSaveAsBuild: isAutoBackupBuild(build)
          ? () => _promoteAutoBackup(build)
          : null,
      onClose: () {
        _optimize.closePanel();
        _controller.closeBuildDetail();
      },
    );
  }

  List<NewUiWeaponRecommendation>? _newUiWeaponRecommendations(
    WeaponRecommendResult? result,
  ) {
    if (result == null) return null;
    if (result.bySlot.isEmpty || result.rule == 'none') {
      return const <NewUiWeaponRecommendation>[];
    }
    final inBuildNames = <String>{
      for (final s in _controller.selected?.slots ?? const <MockSlotAssignment>[])
        if (_isWeaponWire(s.slot) && s.pieceName.trim().isNotEmpty)
          s.pieceName.trim().toLowerCase(),
    };
    final out = <NewUiWeaponRecommendation>[];
    for (final slotRec in result.bySlot) {
      final slotLabel = _newUiWeaponSlotLabel(slotRec.slot);
      for (final pick in slotRec.picks) {
        final item = pick.item;
        final name = (item.name ?? '').trim();
        if (name.isEmpty) continue;
        final alreadyInBuild = inBuildNames.contains(name.toLowerCase());
        out.add(
          NewUiWeaponRecommendation(
            slot: slotLabel,
            name: name,
            subtype: [
              if ((item.damageType ?? '').trim().isNotEmpty)
                item.damageType!.trim(),
              if ((item.weaponType ?? '').trim().isNotEmpty)
                item.weaponType!.trim(),
            ].join(' '),
            why: pick.reason,
            inventoryLabel: alreadyInBuild
                ? 'In build'
                : (pick.owned ? 'Owned' : 'Not owned'),
            canAdd: pick.owned && !alreadyInBuild,
            isExotic: item.isExotic,
          ),
        );
      }
    }
    return out;
  }

  /// Draft-only weapon add from New UI Weapons tab (never Bungie write/equip).
  void _addWeaponRecommendationToDraft(
    MockBuild build,
    NewUiWeaponRecommendation rec,
  ) {
    final updated = applyWeaponRecommendationToDraft(build: build, rec: rec);
    if (updated == null) return;
    _controller.replaceBuild(updated);
  }

  bool _isWeaponWire(String slot) {
    switch (slot.trim().toLowerCase()) {
      case 'primary':
      case 'special':
      case 'heavy':
      case 'kinetic':
      case 'energy':
      case 'power':
        return true;
      default:
        return false;
    }
  }

  Future<void> _saveFillInMissingList(MockBuild build) async {
    final root = widget.storageRoot;
    final plan = _savedFillInPlans[build.id];
    if (root == null || plan == null) return;
    await FillInMissingListStore(root: root).saveBuildPlan(plan);
    if (!mounted) return;
    await _loadFillInPlans(root);
  }

  Future<void> _undoFillInOptimize(MockBuild build) async {
    final restored = await _optimize.undoLastApply();
    if (!mounted || restored == null) return;
    _controller.replaceBuild(restored);
    final root = widget.storageRoot;
    if (root != null) await _loadFillInPlans(root);
  }

  String _newUiWeaponSlotLabel(EquipmentSlot slot) {
    switch (slot) {
      case EquipmentSlot.primary:
        return 'Kinetic';
      case EquipmentSlot.special:
        return 'Energy';
      case EquipmentSlot.heavy:
        return 'Power';
      default:
        return slot.wireName;
    }
  }

  /// Soft targets only — missing keys mean no target (value reads `N / 200`).
  /// Never invent a default of 100 for unset stats.
  Map<MockStatId, int> _newUiStatTargets() {
    final soft = _optimize.statTargets;
    if (soft.values.isEmpty) return const {};
    return {
      for (final e in soft.values.entries)
        if (mockStatIdFromArmorStat(e.key) case final id?) id: e.value,
    };
  }

  Future<void> _runOptimizePanel(BuildContext context, MockBuild build) async {
    // FEAT-20261224-029: load item defs when Optimize needs plug stats.
    await _ensureArmorPoolPlugResolver();
    if (!mounted) return;
    await _optimize.runOptimize(
      build: build,
      mode: BuildsOptimizeMode.panel,
      fillInPlan: _savedFillInPlans[build.id],
      dimStatConstraints: _controller.dimLoadoutFor(build)?.statConstraints,
    );
  }

  Future<void> _useOptimizeResult(
    BuildContext context,
    MockBuild build,
    int index,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final updated = await _optimize.applySelectedResult(
      build: build,
      index: index,
    );
    if (!mounted || updated == null) return;
    _controller.replaceBuild(updated);
    final root = widget.storageRoot;
    if (root != null) await _loadFillInPlans(root);
    if (!mounted) return;

    // After armor confirm: show a separate weapons results list.
    final FillInCacheLoader loader = widget.fillInCacheLoader ??
        (root != null
            ? defaultFillInCacheLoader(root)
            : () async => FillInCacheLoadResult.missing(
                  'DIM Armor/Weapons inventory cache is missing or unreadable.',
                ));
    final cached = await loader();
    final cachedItems =
        cached.isOk ? cached.items : const <FillInInventoryItem>[];
    await _optimize.prepareWeaponResults(
      build: updated,
      existingPlan: _savedFillInPlans[updated.id],
      cachedInventory: cachedItems,
      openPanel: true,
    );
    if (!mounted) return;
    if (_optimize.weaponCombinations.isEmpty) {
      final emptyReason = _optimize.weaponsCsvReason?.trim() ?? '';
      if (emptyReason.isNotEmpty) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            key: const Key('builds_weapon_optimize_empty_toast'),
            content: Text(emptyReason),
            duration: const Duration(seconds: 6),
          ),
        );
      }
      _showOptimizeToast(messenger, index + 1);
    }
  }

  void _showOptimizeToast(
    ScaffoldMessengerState messenger,
    int resultIndexOneBased,
  ) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: const Key('builds_optimize_toast'),
        content: Text(optimizeAppliedToastMessage(resultIndexOneBased)),
        action: SnackBarAction(
          key: const Key('builds_optimize_toast_undo'),
          label: 'Undo',
          onPressed: () async {
            final restored = await _optimize.undoLastApply();
            if (!mounted || restored == null) return;
            _controller.replaceBuild(restored);
            final root = widget.storageRoot;
            if (root != null) await _loadFillInPlans(root);
          },
        ),
        duration: const Duration(seconds: 8),
      ),
    );
  }

  /// Drawer preview/Apply: always fixed (injected seed, else 0).
  Random _drawerFillInRandom() => Random(widget.fillInRandomSeed ?? 0);

  FillInCacheLoader _fillInLoader() {
    final root = widget.storageRoot;
    return widget.fillInCacheLoader ??
        (root != null
            ? defaultFillInCacheLoader(root)
            : () async => FillInCacheLoadResult.missing(
                  'DIM Armor/Weapons inventory cache is missing or unreadable.',
                ));
  }

  /// Mirror Fill In dialog current-labels: exotic weapon name belongs on its
  /// combat slot even when the draft only stores it on [MockBuild.exoticWeapon].
  MockBuild _withDialogParityWeaponLabel(MockBuild build) {
    final exo = build.exoticWeapon.trim();
    final wire = (build.exoticWeaponSlot ?? '').trim();
    if (exo.isEmpty || wire.isEmpty) return build;
    final hasNamed = build.slots.any(
      (s) => s.slot == wire && s.pieceName.trim().isNotEmpty,
    );
    if (hasNamed) return build;
    return build.copyWith(
      slots: List<MockSlotAssignment>.unmodifiable([
        ...build.slots,
        MockSlotAssignment(
          slot: wire,
          setId: 'exotic_weapon',
          pieceName: exo,
          isExoticSlot: true,
        ),
      ]),
    );
  }

  /// Keep draft exotic weapon meta when a legendary substitute lands on that
  /// slot (dialog current-labels path never flips exoticWeapon to the legendary).
  MockBuild _preserveExoticWeaponMeta(MockBuild before, MockBuild after) {
    final exo = before.exoticWeapon.trim();
    final wire = (before.exoticWeaponSlot ?? '').trim();
    if (exo.isEmpty || wire.isEmpty) return after;
    final slots = [
      for (final s in after.slots)
        if (s.slot == wire &&
            s.pieceName.trim().isNotEmpty &&
            s.pieceName.trim().toLowerCase() != exo.toLowerCase())
          s.copyWith(isExoticSlot: false, setId: 'weapon')
        else
          s,
    ];
    return after.copyWith(
      exoticWeapon: exo,
      exoticWeaponSlot: wire,
      slots: List<MockSlotAssignment>.unmodifiable(slots),
    );
  }

  /// Same preview as the legacy Fill In dialog — never writes build/plan/inventory.
  Future<List<FillInSlotDiff>?> _computeFillInPreviewDiffs(
    MockBuild build,
  ) async {
    final result = await planFillInForBuild(
      build: _withDialogParityWeaponLabel(build),
      loadCaches: _fillInLoader(),
      existingPlan: _savedFillInPlans[build.id],
      dimLoadout: _controller.dimLoadoutFor(build),
      catalogSlotByHash: _catalogSlotByHash,
      manifestBucketByHash: _manifestBucketByHash,
      // Same seed as drawer Apply so preview matches what Apply will save.
      random: _drawerFillInRandom(),
    );
    return result?.diffs;
  }

  /// Drawer "Apply to build": same plan as the legacy Fill In dialog Apply
  /// (planFillInForBuild → applyFillInDiffsToBuild → store). Never runs the
  /// Optimize auto-apply path; never writes Bungie inventory.
  Future<void> _applyFillInFromDrawer(MockBuild build) async {
    final root = widget.storageRoot;
    final planned = await planFillInForBuild(
      build: _withDialogParityWeaponLabel(build),
      loadCaches: _fillInLoader(),
      existingPlan: _savedFillInPlans[build.id],
      dimLoadout: _controller.dimLoadoutFor(build),
      catalogSlotByHash: _catalogSlotByHash,
      manifestBucketByHash: _manifestBucketByHash,
      random: _drawerFillInRandom(),
    );
    if (!mounted || planned == null) return;

    final applied = applyFillInDiffsToBuild(
      build: planned.build,
      diffs: planned.diffs,
      missing: planned.missing,
    );
    final nextBuild = _preserveExoticWeaponMeta(build, applied.build);

    // Dialog order: save plan first. On store failure leave the draft unchanged
    // and do not record an Undo baseline for an Apply that did not finish.
    if (root != null) {
      try {
        await FillInMissingListStore(root: root).saveBuildPlan(applied.plan);
      } on FillInMissingListStoreException catch (e) {
        if (!mounted) return;
        _reportFillInStoreError(e.message);
        return;
      }
      if (!mounted) return;
      _clearFillInStoreError();
      await _loadFillInPlans(root);
    } else {
      setState(() {
        _savedFillInPlans = {
          ..._savedFillInPlans,
          build.id: applied.plan,
        };
      });
    }
    if (!mounted) return;
    _fillInUndoBaselines[build.id] = snapshotMockBuildForFillIn(build);
    _controller.replaceBuild(nextBuild);
    setState(() {});
  }

  /// Drawer Undo: exact pre-Apply restore + demote saved plan (dialog Undo).
  Future<void> _undoFillInFromDrawer(MockBuild build) async {
    final baseline = _fillInUndoBaselines.remove(build.id);
    if (baseline == null) return;
    // Always restore the draft first — plan demote can wait on store IO.
    _controller.replaceBuild(snapshotMockBuildForFillIn(baseline));
    setState(() {});

    final plan = _savedFillInPlans[build.id];
    if (plan == null || !plan.hasAppliedSubstitutes) {
      // Plan may still be loading after Apply; demote from disk if present.
      final root = widget.storageRoot;
      if (root == null) return;
      try {
        final store = FillInMissingListStore(root: root);
        final disk = await store.loadForBuild(build.id);
        if (!mounted || disk == null || !disk.hasAppliedSubstitutes) return;
        final restoredPlan = disk.copyWith(
          clearApplied: true,
          rows: _proposedRowsAfterDrawerUndo(disk),
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        );
        await store.saveBuildPlan(restoredPlan);
        if (!mounted) return;
        await _loadFillInPlans(root);
      } on FillInMissingListStoreException catch (e) {
        if (!mounted) return;
        _reportFillInStoreError(e.message);
      }
      return;
    }

    final restoredPlan = plan.copyWith(
      clearApplied: true,
      rows: _proposedRowsAfterDrawerUndo(plan),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );

    final root = widget.storageRoot;
    if (root != null) {
      try {
        await FillInMissingListStore(root: root).saveBuildPlan(restoredPlan);
        if (!mounted) return;
        _clearFillInStoreError();
        await _loadFillInPlans(root);
      } on FillInMissingListStoreException catch (e) {
        if (!mounted) return;
        _reportFillInStoreError(e.message);
        return;
      }
    } else {
      setState(() {
        _savedFillInPlans = {
          ..._savedFillInPlans,
          build.id: restoredPlan,
        };
      });
    }
  }
}

/// Demote filled rows / applied labels to proposed (mirrors dialog Undo).
List<FillInSavedSlotRow> _proposedRowsAfterDrawerUndo(
  FillInSavedBuildPlan plan,
) {
  final byWire = <String, FillInSavedSlotRow>{};
  for (final row in plan.rows) {
    final name = row.itemName.trim();
    final state = row.state == 'filled' ? 'proposed' : row.state;
    if (state != 'proposed' && state != 'held' && state != 'missing') {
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

List<String> artifactPerksFromBuild(MockBuild build) {
  return [
    for (final p in build.artifact.perks)
      if (p.trim().isNotEmpty && p.trim() != '—') p.trim(),
  ];
}

class _ApplyProgressPanel extends StatelessWidget {
  const _ApplyProgressPanel({
    required this.buildId,
    required this.progress,
  });

  final String buildId;
  final ApplyToCharacterProgress progress;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: Key('builds_mock_apply_progress_$buildId'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              progress.running
                  ? progress.applyingLine
                  : (progress.summary ?? ''),
              key: Key('builds_mock_apply_summary_$buildId'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final item in progress.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  key: Key('builds_mock_apply_item_${item.id}'),
                  children: [
                    _ApplyStateIcon(state: item.state),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.reason == null
                            ? item.label
                            : '${item.label} — ${item.reason}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ApplyStateIcon extends StatelessWidget {
  const _ApplyStateIcon({required this.state});

  final ApplyItemState state;

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case ApplyItemState.waiting:
        return Icon(
          Icons.circle_outlined,
          size: 16,
          key: const Key('apply_state_waiting'),
          color: Theme.of(context).disabledColor,
        );
      case ApplyItemState.applying:
        return const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      case ApplyItemState.done:
        return Icon(
          Icons.check_circle,
          size: 16,
          key: const Key('apply_state_done'),
          color: Theme.of(context).colorScheme.primary,
        );
      case ApplyItemState.failed:
        return Icon(
          Icons.cancel,
          size: 16,
          key: const Key('apply_state_failed'),
          color: Theme.of(context).colorScheme.error,
        );
    }
  }
}
