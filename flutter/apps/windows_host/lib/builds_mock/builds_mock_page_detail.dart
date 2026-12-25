part of 'builds_mock_page.dart';

extension _BuildsMockDetail on _BuildsMockPageState {
  static const double _kGridTwoColBreakpoint = 900;

  Widget _buildBrowse(BuildContext context) {
    if (widget.newUiEnabled) {
      return _buildNewUiBrowse(context);
    }
    return _buildLegacyBrowse(context);
  }

  Widget _buildNewUiBrowse(BuildContext context) {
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
      bulkFillInAction: widget.bulkFillInEnabled
          ? _bulkFillInAction(context, newUiStyle: true)
          : null,
      cleanupBanner: _showAutoBackupCleanupBanner
          ? NewUiAutoBackupCleanupBanner(
              untouchedCount: _untouchedAutoBackupCount,
              onReview: _openAutoBackupCleanup,
              onNotNow: _dismissAutoBackupBanner,
            )
          : null,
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

  Widget _buildLegacyBrowse(BuildContext context) {
    final builds = _controller.visibleBuilds;
    final palette = FlapPalette.of(context);
    return Column(
      key: const Key('builds_mock_detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: _disabledOptimizeTabs(palette),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: SegmentedButton<BuildsMockCardLayout>(
            key: const Key('builds_mock_card_layout'),
            segments: const [
              ButtonSegment(
                value: BuildsMockCardLayout.grid,
                label: Text('Grid'),
                icon: Icon(Icons.grid_view_outlined, size: 16),
              ),
              ButtonSegment(
                value: BuildsMockCardLayout.list,
                label: Text('List'),
                icon: Icon(Icons.view_list_outlined, size: 16),
              ),
            ],
            selected: {_controller.cardLayout},
            onSelectionChanged: (s) => _controller.setCardLayout(s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Text(
            kBuildsShowReoptimizeTab
                ? 'Open a build for Armor pool (set coverage) and Optimize. '
                    'Re-optimize is not available yet.'
                : 'Open a build for Armor pool (set coverage) and Optimize.',
            key: const Key('builds_mock_optimize_tabs_hint'),
            style: neonMono(color: palette.muted, fontSize: 10),
          ),
        ),
        Expanded(child: _cardLayoutBody(context, builds)),
      ],
    );
  }

  Widget _disabledOptimizeTabs(FlapPalette palette) {
    return IgnorePointer(
      child: SegmentedButton<String>(
        key: const Key('builds_mock_optimize_tabs'),
        segments: [
          const ButtonSegment(value: 'detail', label: Text('Detail')),
          const ButtonSegment(
            value: 'pool',
            label: Text('Armor pool'),
            enabled: false,
          ),
          if (kBuildsShowReoptimizeTab)
            const ButtonSegment(
              value: 'reopt',
              label: Text('Re-optimize'),
              enabled: false,
            ),
        ],
        selected: const {'detail'},
        onSelectionChanged: (_) {},
        emptySelectionAllowed: false,
      ),
    );
  }

  Widget _cardLayoutBody(BuildContext context, List<MockBuild> builds) {
    switch (_controller.cardLayout) {
      case BuildsMockCardLayout.grid:
        return _buildGrid(builds);
      case BuildsMockCardLayout.list:
        return _buildList(builds);
    }
  }

  Widget _buildGrid(List<MockBuild> builds) {
    final dupes = _derivedNameDupes(builds);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth < _kGridTwoColBreakpoint ? 2 : 3;
        return GridView.builder(
          key: Key('builds_mock_card_grid_$cols'),
          padding: const EdgeInsets.all(kPanelPadSm),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: kPanelPadSm,
            crossAxisSpacing: kPanelPadSm,
            mainAxisExtent: 420,
          ),
          itemCount: builds.length,
          itemBuilder: (context, i) {
            final build = builds[i];
            return _browseCardFor(
              build,
              density: BuildsMockCardDensity.tile,
              duplicateIndex: dupes[build.id] ?? 1,
            );
          },
        );
      },
    );
  }

  Widget _buildList(List<MockBuild> builds) {
    final dupes = _derivedNameDupes(builds);
    return ListView.builder(
      key: const Key('builds_mock_card_list'),
      padding: const EdgeInsets.all(kPanelPadSm),
      itemCount: builds.length,
      itemBuilder: (context, i) {
        final build = builds[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _browseCardFor(
            build,
            density: BuildsMockCardDensity.list,
            duplicateIndex: dupes[build.id] ?? 1,
          ),
        );
      },
    );
  }

  Widget _browseCardFor(
    MockBuild build, {
    required BuildsMockCardDensity density,
    required int duplicateIndex,
  }) {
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
    final derived = deriveBuildsMockName(
      build: withStats,
      loadout: loadout,
      duplicateIndexWithinClass: duplicateIndex,
    );
    final icons = _segmentIcons(build: withStats, loadout: loadout);
    return BuildsMockLoadoutCard(
      loadout: withStats,
      derivedName: derived,
      selected: build.id == _controller.selectedId,
      density: density,
      priorities: _controller.statPrioritiesFor(build),
      fillInPlan: plan,
      superIconPath: icons.superIconPath,
      exoticArmorIconPath: icons.exoticArmorIconPath,
      exoticWeaponIconPath: icons.exoticWeaponIconPath,
      setBonusIconByLowerName: _setIconByLowerName,
      armorItemsForProposedSets: _optimize.armorItems,
      setBonusKeyByItemHash: _optimize.setBonusKeyByItemHash,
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
