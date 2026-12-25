import 'dart:convert';

import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:test/test.dart';

BungieTokens sampleTokens({
  String access = 'access-token-fake-aaa',
  String refresh = 'refresh-token-fake-bbb',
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

void main() {
  group('token codec', () {
    test('round-trips BungieTokens', () {
      final tokens = sampleTokens(
        access: 'pkg-rt-acc-fake',
        refresh: 'pkg-rt-ref-fake',
        membership: 'pkg-rt-memb',
      );
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, 'pkg-rt-acc-fake');
      expect(decoded?.refreshToken, 'pkg-rt-ref-fake');
      expect(decoded?.bungieMembershipId, 'pkg-rt-memb');
      expect(decoded?.expiresAt.toUtc(), DateTime.utc(2026, 7, 24, 13));
      expect(decoded?.refreshExpiresAt.toUtc(), DateTime.utc(2026, 10, 22, 12));
    });

    test('encode uses stable storage keys (wire format)', () {
      final tokens = sampleTokens(
        access: 'pkg-wire-acc-fake',
        refresh: 'pkg-wire-ref-fake',
        membership: 'pkg-wire-memb',
      );
      final map = jsonDecode(encodeBungieTokens(tokens)) as Map<String, dynamic>;
      expect(map.keys.toList()..sort(), [
        'access_token',
        'expires_at',
        'membership_id',
        'refresh_expires_at',
        'refresh_token',
      ]);
      expect(map['access_token'], 'pkg-wire-acc-fake');
      expect(map['refresh_token'], 'pkg-wire-ref-fake');
      expect(map['membership_id'], 'pkg-wire-memb');
      expect(map['expires_at'], '2026-07-24T13:00:00.000Z');
      expect(map['refresh_expires_at'], '2026-10-22T12:00:00.000Z');
    });

    test('decodes frozen historical storage payload', () {
      const frozen =
          '{"access_token":"pkg-hist-acc-fake","refresh_token":"pkg-hist-ref-fake",'
          '"expires_at":"2026-07-24T13:00:00.000Z",'
          '"refresh_expires_at":"2026-10-22T12:00:00.000Z",'
          '"membership_id":"pkg-hist-memb"}';
      final decoded = decodeBungieTokens(frozen);
      expect(decoded?.accessToken, 'pkg-hist-acc-fake');
      expect(decoded?.refreshToken, 'pkg-hist-ref-fake');
      expect(decoded?.bungieMembershipId, 'pkg-hist-memb');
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
        access: 'pkg-empty-ref-acc',
        refresh: '',
        membership: 'pkg-empty-ref-memb',
      );
      final decoded = decodeBungieTokens(encodeBungieTokens(tokens));
      expect(decoded?.accessToken, 'pkg-empty-ref-acc');
      expect(decoded?.refreshToken.length, 0);
      expect(decoded?.bungieMembershipId, 'pkg-empty-ref-memb');
    });

    test('omitted refresh_token key still decodes', () {
      final now = DateTime.utc(2026, 7, 24, 12);
      final raw = jsonEncode({
        'access_token': 'pkg-omit-ref-acc',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(hours: 1)).toIso8601String(),
        'membership_id': 'pkg-omit-ref-memb',
      });
      final decoded = decodeBungieTokens(raw);
      expect(decoded?.accessToken, 'pkg-omit-ref-acc');
      expect(decoded?.refreshToken, isEmpty);
      expect(decoded?.bungieMembershipId, 'pkg-omit-ref-memb');
    });

    test('non-string refresh_token returns null', () {
      final now = DateTime.utc(2026, 7, 24, 12);
      final raw = jsonEncode({
        'access_token': 'pkg-bad-ref-acc',
        'refresh_token': 123,
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(hours: 1)).toIso8601String(),
        'membership_id': 'pkg-bad-ref-memb',
      });
      expect(decodeBungieTokens(raw), isNull);
    });

    test('empty access_token returns null', () {
      final now = DateTime.utc(2026, 7, 24, 12);
      final raw = jsonEncode({
        'access_token': '',
        'refresh_token': 'fake-refresh-token',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(days: 90)).toIso8601String(),
        'membership_id': 'fake-memb-1',
      });
      expect(decodeBungieTokens(raw), isNull);
    });

    test('missing membership_id returns null', () {
      final now = DateTime.utc(2026, 7, 24, 12);
      final raw = jsonEncode({
        'access_token': 'fake-access-token',
        'refresh_token': 'fake-refresh-token',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at':
            now.add(const Duration(days: 90)).toIso8601String(),
      });
      expect(decodeBungieTokens(raw), isNull);
    });

    test('unparseable refresh_expires_at returns null', () {
      final now = DateTime.utc(2026, 7, 24, 12);
      final raw = jsonEncode({
        'access_token': 'fake-access-token',
        'refresh_token': 'fake-refresh-token',
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'refresh_expires_at': 'not-a-date',
        'membership_id': 'fake-memb-1',
      });
      expect(decodeBungieTokens(raw), isNull);
    });
  });
}
