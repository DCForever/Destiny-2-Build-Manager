import 'dart:convert';

import 'package:destiny2_app/destiny2_app.dart'
    show decodeBungieTokens, encodeBungieTokens;
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_web_host/auth/pending_auth_store.dart';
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
  group('storage key pin', () {
    test('web localStorage key is frozen', () {
      // Literal pin: renaming kBungieTokenStorageKey must fail this test.
      expect(kBungieTokenStorageKey, 'destiny2.bungie.oauth.tokens');
    });
  });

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
      final tokens = _sampleTokens(
        access: 'web-rt-acc-fake',
        refresh: 'web-rt-ref-fake',
        membership: 'web-rt-memb',
      );
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, 'web-rt-acc-fake');
      expect(decoded?.refreshToken, 'web-rt-ref-fake');
      expect(decoded?.bungieMembershipId, 'web-rt-memb');
      expect(decoded?.expiresAt.toUtc(), DateTime.utc(2026, 7, 25, 13));
      expect(decoded?.refreshExpiresAt.toUtc(), DateTime.utc(2026, 10, 23, 12));
    });

    test('encode uses stable storage keys (wire format)', () {
      final tokens = _sampleTokens(
        access: 'web-wire-acc-fake',
        refresh: 'web-wire-ref-fake',
        membership: 'web-wire-memb',
      );
      final map = jsonDecode(encodeBungieTokens(tokens)) as Map<String, dynamic>;
      expect(map.keys.toList()..sort(), [
        'access_token',
        'expires_at',
        'membership_id',
        'refresh_expires_at',
        'refresh_token',
      ]);
      expect(map['access_token'], 'web-wire-acc-fake');
      expect(map['refresh_token'], 'web-wire-ref-fake');
      expect(map['membership_id'], 'web-wire-memb');
      expect(map['expires_at'], '2026-07-25T13:00:00.000Z');
      expect(map['refresh_expires_at'], '2026-10-23T12:00:00.000Z');
    });

    test('decodes frozen historical storage payload', () {
      // Pins localStorage JSON shape used before codec consolidation.
      const frozen =
          '{"access_token":"web-hist-acc-fake","refresh_token":"web-hist-ref-fake",'
          '"expires_at":"2026-07-25T13:00:00.000Z",'
          '"refresh_expires_at":"2026-10-23T12:00:00.000Z",'
          '"membership_id":"web-hist-memb"}';
      final decoded = decodeBungieTokens(frozen);
      expect(decoded?.accessToken, 'web-hist-acc-fake');
      expect(decoded?.refreshToken, 'web-hist-ref-fake');
      expect(decoded?.bungieMembershipId, 'web-hist-memb');
      expect(
        decoded?.expiresAt.toUtc().toIso8601String(),
        '2026-07-25T13:00:00.000Z',
      );
      expect(
        decoded?.refreshExpiresAt.toUtc().toIso8601String(),
        '2026-10-23T12:00:00.000Z',
      );
    });

    test('corrupt JSON returns null', () {
      expect(decodeBungieTokens('{not json'), isNull);
      expect(decodeBungieTokens('{"access_token":"x"}'), isNull);
      expect(decodeBungieTokens(null), isNull);
      expect(decodeBungieTokens(''), isNull);
    });

    test('empty refresh_token still decodes (Bungie Public clients)', () {
      final tokens = _sampleTokens(
        access: 'web-empty-ref-acc',
        refresh: '',
        membership: 'web-empty-ref-memb',
      );
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, 'web-empty-ref-acc');
      expect(decoded?.refreshToken.length, 0);
      expect(decoded?.bungieMembershipId, 'web-empty-ref-memb');
    });

    test('omitted refresh_token key still decodes', () {
      final now = DateTime.utc(2026, 7, 25, 12);
      final raw = jsonEncode({
        'access_token': 'web-omit-ref-acc',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(hours: 1)).toIso8601String(),
        'membership_id': 'web-omit-ref-memb',
      });
      final decoded = decodeBungieTokens(raw);
      expect(decoded?.accessToken, 'web-omit-ref-acc');
      expect(decoded?.refreshToken, isEmpty);
      expect(decoded?.bungieMembershipId, 'web-omit-ref-memb');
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
