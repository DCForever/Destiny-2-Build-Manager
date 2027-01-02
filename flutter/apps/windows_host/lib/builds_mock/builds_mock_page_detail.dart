part of 'builds_mock_page.dart';

extension _BuildsMockDetail on _BuildsMockPageState {
  Widget _buildBrowse(BuildContext context) {
    final builds = _controller.visibleBuilds;
    final existingIds = {for (final b in builds) b.id};
    // Panel needs StorageRoot (production always has it). Goldens that omit
    // storageRoot keep the pre-apply-log layout byte-identical.
    final showApplyLog = widget.storageRoot != null;
    return NewUiBuildsBrowse(
      builds: builds,
      cardLayout: _controller.cardLayout,
      onCardLayoutChanged: _controller.setCardLayout,
      gridScrollController: _buildsGridScroll,
      onClearFilters: builds.isEmpty ? _clearBuildsBrowseFilters : null,
      bulkOptimizeAction: _bulkOptimizeAction(context),
      bulkFillInAction: widget.bulkFillInEnabled
          ? _bulkFillInAction(context)
          : null,
      cleanupBanner: _browseBanner(context),
      recentApplies: showApplyLog
          ? NewUiRecentAppliesPanel(
              entries: _applyLogEntries,
              loadError: _applyLogLoadError,
              onOpenBuild: (buildId) {
                if (!existingIds.contains(buildId)) return;
                _controller.openBuildDetail(buildId);
              },
            )
          : null,
      cardBuilder: (build, {required bool compact}) {
        return _newUiBrowseCardFor(build, compact: compact);
      },
    );
  }

  Widget? _browseBanner(BuildContext context) {
    final optimizeErr = _optimizeStoreError;
    final fillInErr = _fillInStoreError;
    final children = <Widget>[
      if (optimizeErr != null && optimizeErr.isNotEmpty)
        _storeErrorBanner(
          context,
          key: const Key('builds_mock_optimize_store_error'),
          label: 'Optimize overlay store error: $optimizeErr',
        ),
      if (fillInErr != null && fillInErr.isNotEmpty)
        _storeErrorBanner(
          context,
          key: const Key('builds_mock_fill_in_store_error'),
          label: 'Fill In store error: $fillInErr',
        ),
      if (_showAutoBackupCleanupBanner)
        NewUiAutoBackupCleanupBanner(
          untouchedCount: _untouchedAutoBackupCount,
          onReview: _openAutoBackupCleanup,
          onNotNow: _dismissAutoBackupBanner,
        ),
    ];
    if (children.isEmpty) return null;
    if (children.length == 1) return children.single;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _storeErrorBanner(
    BuildContext context, {
    required Key key,
    required String label,
  }) {
    final tokens = NewUiTokens.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    return Material(
      key: key,
      color: tokens.panelRaised,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: errorColor.withValues(alpha: 0.45)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: NewUiTokens.spaceMd,
            vertical: NewUiTokens.spaceSm,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: errorColor,
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
        ),
      ),
    );
  }

  void _clearBuildsBrowseFilters() {
    // Stay inside New UI boundary allowlist: use existing setters only
    // (do not add helpers on builds_mock_controller.dart).
    _search.clear();
    _controller.setQuery('');
    _controller.setFilterExoticArmor(null);
    _controller.setFilterExoticWeapon(null);
    _controller.setFilterSubclass(null);
    _controller.setFilterSetId(null);
    _controller.setFilterReadiness(null);
  }

  Widget _newUiBrowseCardFor(MockBuild build, {required bool compact}) {
    final loadout = _controller.dimLoadoutFor(build);
    final enriched = _enrichBuild(build, loadout);
    final plan = _savedFillInPlans[build.id];
    final statsResolution = resolveBuildsMockStats(
      build: enriched,
      armorItems: _optimize.armorItems,
      fillInPlan: plan,
    );
    final withStats = statsResolution.isAvailable
        ? enriched.copyWith(stats: statsResolution.stats)
        : enriched;
    final dupes = _derivedNameDupes(_controller.visibleBuilds);
    final derived = deriveBuildsMockName(
      build: withStats,
      loadout: loadout,
      duplicateIndexWithinClass: dupes[build.id] ?? 1,
    );
    final icons = _segmentIcons(build: withStats, loadout: loadout);
    return buildNewUiBrowseCard(
      loadout: withStats,
      derivedName: derived,
      selected: build.id == _controller.selectedId,
      compact: compact,
      fillInPlan: plan,
      exoticArmorIconPath: icons.exoticArmorIconPath,
      exoticWeaponIconPath: icons.exoticWeaponIconPath,
      armorItemsForProposedSets: _optimize.armorItems,
      setBonusKeyByItemHash: _optimize.setBonusKeyByItemHash,
      readinessRows: _controller.readiness,
      onSelect: () => _controller.openBuildDetail(build.id),
    );
  }

  Map<String, int> _derivedNameDupes(List<MockBuild> builds) {
    return _derivedNameDupeCache.indicesFor(
      visibleBuildsEpoch: _controller.visibleBuildsEpoch,
      dimLoadoutsEpoch: _controller.dimLoadoutsEpoch,
      catalogSlotCount: _catalogSlotByHash.length,
      manifestBucketCount: _manifestBucketByHash.length,
      builds: builds,
      enrich: _enrichBuild,
      loadoutFor: _controller.dimLoadoutFor,
    );
  }
}
