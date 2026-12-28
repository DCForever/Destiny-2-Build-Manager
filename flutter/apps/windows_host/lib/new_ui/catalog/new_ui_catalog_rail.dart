import 'package:flutter/material.dart';

import '../theme/new_ui_button_style.dart';
import '../theme/new_ui_tokens.dart';
import 'new_ui_catalog_models.dart';

/// Saved filter collections left rail (DBD-41). Filters only — never inventory.
class NewUiCatalogRail extends StatelessWidget {
  const NewUiCatalogRail({
    super.key,
    required this.collections,
    required this.activeId,
    required this.onApply,
    required this.onSave,
    this.expandToParent = false,
  });

  final List<NewUiCatalogCollectionRow> collections;
  final String? activeId;
  final ValueChanged<String> onApply;
  final VoidCallback onSave;

  /// When true (bottom sheet / drawer), fill parent width instead of the
  /// fixed filter-rail width used in the desktop dual-pane.
  final bool expandToParent;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final body = Column(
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
              Expanded(
                child: Text(
                  'SAVED FILTER COLLECTIONS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 10,
                    letterSpacing: 1.0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: NewUiTokens.spaceXs),
              Text(
                '${collections.length}',
                key: const Key('new_ui_catalog_rail_count'),
                style: newUiMonoStyle(
                  context,
                  color: tokens.muted,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            NewUiTokens.spaceMd,
            0,
            NewUiTokens.spaceMd,
            NewUiTokens.spaceSm,
          ),
          child: Text(
            'A collection stores filters, not items. Applying one never '
            'changes your inventory.',
            style: TextStyle(
              color: tokens.muted,
              fontSize: 11,
              height: 1.25,
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(
              horizontal: NewUiTokens.spaceSm,
            ),
            itemCount: collections.length,
            itemBuilder: (context, index) {
              final c = collections[index];
              final selected = c.id == activeId;
              return Padding(
                padding: const EdgeInsets.only(bottom: NewUiTokens.spaceXs),
                child: Material(
                  color: selected ? tokens.signalDim : Colors.transparent,
                  child: InkWell(
                    key: Key('new_ui_catalog_collection_${c.id}'),
                    onTap: () => onApply(c.id),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color:
                                selected ? tokens.signal : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          NewUiTokens.spaceSm,
                          NewUiTokens.spaceSm,
                          NewUiTokens.spaceSm,
                          NewUiTokens.spaceSm,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tokens.foreground,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    c.summary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tokens.muted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: NewUiTokens.spaceXs),
                            Text(
                              '${c.matchCount}',
                              style: newUiMonoStyle(
                                context,
                                color: tokens.muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(NewUiTokens.spaceMd),
          child: OutlinedButton(
            key: const Key('new_ui_catalog_save_filters'),
            onPressed: onSave,
            style: newUiOutlinedButtonStyle(
              context,
              foreground: tokens.foreground,
              border: tokens.hairlineStrong,
            ).copyWith(
              padding: WidgetStateProperty.all(
                const EdgeInsets.symmetric(vertical: NewUiTokens.spaceSm),
              ),
            ),
            child: Text(
              '+ Save current filters',
              style: newUiButtonLabelStyle(
                context,
                color: tokens.foreground,
              ),
            ),
          ),
        ),
      ],
    );

    return ColoredBox(
      key: const Key('new_ui_catalog_rail'),
      color: tokens.panel,
      child: expandToParent
          ? body
          : SizedBox(
              width: NewUiTokens.buildsRailWidth,
              child: body,
            ),
    );
  }
}
