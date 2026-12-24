import 'dart:convert';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_web_host/auth/pending_auth_store.dart';
import 'package:destiny2_web_host/auth/token_codec.dart';
import 'package:destiny2_web_host/auth/token_store.dart';
import 'package:test/test.dart';

BungieTokens _sampleTokens({
  String access = 'access-token-value-xyz',
  String refresh = 'refresh-token-value-abc',
  String membership = 'M123',
}) {
  final now = DateTime.utc(2026, 7, 25, 12);
  return BungieTokens(
    accessToken: access,
    refreshToken: refresh,
    expiresAt: now.add(const Duration(hours: 1)),
    refreshExpiresAt: now.add(const Duration(days: 90)),
    bungieMembershipId: membership,
  );
}

void main() {
  group('MemoryTokenStore US1', () {
    test('write then read round-trips membership and tokens', () async {
      final store = MemoryTokenStore();
      final tokens = _sampleTokens();
      await store.write(tokens);
      final read = await store.read();
      expect(read, isNotNull);
      expect(read!.accessToken, tokens.accessToken);
      expect(read.refreshToken, tokens.refreshToken);
      expect(read.bungieMembershipId, 'M123');
      expect(read.expiresAt, tokens.expiresAt);
      expect(read.refreshExpiresAt, tokens.refreshExpiresAt);
    });

    test('clear empties store', () async {
      final store = MemoryTokenStore();
      await store.write(_sampleTokens());
      await store.clear();
      expect(await store.read(), isNull);
    });
  });

  group('LocalStorageTokenStore US1', () {
    test('round-trip via WebStringStorage (not SQLite)', () async {
      final memory = MemoryWebStringStorage();
      final store = LocalStorageTokenStore(storage: memory);
      final tokens = _sampleTokens();
      await store.write(tokens);

      expect(memory.getItem(kBungieTokenStorageKey), isNotNull);
      expect(
        memory.getItem(kBungieTokenStorageKey)!.contains('access-token-value'),
        isTrue,
      );

      final read = await store.read();
      expect(read!.bungieMembershipId, 'M123');
      expect(read.accessToken, tokens.accessToken);

      await store.clear();
      expect(await store.read(), isNull);
      expect(memory.getItem(kBungieTokenStorageKey), isNull);
    });

    test('corrupt JSON yields null', () async {
      final memory = MemoryWebStringStorage();
      memory.setItem(kBungieTokenStorageKey, '{not-json');
      final store = LocalStorageTokenStore(storage: memory);
      expect(await store.read(), isNull);
    });
  });

  group('token_codec', () {
    test('encode/decode stable', () {
      final tokens = _sampleTokens();
      final raw = encodeBungieTokens(tokens);
      final decoded = decodeBungieTokens(raw);
      expect(decoded?.accessToken, tokens.accessToken);
      expect(decoded?.refreshToken, tokens.refreshToken);
      expect(decoded?.bungieMembershipId, 'M123');
      expect(decoded?.expiresAt.toUtc(), tokens.expiresAt.toUtc());
      expect(decoded?.refreshExpiresAt.toUtc(), tokens.refreshExpiresAt.toUtc());
    });

    test('encode uses stable storage keys (wire format)', () {
      final tokens = _sampleTokens(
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
      expect(map['expires_at'], tokens.expiresAt.toUtc().toIso8601String());
      expect(
        map['refresh_expires_at'],
        tokens.refreshExpiresAt.toUtc().toIso8601String(),
      );
    });

    test('decodes frozen historical storage payload', () {
      // Pins localStorage JSON shape used before codec consolidation.
      const frozen =
          '{"access_token":"hist-acc-fake","refresh_token":"hist-ref-fake",'
          '"expires_at":"2026-07-25T13:00:00.000Z",'
          '"refresh_expires_at":"2026-10-23T12:00:00.000Z",'
          '"membership_id":"hist-memb-9"}';
      final decoded = decodeBungieTokens(frozen);
      expect(decoded?.accessToken, 'hist-acc-fake');
      expect(decoded?.refreshToken, 'hist-ref-fake');
      expect(decoded?.bungieMembershipId, 'hist-memb-9');
      expect(decoded?.expiresAt.toUtc(), DateTime.utc(2026, 7, 25, 13));
      expect(decoded?.refreshExpiresAt.toUtc(), DateTime.utc(2026, 10, 23, 12));
    });

    test('corrupt JSON returns null', () {
      expect(decodeBungieTokens('{not json'), isNull);
      expect(decodeBungieTokens('{"access_token":"x"}'), isNull);
      expect(decodeBungieTokens(null), isNull);
      expect(decodeBungieTokens(''), isNull);
    });

    test('empty refresh_token still decodes (Bungie Public clients)', () {
      final tokens = _sampleTokens(refresh: '');
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, tokens.accessToken);
      expect(decoded?.refreshToken, isEmpty);
      expect(decoded?.bungieMembershipId, tokens.bungieMembershipId);
    });

    test('omitted refresh_token key still decodes', () {
      final now = DateTime.utc(2026, 7, 25, 12);
      final raw = jsonEncode({
        'access_token': 'acc-only',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(hours: 1)).toIso8601String(),
        'membership_id': 'm-only',
      });
      final decoded = decodeBungieTokens(raw);
      expect(decoded?.accessToken, 'acc-only');
      expect(decoded?.refreshToken, isEmpty);
      expect(decoded?.bungieMembershipId, 'm-only');
    });
  });

  group('PendingAuthStore', () {
    test('session storage pending round-trip', () async {
      final memory = MemoryWebStringStorage();
      final store = SessionStoragePendingAuthStore(storage: memory);
      final pending = OAuthPendingAuth(
        state: 'state-1',
        codeVerifier: 'verifier-1' * 4,
        redirectUri: 'https://127.0.0.1:8080/auth/callback',
        createdAt: DateTime.utc(2026, 7, 25),
      );
      await store.write(pending);
      final read = await store.read();
      expect(read!.state, 'state-1');
      expect(read.codeVerifier, pending.codeVerifier);
      expect(read.redirectUri, pending.redirectUri);
      await store.clear();
      expect(await store.read(), isNull);
    });
  });
}
