import '../bungie_errors.dart';

/// Canonical Platform path for the Bungie API root (trailing slash omitted).
const String kBungiePlatformPathPrefix = '/Platform';

/// Exact Apply write endpoint paths under [kBungiePlatformPathPrefix].
///
/// Relative call-site paths (`/Destiny2/Actions/...`) are normalized to these
/// before comparison. Do not add dismantle, paid (non-Free) socket-plug
/// actions, postmaster pull, lock/track state, or any other write surface.
const List<String> kAllowedBungieWritePaths = <String>[
  '/Platform/Destiny2/Actions/Items/TransferItem/',
  '/Platform/Destiny2/Actions/Items/EquipItem/',
  '/Platform/Destiny2/Actions/Items/EquipItems/',
  '/Platform/Destiny2/Actions/Items/InsertSocketPlugFree/',
];

/// Exact OAuth token endpoint path (Bungie registers it lowercase).
const String kAllowedBungieOAuthTokenPath = '/platform/app/oauth/token/';

/// Normalize a request path for allowlist comparison.
///
/// - Ensures a leading and trailing `/`
/// - Maps relative Platform actions (`/Destiny2/...`) onto `/Platform/Destiny2/...`
/// - Does **not** treat a prefixed path (`/evil/Destiny2/...`) as relative
String normalizeBungieAllowlistPath(String path) {
  var normalized = path.trim();
  if (normalized.isEmpty) return '/';
  if (!normalized.startsWith('/')) {
    normalized = '/$normalized';
  }
  if (!normalized.endsWith('/')) {
    normalized = '$normalized/';
  }
  if (normalized.startsWith('/Destiny2/')) {
    return '$kBungiePlatformPathPrefix$normalized';
  }
  return normalized;
}

/// True when [path] is exactly one of the four Apply write endpoints.
bool isAllowedBungieWritePath(String path) {
  final normalized = normalizeBungieAllowlistPath(path);
  for (final allowed in kAllowedBungieWritePaths) {
    if (normalized == allowed) return true;
  }
  return false;
}

/// True when [path] is exactly the Bungie OAuth token endpoint.
bool isAllowedBungieOAuthTokenPath(String path) {
  final normalized = normalizeBungieAllowlistPath(path).toLowerCase();
  return normalized == kAllowedBungieOAuthTokenPath;
}

/// True when a non-GET request to [path] is permitted in production.
bool isAllowedBungieNonGetPath(String path) {
  return isAllowedBungieWritePath(path) || isAllowedBungieOAuthTokenPath(path);
}

/// Throws [BungieDisallowedWriteException] when [method] is non-GET and
/// [path] is outside the production write allowlist.
///
/// GET is always allowed. Call before any network I/O.
void assertAllowedBungieNonGet({
  required String method,
  required String path,
}) {
  if (method.toUpperCase() == 'GET') return;
  if (isAllowedBungieNonGetPath(path)) return;
  throw BungieDisallowedWriteException(method: method, path: path);
}
