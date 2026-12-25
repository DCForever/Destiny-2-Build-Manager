import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import '../theme/new_ui_tokens.dart';

/// New-UI shell: restyled left rail only. [child] is the existing page stack
/// (Catalog / Sets / Builds / Settings) until later PRs replace page bodies.
class NewUiShell extends StatelessWidget {
  const NewUiShell({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.child,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget child;

  static const List<String> navLabels = [
    'Catalog',
    'Sets',
    'Builds',
    'Settings',
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        navigationRailTheme: NavigationRailThemeData(
          backgroundColor: tokens.panel,
          indicatorColor: tokens.signalDim,
          selectedIconTheme: IconThemeData(color: tokens.signal),
          unselectedIconTheme: IconThemeData(color: tokens.muted),
          // Pin Inter via neonBody — bare TextStyle(color/size) leaves
          // fontFamily null on NavigationRail's DefaultTextStyle (tofu /
          // Ahem wrap at railWidth 80 under flutter_tester).
          selectedLabelTextStyle: neonBody(
            color: tokens.signal,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelTextStyle: neonBody(
            color: tokens.muted,
            fontSize: 12,
          ),
        ),
        dividerColor: tokens.hairline,
      ),
      child: Row(
        children: [
          ColoredBox(
            color: tokens.panel,
            child: SizedBox(
              key: const Key('new_ui_nav_rail'),
              width: NewUiTokens.railWidth,
              child: NavigationRail(
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                labelType: NavigationRailLabelType.all,
                minWidth: NewUiTokens.railWidth,
                backgroundColor: Colors.transparent,
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.inventory_2_outlined),
                    selectedIcon: Icon(Icons.inventory_2),
                    label: Text('Catalog'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.dashboard_customize_outlined),
                    selectedIcon: Icon(Icons.dashboard_customize),
                    label: Text('Sets'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.construction_outlined),
                    selectedIcon: Icon(Icons.construction),
                    label: Text('Builds'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: Text('Settings'),
                  ),
                ],
              ),
            ),
          ),
          ColoredBox(
            color: tokens.hairlineStrong,
            child: const SizedBox(width: 1, height: double.infinity),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
