import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:flutter/material.dart';

import '../theme/new_ui_button_style.dart';
import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_empty_state.dart';
import 'new_ui_catalog_chips.dart';
import 'new_ui_catalog_models.dart';
import 'new_ui_catalog_table.dart';

/// Catalog title, optional sheet trigger, search, chips, and table/empty body.
class NewUiCatalogMainColumn extends StatelessWidget {
  const NewUiCatalogMainColumn({
    super.key,
    required this.tokens,
    required this.labels,
    required this.facet,
    required this.onCycle,
    required this.filtered,
    required this.sheetTrigger,
    required this.onOpenCollections,
    required this.queryController,
    required this.onQueryChanged,
    required this.actionMessage,
    required this.loading,
    required this.error,
    required this.onReload,
    required this.onOpenSettings,
    required this.emptyBody,
    required this.totalCount,
  });

  final NewUiTokens tokens;
  final List<String> labels;
  final FacetFilter facet;
  final ValueChanged<String> onCycle;
  final List<NewUiCatalogOwnedRow> filtered;
  final bool sheetTrigger;
  final VoidCallback onOpenCollections;
  final TextEditingController queryController;
  final ValueChanged<String> onQueryChanged;
  final String? actionMessage;
  final bool loading;
  final String? error;
  final VoidCallback? onReload;
  final VoidCallback? onOpenSettings;
  final Widget? emptyBody;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NewUiTokens.spaceLg,
        NewUiTokens.spaceLg,
        NewUiTokens.spaceLg,
        NewUiTokens.spaceMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Catalog',
            style: TextStyle(
              color: tokens.foreground,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          const SizedBox(height: NewUiTokens.spaceXs),
          Text(
            'Owned armor, joined to the entity manifest. Aggregates only.',
            style: TextStyle(color: tokens.muted, fontSize: 12.5),
          ),
          if (sheetTrigger) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const Key('new_ui_catalog_collections_open'),
                onPressed: onOpenCollections,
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
                  'Saved filters',
                  style: newUiButtonLabelStyle(
                    context,
                    color: tokens.foreground,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: NewUiTokens.spaceMd),
          SizedBox(
            height: 32,
            child: TextField(
              key: const Key('catalog_query'),
              controller: queryController,
              onChanged: onQueryChanged,
              style: TextStyle(
                color: tokens.foreground,
                fontSize: 12.5,
              ),
              decoration: InputDecoration(
                hintText: 'Find in Catalog',
                hintStyle: TextStyle(color: tokens.muted, fontSize: 12),
                isDense: true,
                filled: true,
                fillColor: tokens.panelRaised,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: NewUiTokens.spaceMd,
                  vertical: NewUiTokens.spaceXs,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2),
                  borderSide: BorderSide(color: tokens.hairlineStrong),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2),
                  borderSide: BorderSide(color: tokens.hairlineStrong),
                ),
              ),
            ),
          ),
          const SizedBox(height: NewUiTokens.spaceMd),
          NewUiCatalogChips(
            labels: labels,
            facet: facet,
            onCycle: onCycle,
            visibleCount: filtered.length,
            totalCount: totalCount,
          ),
          if (actionMessage != null && actionMessage!.isNotEmpty) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Text(
              actionMessage!,
              key: const Key('new_ui_catalog_action_message'),
              style: TextStyle(color: tokens.signal, fontSize: 12),
            ),
          ],
          const SizedBox(height: NewUiTokens.spaceMd),
          Expanded(
            child: loading
                ? Center(
                    child: CircularProgressIndicator(color: tokens.signal),
                  )
                : error != null
                    ? NewUiEmptyState.catalogLoadError(
                        onReload: onReload,
                        onOpenSettings: onOpenSettings,
                      )
                    : emptyBody ?? NewUiCatalogTable(rows: filtered),
          ),
        ],
      ),
    );
  }
}
