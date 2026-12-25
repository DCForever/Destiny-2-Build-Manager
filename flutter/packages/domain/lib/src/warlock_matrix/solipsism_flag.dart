/// Exotic class item that only functions on the Prismatic subclass.
const String solipsismExoticName = 'Solipsism';

/// Subclass key used by the community matrix for Prismatic.
const String prismaticSubclassKey = 'prismatic';

/// Subclass keys the matrix treats as known.
const Set<String> warlockMatrixSubclassKeys = <String>{
  'arc',
  'prismatic',
  'solar',
  'stasis',
  'strand',
  'void',
};

/// Three-way Solipsism × subclass outcome (DBR-SUB-011 / Daniel Dec 21 2026).
///
/// - [ok]: not Solipsism, or Solipsism on Prismatic.
/// - [invalid]: Solipsism on a known non-Prismatic subclass (hard-flag / save block).
/// - [needsReview]: Solipsism with empty or unrecognized subclass (flag; save OK).
enum SolipsismPrismaticStatus {
  ok,
  invalid,
  needsReview,
}

extension SolipsismPrismaticStatusX on SolipsismPrismaticStatus {
  /// True when the UI should show a Solipsism / Prismatic flag.
  bool get isFlagged =>
      this == SolipsismPrismaticStatus.invalid ||
      this == SolipsismPrismaticStatus.needsReview;

  /// True when save hard-gates must reject the build.
  bool get blocksSave => this == SolipsismPrismaticStatus.invalid;
}

/// True only for a recognized subclass key, compared case-insensitively.
bool isKnownWarlockSubclass(String subclassKey) {
  return warlockMatrixSubclassKeys.contains(subclassKey.trim().toLowerCase());
}

/// Shared Solipsism → Prismatic rule used by matrix, Fill In, Builds, save, Optimize.
SolipsismPrismaticStatus resolveSolipsismPrismatic({
  required String exoticName,
  required String subclassKey,
}) {
  if (!_sameName(exoticName, solipsismExoticName)) {
    return SolipsismPrismaticStatus.ok;
  }
  if (_sameName(subclassKey, prismaticSubclassKey)) {
    return SolipsismPrismaticStatus.ok;
  }
  if (isKnownWarlockSubclass(subclassKey)) {
    return SolipsismPrismaticStatus.invalid;
  }
  return SolipsismPrismaticStatus.needsReview;
}

/// True when Solipsism is paired with anything other than Prismatic.
///
/// Includes unknown/empty subclass (Daniel Dec 21 — flagged for review).
bool isSolipsismNotPrismatic({
  required String exoticName,
  required String subclassKey,
}) {
  return resolveSolipsismPrismatic(
    exoticName: exoticName,
    subclassKey: subclassKey,
  ).isFlagged;
}

bool _sameName(String left, String right) {
  return left.trim().toLowerCase() == right.trim().toLowerCase();
}
