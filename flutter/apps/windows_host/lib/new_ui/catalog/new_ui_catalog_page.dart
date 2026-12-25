import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart'
    hide FacetFilter,
        FacetChipState,
        emptyFacet,
        cycleFacetValue,
        facetChipState,
        isFacetEmpty;
import 'package:flutter/material.dart';

import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_empty_state.dart';
import 'new_ui_catalog_chips.dart';
import 'new_ui_catalog_models.dart';
import 'new_ui_catalog_rail.dart';
import 'new_ui_catalog_table.dart';

/// New-UI Catalog board: optional collections rail + set chips + owned table.
///
/// When [setFacet] is null, chips keep local include/exclude state (goldens /
/// unit tests). Host Catalog passes set + client facets so collections and
/// chips share one filter path.
class NewUiCatalogPage extends StatefulWidget {
  const NewUiCatalogPage({
    super.key,
    required this.rows,
    required this.collections,
    required this.savedFilterCollectionsEnabled,
    required this.queryController,
    required this.onQueryChanged,
    this.setFacet,
    this.onSetFacetChanged,
    this.slots = const FacetFilter(),
    this.elements = const FacetFilter(),
    this.classNames = const FacetFilter(),
    this.synergies = const FacetFilter(),
    this.exotic,
    this.activeCollectionId,
    this.onApplyCollection,
    this.onSaveFilters,
    this.loading = false,
    this.error,
    this.actionMessage,
    this.emptyKind = CatalogEmptyKind.generic,
    this.emptyMessage = 'Nothing to show in Catalog.',
    this.onClearFilters,
    this.onReload,
    this.onSync,
    this.onOpenSettings,
  });

  final List<NewUiCatalogOwnedRow> rows;
  final List<NewUiCatalogCollectionRow> collections;
  final bool savedFilterCollectionsEnabled;
  final TextEditingController queryController;
  final ValueChanged<String> onQueryChanged;
  final FacetFilter? setFacet;
  final ValueChanged<FacetFilter>? onSetFacetChanged;
  final FacetFilter slots;
  final FacetFilter elements;
  final FacetFilter classNames;
  final FacetFilter synergies;
  final bool? exotic;
  final String? activeCollectionId;
  final ValueChanged<String>? onApplyCollection;
  final VoidCallback? onSaveFilters;
  final bool loading;
  final String? error;

  /// Host Catalog action toast (sign-in / save / apply errors).
  final String? actionMessage;

  /// Empty reason when [rows] (or the filtered view) is empty.
  final CatalogEmptyKind emptyKind;

  /// Plain-language empty copy from the host (no exception text).
  final String emptyMessage;

  final VoidCallback? onClearFilters;
  final VoidCallback? onReload;
  final VoidCallback? onSync;
  final VoidCallback? onOpenSettings;

  @override
  State<NewUiCatalogPage> createState() => _NewUiCatalogPageState();
}

class _NewUiCatalogPageState extends State<NewUiCatalogPage> {
  FacetFilter _localFacet = emptyFacet();

  FacetFilter get _facet => widget.setFacet ?? _localFacet;

  void _cycle(String label) {
    final next = cycleFacetValue(_facet, label);
    if (widget.onSetFacetChanged != null) {
      widget.onSetFacetChanged!(next);
    } else {
      setState(() => _localFacet = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final filtered = filterNewUiCatalogRows(
      rows: widget.rows,
      setFacet: _facet,
      query: widget.queryController.text,
      slots: widget.slots,
      elements: widget.elements,
      classNames: widget.classNames,
      synergies: widget.synergies,
      exotic: widget.exotic,
    );
    final labels = newUiCatalogChipLabels(widget.rows);
    final showRail = widget.savedFilterCollectionsEnabled;

    return ColoredBox(
      key: const Key('new_ui_catalog_page'),
      color: tokens.panel,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showRail) ...[
            NewUiCatalogRail(
              collections: widget.collections,
              activeId: widget.activeCollectionId,
              onApply: widget.onApplyCollection ?? (_) {},
              onSave: widget.onSaveFilters ?? () {},
            ),
            ColoredBox(
              color: tokens.hairlineStrong,
              child: const SizedBox(width: 1),
            ),
          ],
          Expanded(
            child: Padding(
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
                  const SizedBox(height: NewUiTokens.spaceMd),
                  SizedBox(
                    height: 32,
                    child: TextField(
                      key: const Key('catalog_query'),
                      controller: widget.queryController,
                      onChanged: (v) {
                        widget.onQueryChanged(v);
                        setState(() {});
                      },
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
                    facet: _facet,
                    onCycle: _cycle,
                    visibleCount: filtered.length,
                    totalCount: widget.rows.length,
                  ),
                  if (widget.actionMessage != null &&
                      widget.actionMessage!.isNotEmpty) ...[
                    const SizedBox(height: NewUiTokens.spaceSm),
                    Text(
                      widget.actionMessage!,
                      key: const Key('new_ui_catalog_action_message'),
                      style: TextStyle(color: tokens.signal, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: NewUiTokens.spaceMd),
                  Expanded(
                    child: widget.loading
                        ? Center(
                            child: CircularProgressIndicator(
                              color: tokens.signal,
                            ),
                          )
                        : widget.error != null
                            ? Center(
                                child: Text(
                                  widget.error!,
                                  key: const Key('new_ui_catalog_error'),
                                  style: TextStyle(color: tokens.muted),
                                ),
                              )
                            : filtered.isEmpty
                                ? _emptyBody(filteredEmpty: true)
                                : NewUiCatalogTable(rows: filtered),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyBody({required bool filteredEmpty}) {
    final filterDriven = filteredEmpty &&
        (widget.rows.isNotEmpty ||
            widget.queryController.text.trim().isNotEmpty ||
            !isFacetEmpty(_facet) ||
            !isFacetEmpty(widget.slots) ||
            !isFacetEmpty(widget.elements) ||
            !isFacetEmpty(widget.classNames) ||
            !isFacetEmpty(widget.synergies) ||
            widget.exotic != null);
    final kind =
        filterDriven ? CatalogEmptyKind.zeroMatch : widget.emptyKind;
    final message = filterDriven
        ? 'No items match the current filters.'
        : widget.emptyMessage;
    return NewUiEmptyState.catalog(
      kind: kind,
      message: message,
      onClearFilters: kind == CatalogEmptyKind.zeroMatch
          ? widget.onClearFilters
          : null,
      onReload: widget.onReload,
      onSync: widget.onSync,
      onOpenSettings: widget.onOpenSettings,
    );
  }
}
