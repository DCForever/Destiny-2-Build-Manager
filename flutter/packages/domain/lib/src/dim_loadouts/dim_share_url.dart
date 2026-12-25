// Shared DIM share URL allowlist and parse helpers.
// One host allowlist for every caller. Each public API layers its own
// scheme / www / userInfo policy so no surface widens vs its prior rules.

/// Canonical DIM share host (`dim.gg`).
const kDimShareHost = 'dim.gg';
/// Optional www host accepted only by [parseDimGgShareId].
const kDimShareWwwHost = 'www.dim.gg';

/// Whether [host] is an allowed DIM share host (case-insensitive).
///
/// When [allowWww] is false (default), only [kDimShareHost] matches.
bool isDimShareHost(String host, {bool allowWww = false}) {
  final normalized = host.toLowerCase();
  if (normalized == kDimShareHost) return true;
  if (allowWww && normalized == kDimShareWwwHost) return true;
  return false;
}

/// Parse [raw] into a [Uri], optionally prepending `https://` when schemeless.
Uri? tryParseDimShareInput(
  String? raw, {
  bool prependHttpsIfMissing = false,
}) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  var candidate = trimmed;
  if (prependHttpsIfMissing && !candidate.contains('://')) {
    candidate = 'https://$candidate';
  }
  return Uri.tryParse(candidate);
}

/// Non-empty path segments of a DIM share [uri].
List<String> dimSharePathSegments(Uri uri) {
  return uri.pathSegments
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
}

/// Parse `dim.gg/<shareId>` or `dim.gg/<shareId>/…` (optional scheme).
///
/// Accepts [kDimShareHost] and [kDimShareWwwHost]. Returns null when the host
/// is not allowed or the path has no share segment. No https / userInfo gate
/// (match/cache binding only — launch uses [allowedDimShareUri]).
String? parseDimGgShareId(String? link) {
  final uri = tryParseDimShareInput(link, prependHttpsIfMissing: true);
  if (uri == null) return null;
  if (!isDimShareHost(uri.host, allowWww: true)) return null;
  final segments = dimSharePathSegments(uri);
  if (segments.isEmpty) return null;
  final shareId = segments.first.trim();
  return shareId.isEmpty ? null : shareId;
}

/// Launch-safe DIM share [Uri]: `https`, no userinfo, host exactly `dim.gg`.
///
/// Lookalikes, `http://`, other schemes, www, and trailing-dot hosts refused.
Uri? allowedDimShareUri(String? raw) {
  final uri = tryParseDimShareInput(raw, prependHttpsIfMissing: false);
  if (uri == null) return null;
  if (uri.scheme.toLowerCase() != 'https') return null;
  if (uri.userInfo.isNotEmpty) return null;
  if (!isDimShareHost(uri.host)) return null;
  return uri;
}
