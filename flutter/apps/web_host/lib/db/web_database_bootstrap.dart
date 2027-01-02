/// Bootstrap: tab lock → open Drift only for writer (DART-043).
library;

import 'dart:async';

import 'package:destiny2_db/destiny2_db.dart';

import 'tab_lock_backend.dart';
import 'tab_writer_lock.dart';
import 'web_database_opener.dart';
import 'web_db_status.dart';

/// Owns lock + optional [AppDatabase] for the Jaspr web host.
class WebDatabaseBootstrap {
  WebDatabaseBootstrap({
    required TabLockBackend lockBackend,
    required WebDatabaseOpener opener,
    String? tabId,
    this.heartbeatInterval = const Duration(seconds: 2),
  })  : _opener = opener,
        _coordinator = TabWriterCoordinator(
          backend: lockBackend,
          tabId: tabId ?? generateTabId(),
        );

  final WebDatabaseOpener _opener;
  final TabWriterCoordinator _coordinator;
  final Duration heartbeatInterval;

  final _statusController = StreamController<WebDbSessionStatus>.broadcast();

  WebDbSessionStatus _status = WebDbSessionStatus.loadingWriter;
  AppDatabase? _database;
  Future<WebDbSessionStatus>? _startFuture;
  Timer? _heartbeatTimer;
  bool _disposed = false;
  bool _refreshInFlight = false;

  Stream<WebDbSessionStatus> get statusStream => _statusController.stream;
  WebDbSessionStatus get status => _status;
  AppDatabase? get database => _database;
  String get tabId => _coordinator.tabId;

  void _emit(WebDbSessionStatus next) {
    _status = next;
    if (!_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    if (_disposed || heartbeatInterval <= Duration.zero) return;
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      unawaited(_tickHeartbeat());
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _tickHeartbeat() async {
    if (_disposed || _refreshInFlight) return;
    if (_coordinator.role != WebDbRole.writer) {
      _stopHeartbeat();
      return;
    }
    _refreshInFlight = true;
    try {
      final nextRole = await _coordinator.refresh();
      if (_disposed) return;
      if (nextRole != WebDbRole.writer) {
        _stopHeartbeat();
        final db = _database;
        _database = null;
        if (db != null) {
          try {
            await db.close();
          } catch (_) {}
        }
        _emit(
          WebDbSessionStatus(
            phase: WebDbPhase.ready,
            role: WebDbRole.blocked,
            tabId: tabId,
          ),
        );
      }
    } catch (_) {
      // Transient backend failure — next heartbeat tick retries.
    } finally {
      _refreshInFlight = false;
    }
  }

  /// Acquire writer lock; open DB only if writer.
  ///
  /// Safe to call multiple times — concurrent callers share one future.
  Future<WebDbSessionStatus> start() {
    return _startFuture ??= _startOnce();
  }

  Future<WebDbSessionStatus> _startOnce() async {
    _emit(
      WebDbSessionStatus(
        phase: WebDbPhase.loading,
        role: WebDbRole.writer,
        tabId: tabId,
      ),
    );

    try {
      final role = await _coordinator.acquire();

      if (role == WebDbRole.blocked) {
        _emit(
          WebDbSessionStatus(
            phase: WebDbPhase.ready,
            role: WebDbRole.blocked,
            tabId: tabId,
          ),
        );
        return _status;
      }

      _startHeartbeat();

      final opened = await _opener.open();
      if (_disposed) {
        await opened.database.close();
        await _coordinator.release();
        return _status;
      }
      _database = opened.database;

      // Touch schema so migrations / ensure* run.
      await _database!.listUserTableNames();

      if (_disposed) {
        final db = _database;
        _database = null;
        await db?.close();
        await _coordinator.release();
        return _status;
      }

      _emit(
        WebDbSessionStatus(
          phase: WebDbPhase.ready,
          role: WebDbRole.writer,
          storageImplementation: opened.storageImplementation,
          missingFeatures: opened.missingFeatures,
          tabId: tabId,
        ),
      );
      return _status;
    } catch (e) {
      _stopHeartbeat();
      final openedDb = _database;
      _database = null;
      if (openedDb != null) {
        try {
          await openedDb.close();
        } catch (_) {}
      }
      if (_coordinator.role == WebDbRole.writer) {
        try {
          await _coordinator.release();
        } catch (_) {}
      }
      _emit(
        WebDbSessionStatus(
          phase: WebDbPhase.error,
          role: _coordinator.role ?? WebDbRole.writer,
          errorMessage: e.toString(),
          tabId: tabId,
        ),
      );
      return _status;
    }
  }

  /// Release lock and close DB if open.
  Future<void> dispose() async {
    _disposed = true;
    _stopHeartbeat();
    await _coordinator.release();
    final db = _database;
    _database = null;
    await db?.close();
    await _statusController.close();
  }
}
