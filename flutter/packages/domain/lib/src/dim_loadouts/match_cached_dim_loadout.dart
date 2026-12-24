import 'cached_dim_loadout.dart';
import 'dim_share_url.dart';

/// Result of binding a UI build card to one compiled DIM loadout.
///
/// Never returns an exotic-only guess — that path is [ambiguous] or [none].
enum CachedDimLoadoutMatchKind { matched, ambiguous, none }

/// Outcome of [matchCachedDimLoadout].
class CachedDimLoadoutMatch {
  const CachedDimLoadoutMatch._({
    required this.kind,
    this.loadout,
    this.ambiguousCount = 0,
  });

  factory CachedDimLoadoutMatch.matched(CachedDimLoadout loadout) {
    return CachedDimLoadoutMatch._(
      kind: CachedDimLoadoutMatchKind.matched,
      loadout: loadout,
    );
  }

  factory CachedDimLoadoutMatch.ambiguous(int count) {
    return CachedDimLoadoutMatch._(
      kind: CachedDimLoadoutMatchKind.ambiguous,
      ambiguousCount: count,
    );
  }

  factory CachedDimLoadoutMatch.none() {
    return const CachedDimLoadoutMatch._(kind: CachedDimLoadoutMatchKind.none);
  }

  final CachedDimLoadoutMatchKind kind;
  final CachedDimLoadout? loadout;
  final int ambiguousCount;

  /// UI copy when [kind] is [CachedDimLoadoutMatchKind.ambiguous].
  String get ambiguousLabel => 'ambiguous ($ambiguousCount loadouts)';
}

/// Bind a card to a compiled loadout: shareId first, then exact name.
///
/// Duplicate shareId or exact-name hits return [CachedDimLoadoutMatch.ambiguous]
/// (never first-wins). Exotic-only overlap never selects a row — ambiguous with
/// the exotic hit count (or [none] when there are no exotic hits either).
CachedDimLoadoutMatch matchCachedDimLoadout({
  required List<CachedDimLoadout> loadouts,
  String? dimLink,
  String? buildName,
  String? exoticName,
}) {
  final shareId = parseDimGgShareId(dimLink);
  if (shareId != null) {
    final byShare = <CachedDimLoadout>[
      for (final row in loadouts)
        if (row.shareId == shareId) row,
    ];
    if (byShare.length == 1) {
      return CachedDimLoadoutMatch.matched(byShare.first);
    }
    if (byShare.length > 1) {
      return CachedDimLoadoutMatch.ambiguous(byShare.length);
    }
  }

  final name = buildName?.trim() ?? '';
  if (name.isNotEmpty) {
    final byName = <CachedDimLoadout>[
      for (final row in loadouts)
        if (row.name == name) row,
    ];
    if (byName.length == 1) {
      return CachedDimLoadoutMatch.matched(byName.first);
    }
    if (byName.length > 1) {
      return CachedDimLoadoutMatch.ambiguous(byName.length);
    }
  }

  final exotic = exoticName?.trim() ?? '';
  if (exotic.isEmpty) return CachedDimLoadoutMatch.none();
  final exoticNeedle = exotic.toLowerCase();
  var exoticHits = 0;
  for (final row in loadouts) {
    final rowExotic = row.exotic?.name.trim().toLowerCase() ?? '';
    if (rowExotic == exoticNeedle) exoticHits++;
  }
  if (exoticHits >= 1) {
    return CachedDimLoadoutMatch.ambiguous(exoticHits);
  }
  return CachedDimLoadoutMatch.none();
}
