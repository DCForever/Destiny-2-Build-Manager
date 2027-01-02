import 'package:flutter/material.dart';

import '../theme/new_ui_button_style.dart';
import '../theme/new_ui_tokens.dart';

/// Full-bleed dual-pane for new-UI Builds — no page-frame max-width / soft zones.
///
/// Legacy [LibraryWorkspace] centers a capped frame and pads soft Neon zones;
/// that left empty bands beside the card grid vs the mockup.
///
/// Below [NewUiTokens.drawerReplaceWidth] the filter side rail collapses to a
/// bottom sheet (same breakpoint as Catalog / Fill In drawer replace).
class NewUiBuildsWorkspace extends StatelessWidget {
  const NewUiBuildsWorkspace({
    super.key,
    required this.railBuilder,
    required this.detail,
    this.railListenable,
  });

  /// Builds the filter rail. [expandToParent] is true in the narrow sheet.
  final Widget Function({required bool expandToParent}) railBuilder;
  final Widget detail;

  /// Optional controller listened to inside the narrow Filters bottom sheet so
  /// interactions repaint the modal route immediately.
  final Listenable? railListenable;

  Future<void> _openFiltersSheet(BuildContext context) async {
    final tokens = NewUiTokens.of(context);
    final listenable = railListenable;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.panel,
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.72;
        final child = listenable == null
            ? railBuilder(expandToParent: true)
            : ListenableBuilder(
                listenable: listenable,
                builder: (_, __) => railBuilder(expandToParent: true),
              );
        return SizedBox(
          key: const Key('new_ui_builds_filters_sheet'),
          height: height,
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideRail =
            constraints.maxWidth >= NewUiTokens.drawerReplaceWidth;
        if (!sideRail) {
          return ColoredBox(
            key: const Key('new_ui_builds_workspace'),
            color: tokens.panel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    NewUiTokens.spaceMd,
                    NewUiTokens.spaceMd,
                    NewUiTokens.spaceMd,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      key: const Key('new_ui_builds_filters_open'),
                      onPressed: () => _openFiltersSheet(context),
                      style: newUiOutlinedButtonStyle(
                        context,
                        foreground: tokens.foreground,
                        border: tokens.hairlineStrong,
                      ).copyWith(
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(
                            horizontal: NewUiTokens.spaceMd,
                            vertical: NewUiTokens.spaceXs,
                          ),
                        ),
                      ),
                      child: Text(
                        'Filters',
                        style: newUiButtonLabelStyle(
                          context,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(child: detail),
              ],
            ),
          );
        }

        return Row(
          key: const Key('new_ui_builds_workspace'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: NewUiTokens.buildsRailWidth,
              child: ColoredBox(
                color: tokens.panel,
                child: railBuilder(expandToParent: false),
              ),
            ),
            ColoredBox(
              color: tokens.hairlineStrong,
              child: const SizedBox(width: 1, height: double.infinity),
            ),
            Expanded(
              child: ColoredBox(color: tokens.panel, child: detail),
            ),
          ],
        );
      },
    );
  }
}
