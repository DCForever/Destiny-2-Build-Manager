import 'app_database.dart';

/// Web/non-IO stub for [openAppDatabaseGuarded].
Future<AppDatabase> openAppDatabaseGuarded(
  String dbPath, {
  AppDatabaseUpgradeHook? upgradeHook,
  DateTime? utcNow,
  String? stampOverride,
  bool Function()? forceSnapshotFailForTest,
  bool Function()? forceRestoreFailForTest,
  bool Function()? forceRestoreRenameFailForTest,
  Future<void> Function(AppDatabase closedDb)? beforeRestoreForTest,
  Future<void> Function()? forceCloseFailForTest,
}) =>
    throw UnsupportedError(
      'openAppDatabaseGuarded is native/IO only; use WasmDatabase on web.',
    );
