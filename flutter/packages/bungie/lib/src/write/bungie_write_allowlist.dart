import '../bungie_errors.dart';

/// Path suffixes of the four Apply write endpoints.
///
/// Matched with [String.endsWith] so both relative Platform paths
/// (`/Destiny2/Actions/...`) and `/Platform/Destiny2/Actions/...` work.
///
/// Do not add dismantle, paid (non-Free) socket-plug actions, postmaster pull,
/// lock/track state, or any other write surface here.
const List<String> kAllowedBungieWritePathSuffixes = <String>[
  '/Destiny2/Actions/Items/TransferItem/',
  '/Destiny2/Actions/Items/EquipItem/',
  '/Destiny2/Actions/Items/EquipItems/',
  '/Destiny2/Actions/Items/InsertSocketPlugFree/',
];

/// OAuth token endpoint path suffix (Bungie registers it lowercase).
const String kAllowedBungieOAuthTokenPathSuffix =
    '/platform/app/oauth/token/';

/// True when [path] is one of the four Apply write endpoints.
bool isAllowedBungieWritePath(String path) {
  for (final suffix in kAllowedBungieWritePathSuffixes) {
    if (path.endsWith(suffix)) return true;
  }
  return false;
}

/// True when [path] is the Bungie OAuth token endpoint.
bool isAllowedBungieOAuthTokenPath(String path) {
  return path.toLowerCase().endsWith(kAllowedBungieOAuthTokenPathSuffix);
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
