import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_empty_state.dart';
import 'new_ui_catalog_main_column.dart';
import 'new_ui_catalog_models.dart';
import 'new_ui_catalog_rail.dart';

/// New-UI Catalog board: optional collections rail + set chips + owned table.
///
/// When [setFacet] is null, chips keep local include/exclude state (goldens /
/// unit tests). Host Catalog passes set + client facets so collections and
/// chips share one filter path.
///
/// Below [NewUiTokens.drawerReplaceWidth] the collections side rail collapses
/// to a bottom sheet (same breakpoint as Fill In drawer replace).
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

  /// Non-null triggers the load-error surface. Display copy is always
  /// [NewUiEmptyState.kNewUiCatalogLoadErrorMessage] — never [error.toString()].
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

  Future<void> _openCollectionsSheet(BuildContext context) async {
    final tokens = NewUiTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.panel,
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.72;
        return SizedBox(
          key: const Key('new_ui_catalog_collections_sheet'),
          height: height,
          child: NewUiCatalogRail(
            collections: widget.collections,
            activeId: widget.activeCollectionId,
            expandToParent: true,
            onApply: (id) {
              Navigator.of(sheetContext).maybePop();
              (widget.onApplyCollection ?? (_) {})(id);
            },
            onSave: () {
              Navigator.of(sheetContext).maybePop();
              (widget.onSaveFilters ?? () {})();
            },
          ),
        );
      },
    );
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
    final collectionsEnabled = widget.savedFilterCollectionsEnabled;

    return ColoredBox(
      key: const Key('new_ui_catalog_page'),
      color: tokens.panel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sideRail = collectionsEnabled &&
              constraints.maxWidth >= NewUiTokens.drawerReplaceWidth;
          final sheetTrigger = collectionsEnabled && !sideRail;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sideRail) ...[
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
                child: NewUiCatalogMainColumn(
                  tokens: tokens,
                  labels: labels,
                  facet: _facet,
                  onCycle: _cycle,
                  filtered: filtered,
                  sheetTrigger: sheetTrigger,
                  onOpenCollections: () => _openCollectionsSheet(context),
                  queryController: widget.queryController,
                  onQueryChanged: (v) {
                    widget.onQueryChanged(v);
                    setState(() {});
                  },
                  actionMessage: widget.actionMessage,
                  loading: widget.loading,
                  error: widget.error,
                  onReload: widget.onReload,
                  onOpenSettings: widget.onOpenSettings,
                  emptyBody: filtered.isEmpty
                      ? _emptyBody(filteredEmpty: true)
                      : null,
                  totalCount: widget.rows.length,
                ),
              ),
            ],
          );
        },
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
