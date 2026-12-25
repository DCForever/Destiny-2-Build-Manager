import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import '../theme/new_ui_tokens.dart';

/// New-UI empty surface: plain-language copy + optional CTAs.
///
/// Mirrors [CatalogEmptyState] action kinds for Catalog, styled with
/// [NewUiTokens] so it matches the Windows New UI board (not Flap/neon).
class NewUiEmptyState extends StatelessWidget {
  const NewUiEmptyState({
    super.key,
    required this.message,
    this.messageKey = const Key('new_ui_empty_message'),
    this.primaryLabel,
    this.primaryKey,
    this.onPrimary,
    this.secondaryLabel,
    this.secondaryKey,
    this.onSecondary,
  });

  /// Catalog zero-match / missing-manifest / signed-out / owned-empty helper.
  factory NewUiEmptyState.catalog({
    Key? key,
    required CatalogEmptyKind kind,
    required String message,
    VoidCallback? onClearFilters,
    VoidCallback? onReload,
    VoidCallback? onSync,
    VoidCallback? onOpenSettings,
  }) {
    final actions = _catalogActions(
      kind: kind,
      onClearFilters: onClearFilters,
      onReload: onReload,
      onSync: onSync,
      onOpenSettings: onOpenSettings,
    );
    return NewUiEmptyState(
      key: key ?? const Key('new_ui_catalog_empty'),
      message: message,
      messageKey: const Key('new_ui_catalog_empty_message'),
      primaryLabel: actions.primaryLabel,
      primaryKey: actions.primaryKey,
      onPrimary: actions.onPrimary,
      secondaryLabel: actions.secondaryLabel,
      secondaryKey: actions.secondaryKey,
      onSecondary: actions.onSecondary,
    );
  }

  /// Builds library zero-match helper.
  factory NewUiEmptyState.buildsNoMatch({
    Key? key,
    VoidCallback? onClearFilters,
  }) {
    return NewUiEmptyState(
      key: key ?? const Key('new_ui_builds_empty'),
      message: 'No builds match the current filters.',
      messageKey: const Key('new_ui_builds_empty_message'),
      primaryLabel: onClearFilters == null ? null : 'Clear filters',
      primaryKey: const Key('new_ui_builds_empty_clear_filters'),
      onPrimary: onClearFilters,
    );
  }

  /// Catalog load failure — fixed plain copy; never surfaces [error.toString()].
  factory NewUiEmptyState.catalogLoadError({
    Key? key,
    VoidCallback? onReload,
    VoidCallback? onOpenSettings,
  }) {
    return NewUiEmptyState(
      key: key ?? const Key('new_ui_catalog_error'),
      message: kNewUiCatalogLoadErrorMessage,
      messageKey: const Key('new_ui_catalog_error_message'),
      primaryLabel: onReload == null ? null : 'Reload catalog',
      primaryKey: const Key('new_ui_catalog_error_reload'),
      onPrimary: onReload,
      secondaryLabel: onOpenSettings == null ? null : 'Settings',
      secondaryKey: const Key('new_ui_catalog_error_settings'),
      onSecondary: onOpenSettings,
    );
  }

  /// Plain-language Catalog load failure (FEAT-20261224-044).
  static const String kNewUiCatalogLoadErrorMessage =
      'Catalog failed to load. Try again.';

  final String message;
  final Key messageKey;
  final String? primaryLabel;
  final Key? primaryKey;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final Key? secondaryKey;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NewUiTokens.spaceLg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                key: messageKey,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.foreground,
                  fontSize: 13.5,
                  height: 1.35,
                ),
              ),
              if (onPrimary != null || onSecondary != null) ...[
                const SizedBox(height: NewUiTokens.spaceLg),
                Wrap(
                  spacing: NewUiTokens.spaceMd,
                  runSpacing: NewUiTokens.spaceMd,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onPrimary != null && primaryLabel != null)
                      FilledButton(
                        key: primaryKey,
                        onPressed: onPrimary,
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.signal,
                          foregroundColor: tokens.panel,
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        child: Text(primaryLabel!),
                      ),
                    if (onSecondary != null && secondaryLabel != null)
                      OutlinedButton(
                        key: secondaryKey,
                        onPressed: onSecondary,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.foreground,
                          side: BorderSide(color: tokens.hairlineStrong),
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        child: Text(secondaryLabel!),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Debug-log sanitizer for Catalog load failures (and stack traces).
///
/// Redacts JSON token fields (same approach as Bungie OAuth `_snippet`),
/// Authorization / X-API-Key headers, colon and `key=value` secret shapes,
/// and URL query strings (case-insensitive scheme). Safe for [debugPrint].
String sanitizeCatalogLoadErrorForDebug(Object error) {
  var text = error.toString();

  // JSON string values — mirrors bungie_oauth_client._snippet.
  text = text.replaceAllMapped(
    RegExp(
      r'"(access_token|refresh_token|client_secret|api_key|membershipId|'
      r'membership_id|code|token)"\s*:\s*"[^"]*"',
      caseSensitive: false,
    ),
    (m) => '"${m[1]}":"[redacted]"',
  );

  // Authorization: Bearer … / Basic …
  text = text.replaceAllMapped(
    RegExp(
      r'(Authorization:\s*)(Bearer|Basic)\s+\S+',
      caseSensitive: false,
    ),
    (m) => '${m[1]}${m[2]} [redacted]',
  );

  // X-API-Key: …
  text = text.replaceAllMapped(
    RegExp(r'(X-API-Key:\s*)\S+', caseSensitive: false),
    (m) => '${m[1]}[redacted]',
  );

  // Colon forms: access_token: …, membershipId: …, client_secret: …
  text = text.replaceAllMapped(
    RegExp(
      r'\b(access_token|refresh_token|client_secret|api_key|membershipId|'
      r'membership_id|token)\s*:\s*\S+',
      caseSensitive: false,
    ),
    (m) => '${m[1]}: [redacted]',
  );

  // URLs (case-insensitive scheme); strip query strings.
  text = text.replaceAllMapped(
    RegExp(r'https?://[^\s<>\"]+', caseSensitive: false),
    (match) {
      final url = match[0]!;
      final queryAt = url.indexOf('?');
      if (queryAt < 0) return url;
      return '${url.substring(0, queryAt)}?[redacted]';
    },
  );

  // Form / query key=value secret shapes (incl. api_key=).
  text = text.replaceAllMapped(
    RegExp(
      r'(membershipId|membership_id|access_token|refresh_token|client_secret|'
      r'api_key|code|token)=([^\s&\"<>]+)',
      caseSensitive: false,
    ),
    (match) => '${match[1]}=[redacted]',
  );

  return text;
}

class _CatalogActionPair {
  const _CatalogActionPair({
    this.primaryLabel,
    this.primaryKey,
    this.onPrimary,
    this.secondaryLabel,
    this.secondaryKey,
    this.onSecondary,
  });

  final String? primaryLabel;
  final Key? primaryKey;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final Key? secondaryKey;
  final VoidCallback? onSecondary;
}

_CatalogActionPair _catalogActions({
  required CatalogEmptyKind kind,
  VoidCallback? onClearFilters,
  VoidCallback? onReload,
  VoidCallback? onSync,
  VoidCallback? onOpenSettings,
}) {
  switch (kind) {
    case CatalogEmptyKind.zeroMatch:
      return _CatalogActionPair(
        primaryLabel: onClearFilters == null ? null : 'Clear filters',
        primaryKey: const Key('new_ui_catalog_empty_clear_filters'),
        onPrimary: onClearFilters,
      );
    case CatalogEmptyKind.ownedEmpty:
      return _CatalogActionPair(
        primaryLabel: onSync == null ? null : 'Sync inventory',
        primaryKey: const Key('new_ui_catalog_empty_sync'),
        onPrimary: onSync,
        secondaryLabel: onOpenSettings == null ? null : 'Settings',
        secondaryKey: const Key('new_ui_catalog_empty_settings'),
        onSecondary: onOpenSettings,
      );
    case CatalogEmptyKind.missingManifest:
      return _CatalogActionPair(
        primaryLabel: onReload == null ? null : 'Reload catalog',
        primaryKey: const Key('new_ui_catalog_empty_reload'),
        onPrimary: onReload,
        secondaryLabel: onOpenSettings == null ? null : 'Settings',
        secondaryKey: const Key('new_ui_catalog_empty_settings'),
        onSecondary: onOpenSettings,
      );
    case CatalogEmptyKind.ownedSignedOut:
      return _CatalogActionPair(
        primaryLabel: onOpenSettings == null ? null : 'Sign in · Settings',
        primaryKey: const Key('new_ui_catalog_empty_settings'),
        onPrimary: onOpenSettings,
      );
    case CatalogEmptyKind.generic:
      return _CatalogActionPair(
        primaryLabel: onReload == null ? null : 'Reload catalog',
        primaryKey: const Key('new_ui_catalog_empty_reload'),
        onPrimary: onReload,
      );
  }
}
