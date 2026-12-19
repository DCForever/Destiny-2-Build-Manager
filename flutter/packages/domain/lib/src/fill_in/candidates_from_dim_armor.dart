import '../models/equipment.dart';
import '../models/optimizer.dart';
import '../models/soft_stats.dart';
import 'armor_pool_set_coverage.dart';
import 'fill_in_dim_armor_csv.dart' show directionalTuningDeltasFromPerkTags;
import 'fill_in_inventory.dart';

/// Map DIM armor CSV rows into optimizer [CandidatePiece]s for one class.
///
/// Skips weapons and other-class armor. [setBonusKeyByItemHash] stamps legendary
/// set-bonus keys when [FillInInventoryItem.armorSetHash] alone is not enough
/// for display goals. No network; inventory is injected.
///
/// Optimize stats are CSV `(Base)` plus socketed directional tuning deltas
/// (BUG-019). [FillInInventoryItem.statValues] stay base-only for Fill In and
/// the build detail line; tuning is applied only here.
List<CandidatePiece> candidatesFromDimArmorItems({
  required List<FillInInventoryItem> items,
  required GuardianClass guardianClass,
  Map<int, String> setBonusKeyByItemHash = const <int, String>{},
}) {
  final out = <CandidatePiece>[];
  for (final item in items) {
    if (item.guardianClass != guardianClass) continue;
    if (!EquipmentSlot.armorSlots.contains(item.slot)) continue;
    final mapped = setBonusKeyByItemHash[item.itemHash]?.trim();
    final fromHash = item.armorSetHash;
    final String? setKey;
    if (mapped != null && mapped.isNotEmpty) {
      setKey = mapped;
    } else if (fromHash != null && fromHash > 0) {
      setKey = 'set:$fromHash';
    } else {
      setKey = null;
    }
    out.add(
      CandidatePiece(
        slot: item.slot,
        itemHash: item.itemHash,
        instanceId: item.instanceId,
        itemName: item.name,
        isExotic: item.isExotic,
        setBonusKey: item.isExotic ? null : setKey,
        statValues: _basePlusTuning(item),
      ),
    );
  }
  return out;
}

/// Base CSV stats plus the first directional tuning plug on the piece.
Map<ArmorStatName, int> _basePlusTuning(FillInInventoryItem item) {
  final deltas = directionalTuningDeltasFromPerkTags(item.perkTags);
  if (deltas.isEmpty) return item.statValues;
  final out = Map<ArmorStatName, int>.from(item.statValues);
  for (final e in deltas.entries) {
    out[e.key] = (out[e.key] ?? 0) + e.value;
  }
  return out;
}

/// Format [ArmorCombination.setBonusSummary] as one combined box label.
String formatCombinationSetBonusBox(ArmorCombination combo) {
  return formatOptimizerSetBonusBox([
    for (final e in combo.setBonusSummary)
      (
        setBonusKey: e.setBonusKey,
        pieceCount: e.pieceCount,
        active2pc: e.active2pc,
        active4pc: e.active4pc,
      ),
  ]);
}

/// Lookup location for an instance id from the CSV inventory board.
String? locationForInstanceId({
  required List<FillInInventoryItem> items,
  required String instanceId,
}) {
  final id = instanceId.trim();
  if (id.isEmpty) return null;
  for (final item in items) {
    if (item.instanceId == id) return item.location;
  }
  return null;
}
