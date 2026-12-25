import 'dart:convert';
import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_windows_host/auth/browser_launcher.dart';
import 'package:destiny2_windows_host/auth/loopback_callback_server.dart';
import 'package:destiny2_windows_host/auth/token_store.dart';
import 'package:destiny2_windows_host/auth/windows_oauth_session.dart';
import 'package:flutter_test/flutter_test.dart';

/// FEAT-20261224-034 / AUDIT-TASK-033 — live loopback fail-closed coverage.
///
/// Binds real [LoopbackCallbackServer] on `127.0.0.1` port `0` (ephemeral),
/// drives the callback with [HttpClient] (no external network), and exercises
/// [validateOAuthState] through [WindowsOAuthSession.signIn].

const _fakeClientId = 'FAKE-client-id';
const _fakeAuthCode = 'fake-auth-code-0000';
const _fakeAccess = 'fake-token-0000-access';
const _fakeRefresh = 'fake-token-0000-refresh';
const _fakeMembership = 'FAKE-membership-0000';
/// Wrong CSRF state — must not equal the authorize `state` query value.
const _fakeWrongState = 'FAKE-wrong-state-00000000000000';

Map<String, dynamic> _fakeTokenJson() => {
      'access_token': _fakeAccess,
      'token_type': 'Bearer',
      'expires_in': 3600,
      'refresh_token': _fakeRefresh,
      'refresh_expires_in': 7776000,
      'membership_id': _fakeMembership,
    };

/// Opens authorize URL, then GETs the live loopback callback on the bound port.
class _LiveLoopbackBrowser implements BrowserLauncher {
  _LiveLoopbackBrowser({
    required this.loopback,
    required this.matchState,
  });

  final LoopbackCallbackServer loopback;
  final bool matchState;
  final List<String> opened = <String>[];
  int? lastCallbackStatus;

  @override
  Future<void> open(String url) async {
    if (!isAllowedBungieAuthorizeUrl(url)) {
      throw StateError(kUnsafeAuthorizeUrlMessage);
    }
    opened.add(url);

    final port = loopback.port;
    if (port == null) {
      throw StateError('LoopbackCallbackServer has no bound port');
    }
    final authorizeState = Uri.parse(url).queryParameters['state'] ?? '';
    final callbackState = matchState ? authorizeState : _fakeWrongState;

    final callbackUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      path: '/callback',
      queryParameters: <String, String>{
        'code': _fakeAuthCode,
        'state': callbackState,
      },
    );

    final client = HttpClient();
    try {
      final request = await client.getUrl(callbackUri);
      final response = await request.close();
      lastCallbackStatus = response.statusCode;
      await response.drain<void>();
    } finally {
      client.close(force: true);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test installs a mock HttpClient that returns 400 for every
  // request. Live loopback needs a real dart:io client to 127.0.0.1 only.
  HttpOverrides.global = null;

  group('Live LoopbackCallbackServer (ephemeral 127.0.0.1)', () {
    test('binds port 0, returns query state, and always stops', () async {
      final server = LoopbackCallbackServer();
      addTearDown(() async {
        if (server.isRunning) await server.stop();
      });

      await server.start(
        host: '127.0.0.1',
        port: 0,
        callbackPath: '/callback',
        useTls: false,
      );
      expect(server.isRunning, isTrue);
      final port = server.port;
      // Bound ephemeral port must be a positive OS-assigned value (not the
      // requested 0). greaterThan fails closed if port is still null.
      expect(port, greaterThan(0));

      const expectedState = 'FAKE-live-state-aaaaaaaaaaaaaaaa';
      final client = HttpClient();
      late LoopbackCallbackResult result;
      try {
        final wait = server.waitForCallback(
          timeout: const Duration(seconds: 5),
        );
        final request = await client.getUrl(
          Uri(
            scheme: 'http',
            host: '127.0.0.1',
            port: port,
            path: '/callback',
            queryParameters: <String, String>{
              'code': _fakeAuthCode,
              'state': expectedState,
            },
          ),
        );
        final response = await request.close();
        expect(response.statusCode, HttpStatus.ok);
        await response.drain<void>();
        result = await wait;
      } finally {
        client.close(force: true);
        await server.stop();
      }

      expect(server.isRunning, isFalse);
      expect(result.hasCode, isTrue);
      expect(result.code, _fakeAuthCode);
      expect(result.state, expectedState);
      expect(result.hasError, isFalse);
    });

    test(
      'matching state via live loopback signs in and stores fake tokens',
      () async {
        final store = MemoryTokenStore();
        final loopback = LoopbackCallbackServer();
        addTearDown(() async {
          if (loopback.isRunning) await loopback.stop();
        });
        final browser = _LiveLoopbackBrowser(
          loopback: loopback,
          matchState: true,
        );
        // Ephemeral port — OS assigns a free local port at bind time.
        const redirectUri = 'http://127.0.0.1:0/callback';

        final session = WindowsOAuthSession(
          clientId: _fakeClientId,
          redirectUri: redirectUri,
          tokenStore: store,
          oauthClient: BungieOAuthClient(
            clientId: _fakeClientId,
            redirectUri: redirectUri,
            transport: (_) async => BungieHttpResponse(
              statusCode: 200,
              body: jsonEncode(_fakeTokenJson()),
            ),
          ),
          browserLauncher: browser,
          loopbackServer: loopback,
          loopbackTimeout: const Duration(seconds: 5),
        );

        await session.signIn();

        expect(browser.opened, hasLength(1));
        expect(browser.lastCallbackStatus, HttpStatus.ok);
        expect(loopback.isRunning, isFalse);
        expect(session.isSignedIn, isTrue);
        expect(session.status, OAuthSessionStatus.signedIn);
        expect(session.lastSignInFailureKind, isNull);

        final loaded = await store.read();
        expect(loaded!.accessToken, _fakeAccess);
        expect(loaded.refreshToken, _fakeRefresh);
        expect(loaded.bungieMembershipId, _fakeMembership);
        // Shape / redaction only — never print token values.
        expect(loaded.toString(), contains('[redacted]'));
        expect(loaded.toString(), isNot(contains(_fakeAccess)));
        expect(loaded.toString(), isNot(contains(_fakeRefresh)));
      },
    );

    test(
      'mismatched state via live loopback leaves signed-out (fail-closed)',
      () async {
        final store = MemoryTokenStore();
        final loopback = LoopbackCallbackServer();
        addTearDown(() async {
          if (loopback.isRunning) await loopback.stop();
        });
        final browser = _LiveLoopbackBrowser(
          loopback: loopback,
          matchState: false,
        );
        const redirectUri = 'http://127.0.0.1:0/callback';

        var exchangeCalls = 0;
        final session = WindowsOAuthSession(
          clientId: _fakeClientId,
          redirectUri: redirectUri,
          tokenStore: store,
          oauthClient: BungieOAuthClient(
            clientId: _fakeClientId,
            redirectUri: redirectUri,
            transport: (_) async {
              exchangeCalls += 1;
              return BungieHttpResponse(
                statusCode: 200,
                body: jsonEncode(_fakeTokenJson()),
              );
            },
          ),
          browserLauncher: browser,
          loopbackServer: loopback,
          loopbackTimeout: const Duration(seconds: 5),
        );

        await session.signIn();

        expect(browser.opened, hasLength(1));
        expect(browser.lastCallbackStatus, HttpStatus.ok);
        expect(loopback.isRunning, isFalse);
        expect(session.isSignedIn, isFalse);
        expect(session.status, OAuthSessionStatus.error);
        expect(
          session.lastSignInFailureKind,
          OAuthSignInFailureKind.stateMismatch,
        );
        expect(
          session.errorMessage,
          'Sign-in could not be verified. Please try again.',
        );
        expect(session.errorMessage, isNot(contains(_fakeWrongState)));
        expect(await store.read(), isNull);
        // CSRF fail-closed: never exchange the authorization code.
        expect(exchangeCalls, 0);
      },
    );
  });
}
