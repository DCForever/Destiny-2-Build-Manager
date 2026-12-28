import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:flutter/material.dart';

import '../../builds_mock/builds_mock_derived_name.dart';
import '../../builds_mock/builds_mock_logic.dart';
import '../../builds_mock/builds_mock_models.dart';
import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_empty_state.dart';
import 'new_ui_build_card.dart';
import 'new_ui_builds_browse_toolbar.dart';

/// New-UI builds browse pane: compact toolbar + full-width card grid.
///
/// Sort is in-memory only (no persistence). Default keeps filter order.
class NewUiBuildsBrowse extends StatefulWidget {
  const NewUiBuildsBrowse({
    super.key,
    required this.builds,
    required this.cardLayout,
    required this.onCardLayoutChanged,
    required this.cardBuilder,
    this.bulkFillInAction,
    this.bulkOptimizeAction,
    this.recentApplies,
    this.cleanupBanner,
    this.gridScrollController,
    this.onClearFilters,
    this.initialSort = BuildsMockSort.defaultOrder,
  });

  final List<MockBuild> builds;
  final BuildsMockCardLayout cardLayout;
  final ValueChanged<BuildsMockCardLayout> onCardLayoutChanged;
  final Widget Function(MockBuild build, {required bool compact}) cardBuilder;
  final Widget? bulkFillInAction;

  /// Always-on Bulk Optimize entry (BUG-023). Key `builds_mock_bulk_optimize`.
  final Widget? bulkOptimizeAction;

  /// Optional "Recent applies" panel (New UI Apply log).
  final Widget? recentApplies;

  /// Optional weekly auto-backup cleanup banner.
  final Widget? cleanupBanner;

  /// Preserves grid/list scroll when returning from build detail.
  final ScrollController? gridScrollController;

  /// Clears search + facet filters when the browse list is empty.
  final VoidCallback? onClearFilters;

  /// Starting sort (tests); production leaves [BuildsMockSort.defaultOrder].
  final BuildsMockSort initialSort;

  /// Minimum card width before dropping to a single column (padding excluded).
  ///
  /// Dual-pane ~500px browse (860 shell) still fits 2 columns; phone-width
  /// browse (~330 after shell) collapses to 1 (BUG-20261228-009). The legacy
  /// 900px breakpoint still decides 2 vs 3 when two columns fit.
  static const double minGridCardWidth = 200;

  /// Pre-412 desktop breakpoint: below this (when 2 cols fit) use 2, else 3.
  static const double gridThreeColBreakpoint = 900;

  /// Column count for the browse grid.
  ///
  /// - 1 when two [minGridCardWidth] cards cannot fit (412 phone).
  /// - Else 2 below [gridThreeColBreakpoint], 3 at/above it (860/1280 unchanged).
  static int gridColumnCountForWidth(double maxWidth) {
    final inner = maxWidth - NewUiTokens.spaceMd * 2;
    final gap = NewUiTokens.spaceMd;
    final canTwo = inner >= minGridCardWidth * 2 + gap;
    if (!canTwo) return 1;
    if (maxWidth < gridThreeColBreakpoint) return 2;
    return 3;
  }

  @override
  State<NewUiBuildsBrowse> createState() => _NewUiBuildsBrowseState();
}

class _NewUiBuildsBrowseState extends State<NewUiBuildsBrowse> {
  late BuildsMockSort _sort;

  @override
  void initState() {
    super.initState();
    _sort = widget.initialSort;
  }

  @override
  void didUpdateWidget(covariant NewUiBuildsBrowse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSort != widget.initialSort &&
        widget.initialSort != _sort) {
      _sort = widget.initialSort;
    }
  }

  List<MockBuild> get _orderedBuilds => sortMockBuilds(
        builds: widget.builds,
        sort: _sort,
      );

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Column(
      key: const Key('new_ui_builds_browse'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            NewUiTokens.spaceMd,
            NewUiTokens.spaceMd,
            NewUiTokens.spaceMd,
            0,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final title = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Builds',
                    style: TextStyle(
                      color: tokens.foreground,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Open a build to see its armor pool and run Optimize or Fill In.',
                    style: TextStyle(
                      color: tokens.muted,
                      fontSize: 11,
                      height: 1.25,
                    ),
                  ),
                ],
              );
              final actions = <Widget>[
                NewUiBuildsSortDropdown(
                  sort: _sort,
                  onChanged: (next) {
                    if (next == null || next == _sort) return;
                    setState(() => _sort = next);
                  },
                ),
                NewUiBuildsLayoutSeg(
                  layout: widget.cardLayout,
                  onChanged: widget.onCardLayoutChanged,
                ),
                if (widget.bulkOptimizeAction != null)
                  widget.bulkOptimizeAction!,
                if (widget.bulkFillInAction != null) widget.bulkFillInAction!,
              ];
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    const SizedBox(height: NewUiTokens.spaceSm),
                    Wrap(
                      spacing: NewUiTokens.spaceSm,
                      runSpacing: NewUiTokens.spaceXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: actions,
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: title),
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: NewUiTokens.spaceSm),
                    actions[i],
                  ],
                ],
              );
            },
          ),
        ),
        if (widget.cleanupBanner != null) widget.cleanupBanner!,
        if (widget.recentApplies != null) widget.recentApplies!,
        const SizedBox(height: NewUiTokens.spaceSm),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    final builds = _orderedBuilds;
    if (builds.isEmpty) {
      return NewUiEmptyState.buildsNoMatch(
        onClearFilters: widget.onClearFilters,
      );
    }
    switch (widget.cardLayout) {
      case BuildsMockCardLayout.grid:
        return LayoutBuilder(
          builder: (context, constraints) {
            final cols =
                NewUiBuildsBrowse.gridColumnCountForWidth(constraints.maxWidth);
            // Grow with text scaler so focus chips / footer stay visible
            // (FEAT-20261224-043). Design extent = NewUiTokens.cardGridExtent.
            final extent = NewUiTokens.scaledCardGridExtent(context);
            return GridView.builder(
              key: Key('new_ui_builds_grid_$cols'),
              controller: widget.gridScrollController,
              padding: const EdgeInsets.all(NewUiTokens.spaceMd),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: NewUiTokens.spaceMd,
                crossAxisSpacing: NewUiTokens.spaceMd,
                mainAxisExtent: extent,
              ),
              itemCount: builds.length,
              itemBuilder: (context, i) {
                return widget.cardBuilder(builds[i], compact: false);
              },
            );
          },
        );
      case BuildsMockCardLayout.list:
        return LayoutBuilder(
          builder: (context, _) {
            final scale = MediaQuery.textScalerOf(context).scale(1.0);
            final listExtent =
                (NewUiTokens.cardGridExtent - 28) * scale;
            return ListView.builder(
              key: const Key('new_ui_builds_list'),
              controller: widget.gridScrollController,
              padding: const EdgeInsets.all(NewUiTokens.spaceMd),
              itemCount: builds.length,
              itemBuilder: (context, i) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: NewUiTokens.spaceMd),
                  child: SizedBox(
                    height: listExtent,
                    child: widget.cardBuilder(builds[i], compact: true),
                  ),
                );
              },
            );
          },
        );
    }
  }
}

/// Helper used by the page entry point to build a [NewUiBuildCard].
NewUiBuildCard buildNewUiBrowseCard({
  required MockBuild loadout,
  required BuildsMockDerivedName derivedName,
  required bool selected,
  required bool compact,
  required VoidCallback onSelect,
  FillInSavedBuildPlan? fillInPlan,
  String? exoticArmorIconPath,
  String? exoticWeaponIconPath,
  List<FillInInventoryItem> armorItemsForProposedSets = const [],
  Map<int, String> setBonusKeyByItemHash = const {},
  List<MockSetReadiness> readinessRows = const [],
}) {
  return NewUiBuildCard(
    loadout: loadout,
    derivedName: derivedName,
    selected: selected,
    compact: compact,
    onSelect: onSelect,
    fillInPlan: fillInPlan,
    exoticArmorIconPath: exoticArmorIconPath,
    exoticWeaponIconPath: exoticWeaponIconPath,
    armorItemsForProposedSets: armorItemsForProposedSets,
    setBonusKeyByItemHash: setBonusKeyByItemHash,
    readinessRows: readinessRows,
  );
}
