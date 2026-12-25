import 'dart:convert';
import 'dart:io';

import 'package:destiny2_app/destiny2_app.dart'
    show decodeBungieTokens, encodeBungieTokens;
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_db/destiny2_db.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

BungieTokens sampleTokens({
  String access = 'access-token-SECRET-aaa',
  String refresh = 'refresh-token-SECRET-bbb',
  String membership = 'memb-999',
}) {
  final now = DateTime.utc(2026, 7, 24, 12);
  return BungieTokens(
    accessToken: access,
    refreshToken: refresh,
    expiresAt: now.add(const Duration(hours: 1)),
    refreshExpiresAt: now.add(const Duration(days: 90)),
    bungieMembershipId: membership,
  );
}

/// Mirrors [SecureTokenStore] corrupt/empty behavior without Credential Locker.
class InMemorySecureStore implements TokenStore {
  String? raw;
  int clearSecureOnlyCalls = 0;

  @override
  Future<BungieTokens?> read() async {
    if (raw == null || raw!.trim().isEmpty) return null;
    final decoded = decodeBungieTokens(raw);
    if (decoded == null) {
      throw const TokenStoreCorruptException();
    }
    return decoded;
  }

  @override
  Future<BungieTokens?> readSecureOnly() async => read();

  @override
  Future<void> write(BungieTokens tokens) async {
    raw = encodeBungieTokens(tokens);
  }

  @override
  Future<void> clear() async {
    raw = null;
  }

  @override
  Future<void> clearSecureOnly() async {
    clearSecureOnlyCalls += 1;
    raw = null;
  }

  @override
  Future<void> deleteLegacySidecarIfPresent() async {}
}

/// Empty until written; then read-back returns different secrets (verify fail).
class MismatchReadBackStore implements TokenStore {
  bool _written = false;
  int clearSecureOnlyCalls = 0;

  @override
  Future<BungieTokens?> read() async {
    if (!_written) return null;
    return sampleTokens(
      access: 'other-access-SECRET',
      refresh: 'other-refresh-SECRET',
    );
  }

  @override
  Future<BungieTokens?> readSecureOnly() async => read();

  @override
  Future<void> write(BungieTokens tokens) async {
    _written = true;
  }

  @override
  Future<void> clear() async {
    _written = false;
  }

  @override
  Future<void> clearSecureOnly() async {
    clearSecureOnlyCalls += 1;
    _written = false;
  }

  @override
  Future<void> deleteLegacySidecarIfPresent() async {}
}

enum _ReadBackFailMode { nullValue, corrupt, throwIo }

/// Empty until written; then read-back fails per [mode] (rollback coverage).
class ScriptedFailReadBackStore implements TokenStore {
  ScriptedFailReadBackStore(this.mode);

  final _ReadBackFailMode mode;
  bool _written = false;
  int clearSecureOnlyCalls = 0;

  @override
  Future<BungieTokens?> read() async {
    if (!_written) return null;
    switch (mode) {
      case _ReadBackFailMode.nullValue:
        return null;
      case _ReadBackFailMode.corrupt:
        throw const TokenStoreCorruptException();
      case _ReadBackFailMode.throwIo:
        throw StateError('simulated secure-store I/O failure');
    }
  }

  @override
  Future<BungieTokens?> readSecureOnly() async => read();

  @override
  Future<void> write(BungieTokens tokens) async {
    _written = true;
  }

  @override
  Future<void> clear() async {
    _written = false;
  }

  @override
  Future<void> clearSecureOnly() async {
    clearSecureOnlyCalls += 1;
    _written = false;
  }

  @override
  Future<void> deleteLegacySidecarIfPresent() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('storage key and sidecar name pins', () {
    test('Windows Credential Locker storage key is frozen', () {
      // Literal pin: renaming kBungieTokenStorageKey must fail this test.
      expect(kBungieTokenStorageKey, 'destiny2.bungie.oauth.tokens');
    });

    test('Windows legacy sidecar file name is frozen', () {
      // Literal pin: renaming kBungieTokenFileName must fail this test.
      expect(kBungieTokenFileName, 'oauth_session.tokens.json');
    });
  });

  group('token codec', () {
    test('round-trips BungieTokens', () {
      final tokens = sampleTokens(
        access: 'rt-acc-fake',
        refresh: 'rt-ref-fake',
        membership: 'rt-memb-1',
      );
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, 'rt-acc-fake');
      expect(decoded?.refreshToken, 'rt-ref-fake');
      expect(decoded?.bungieMembershipId, 'rt-memb-1');
      expect(decoded?.expiresAt.toUtc(), DateTime.utc(2026, 7, 24, 13));
      expect(decoded?.refreshExpiresAt.toUtc(), DateTime.utc(2026, 10, 22, 12));
    });

    test('encode uses stable storage keys (wire format)', () {
      final tokens = sampleTokens(
        access: 'wire-acc-fake',
        refresh: 'wire-ref-fake',
        membership: 'wire-memb-1',
      );
      final map = jsonDecode(encodeBungieTokens(tokens)) as Map<String, dynamic>;
      expect(map.keys.toList()..sort(), [
        'access_token',
        'expires_at',
        'membership_id',
        'refresh_expires_at',
        'refresh_token',
      ]);
      expect(map['access_token'], 'wire-acc-fake');
      expect(map['refresh_token'], 'wire-ref-fake');
      expect(map['membership_id'], 'wire-memb-1');
      expect(map['expires_at'], '2026-07-24T13:00:00.000Z');
      expect(map['refresh_expires_at'], '2026-10-22T12:00:00.000Z');
    });

    test('decodes frozen historical storage payload', () {
      // Pins on-disk / Credential Locker JSON shape used before codec consolidation.
      const frozen =
          '{"access_token":"hist-acc-fake","refresh_token":"hist-ref-fake",'
          '"expires_at":"2026-07-24T13:00:00.000Z",'
          '"refresh_expires_at":"2026-10-22T12:00:00.000Z",'
          '"membership_id":"hist-memb-9"}';
      final decoded = decodeBungieTokens(frozen);
      expect(decoded?.accessToken, 'hist-acc-fake');
      expect(decoded?.refreshToken, 'hist-ref-fake');
      expect(decoded?.bungieMembershipId, 'hist-memb-9');
      expect(
        decoded?.expiresAt.toUtc().toIso8601String(),
        '2026-07-24T13:00:00.000Z',
      );
      expect(
        decoded?.refreshExpiresAt.toUtc().toIso8601String(),
        '2026-10-22T12:00:00.000Z',
      );
    });

    test('corrupt JSON returns null', () {
      expect(decodeBungieTokens('{not json'), isNull);
      expect(decodeBungieTokens('{"access_token":"x"}'), isNull);
      expect(decodeBungieTokens(null), isNull);
      expect(decodeBungieTokens(''), isNull);
    });

    test('empty refresh_token still decodes (Bungie Public clients)', () {
      final tokens = sampleTokens(
        access: 'empty-ref-acc-fake',
        refresh: '',
        membership: 'empty-ref-memb',
      );
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, 'empty-ref-acc-fake');
      expect(decoded?.refreshToken.length, 0);
      expect(decoded?.bungieMembershipId, 'empty-ref-memb');
    });

    test('omitted refresh_token key still decodes', () {
      final now = DateTime.utc(2026, 7, 24, 12);
      final raw = jsonEncode({
        'access_token': 'omit-ref-acc-fake',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(hours: 1)).toIso8601String(),
        'membership_id': 'omit-ref-memb',
      });
      final decoded = decodeBungieTokens(raw);
      expect(decoded?.accessToken, 'omit-ref-acc-fake');
      expect(decoded?.refreshToken, isEmpty);
      expect(decoded?.bungieMembershipId, 'omit-ref-memb');
    });
  });

  group('FileTokenStore + DualTokenStore hardening', () {
    test('file store round-trips under temp dir', () async {
      final dir = await Directory.systemTemp.createTemp('tok_file_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = FileTokenStore(baseDir: dir.path);
      final tokens = sampleTokens();
      await store.write(tokens);
      final read = await store.read();
      expect(read, isNotNull);
      expect(read!.accessToken, tokens.accessToken);
      expect(read.refreshToken, tokens.refreshToken);
      await store.clear();
      expect(await store.read(), isNull);
    });

    test('(a) save never creates the plaintext sidecar', () async {
      final dir = await Directory.systemTemp.createTemp('tok_no_sidecar_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final primary = InMemorySecureStore();
      final secondary = FileTokenStore(baseDir: dir.path);
      final reports = <String>[];
      final dual = DualTokenStore(
        primary: primary,
        secondary: secondary,
        report: reports.add,
      );
      final tokens = sampleTokens(access: 'save-acc-SECRET', refresh: 'save-ref-SECRET');
      await dual.write(tokens);

      final sidecar = File(p.join(dir.path, kBungieTokenFileName));
      expect(await sidecar.exists(), isFalse);
      expect((await primary.read())?.accessToken, 'save-acc-SECRET');
      expect(await secondary.read(), isNull);
    });

    test(
      '(b) migration happy path deletes sidecar only after verified read-back',
      () async {
        final dir = await Directory.systemTemp.createTemp('tok_mig_ok_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final primary = InMemorySecureStore();
        final secondary = FileTokenStore(baseDir: dir.path);
        final tokens = sampleTokens(
          access: 'mig-acc-SECRET',
          refresh: 'mig-ref-SECRET',
        );
        await secondary.write(tokens);
        final sidecar = File(p.join(dir.path, kBungieTokenFileName));
        expect(await sidecar.exists(), isTrue);

        final reports = <String>[];
        final dual = DualTokenStore(
          primary: primary,
          secondary: secondary,
          report: reports.add,
        );
        final recovered = await dual.read();
        expect(recovered, isNotNull);
        expect(recovered!.accessToken, 'mig-acc-SECRET');
        expect(recovered.refreshToken, 'mig-ref-SECRET');
        expect((await primary.read())?.accessToken, 'mig-acc-SECRET');
        expect(await sidecar.exists(), isFalse);
        expect(
          reports.any((m) => m.contains('migrated tokens into secure store')),
          isTrue,
        );
      },
    );

    test(
      '(c)/(1) read-back mismatch clears Locker entry and keeps sidecar',
      () async {
        final dir = await Directory.systemTemp.createTemp('tok_mig_fail_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final secondary = FileTokenStore(baseDir: dir.path);
        final tokens = sampleTokens(
          access: 'keep-acc-SECRET',
          refresh: 'keep-ref-SECRET',
        );
        await secondary.write(tokens);
        final sidecar = File(p.join(dir.path, kBungieTokenFileName));
        expect(await sidecar.exists(), isTrue);

        final primary = MismatchReadBackStore();
        final reports = <String>[];
        final dual = DualTokenStore(
          primary: primary,
          secondary: secondary,
          report: reports.add,
        );
        final recovered = await dual.read();
        expect(recovered, isNull);
        expect(await sidecar.exists(), isTrue);
        expect(await secondary.read(), isNotNull);
        // Skeptic fix 1: remove the just-written Locker payload.
        expect(primary.clearSecureOnlyCalls, 1);
        expect(await primary.read(), isNull);
        expect(
          reports.any(
            (m) => m.contains('verify failed') && m.contains('sidecar kept'),
          ),
          isTrue,
        );
        for (final msg in reports) {
          expect(msg.contains('keep-acc-SECRET'), isFalse);
          expect(msg.contains('keep-ref-SECRET'), isFalse);
        }
      },
    );

    for (final mode in _ReadBackFailMode.values) {
      test(
        'rollback: ${mode.name} read-back clears Locker and keeps sidecar',
        () async {
          final dir =
              await Directory.systemTemp.createTemp('tok_rb_${mode.name}_');
          addTearDown(() async {
            if (await dir.exists()) await dir.delete(recursive: true);
          });
          final secondary = FileTokenStore(baseDir: dir.path);
          await secondary.write(
            sampleTokens(
              access: 'rb-acc-SECRET-${mode.name}',
              refresh: 'rb-ref-SECRET-${mode.name}',
            ),
          );
          final sidecar = File(p.join(dir.path, kBungieTokenFileName));
          expect(await sidecar.exists(), isTrue);

          final primary = ScriptedFailReadBackStore(mode);
          final reports = <String>[];
          final dual = DualTokenStore(
            primary: primary,
            secondary: secondary,
            report: reports.add,
          );
          final recovered = await dual.read();
          expect(recovered, isNull);
          expect(primary.clearSecureOnlyCalls, 1);
          expect(await primary.read(), isNull);
          expect(await sidecar.exists(), isTrue);
          expect(await secondary.read(), isNotNull);
          expect(
            reports.any((m) => m.contains('sidecar kept')),
            isTrue,
          );
        },
      );
    }

    test(
      '(d) corrupt secure store is signed-out path — no plaintext fallback',
      () async {
        final dir = await Directory.systemTemp.createTemp('tok_corrupt_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final primary = InMemorySecureStore()..raw = '{not-valid-json';
        final secondary = FileTokenStore(baseDir: dir.path);
        await secondary.write(
          sampleTokens(access: 'fallback-acc-SECRET', refresh: 'fallback-ref-SECRET'),
        );

        final dual = DualTokenStore(primary: primary, secondary: secondary);
        expect(
          () => dual.read(),
          throwsA(
            isA<TokenStoreCorruptException>().having(
              (e) => e.message,
              'message',
              'Sign-in data could not be read - please sign in again',
            ),
          ),
        );
        // Sidecar must remain (never used as fallback for corrupt primary).
        expect(
          await File(p.join(dir.path, kBungieTokenFileName)).exists(),
          isTrue,
        );
      },
    );

    test('(e) no secret values appear in logs/errors (redaction)', () async {
      const access = 'access-token-SECRET-redact-xyz';
      const refresh = 'refresh-token-SECRET-redact-uvw';
      final tokens = sampleTokens(access: access, refresh: refresh);

      expect(tokens.toString().contains(access), isFalse);
      expect(tokens.toString().contains(refresh), isFalse);
      expect(tokens.toString(), contains('[redacted]'));

      const corrupt = TokenStoreCorruptException();
      expect(corrupt.toString(), isNot(contains(access)));
      expect(corrupt.toString(), isNot(contains(refresh)));
      expect(
        corrupt.toString(),
        'Sign-in data could not be read - please sign in again',
      );

      final dir = await Directory.systemTemp.createTemp('tok_redact_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final reports = <String>[];
      final dual = DualTokenStore(
        primary: MismatchReadBackStore(),
        secondary: FileTokenStore(baseDir: dir.path),
        report: reports.add,
      );
      await FileTokenStore(baseDir: dir.path).write(tokens);
      await dual.read();
      final blob = reports.join('\n');
      expect(blob.contains(access), isFalse);
      expect(blob.contains(refresh), isFalse);
      expect(blob.contains('access-token-SECRET'), isFalse);
      expect(blob.contains('refresh-token-SECRET'), isFalse);
    });

    test(
      'SecureTokenStore write/read round-trip via TestFlutterSecureStoragePlatform',
      () async {
        // FEAT-20261224-034 / AUDIT-TASK-033 — Credential Locker happy path.
        final previous = FlutterSecureStoragePlatform.instance;
        addTearDown(() {
          FlutterSecureStoragePlatform.instance = previous;
        });
        final data = <String, String>{};
        FlutterSecureStoragePlatform.instance =
            TestFlutterSecureStoragePlatform(data);
        final store = SecureTokenStore(storage: const FlutterSecureStorage());

        const access = 'fake-token-0000-access';
        const refresh = 'fake-token-0000-refresh';
        const membership = 'FAKE-membership-0000';
        final tokens = sampleTokens(
          access: access,
          refresh: refresh,
          membership: membership,
        );

        expect(await store.read(), isNull);
        await store.write(tokens);

        final loaded = await store.read();
        expect(loaded, isNotNull);
        expect(loaded!.accessToken, access);
        expect(loaded.refreshToken, refresh);
        expect(loaded.bungieMembershipId, membership);
        expect(loaded.expiresAt.toUtc(), tokens.expiresAt.toUtc());
        expect(
          loaded.refreshExpiresAt.toUtc(),
          tokens.refreshExpiresAt.toUtc(),
        );
        expect(data.containsKey(kBungieTokenStorageKey), isTrue);
        // Shape / redaction only — never print token values.
        expect(loaded.toString(), contains('[redacted]'));
        expect(loaded.toString(), isNot(contains(access)));
        expect(loaded.toString(), isNot(contains(refresh)));

        await store.clear();
        expect(await store.read(), isNull);
        expect(data.containsKey(kBungieTokenStorageKey), isFalse);
      },
    );

    test(
      '(4) SecureTokenStore garbage FlutterSecureStorage throws corrupt',
      () async {
        final previous = FlutterSecureStoragePlatform.instance;
        addTearDown(() {
          FlutterSecureStoragePlatform.instance = previous;
        });
        final data = <String, String>{
          kBungieTokenStorageKey: '{not-valid-json-SECRET-should-not-leak}',
        };
        FlutterSecureStoragePlatform.instance =
            TestFlutterSecureStoragePlatform(data);
        final store = SecureTokenStore(storage: const FlutterSecureStorage());

        await expectLater(
          store.read(),
          throwsA(
            isA<TokenStoreCorruptException>().having(
              (e) => e.message,
              'message',
              'Sign-in data could not be read - please sign in again',
            ),
          ),
        );
        // Garbage remains in fake storage until clearSecureOnly / clear.
        expect(data[kBungieTokenStorageKey], isNotNull);
      },
    );

    test(
      '(5) oversized Locker write fails rather than silently truncating',
      () async {
        final previous = FlutterSecureStoragePlatform.instance;
        addTearDown(() {
          FlutterSecureStoragePlatform.instance = previous;
        });
        final data = <String, String>{};
        FlutterSecureStoragePlatform.instance =
            TestFlutterSecureStoragePlatform(data);
        final store = SecureTokenStore(storage: const FlutterSecureStorage());

        final oversized = sampleTokens(
          access: 'A' * 3000,
          refresh: 'R' * 3000,
        );
        final encodedLen =
            utf8.encode(encodeBungieTokens(oversized)).length;
        expect(encodedLen, greaterThan(kMaxSecureTokenPayloadBytes));

        await expectLater(
          store.write(oversized),
          throwsA(isA<TokenStoreOverflowException>()),
        );
        expect(data.containsKey(kBungieTokenStorageKey), isFalse);

        // Normal-sized payload still writes.
        await store.write(sampleTokens());
        expect(data.containsKey(kBungieTokenStorageKey), isTrue);
      },
    );
  });

  group('MemoryTokenStore US1', () {
    test('write/read/clear', () async {
      final store = MemoryTokenStore();
      expect(await store.read(), isNull);

      final tokens = sampleTokens();
      await store.write(tokens);
      final loaded = await store.read();
      expect(loaded, isNotNull);
      expect(loaded!.accessToken, tokens.accessToken);
      expect(loaded.refreshToken, tokens.refreshToken);
      expect(loaded.bungieMembershipId, tokens.bungieMembershipId);

      await store.clear();
      expect(await store.read(), isNull);
    });
  });

  group('tokens not in SQLite plaintext', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dart023_token_sqlite_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('secure MemoryTokenStore write leaves app.db free of token strings',
        () async {
      final root = StorageRoot(basePath: tempDir.path);
      await root.ensureLayout();
      final db = AppDatabase.file(root.appDbPath);
      await db.customSelect('SELECT 1').get();

      const access = 'access-token-SECRET-sqlite-guard-xyz';
      const refresh = 'refresh-token-SECRET-sqlite-guard-uvw';
      final store = MemoryTokenStore();
      await store.write(
        sampleTokens(access: access, refresh: refresh),
      );

      // Touch DB after token write (as host would keep DB open).
      await db.customSelect('SELECT 1').get();
      await db.close();

      final bytes = await File(root.appDbPath).readAsBytes();
      final asString = String.fromCharCodes(bytes);
      expect(asString.contains(access), isFalse);
      expect(asString.contains(refresh), isFalse);
      expect(asString.contains('access-token-SECRET'), isFalse);
      expect(asString.contains('refresh-token-SECRET'), isFalse);

      // Store still has tokens (not in SQLite).
      final loaded = await store.read();
      expect(loaded!.accessToken, access);
      expect(loaded.refreshToken, refresh);
    });
  });
}
