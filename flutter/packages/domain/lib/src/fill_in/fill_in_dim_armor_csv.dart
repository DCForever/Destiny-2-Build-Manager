import 'dart:convert';

import '../models/equipment.dart';
import '../models/soft_stats.dart';
import '../csv/csv_table.dart' show parseCsvTable;
import 'armor_pool_set_coverage.dart' show armorLocationFromDimOwner;
import 'fill_in_inventory.dart';

/// Max DIM Armor CSV payload accepted by [parseDimArmorCsv].
///
/// Untrusted import surface — larger inputs fail closed.
const int kDimArmorCsvMaxBytes = 8 * 1024 * 1024;

/// Required DIM Armor spreadsheet columns (English headers).
///
/// Source: DestinyItemManager/DIM `src/app/organizer/Columns.tsx`
/// (`csv: 'Name'|'Hash'|'Id'|'Equippable'|'Type'|'Rarity'`) driven by
/// `src/app/inventory/spreadsheets.ts` `generateCSVExportData('armor', …)`.
///
/// Measured from Daniel's export, Nov 12, 2026: 48-column Armor CSV;
/// `Equippable` values are Warlock / Titan / Hunter. Unused columns are
/// ignored when row width matches the header.
const List<String> kDimArmorCsvRequiredColumns = <String>[
  'Name',
  'Hash',
  'Id',
  'Equippable',
  'Type',
  'Rarity',
];

/// Result of parsing a DIM Armor CSV export (fail closed; no partial guesses).
class DimArmorCsvParseResult {
  DimArmorCsvParseResult._({this.items, this.error});

  factory DimArmorCsvParseResult.ok(List<FillInInventoryItem> items) {
    return DimArmorCsvParseResult._(
      items: List<FillInInventoryItem>.unmodifiable(items),
    );
  }

  factory DimArmorCsvParseResult.couldNotRead(String detail) {
    return DimArmorCsvParseResult._(error: "Couldn't read file: $detail");
  }

  final List<FillInInventoryItem>? items;
  final String? error;

  bool get isOk => items != null && error == null;
}

/// Parse DIM Armor CSV [text] into [FillInInventoryItem] rows.
///
/// Pure: no filesystem or network access, no path following. Cell values that
/// look like paths or URLs are ignored as data only — never opened.
///
/// Fail closed: any data row shorter/longer than the header, or with an
/// unparseable `Id`/`Hash`, rejects the **whole** import (no partial held
/// inventory). Rows whose class/slot cannot be mapped are skipped (not held).
///
/// [armorSetHashByItemHash] supplies legendary set hashes. DIM's armor CSV
/// has no set-hash column; hosts with manifest data pass this map. Without it,
/// legendary rows keep `armorSetHash == null`.
DimArmorCsvParseResult parseDimArmorCsv(
  String text, {
  Map<int, int> armorSetHashByItemHash = const <int, int>{},
  int maxBytes = kDimArmorCsvMaxBytes,
}) {
  if (maxBytes < 1) {
    return DimArmorCsvParseResult.couldNotRead('invalid size cap');
  }
  final byteLength = utf8.encode(text).length;
  if (byteLength > maxBytes) {
    return DimArmorCsvParseResult.couldNotRead(
      'file exceeds size limit ($byteLength > $maxBytes bytes)',
    );
  }

  final normalized = text.startsWith('\uFEFF') ? text.substring(1) : text;
  if (normalized.trim().isEmpty) {
    return DimArmorCsvParseResult.couldNotRead('file is empty');
  }

  final List<List<String>> rows;
  try {
    rows = parseCsvTable(normalized);
  } on FormatException catch (e) {
    return DimArmorCsvParseResult.couldNotRead(e.message);
  }

  if (rows.isEmpty) {
    return DimArmorCsvParseResult.couldNotRead('file is empty');
  }

  final header = rows.first;
  final indexByName = <String, int>{};
  for (var i = 0; i < header.length; i++) {
    final name = header[i].trim();
    if (name.isEmpty) continue;
    if (indexByName.containsKey(name)) {
      return DimArmorCsvParseResult.couldNotRead(
        'duplicate column "$name"',
      );
    }
    indexByName[name] = i;
  }

  for (final required in kDimArmorCsvRequiredColumns) {
    if (!indexByName.containsKey(required)) {
      return DimArmorCsvParseResult.couldNotRead(
        'missing required column "$required"',
      );
    }
  }

  final headerWidth = header.length;
  final seenIds = <String>{};
  final items = <FillInInventoryItem>[];
  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    if (_rowIsBlank(row)) continue;
    if (row.length != headerWidth) {
      return DimArmorCsvParseResult.couldNotRead(
        'row ${r + 1} width ${row.length} does not match header width '
        '$headerWidth',
      );
    }
    final parsed = _itemFromRow(
      row: row,
      rowNumber: r + 1,
      indexByName: indexByName,
      armorSetHashByItemHash: armorSetHashByItemHash,
    );
    if (parsed.error != null) {
      return DimArmorCsvParseResult.couldNotRead(parsed.error!);
    }
    final item = parsed.item;
    if (item == null) continue;
    if (!seenIds.add(item.instanceId)) continue;
    items.add(item);
  }

  return DimArmorCsvParseResult.ok(items);
}

/// Decode UTF-8 [bytes] then parse. Fails closed on invalid UTF-8 or oversize.
DimArmorCsvParseResult parseDimArmorCsvBytes(
  List<int> bytes, {
  Map<int, int> armorSetHashByItemHash = const <int, int>{},
  int maxBytes = kDimArmorCsvMaxBytes,
}) {
  if (bytes.length > maxBytes) {
    return DimArmorCsvParseResult.couldNotRead(
      'file exceeds size limit (${bytes.length} > $maxBytes bytes)',
    );
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException catch (e) {
    return DimArmorCsvParseResult.couldNotRead(e.message);
  }
  return parseDimArmorCsv(
    text,
    armorSetHashByItemHash: armorSetHashByItemHash,
    maxBytes: maxBytes,
  );
}

class _RowParse {
  const _RowParse({this.item, this.error});

  final FillInInventoryItem? item;
  final String? error;
}

_RowParse _itemFromRow({
  required List<String> row,
  required int rowNumber,
  required Map<String, int> indexByName,
  required Map<int, int> armorSetHashByItemHash,
}) {
  final idRaw = _cell(row, indexByName, 'Id');
  final hashRaw = _cell(row, indexByName, 'Hash');
  final nameRaw = _cell(row, indexByName, 'Name');
  final equippable = _cell(row, indexByName, 'Equippable');
  final typeName = _cell(row, indexByName, 'Type');
  final rarity = _cell(row, indexByName, 'Rarity');
  // Width already checked; missing map index would be a programmer error.
  if (idRaw == null ||
      hashRaw == null ||
      nameRaw == null ||
      equippable == null ||
      typeName == null ||
      rarity == null) {
    return _RowParse(error: 'row $rowNumber is missing a required field');
  }

  final instanceId = _normalizeInstanceId(idRaw);
  if (instanceId.isEmpty) {
    return _RowParse(error: 'row $rowNumber has an empty Id');
  }

  final itemHash = int.tryParse(hashRaw.trim());
  if (itemHash == null || itemHash <= 0) {
    return _RowParse(error: 'row $rowNumber has an unparseable Hash');
  }

  final guardianClass = _parseClass(equippable);
  if (guardianClass == null) return const _RowParse();

  final slot = _parseSlot(typeName);
  if (slot == null) return const _RowParse();

  final isExotic = rarity.trim().toLowerCase() == 'exotic';
  final setHash = isExotic ? null : armorSetHashByItemHash[itemHash];
  final displayName = nameRaw.trim();
  final ownerRaw = _cell(row, indexByName, 'Owner');
  final location = armorLocationFromDimOwner(ownerRaw);
  final parsedStats = _parseArmorStats(row, indexByName);
  final perkTags = _perkTagsFromRow(row, indexByName);

  return _RowParse(
    item: FillInInventoryItem(
      instanceId: instanceId,
      itemHash: itemHash,
      name: displayName.isEmpty ? null : displayName,
      guardianClass: guardianClass,
      slot: slot,
      isExotic: isExotic,
      armorSetHash: setHash,
      location: location,
      statValues: parsedStats.stats,
      statsIncludeTuning: parsedStats.statsIncludeTuning,
      perkTags: perkTags,
    ),
  );
}

({Map<ArmorStatName, int> stats, bool statsIncludeTuning}) _parseArmorStats(
  List<String> row,
  Map<String, int> indexByName,
) {
  final out = <ArmorStatName, int>{};
  var usedTunedFallback = false;
  for (final stat in ArmorStatName.all) {
    // Prefer base columns when present; else the tuned Total columns.
    final base = _cell(row, indexByName, '${stat.wireName} (Base)');
    final tuned = _cell(row, indexByName, stat.wireName);
    final hasBase = base != null && base.trim().isNotEmpty;
    final raw = hasBase ? base : tuned;
    if (raw == null || raw.trim().isEmpty) continue;
    final n = int.tryParse(raw.trim());
    if (n != null) {
      out[stat] = n;
      if (!hasBase) usedTunedFallback = true;
    }
  }
  return (stats: out, statsIncludeTuning: usedTunedFallback);
}

/// Collect non-empty DIM Armor `Perks 0`–`Perks 18` cells (offline CSV only).
///
/// Preserves DIM's trailing `*` equipped marker so socketed tuning mods can
/// be distinguished from unselected Tier 5 tuning options.
List<String> _perkTagsFromRow(
  List<String> row,
  Map<String, int> indexByName,
) {
  final tags = <String>[];
  for (var i = 0; i <= 18; i++) {
    final raw = _cell(row, indexByName, 'Perks $i');
    if (raw == null) continue;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    tags.add(trimmed);
  }
  return List<String>.unmodifiable(tags);
}

/// Directional Armor 3.0 tuning deltas from DIM perk names.
///
/// Matches socketed plugs like `'+Weapons / -Health*` or `+Class / -Melee*`
/// (optional leading apostrophe, required trailing `*` equipped marker). Each
/// match is +5 on the first stat and −5 on the second. [Balanced Tuning] is not
/// a fixed pair and is ignored. Only the first equipped directional match
/// counts (one tuning socket per piece).
Map<ArmorStatName, int> directionalTuningDeltasFromPerkTags(
  Iterable<String> perkTags,
) {
  for (final raw in perkTags) {
    final match = _directionalTuningPattern.firstMatch(raw.trim());
    if (match == null) continue;
    final plus = ArmorStatName.tryParse(match.group(1)!);
    final minus = ArmorStatName.tryParse(match.group(2)!);
    if (plus == null || minus == null || plus == minus) continue;
    return <ArmorStatName, int>{plus: 5, minus: -5};
  }
  return const <ArmorStatName, int>{};
}

/// Merge base armor stats with tuning deltas (BUG-019 CSV / BUG-022 sync).
///
/// Returns [base] unchanged when [tuningDeltas] is empty. Clamps resulting
/// values to `>= 0`.
Map<ArmorStatName, int> armorStatsBasePlusTuningDeltas(
  Map<ArmorStatName, int> base,
  Map<ArmorStatName, int> tuningDeltas,
) {
  if (tuningDeltas.isEmpty) return base;
  final out = Map<ArmorStatName, int>.from(base);
  for (final e in tuningDeltas.entries) {
    final next = (out[e.key] ?? 0) + e.value;
    out[e.key] = next < 0 ? 0 : next;
  }
  return out;
}

final RegExp _directionalTuningPattern = RegExp(
  r"^'?\+(\w+)\s*/\s*-(\w+)\*$",
);

String? _cell(List<String> row, Map<String, int> indexByName, String name) {
  final index = indexByName[name];
  if (index == null || index >= row.length) return null;
  return row[index];
}

bool _rowIsBlank(List<String> row) {
  for (final cell in row) {
    if (cell.trim().isNotEmpty) return false;
  }
  return true;
}

String _normalizeInstanceId(String raw) {
  // DIM wraps Id in quotes in CSV; import strips every `"` (spreadsheets.ts).
  return raw.replaceAll('"', '').trim();
}

GuardianClass? _parseClass(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower == 'any' || lower == 'unknown' || lower == 'classified') {
    return null;
  }
  return GuardianClass.tryParse(trimmed);
}

EquipmentSlot? _parseSlot(String typeName) {
  switch (typeName.trim().toLowerCase()) {
    case 'helmet':
      return EquipmentSlot.helmet;
    case 'gauntlets':
      return EquipmentSlot.arms;
    case 'chest armor':
      return EquipmentSlot.chest;
    case 'leg armor':
      return EquipmentSlot.legs;
    case 'warlock bond':
    case 'titan mark':
    case 'hunter cloak':
      return EquipmentSlot.classItem;
    default:
      return null;
  }
}
