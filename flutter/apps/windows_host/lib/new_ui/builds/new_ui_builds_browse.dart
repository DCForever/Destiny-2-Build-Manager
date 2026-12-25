import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:flutter/material.dart';

import '../../builds_mock/builds_mock_derived_name.dart';
import '../../builds_mock/builds_mock_models.dart';
import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_empty_state.dart';
import 'new_ui_build_card.dart';

/// New-UI builds browse pane: compact toolbar + full-width card grid.
class NewUiBuildsBrowse extends StatelessWidget {
  const NewUiBuildsBrowse({
    super.key,
    required this.builds,
    required this.cardLayout,
    required this.onCardLayoutChanged,
    required this.cardBuilder,
    this.bulkFillInAction,
    this.recentApplies,
    this.cleanupBanner,
    this.gridScrollController,
    this.onClearFilters,
  });

  final List<MockBuild> builds;
  final BuildsMockCardLayout cardLayout;
  final ValueChanged<BuildsMockCardLayout> onCardLayoutChanged;
  final Widget Function(MockBuild build, {required bool compact}) cardBuilder;
  final Widget? bulkFillInAction;

  /// Optional "Recent applies" panel (New UI Apply log).
  final Widget? recentApplies;

  /// Optional weekly auto-backup cleanup banner.
  final Widget? cleanupBanner;

  /// Preserves grid/list scroll when returning from build detail.
  final ScrollController? gridScrollController;

  /// Clears search + facet filters when the browse list is empty.
  final VoidCallback? onClearFilters;

  static const double _kGridTwoColBreakpoint = 900;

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
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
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
                ),
              ),
              _LayoutSeg(
                layout: cardLayout,
                onChanged: onCardLayoutChanged,
              ),
              if (bulkFillInAction != null) ...[
                const SizedBox(width: NewUiTokens.spaceSm),
                bulkFillInAction!,
              ],
            ],
          ),
        ),
        if (cleanupBanner != null) cleanupBanner!,
        if (recentApplies != null) recentApplies!,
        const SizedBox(height: NewUiTokens.spaceSm),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (builds.isEmpty) {
      return NewUiEmptyState.buildsNoMatch(onClearFilters: onClearFilters);
    }
    switch (cardLayout) {
      case BuildsMockCardLayout.grid:
        return LayoutBuilder(
          builder: (context, constraints) {
            final cols =
                constraints.maxWidth < _kGridTwoColBreakpoint ? 2 : 3;
            return GridView.builder(
              key: Key('new_ui_builds_grid_$cols'),
              controller: gridScrollController,
              padding: const EdgeInsets.all(NewUiTokens.spaceMd),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: NewUiTokens.spaceMd,
                crossAxisSpacing: NewUiTokens.spaceMd,
                mainAxisExtent: NewUiTokens.cardGridExtent,
              ),
              itemCount: builds.length,
              itemBuilder: (context, i) {
                return cardBuilder(builds[i], compact: false);
              },
            );
          },
        );
      case BuildsMockCardLayout.list:
        return ListView.builder(
          key: const Key('new_ui_builds_list'),
          controller: gridScrollController,
          padding: const EdgeInsets.all(NewUiTokens.spaceMd),
          itemCount: builds.length,
          itemBuilder: (context, i) {
            return Padding(
              padding: const EdgeInsets.only(bottom: NewUiTokens.spaceMd),
              child: SizedBox(
                height: NewUiTokens.cardGridExtent - 28,
                child: cardBuilder(builds[i], compact: true),
              ),
            );
          },
        );
    }
  }
}

class _LayoutSeg extends StatelessWidget {
  const _LayoutSeg({
    required this.layout,
    required this.onChanged,
  });

  final BuildsMockCardLayout layout;
  final ValueChanged<BuildsMockCardLayout> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Semantics(
      label: 'Build card layout',
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: tokens.hairlineStrong),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Row(
          key: const Key('new_ui_card_layout'),
          mainAxisSize: MainAxisSize.min,
          children: [
            _SegBtn(
              label: 'Grid',
              icon: Icons.grid_view_outlined,
              selected: layout == BuildsMockCardLayout.grid,
              onPressed: () => onChanged(BuildsMockCardLayout.grid),
            ),
            ColoredBox(
              color: tokens.hairlineStrong,
              child: const SizedBox(width: 1, height: 28),
            ),
            _SegBtn(
              label: 'List',
              icon: Icons.view_list_outlined,
              selected: layout == BuildsMockCardLayout.list,
              onPressed: () => onChanged(BuildsMockCardLayout.list),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegBtn extends StatelessWidget {
  const _SegBtn({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Material(
      color: selected ? tokens.panelRaised : Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: 28,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: NewUiTokens.spaceMd),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: selected ? tokens.foreground : tokens.muted,
                ),
                const SizedBox(width: NewUiTokens.spaceXs),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? tokens.foreground : tokens.muted,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
