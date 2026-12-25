import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import '../../builds_mock/builds_mock_models.dart';
import '../theme/new_ui_tokens.dart';

/// Compact Sort dropdown for the New UI Builds browse toolbar.
class NewUiBuildsSortDropdown extends StatelessWidget {
  const NewUiBuildsSortDropdown({
    super.key,
    required this.sort,
    required this.onChanged,
  });

  final BuildsMockSort sort;
  final ValueChanged<BuildsMockSort?> onChanged;

  static String labelFor(BuildsMockSort value) {
    switch (value) {
      case BuildsMockSort.defaultOrder:
        return 'Default';
      case BuildsMockSort.nameAsc:
        return 'Name A–Z';
      case BuildsMockSort.nameDesc:
        return 'Name Z–A';
      case BuildsMockSort.subclass:
        return 'Subclass';
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Semantics(
      label: 'Sort builds',
      child: SizedBox(
        width: 128,
        height: 32,
        child: DropdownButtonFormField<BuildsMockSort>(
          key: const Key('new_ui_builds_sort'),
          // ignore: deprecated_member_use
          value: sort,
          isExpanded: true,
          isDense: true,
          dropdownColor: tokens.panelRaised,
          // Pin Inter via neonBody — a bare TextStyle(color/size) becomes
          // DefaultTextStyle inside DropdownButton and drops ThemeData.fontFamily
          // (Ahem under flutter_test; platform default in release).
          style: neonBody(color: tokens.foreground, fontSize: 11),
          decoration: InputDecoration(
            labelText: 'Sort',
            labelStyle: neonBody(color: tokens.muted, fontSize: 10),
            isDense: true,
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
          ),
          items: [
            for (final option in BuildsMockSort.values)
              DropdownMenuItem(
                value: option,
                child: Text(
                  labelFor(option),
                  style: neonBody(color: tokens.foreground, fontSize: 11),
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// Grid / List segmented control for New UI Builds browse.
class NewUiBuildsLayoutSeg extends StatelessWidget {
  const NewUiBuildsLayoutSeg({
    super.key,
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
