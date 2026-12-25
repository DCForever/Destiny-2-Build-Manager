import 'dart:convert';

import '../csv/csv_table.dart' show parseCsvTable;
import 'synergy_coverage.dart';

/// Soft upper bound for the coverage CSV (2 MiB).
const int kSynergyCoverageCsvMaxBytes = 2 * 1024 * 1024;

/// Fail-closed outcome for [parseSynergyCoverageTable].
///
/// Callers treat [isUnavailable] as synergy-off (no throw escapes).
class SynergyCoverageLoadResult {
  SynergyCoverageLoadResult._({this.table, this.detail});

  factory SynergyCoverageLoadResult.ok(SynergyTable table) {
    return SynergyCoverageLoadResult._(table: table);
  }

  factory SynergyCoverageLoadResult.unavailable([String detail = '']) {
    return SynergyCoverageLoadResult._(detail: detail);
  }

  final SynergyTable? table;
  final String? detail;

  bool get isOk => table != null;
  bool get isUnavailable => table == null;
}

/// Parse static synergy coverage CSV [text] (UTF-8; BOM optional).
///
/// Pure: no filesystem or network. Fail closed on malformed / truncated /
/// wrong-header / bad row data — returns [SynergyCoverageLoadResult.unavailable]
/// and never throws to callers.
SynergyCoverageLoadResult parseSynergyCoverageTable(
  String text, {
  int maxBytes = kSynergyCoverageCsvMaxBytes,
}) {
  try {
    return _parseSynergyCoverageTable(text, maxBytes: maxBytes);
  } catch (_) {
    return SynergyCoverageLoadResult.unavailable('unexpected parse failure');
  }
}

SynergyCoverageLoadResult _parseSynergyCoverageTable(
  String text, {
  required int maxBytes,
}) {
  if (maxBytes < 1) {
    return SynergyCoverageLoadResult.unavailable('invalid size cap');
  }
  final byteLength = utf8.encode(text).length;
  if (byteLength > maxBytes) {
    return SynergyCoverageLoadResult.unavailable(
      'file exceeds size limit ($byteLength > $maxBytes bytes)',
    );
  }

  final normalized = text.startsWith('\uFEFF') ? text.substring(1) : text;
  if (normalized.trim().isEmpty) {
    return SynergyCoverageLoadResult.unavailable('file is empty');
  }

  final List<List<String>> rows;
  try {
    rows = parseCsvTable(normalized);
  } on FormatException catch (e) {
    return SynergyCoverageLoadResult.unavailable(e.message);
  }

  if (rows.isEmpty) {
    return SynergyCoverageLoadResult.unavailable('file is empty');
  }

  final header = rows.first;
  if (header.length != kSynergyCoverageCsvColumns.length) {
    return SynergyCoverageLoadResult.unavailable(
      'header has ${header.length} columns, '
      'expected ${kSynergyCoverageCsvColumns.length}',
    );
  }
  for (var i = 0; i < kSynergyCoverageCsvColumns.length; i++) {
    if (header[i].trim() != kSynergyCoverageCsvColumns[i]) {
      return SynergyCoverageLoadResult.unavailable(
        'header column ${i + 1} is "${header[i]}", '
        'expected "${kSynergyCoverageCsvColumns[i]}"',
      );
    }
  }

  final parsed = <SynergyRow>[];
  final width = kSynergyCoverageCsvColumns.length;
  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    if (row.length != width) {
      return SynergyCoverageLoadResult.unavailable(
        'row ${r + 1} has ${row.length} fields, expected $width',
      );
    }
    final item = _rowFromCells(row);
    if (item == null) {
      return SynergyCoverageLoadResult.unavailable(
        'row ${r + 1} is malformed',
      );
    }
    parsed.add(item);
  }
  if (parsed.isEmpty) {
    return SynergyCoverageLoadResult.unavailable(
      'coverage CSV has no data rows',
    );
  }

  return SynergyCoverageLoadResult.ok(SynergyTable(parsed));
}

SynergyRow? _rowFromCells(List<String> cells) {
  final category = cells[0].trim();
  final itemName = cells[1].trim();
  final hashRaw = cells[2].trim();
  if (category.isEmpty || itemName.isEmpty || hashRaw.isEmpty) {
    return null;
  }
  final itemHash = int.tryParse(hashRaw);
  if (itemHash == null) return null;
  final grade = SynergyCoverageGrade.tryParse(cells[15]);
  if (grade == null) return null;

  return SynergyRow(
    category: category,
    itemName: itemName,
    itemHash: itemHash,
    source: cells[3].trim(),
    description: cells[4],
    verbs: _splitTags(cells[5]),
    elements: _splitTags(cells[6]),
    resources: _splitTags(cells[7]),
    abilities: _splitTags(cells[8]),
    weapons: _splitTags(cells[9]),
    weaponTypes: _splitTags(cells[10]),
    stats: _splitTags(cells[11]),
    originTraits: _splitTags(cells[12]),
    champions: _splitTags(cells[13]),
    conditions: _splitTags(cells[14]),
    grade: grade,
    ruleMatched: cells[16].trim(),
  );
}

List<String> _splitTags(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const <String>[];
  return List<String>.unmodifiable(
    trimmed
        .split(';')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(),
  );
}
