import 'solipsism_flag.dart';

/// One creator performance claim attached to a matrix build entry.
///
/// All fields are plain strings. [activity] may be empty when the matrix omits
/// it. Parsing never throws; missing or non-string JSON values become `''`.
class CreatorClaim {
  const CreatorClaim({
    required this.text,
    required this.date,
    required this.activity,
    required this.metricType,
    required this.value,
    required this.unit,
    required this.quote,
    required this.videoUrl,
  });

  /// Free-text claim summary from the matrix `text` field.
  final String text;

  /// Claim date string (`YYYY-MM-DD` when the matrix provides one).
  final String date;

  /// Activity label; empty string when the matrix left `activity` blank.
  final String activity;

  /// Metric kind from `metric_type` (for example `kills` or `clear_time`).
  final String metricType;

  /// Metric magnitude as a string (matrix stores numbers as strings).
  final String value;

  /// Unit for [value] (for example `kills` or `minutes`).
  final String unit;

  /// Quoted creator line from the matrix `quote` field.
  final String quote;

  /// Optional video URL from `video_url` (often a YouTube link).
  final String videoUrl;
}

/// One community Warlock build from the local matrix file.
class WarlockMatrixBuild {
  const WarlockMatrixBuild({
    required this.exoticName,
    required this.subclassKey,
    required this.name,
    this.buildId,
    this.possibleReplacementFor,
    this.creator,
    this.dimLink,
    this.armorSetProposal,
    this.armorSetReason,
    this.loop,
    this.does,
    this.note,
    this.youtubeUrl,
    this.aspectNames = const [],
    this.fragmentNames = const [],
    this.modNames = const [],
    this.creatorClaims = const [],
    this.isWeaponExotic = false,
  });

  /// Exotic key the build is filed under.
  final String exoticName;

  /// Matrix subclass key (`solar`, `prismatic`, …).
  final String subclassKey;

  /// Build title from the matrix.
  final String name;

  /// Stable matrix identifier (`wlk-NNNN`), when present and valid.
  final String? buildId;

  /// Matrix build identifier this row may replace, when present and valid.
  final String? possibleReplacementFor;

  /// Optional author label.
  final String? creator;

  /// Optional `dim.gg/…` share URL from the matrix `dim` field.
  final String? dimLink;

  /// Mario's free-text armor set proposal (`armor_set_proposal`), when present.
  final String? armorSetProposal;

  /// Mario's free-text reason (`armor_set_reason`), when present.
  final String? armorSetReason;

  /// Mario's gameplay loop text (`loop`), when present.
  final String? loop;

  /// Mario's build summary text (`does`), when present.
  final String? does;

  /// Mario's build note text (`note`), when present.
  final String? note;

  /// Optional YouTube source URL from the matrix `youtube` field.
  final String? youtubeUrl;

  /// Optional aspect names when present on the matrix / enriched row.
  final List<String> aspectNames;

  /// Optional fragment names when present on the matrix / enriched row.
  final List<String> fragmentNames;

  /// Optional armor mod names when present on the matrix / enriched row.
  final List<String> modNames;

  /// Optional `creator_claims` rows from the matrix (file order, not merged).
  final List<CreatorClaim> creatorClaims;

  /// True when the row came from `weapons.cells` (exotic weapon filing).
  final bool isWeaponExotic;

  /// False when [subclassKey] is empty or not one of the six known keys.
  bool get subclassRecognized => isKnownWarlockSubclass(subclassKey);

  /// Shared Solipsism → Prismatic three-way outcome.
  SolipsismPrismaticStatus get solipsismPrismaticStatus =>
      resolveSolipsismPrismatic(
        exoticName: exoticName,
        subclassKey: subclassKey,
      );

  /// Solipsism paired with a non-Prismatic subclass (known or unknown/empty).
  ///
  /// Unknown/empty is flagged for review (Daniel Dec 21 2026); it does not
  /// alone block save.
  bool get solipsismNotPrismatic => solipsismPrismaticStatus.isFlagged;
}

/// Title-case label for a matrix subclass key.
String warlockSubclassLabel(String subclassKey) {
  final trimmed = subclassKey.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed[0].toUpperCase() + trimmed.substring(1).toLowerCase();
}
