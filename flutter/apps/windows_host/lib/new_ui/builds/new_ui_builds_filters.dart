import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import '../../builds_mock/builds_mock_controller.dart';
import '../../builds_mock/builds_mock_models.dart';
import '../theme/new_ui_tokens.dart';

Widget newUiFilterRow({required Widget left, required Widget right}) {
  return Row(
    children: [
      Expanded(child: left),
      const SizedBox(width: NewUiTokens.spaceXs),
      Expanded(child: right),
    ],
  );
}

InputDecoration newUiFilterDecoration(NewUiTokens tokens, String label) {
  return InputDecoration(
    labelText: label,
    // Pin Inter via neonBody — same as Sort (#217): a bare TextStyle
    // (color/size) becomes DefaultTextStyle inside DropdownButton and drops
    // ThemeData.fontFamily.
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
  );
}

TextStyle _filterFieldStyle(NewUiTokens tokens) =>
    neonBody(color: tokens.foreground, fontSize: 11);

Widget _filterMenuLabel(String text, NewUiTokens tokens) {
  return Text(text, style: _filterFieldStyle(tokens));
}

Widget newUiStringFilterDropdown({
  required Key key,
  required String label,
  required String? value,
  required List<String> options,
  required ValueChanged<String?> onChanged,
  required NewUiTokens tokens,
}) {
  return DropdownButtonFormField<String>(
    key: key,
    // ignore: deprecated_member_use
    value: value ?? '',
    isExpanded: true,
    isDense: true,
    dropdownColor: tokens.panelRaised,
    style: _filterFieldStyle(tokens),
    decoration: newUiFilterDecoration(tokens, label),
    items: [
      DropdownMenuItem(value: '', child: _filterMenuLabel('Any', tokens)),
      for (final o in options)
        DropdownMenuItem(value: o, child: _filterMenuLabel(o, tokens)),
    ],
    onChanged: onChanged,
  );
}

Widget newUiSetFilterDropdown({
  required BuildsMockController controller,
  required NewUiTokens tokens,
}) {
  return DropdownButtonFormField<String>(
    key: const Key('builds_mock_filter_set'),
    // ignore: deprecated_member_use
    value: controller.filterSetId ?? '',
    isExpanded: true,
    isDense: true,
    dropdownColor: tokens.panelRaised,
    style: _filterFieldStyle(tokens),
    decoration: newUiFilterDecoration(tokens, 'Set'),
    items: [
      DropdownMenuItem(value: '', child: _filterMenuLabel('Any', tokens)),
      for (final s in controller.fixture.sets)
        DropdownMenuItem(
          value: s.id,
          child: _filterMenuLabel(s.name, tokens),
        ),
    ],
    onChanged: controller.setFilterSetId,
  );
}

String newUiReadinessWire(MockReadiness? current) {
  switch (current) {
    case null:
      return '';
    case MockReadiness.ready:
      return 'ready';
    case MockReadiness.notReady:
      return 'not_ready';
    case MockReadiness.filledIn:
      return 'filled_in';
    case MockReadiness.optimized:
      return 'optimized';
  }
}

MockReadiness? newUiReadinessFromWire(String? v) {
  switch (v) {
    case 'ready':
      return MockReadiness.ready;
    case 'not_ready':
      return MockReadiness.notReady;
    case 'filled_in':
      return MockReadiness.filledIn;
    case 'optimized':
      return MockReadiness.optimized;
    default:
      return null;
  }
}

Widget newUiReadinessFilterDropdown({
  required BuildsMockController controller,
  required NewUiTokens tokens,
}) {
  return DropdownButtonFormField<String>(
    key: const Key('builds_mock_filter_readiness'),
    // ignore: deprecated_member_use
    value: newUiReadinessWire(controller.filterReadiness),
    isExpanded: true,
    isDense: true,
    dropdownColor: tokens.panelRaised,
    style: _filterFieldStyle(tokens),
    decoration: newUiFilterDecoration(tokens, 'Readiness'),
    items: [
      DropdownMenuItem(value: '', child: _filterMenuLabel('Any', tokens)),
      DropdownMenuItem(
        value: 'ready',
        child: _filterMenuLabel('Ready', tokens),
      ),
      DropdownMenuItem(
        value: 'not_ready',
        child: _filterMenuLabel('Not ready', tokens),
      ),
      DropdownMenuItem(
        value: 'filled_in',
        child: _filterMenuLabel('Filled In', tokens),
      ),
      DropdownMenuItem(
        value: 'optimized',
        child: _filterMenuLabel('Optimized', tokens),
      ),
    ],
    onChanged: (v) => controller.setFilterReadiness(newUiReadinessFromWire(v)),
  );
}
