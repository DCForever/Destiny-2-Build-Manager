/// Sanitizes a Bungie manifest version string for use as a single path segment.
///
/// Parity with product `versionToDirName` in `src/lib/manifest/cachePaths.ts`:
/// replace any run of characters outside `[A-Za-z0-9._-]` with `_`.
/// Rejects empty or dot-only traversal segments (`.`, `..`).
String versionToDirName(String version) {
  final sanitized = version.replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
  if (sanitized.isEmpty || RegExp(r'^\.+$').hasMatch(sanitized)) {
    throw ArgumentError.value(
      version,
      'version',
      'Invalid manifest version path segment',
    );
  }
  return sanitized;
}
