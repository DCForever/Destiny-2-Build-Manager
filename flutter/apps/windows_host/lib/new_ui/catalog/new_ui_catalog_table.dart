import 'package:flutter/material.dart';

import '../theme/new_ui_tokens.dart';
import 'new_ui_catalog_models.dart';

/// Ruled owned-armor table: item · slot · set · top stat · owned (no instance IDs).
class NewUiCatalogTable extends StatelessWidget {
  const NewUiCatalogTable({
    super.key,
    required this.rows,
  });

  final List<NewUiCatalogOwnedRow> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return DecoratedBox(
      key: const Key('new_ui_catalog_table'),
      decoration: BoxDecoration(
        color: tokens.panelRaised,
        border: Border.all(color: tokens.hairlineStrong),
      ),
      child: Column(
        children: [
          _Header(tokens: tokens),
          Expanded(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                thickness: 1,
                color: tokens.hairline,
              ),
              itemBuilder: (context, index) {
                final row = rows[index];
                return _Row(
                  key: Key('new_ui_catalog_row_${row.hash}'),
                  row: row,
                  tokens: tokens,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.tokens});

  final NewUiTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NewUiTokens.spaceMd,
        vertical: NewUiTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.hairlineStrong)),
      ),
      child: Row(
        children: [
          _CheckColumn(tokens: tokens, outlined: false),
          _cell('ITEM', flex: 3, tokens: tokens, header: true),
          _cell('SLOT', flex: 1, tokens: tokens, header: true),
          _cell('SET', flex: 1, tokens: tokens, header: true),
          _cell('TOP STAT', flex: 1, tokens: tokens, header: true),
          _cell('OWNED', flex: 1, tokens: tokens, header: true, alignEnd: true),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.row,
    required this.tokens,
  });

  final NewUiCatalogOwnedRow row;
  final NewUiTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: NewUiTokens.spaceMd,
        vertical: NewUiTokens.spaceSm,
      ),
      child: Row(
        children: [
          _CheckColumn(tokens: tokens, outlined: true),
          _cell(row.itemName, flex: 3, tokens: tokens, emph: true),
          _cell(row.slot, flex: 1, tokens: tokens),
          _cell(row.setName, flex: 1, tokens: tokens),
          _cell(row.topStat, flex: 1, tokens: tokens),
          _cell(
            'x${row.ownedCount}',
            flex: 1,
            tokens: tokens,
            alignEnd: true,
          ),
        ],
      ),
    );
  }
}

/// Design `catalog.elyx` check column: 14×14 frame in a 22px grid slot.
/// Header (`hCheck`) is empty; rows (`c1`) are a muted outlined rect.
class _CheckColumn extends StatelessWidget {
  const _CheckColumn({
    required this.tokens,
    required this.outlined,
  });

  final NewUiTokens tokens;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      child: Align(
        alignment: Alignment.centerLeft,
        child: outlined
            ? DecoratedBox(
                key: const Key('new_ui_catalog_check_outline'),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: tokens.muted,
                    width: NewUiTokens.hairlineWidth,
                  ),
                ),
                child: const SizedBox(
                  width: NewUiTokens.checkboxSize,
                  height: NewUiTokens.checkboxSize,
                ),
              )
            : const SizedBox(
                key: Key('new_ui_catalog_check_header'),
                width: NewUiTokens.checkboxSize,
                height: NewUiTokens.checkboxSize,
              ),
      ),
    );
  }
}

Widget _cell(
  String text, {
  required int flex,
  required NewUiTokens tokens,
  bool header = false,
  bool emph = false,
  bool alignEnd = false,
}) {
  return Expanded(
    flex: flex,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignEnd ? TextAlign.right : TextAlign.left,
      style: TextStyle(
        color: header
            ? tokens.muted
            : emph
                ? tokens.foreground
                : tokens.muted,
        fontSize: header ? 10 : 12.5,
        letterSpacing: header ? 0.8 : 0,
        fontWeight: header
            ? FontWeight.w600
            : emph
                ? FontWeight.w500
                : FontWeight.w400,
      ),
    ),
  );
}
