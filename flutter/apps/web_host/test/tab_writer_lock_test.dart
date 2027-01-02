import 'package:destiny2_web_host/db/tab_lock_backend.dart';
import 'package:destiny2_web_host/db/tab_writer_lock.dart';
import 'package:destiny2_web_host/db/web_database_bootstrap.dart';
import 'package:destiny2_web_host/db/web_database_opener.dart';
import 'package:destiny2_web_host/db/web_db_status.dart';
import 'package:test/test.dart';

void main() {
  group('TabWriterCoordinator', () {
    late MemoryTabLockBackend backend;

    setUp(() {
      backend = MemoryTabLockBackend();
    });

    test('first acquire is writer', () async {
      final a = TabWriterCoordinator(backend: backend, tabId: 'a');
      expect(await a.acquire(), WebDbRole.writer);
    });

    test('second concurrent tab is blocked', () async {
      final a = TabWriterCoordinator(backend: backend, tabId: 'a');
      final b = TabWriterCoordinator(backend: backend, tabId: 'b');
      expect(await a.acquire(), WebDbRole.writer);
      expect(await b.acquire(), WebDbRole.blocked);
    });

    test('after release, another tab can become writer', () async {
      final a = TabWriterCoordinator(backend: backend, tabId: 'a');
      final b = TabWriterCoordinator(backend: backend, tabId: 'b');
      await a.acquire();
      await a.release();
      expect(await b.acquire(), WebDbRole.writer);
    });

    test('expired lock can be taken over', () async {
      var now = DateTime.utc(2026, 1, 1, 12);
      final timed = MemoryTabLockBackend(
        ttl: const Duration(seconds: 5),
        clock: () => now,
      );
      final a = TabWriterCoordinator(backend: timed, tabId: 'a');
      final b = TabWriterCoordinator(backend: timed, tabId: 'b');
      expect(await a.acquire(), WebDbRole.writer);
      now = now.add(const Duration(seconds: 6));
      expect(await b.acquire(), WebDbRole.writer);
    });
  });

  group('WebDatabaseBootstrap', () {
    test('writer opens database via opener', () async {
      final backend = MemoryTabLockBackend();
      final opener = FakeWebDatabaseOpener(storageImplementation: 'opfsLocks');
      final boot = WebDatabaseBootstrap(
        lockBackend: backend,
        opener: opener,
        tabId: 'writer-tab',
      );
      final status = await boot.start();
      expect(status.role, WebDbRole.writer);
      expect(status.phase, WebDbPhase.ready);
      expect(status.storageImplementation, 'opfsLocks');
      expect(opener.openCount, 1);
      expect(boot.database, isNotNull);
      await boot.dispose();
    });

    test('blocked tab does not open database', () async {
      final backend = MemoryTabLockBackend();
      final openerA = FakeWebDatabaseOpener();
      final openerB = FakeWebDatabaseOpener();
      final a = WebDatabaseBootstrap(
        lockBackend: backend,
        opener: openerA,
        tabId: 'a',
      );
      final b = WebDatabaseBootstrap(
        lockBackend: backend,
        opener: openerB,
        tabId: 'b',
      );
      await a.start();
      final statusB = await b.start();
      expect(statusB.role, WebDbRole.blocked);
      expect(statusB.phase, WebDbPhase.ready);
      expect(statusB.summaryLine, contains('blocked'));
      expect(openerB.openCount, 0);
      expect(b.database, isNull);
      await a.dispose();
      await b.dispose();
    });
  });

  group('WebDbSessionStatus copy', () {
    test('blocked summary mentions another tab', () {
      const s = WebDbSessionStatus(
        phase: WebDbPhase.ready,
        role: WebDbRole.blocked,
      );
      expect(s.summaryLine, contains('another tab'));
      expect(s.roleLabel, 'Role: blocked');
    });

    test('writer ready summary includes storage', () {
      const s = WebDbSessionStatus(
        phase: WebDbPhase.ready,
        role: WebDbRole.writer,
        storageImplementation: 'sharedIndexedDb',
      );
      expect(s.summaryLine, contains('writer'));
      expect(s.summaryLine, contains('sharedIndexedDb'));
      expect(s.roleLabel, 'Role: writer');
    });
  });

  group('AUDIT-20261231-BUG-09 writer lock heartbeat, error release, and entropy', () {
    test('writer heartbeat keeps lock alive past TTL so second tab stays blocked', () async {
      var now = DateTime.utc(2026, 1, 1, 12);
      final timed = MemoryTabLockBackend(
        ttl: const Duration(milliseconds: 80),
        clock: () => now,
      );
      final openerA = FakeWebDatabaseOpener();
      final openerB = FakeWebDatabaseOpener();
      final a = WebDatabaseBootstrap(
        lockBackend: timed,
        opener: openerA,
        tabId: 'tab-a',
        heartbeatInterval: const Duration(milliseconds: 20),
      );
      final b = WebDatabaseBootstrap(
        lockBackend: timed,
        opener: openerB,
        tabId: 'tab-b',
        heartbeatInterval: const Duration(milliseconds: 20),
      );

      final statusA = await a.start();
      expect(statusA.role, WebDbRole.writer);

      // Advance logical clock in steps smaller than TTL while letting the
      // heartbeat timer tick; total elapsed exceeds TTL (150ms > 80ms).
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(milliseconds: 30));
        await Future<void>.delayed(const Duration(milliseconds: 35));
      }

      final statusB = await b.start();
      expect(
        statusB.role,
        WebDbRole.blocked,
        reason: 'active writer heartbeat must prevent lock expiry and takeover',
      );
      expect(openerB.openCount, 0);

      await a.dispose();
      await b.dispose();
    });

    test('releases lock when opener.open() throws', () async {
      final backend = MemoryTabLockBackend();
      final failingOpener = _ThrowingWebDatabaseOpener();
      final boot = WebDatabaseBootstrap(
        lockBackend: backend,
        opener: failingOpener,
        tabId: 'tab-fail',
        heartbeatInterval: const Duration(milliseconds: 50),
      );

      final status = await boot.start();
      expect(status.phase, WebDbPhase.error);
      expect(
        await backend.isHeldBy(kWebAppDbWriterLockName, 'tab-fail'),
        isFalse,
        reason: 'writer lock must be released when DB open throws',
      );
      await boot.dispose();
    });

    test('generateTabId produces distinct ids for identical timestamps', () {
      DateTime fixedClock() => DateTime.utc(2026, 1, 1, 12, 0, 0);
      final ids = {for (var i = 0; i < 20; i++) generateTabId(fixedClock)};
      expect(
        ids.length,
        greaterThan(1),
        reason: 'generateTabId must include random entropy beyond timestamp',
      );
    });

    test('heartbeat transitions to blocked and closes DB when another tab takes over lock', () async {
      var now = DateTime.utc(2026, 1, 1, 12);
      final timed = MemoryTabLockBackend(
        ttl: const Duration(milliseconds: 50),
        clock: () => now,
      );
      final boot = WebDatabaseBootstrap(
        lockBackend: timed,
        opener: FakeWebDatabaseOpener(),
        tabId: 'tab-a',
        heartbeatInterval: const Duration(milliseconds: 25),
      );

      final initial = await boot.start();
      expect(initial.role, WebDbRole.writer);
      expect(boot.database, isNotNull);

      // Simulate tab-a frozen past TTL while tab-b acquires the lock.
      now = now.add(const Duration(seconds: 1));
      final stolen = await timed.tryAcquire(kWebAppDbWriterLockName, 'tab-b');
      expect(stolen, isTrue);

      // Wait for tab-a's next heartbeat tick to observe lock loss.
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(boot.status.role, WebDbRole.blocked);
      expect(boot.database, isNull);
      await boot.dispose();
    });
  });
}

class _ThrowingWebDatabaseOpener implements WebDatabaseOpener {
  @override
  Future<WebDatabaseOpenResult> open() async {
    throw StateError('simulated wasm open failure');
  }
}
