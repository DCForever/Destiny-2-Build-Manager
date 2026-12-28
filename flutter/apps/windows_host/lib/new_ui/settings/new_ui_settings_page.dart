import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:flutter/material.dart';

import '../../auth/windows_oauth_session.dart';
import '../../settings/bulk_fill_in_enabled_controller.dart';
import '../../settings/legacy_db_import_controller.dart';
import '../theme/new_ui_button_style.dart';
import '../theme/new_ui_tokens.dart';
import 'new_ui_account_panel.dart';

/// New-UI Settings: two columns — connection/data left, features/appearance right.
///
/// New UI is the only Settings chrome. Feature rows only for real gates
/// (Bulk Fill In). Synergy-driven Fill In, Gap report, and Saved filter
/// collections have no Settings-persisted gate today — omitted. No
/// oauth_account_card.dart edits.
class NewUiSettingsPage extends StatelessWidget {
  const NewUiSettingsPage({
    super.key,
    required this.session,
    required this.inventorySignedIn,
    required this.inventoryLastSyncLabel,
    required this.inventorySyncing,
    required this.onSyncInventory,
    required this.matrixPathLabel,
    required this.matrixStatus,
    required this.onChangeMatrixFile,
    required this.dimArmorStatus,
    required this.dimWeaponsStatus,
    required this.onImportDimArmorCsv,
    required this.onImportDimWeaponsCsv,
    required this.onImportLegacyDb,
    required this.legacyImport,
    required this.onApplyLegacyDb,
    required this.bulkFillIn,
    required this.onBulkFillInChanged,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.manifestStatus,
    required this.manifestLoading,
    required this.manifestRefreshing,
    required this.onRefreshManifest,
    this.manifestError,
    this.manifestMessage,
    this.onOpenAutoBackupCleanup,
    this.autoBackupAttentionMessage,
    this.autoBackupBannerEnabled = true,
    this.onAutoBackupBannerEnabledChanged,
  });

  final WindowsOAuthSession session;
  final bool inventorySignedIn;
  final String inventoryLastSyncLabel;
  final bool inventorySyncing;
  final VoidCallback onSyncInventory;
  final String matrixPathLabel;
  final String matrixStatus;
  final VoidCallback onChangeMatrixFile;
  final String dimArmorStatus;
  final String dimWeaponsStatus;
  final VoidCallback onImportDimArmorCsv;
  final VoidCallback onImportDimWeaponsCsv;
  final VoidCallback onImportLegacyDb;
  final LegacyDbImportController legacyImport;
  final VoidCallback onApplyLegacyDb;
  final BulkFillInEnabledController bulkFillIn;
  final ValueChanged<bool> onBulkFillInChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ManifestStatus? manifestStatus;
  final bool manifestLoading;
  final bool manifestRefreshing;
  final Object? manifestError;
  final String? manifestMessage;
  final VoidCallback onRefreshManifest;
  final VoidCallback? onOpenAutoBackupCleanup;
  final String? autoBackupAttentionMessage;
  final bool autoBackupBannerEnabled;
  final ValueChanged<bool>? onAutoBackupBannerEnabledChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return ColoredBox(
      key: const Key('new_ui_settings_page'),
      color: tokens.panel,
      child: ListView(
        padding: const EdgeInsets.all(NewUiTokens.spaceLg),
        children: [
          Text(
            'Settings',
            style: TextStyle(
              color: tokens.foreground,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          const SizedBox(height: NewUiTokens.spaceXs),
          Text(
            'Connection, data and features. Sign-in lives first, and sign-out '
            'is clearly separate.',
            style: TextStyle(color: tokens.muted, fontSize: 12.5),
          ),
          const SizedBox(height: NewUiTokens.spaceLg),
          LayoutBuilder(
            builder: (context, constraints) {
              final left = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NewUiAccountPanel(session: session),
                  const SizedBox(height: NewUiTokens.spaceMd),
                  ListenableBuilder(
                    listenable: legacyImport,
                    builder: (context, _) => _InventoryCard(
                      signedIn: inventorySignedIn,
                      lastSyncLabel: inventoryLastSyncLabel,
                      syncing: inventorySyncing,
                      onSync: onSyncInventory,
                      dimArmorStatus: dimArmorStatus,
                      dimWeaponsStatus: dimWeaponsStatus,
                      onImportDimArmorCsv: onImportDimArmorCsv,
                      onImportDimWeaponsCsv: onImportDimWeaponsCsv,
                      onImportLegacyDb: onImportLegacyDb,
                      legacyImport: legacyImport,
                      onApplyLegacyDb: onApplyLegacyDb,
                    ),
                  ),
                  const SizedBox(height: NewUiTokens.spaceMd),
                  _MatrixCard(
                    pathLabel: matrixPathLabel,
                    status: matrixStatus,
                    onChangeFile: onChangeMatrixFile,
                  ),
                ],
              );
              final right = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListenableBuilder(
                    listenable: bulkFillIn,
                    builder: (context, _) => _FeaturesCard(
                      bulkFillIn: bulkFillIn,
                      onBulkFillInChanged: onBulkFillInChanged,
                    ),
                  ),
                  if (onOpenAutoBackupCleanup != null) ...[
                    const SizedBox(height: NewUiTokens.spaceMd),
                    _AutoBackupCleanupCard(
                      attentionMessage: autoBackupAttentionMessage,
                      onOpen: onOpenAutoBackupCleanup!,
                      bannerEnabled: autoBackupBannerEnabled,
                      onBannerEnabledChanged: onAutoBackupBannerEnabledChanged,
                    ),
                  ],
                  const SizedBox(height: NewUiTokens.spaceMd),
                  _AppearanceCard(
                    themeMode: themeMode,
                    onThemeModeChanged: onThemeModeChanged,
                  ),
                  const SizedBox(height: NewUiTokens.spaceMd),
                  _ManifestCard(
                    status: manifestStatus,
                    loading: manifestLoading,
                    refreshing: manifestRefreshing,
                    error: manifestError,
                    message: manifestMessage,
                    onRefresh: onRefreshManifest,
                  ),
                ],
              );
              if (constraints.maxWidth < 900) {
                return Column(
                  children: [
                    left,
                    const SizedBox(height: NewUiTokens.spaceMd),
                    right,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: left),
                  const SizedBox(width: NewUiTokens.spaceMd),
                  Expanded(child: right),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _InventoryCard extends StatelessWidget {
  const _InventoryCard({
    required this.signedIn,
    required this.lastSyncLabel,
    required this.syncing,
    required this.onSync,
    required this.dimArmorStatus,
    required this.dimWeaponsStatus,
    required this.onImportDimArmorCsv,
    required this.onImportDimWeaponsCsv,
    required this.onImportLegacyDb,
    required this.legacyImport,
    required this.onApplyLegacyDb,
  });

  final bool signedIn;
  final String lastSyncLabel;
  final bool syncing;
  final VoidCallback onSync;
  final String dimArmorStatus;
  final String dimWeaponsStatus;
  final VoidCallback onImportDimArmorCsv;
  final VoidCallback onImportDimWeaponsCsv;
  final VoidCallback onImportLegacyDb;
  final LegacyDbImportController legacyImport;
  final VoidCallback onApplyLegacyDb;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final legacy = legacyImport;
    final plan = legacy.plan;
    final legacyError = legacy.errorMessage;
    final showLegacyError = legacyError != null &&
        legacyError.isNotEmpty &&
        legacy.phase == LegacyDbImportPhase.error;
    final busy = legacy.isBusy;
    return NewUiSettingsCard(
      key: const Key('new_ui_inventory_card'),
      title: 'INVENTORY SYNC',
      trailing: Text(
        'Read only',
        style: TextStyle(color: tokens.muted, fontSize: 11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Last sync: $lastSyncLabel',
            key: const Key('inventory_last_sync'),
            style: TextStyle(color: tokens.foreground, fontSize: 12.5),
          ),
          const SizedBox(height: 2),
          Text(
            'Source: Bungie profile + DIM CSV import',
            style: TextStyle(color: tokens.muted, fontSize: 12),
          ),
          const SizedBox(height: NewUiTokens.spaceMd),
          Wrap(
            spacing: NewUiTokens.spaceSm,
            runSpacing: NewUiTokens.spaceSm,
            children: [
              _Outlined(
                keyName: 'inventory_sync_now',
                label: syncing ? 'Syncing…' : 'Sync Inventory',
                onPressed: signedIn && !syncing ? onSync : null,
              ),
              _Outlined(
                keyName: 'new_ui_import_dim_csv',
                label: 'Import DIM CSV',
                onPressed: onImportDimArmorCsv,
              ),
              _Outlined(
                keyName: 'new_ui_import_dim_weapons_csv',
                label: 'Import DIM Weapons CSV',
                onPressed: onImportDimWeaponsCsv,
              ),
              _Outlined(
                keyName: 'new_ui_import_legacy_db',
                label: busy && legacy.phase == LegacyDbImportPhase.dryRunning
                    ? 'Dry-run…'
                    : 'Import legacy DB',
                onPressed: busy ? null : onImportLegacyDb,
              ),
            ],
          ),
          const SizedBox(height: NewUiTokens.spaceSm),
          Text(
            'DIM armor: $dimArmorStatus',
            key: const Key('new_ui_dim_armor_status'),
            style: TextStyle(color: tokens.muted, fontSize: 11.5),
          ),
          const SizedBox(height: 2),
          Text(
            'DIM weapons: $dimWeaponsStatus',
            key: const Key('new_ui_dim_weapons_status'),
            style: TextStyle(color: tokens.muted, fontSize: 11.5),
          ),
          if (plan != null) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            SelectableText(
              plan.summaryText,
              key: const Key('legacy_db_import_plan_summary'),
              style: TextStyle(color: tokens.foreground, fontSize: 11.5),
            ),
          ],
          if (showLegacyError) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Text(
              legacyError,
              key: const Key('legacy_db_import_error'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ],
          if (legacy.hasSuccessfulDryRun && plan?.targetExists == true) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            CheckboxListTile(
              key: const Key('legacy_db_import_confirm'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: legacy.confirmReplace,
              onChanged: busy
                  ? null
                  : (v) => legacy.setConfirmReplace(v ?? false),
              title: Text(
                'I understand existing platform app.db will be backed up '
                'and replaced',
                style: TextStyle(color: tokens.foreground, fontSize: 11.5),
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
          if (legacy.hasSuccessfulDryRun) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                key: const Key('legacy_db_import_apply'),
                onPressed:
                    (!legacy.canApply || busy) ? null : onApplyLegacyDb,
                style: newUiFilledButtonStyle(
                  context,
                  background: tokens.signal,
                  foreground: tokens.panel,
                  disabledBackground: tokens.hairlineStrong,
                ),
                child: Text(
                  legacy.phase == LegacyDbImportPhase.applying
                      ? 'Applying…'
                      : 'Apply import',
                  style: newUiButtonLabelStyle(
                    context,
                    color: tokens.panel,
                  ),
                ),
              ),
            ),
          ],
          if (legacy.phase == LegacyDbImportPhase.applied &&
              legacy.result != null) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Text(
              'Import applied to ${legacy.result!.targetPath}'
              '${legacy.result!.backupPath != null ? '\nBackup: ${legacy.result!.backupPath}' : ''}'
              '\nRestart the app to use the imported database.',
              key: const Key('legacy_db_import_success'),
              style: TextStyle(color: tokens.foreground, fontSize: 11.5),
            ),
          ],
          if (!signedIn) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Text(
              'Sign in first to sync.',
              style: TextStyle(color: tokens.muted, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _Outlined extends StatelessWidget {
  const _Outlined({
    required this.keyName,
    required this.label,
    required this.onPressed,
  });

  final String keyName;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return OutlinedButton(
      key: Key(keyName),
      onPressed: onPressed,
      style: newUiOutlinedButtonStyle(
        context,
        foreground: tokens.foreground,
        border: tokens.hairlineStrong,
      ),
      child: Text(
        label,
        style: newUiButtonLabelStyle(context, color: tokens.foreground),
      ),
    );
  }
}

class _MatrixCard extends StatelessWidget {
  const _MatrixCard({
    required this.pathLabel,
    required this.status,
    required this.onChangeFile,
  });

  final String pathLabel;
  final String status;
  final VoidCallback onChangeFile;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final loaded = pathLabel.trim().isNotEmpty;
    return NewUiSettingsCard(
      key: const Key('new_ui_matrix_card'),
      title: 'WARLOCK MATRIX',
      trailing: NewUiSettingsStatusBadge(
        label: loaded ? 'Loaded' : 'Not set',
        ok: loaded,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.panel,
              border: Border.all(color: tokens.hairline),
            ),
            child: Padding(
              padding: const EdgeInsets.all(NewUiTokens.spaceSm),
              child: Text(
                loaded ? pathLabel : 'No matrix file selected',
                key: const Key('warlock_matrix_path_field'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: newUiMonoStyle(context, color: tokens.foreground),
              ),
            ),
          ),
          const SizedBox(height: NewUiTokens.spaceSm),
          Text(
            status,
            key: const Key('new_ui_matrix_status'),
            style: TextStyle(color: tokens.muted, fontSize: 11.5),
          ),
          const SizedBox(height: NewUiTokens.spaceMd),
          Align(
            alignment: Alignment.centerLeft,
            child: _Outlined(
              keyName: 'warlock_matrix_browse',
              label: 'Change file',
              onPressed: onChangeFile,
            ),
          ),
        ],
      ),
    );
  }
}

class _AutoBackupCleanupCard extends StatelessWidget {
  const _AutoBackupCleanupCard({
    required this.onOpen,
    this.attentionMessage,
    this.bannerEnabled = true,
    this.onBannerEnabledChanged,
  });

  final VoidCallback onOpen;
  final String? attentionMessage;
  final bool bannerEnabled;
  final ValueChanged<bool>? onBannerEnabledChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final attention = (attentionMessage ?? '').trim();
    return NewUiSettingsCard(
      key: const Key('new_ui_auto_backup_cleanup_card'),
      title: 'AUTO-BACKUPS',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (attention.isNotEmpty) ...[
            Text(
              key: const Key('settings_auto_backup_attention'),
              'Auto-backups need attention: $attention',
              style: TextStyle(color: tokens.foreground, fontSize: 12.5),
            ),
            const SizedBox(height: NewUiTokens.spaceMd),
          ],
          Text(
            'Review untouched Apply auto-backups stored in app.db and delete '
            'ones you no longer need.',
            style: TextStyle(color: tokens.muted, fontSize: 12, height: 1.35),
          ),
          if (onBannerEnabledChanged != null) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            _FeatureToggle(
              tileKey: const Key('settings_auto_backup_banner_toggle'),
              title: 'Weekly cleanup banner',
              subtitle:
                  'Show at most once per 7 days when untouched backups exist.',
              value: bannerEnabled,
              loading: false,
              onChanged: onBannerEnabledChanged!,
            ),
          ],
          const SizedBox(height: NewUiTokens.spaceMd),
          Align(
            alignment: Alignment.centerLeft,
            child: _Outlined(
              keyName: 'settings_open_auto_backup_cleanup',
              label: 'Clean up auto-backed-up builds',
              onPressed: onOpen,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturesCard extends StatelessWidget {
  const _FeaturesCard({
    required this.bulkFillIn,
    required this.onBulkFillInChanged,
  });

  final BulkFillInEnabledController bulkFillIn;
  final ValueChanged<bool> onBulkFillInChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return NewUiSettingsCard(
      key: const Key('new_ui_features_card'),
      title: 'FEATURES',
      trailing: Text(
        'New features ship off by default',
        style: TextStyle(color: tokens.muted, fontSize: 11),
      ),
      child: Column(
        children: [
          _FeatureToggle(
            tileKey: const Key('settings_bulk_fill_in_toggle'),
            title: 'Bulk Fill In',
            subtitle: 'Show the Bulk Fill In action on Builds.',
            value: bulkFillIn.enabled,
            loading: bulkFillIn.loading,
            onChanged: (v) async {
              try {
                await bulkFillIn.setEnabled(v);
                onBulkFillInChanged(v);
              } catch (error, stackTrace) {
                debugPrint('Bulk Fill In setting update failed: $error');
                debugPrintStack(stackTrace: stackTrace);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _FeatureToggle extends StatelessWidget {
  const _FeatureToggle({
    required this.tileKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.loading,
    required this.onChanged,
  });

  final Key tileKey;
  final String title;
  final String subtitle;
  final bool value;
  final bool loading;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Padding(
      key: tileKey,
      padding: const EdgeInsets.symmetric(vertical: NewUiTokens.spaceSm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: tokens.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(color: tokens.muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: loading ? null : onChanged,
          ),
        ],
      ),
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    const opts = [
      (ThemeMode.system, 'System'),
      (ThemeMode.dark, 'Neutral charcoal'),
      (ThemeMode.light, 'Neutral stage'),
    ];
    return NewUiSettingsCard(
      key: const Key('new_ui_appearance_card'),
      title: 'APPEARANCE',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.panel,
          border: Border.all(color: tokens.hairlineStrong),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Row(
          children: [
            for (final opt in opts)
              Expanded(
                child: Material(
                  color: themeMode == opt.$1
                      ? tokens.panelRaised
                      : Colors.transparent,
                  child: InkWell(
                    key: Key('new_ui_appearance_${opt.$2}'),
                    onTap: () => onThemeModeChanged(opt.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: NewUiTokens.spaceSm,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: themeMode == opt.$1
                              ? tokens.hairlineStrong
                              : Colors.transparent,
                        ),
                      ),
                      child: Text(
                        opt.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: themeMode == opt.$1
                              ? tokens.foreground
                              : tokens.muted,
                          fontSize: 11.5,
                          fontWeight: themeMode == opt.$1
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ManifestCard extends StatelessWidget {
  const _ManifestCard({
    required this.status,
    required this.loading,
    required this.refreshing,
    required this.onRefresh,
    this.error,
    this.message,
  });

  final ManifestStatus? status;
  final bool loading;
  final bool refreshing;
  final VoidCallback onRefresh;
  final Object? error;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final ready = status?.entityCache != null && !loading;
    final version = status?.cachedVersion ?? '—';
    final counts = status?.entityCache?.counts ?? const <String, int>{};
    final armorSets =
        (counts['legendary-armor'] ?? 0) + (counts['exotic-armor'] ?? 0);
    return NewUiSettingsCard(
      key: const Key('new_ui_manifest_card'),
      title: 'MANIFEST',
      trailing: NewUiSettingsStatusBadge(
        label: ready ? 'Ready' : 'Pending',
        ok: ready,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Version: $version',
            key: const Key('manifest_cached_version'),
            style: TextStyle(color: tokens.foreground, fontSize: 12.5),
          ),
          const SizedBox(height: 2),
          Text(
            'Entity cache: ${ready ? 'Built' : 'Missing'}'
            '${ready ? ' · $armorSets armor sets' : ''}',
            style: TextStyle(color: tokens.muted, fontSize: 12),
          ),
          if (error != null) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Text(
              '$error',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ],
          if (message != null) ...[
            const SizedBox(height: NewUiTokens.spaceSm),
            Text(
              message!,
              key: const Key('manifest_refresh_message'),
              style: TextStyle(color: tokens.muted, fontSize: 11.5),
            ),
          ],
          const SizedBox(height: NewUiTokens.spaceMd),
          Align(
            alignment: Alignment.centerLeft,
            child: _Outlined(
              keyName: 'refresh_manifest',
              label: refreshing ? 'Refreshing…' : 'Refresh manifest',
              onPressed: (loading || refreshing) ? null : onRefresh,
            ),
          ),
        ],
      ),
    );
  }
}
