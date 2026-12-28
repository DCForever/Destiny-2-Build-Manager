import 'package:flutter/material.dart';

import '../../builds_mock/builds_mock_controller.dart';
import '../theme/new_ui_tokens.dart';
import 'new_ui_builds_filters.dart';
import 'new_ui_subclass_chip.dart';

const List<String> kNewUiSubclassFilterOrder = [
  'Solar',
  'Arc',
  'Void',
  'Stasis',
  'Strand',
  'Prismatic',
];

/// New-UI builds library rail: dense search, subclass chips, and filters.
///
/// The left build-list sidebar was removed — the browse grid is the only
/// build picker (Daniel Builds markup #6).
class NewUiBuildsRail extends StatelessWidget {
  const NewUiBuildsRail({
    super.key,
    required this.controller,
    required this.searchController,
    this.expandToParent = false,
  });

  final BuildsMockController controller;
  final TextEditingController searchController;

  /// When true (bottom sheet / drawer), fill parent width instead of the
  /// fixed filter-rail width used in the desktop dual-pane.
  final bool expandToParent;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final visible = controller.visibleBuildCount;
    final total = controller.totalBuildCount;
    final body = Column(
      key: const Key('new_ui_builds_rail'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            NewUiTokens.spaceMd,
            NewUiTokens.spaceMd,
            NewUiTokens.spaceMd,
            NewUiTokens.spaceXs,
          ),
          child: Row(
            children: [
              Text(
                'FILTERS',
                style: TextStyle(
                  color: tokens.muted,
                  fontSize: 10,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '$visible of $total',
                key: const Key('new_ui_builds_count'),
                style: TextStyle(
                  color: tokens.muted,
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: NewUiTokens.spaceMd),
          child: SizedBox(
            height: 32,
            child: Tooltip(
              message: 'Search name, ID, exotic, set, creator.',
              child: TextField(
                key: const Key('builds_mock_search'),
                controller: searchController,
                style: TextStyle(color: tokens.foreground, fontSize: 12),
                decoration: InputDecoration(
                  hintText: 'Search name, exotic, set, creator.',
                  hintStyle: TextStyle(color: tokens.muted, fontSize: 11),
                  isDense: true,
                  prefixIcon:
                      Icon(Icons.search, size: 16, color: tokens.muted),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  filled: true,
                  fillColor: tokens.panelRaised,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: NewUiTokens.spaceSm,
                    vertical: NewUiTokens.spaceXs,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2),
                    borderSide: BorderSide(color: tokens.hairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2),
                    borderSide: BorderSide(color: tokens.hairline),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2),
                    borderSide: BorderSide(color: tokens.signal),
                  ),
                ),
                onChanged: controller.setQuery,
              ),
            ),
          ),
        ),
        const SizedBox(height: NewUiTokens.spaceSm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: NewUiTokens.spaceMd),
          child: GridView.count(
            key: const Key('new_ui_subclass_filter_row'),
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: NewUiTokens.spaceXs,
            crossAxisSpacing: NewUiTokens.spaceXs,
            childAspectRatio: 3.4,
            children: [
              for (final label in kNewUiSubclassFilterOrder)
                NewUiSubclassFilterChip(
                  label: label,
                  selected: controller.filterSubclass == label,
                  onPressed: () {
                    if (controller.filterSubclass == label) {
                      controller.setFilterSubclass(null);
                    } else {
                      controller.setFilterSubclass(label);
                    }
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: NewUiTokens.spaceSm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: NewUiTokens.spaceMd),
          child: Column(
            children: [
              newUiFilterRow(
                left: newUiStringFilterDropdown(
                  key: const Key('builds_mock_filter_exotic_armor'),
                  label: 'Exotic armor',
                  value: controller.filterExoticArmor,
                  options: controller.exoticArmorOptions,
                  onChanged: controller.setFilterExoticArmor,
                  tokens: tokens,
                ),
                right: newUiStringFilterDropdown(
                  key: const Key('builds_mock_filter_exotic_weapon'),
                  label: 'Exotic weapon',
                  value: controller.filterExoticWeapon,
                  options: controller.exoticWeaponOptions,
                  onChanged: controller.setFilterExoticWeapon,
                  tokens: tokens,
                ),
              ),
              const SizedBox(height: NewUiTokens.spaceXs),
              newUiFilterRow(
                left: newUiSetFilterDropdown(
                  controller: controller,
                  tokens: tokens,
                ),
                right: newUiReadinessFilterDropdown(
                  controller: controller,
                  tokens: tokens,
                ),
              ),
            ],
          ),
        ),
        ],
      );

    // Parent sets width: workspace uses buildsRailWidth; sheet uses expandToParent
    // with a full-bleed parent (same Catalog pattern).
    return _BuildsRailViewport(
      expandToParent: expandToParent,
      child: body,
    );
  }
}

class _BuildsRailViewport extends StatelessWidget {
  const _BuildsRailViewport({
    required this.child,
    this.expandToParent = false,
  });

  final Widget child;
  final bool expandToParent;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Side rail: keep a min content width and scroll horizontally when the
        // parent is tighter than the filter controls. Sheet / expandToParent:
        // fill the parent so controls use the usable sheet width.
        final width = expandToParent
            ? constraints.maxWidth
            : (constraints.maxWidth < 240 ? 240.0 : constraints.maxWidth);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(child: child),
          ),
        );
      },
    );
  }
}
