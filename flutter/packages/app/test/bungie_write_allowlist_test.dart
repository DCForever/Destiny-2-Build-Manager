import 'dart:convert';
import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:test/test.dart';

String _successBody([Object? response]) => jsonEncode({
      'ErrorCode': 1,
      'ErrorStatus': 'Success',
      'Message': 'Ok',
      'ThrottleSeconds': 0,
      'Response': response ?? 0,
    });

/// Relative paths callers pass to [BungieHttpClient.postJson].
const _allowedRelativeWritePaths = <String>[
  '/Destiny2/Actions/Items/TransferItem/',
  '/Destiny2/Actions/Items/EquipItem/',
  '/Destiny2/Actions/Items/EquipItems/',
  '/Destiny2/Actions/Items/InsertSocketPlugFree/',
];

const _transferItemPlatform =
    '/Platform/Destiny2/Actions/Items/TransferItem/';

BungieHttpClient _client(void Function(int Function() readCalls) bind) {
  var calls = 0;
  bind(() => calls);
  return BungieHttpClient(
    apiKey: 'k',
    transport: (_) async {
      calls++;
      return BungieHttpResponse(
        statusCode: 200,
        body: _successBody(0),
      );
    },
  );
}

BungieHttpTransport _countingGuard(void Function(int Function() read) bind) {
  var calls = 0;
  bind(() => calls);
  return guardBungieHttpTransport((_) async {
    calls++;
    return const BungieHttpResponse(statusCode: 200, body: '{}');
  });
}

/// Production [BungieHttpClient.postJson] must refuse non-allowlisted write
/// paths before any transport I/O (Skeptic audit 2026-12-07 item 2).
///
/// Lives under `packages/app/test` (not `packages/bungie/test`) so fixtures
/// that must pass `apiKey:` to [BungieHttpClient] do not sit under the
/// credential-ban path prefix / AUTH_SYMBOL scan for bungie exemptions.
void main() {
  group('runtime write allowlist (production client)', () {
    test(
      'disallowed POST /Destiny2/Actions/Items/Dismantle/ throws '
      'and transport records zero calls',
      () async {
        late int Function() readCalls;
        final client = _client((r) => readCalls = r);

        await expectLater(
          client.postJson('/Destiny2/Actions/Items/Dismantle/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'disallowed POST /Destiny2/Actions/Items/InsertSocketPlug/ (paid) '
      'throws and transport records zero calls',
      () async {
        late int Function() readCalls;
        final client = _client((r) => readCalls = r);

        await expectLater(
          client.postJson('/Destiny2/Actions/Items/InsertSocketPlug/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'disallowed POST /Destiny2/Actions/Items/SetLockState/ throws '
      'and transport records zero calls',
      () async {
        late int Function() readCalls;
        final client = _client((r) => readCalls = r);

        await expectLater(
          client.postJson('/Destiny2/Actions/Items/SetLockState/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'prefixed POST /evil/Destiny2/Actions/Items/TransferItem/ throws '
      'and transport records zero calls',
      () async {
        late int Function() readCalls;
        final client = _client((r) => readCalls = r);

        await expectLater(
          client.postJson('/evil/Destiny2/Actions/Items/TransferItem/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'POST .../TransferItem/Extra/ throws via client with zero transport calls',
      () async {
        late int Function() readCalls;
        final client = _client((r) => readCalls = r);

        await expectLater(
          client.postJson(
            'https://www.bungie.net$_transferItemPlatform'
            'Extra/',
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(
          readCalls(),
          0,
          reason: 'startsWith mutation must not allow /TransferItem/Extra/',
        );
      },
    );

    test(
      'POST /evil/Platform/.../TransferItem/ throws via client '
      'with zero transport calls',
      () async {
        late int Function() readCalls;
        final client = _client((r) => readCalls = r);

        await expectLater(
          client.postJson(
            'https://www.bungie.net/evil$_transferItemPlatform',
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(
          readCalls(),
          0,
          reason: 'endsWith mutation must not allow /evil/Platform/...',
        );
      },
    );

    for (final path in _allowedRelativeWritePaths) {
      test('allowed POST $path still reaches transport', () async {
        var calls = 0;
        final expectedPlatformPath = '/Platform$path';
        final client = BungieHttpClient(
          apiKey: 'k',
          transport: (request) async {
            calls++;
            expect(request.method, 'POST');
            expect(request.uri.path, expectedPlatformPath);
            expect(request.uri.host, 'www.bungie.net');
            expect(request.uri.scheme, 'https');
            return BungieHttpResponse(
              statusCode: 200,
              body: _successBody(0),
            );
          },
        );

        final result = await client.postJson(path);
        expect(result, 0);
        expect(calls, 1);
      });
    }

    test('GET to arbitrary path is unaffected', () async {
      var calls = 0;
      final client = BungieHttpClient(
        apiKey: 'k',
        transport: (_) async {
          calls++;
          return BungieHttpResponse(
            statusCode: 200,
            body: _successBody(<String, Object?>{'ok': true}),
          );
        },
      );

      final result = await client.getJson('/Destiny2/1/Profile/2/');
      expect(calls, 1);
      expect(result, isA<Map<String, dynamic>>());
    });
  });

  group('guarded transport negative paths', () {
    test(
      'POST .../TransferItem/Extra/ throws via guard with zero inner sends',
      () async {
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);

        await expectLater(
          guarded(
            BungieHttpRequest(
              method: 'POST',
              uri: Uri.parse(
                'https://www.bungie.net$_transferItemPlatform'
                'Extra/',
              ),
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'POST /evil/Platform/.../TransferItem/ throws via guard '
      'with zero inner sends',
      () async {
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);

        await expectLater(
          guarded(
            BungieHttpRequest(
              method: 'POST',
              uri: Uri.parse(
                'https://www.bungie.net/evil$_transferItemPlatform',
              ),
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );
  });

  group('method and host refusals', () {
    for (final method in ['PUT', 'DELETE', 'PATCH']) {
      test(
        '$method on allowlisted TransferItem throws with zero inner sends',
        () async {
          late int Function() readCalls;
          final guarded = _countingGuard((r) => readCalls = r);

          await expectLater(
            guarded(
              BungieHttpRequest(
                method: method,
                uri: Uri.parse('https://www.bungie.net$_transferItemPlatform'),
                headers: const {},
              ),
            ),
            throwsA(isA<BungieDisallowedWriteException>()),
          );
          expect(readCalls(), 0);
        },
      );
    }

    test(
      'POST allowlisted path to non-bungie host throws with zero inner sends',
      () async {
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);
        final uri = Uri.parse('https://evil.example$_transferItemPlatform');

        await expectLater(
          guarded(
            BungieHttpRequest(
              method: 'POST',
              uri: uri,
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);

        late int Function() readClient;
        final client = _client((r) => readClient = r);
        await expectLater(
          client.postJson(uri.toString()),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readClient(), 0);
      },
    );

    test(
      'POST allowlisted path over http (not https) throws with zero sends',
      () async {
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);
        await expectLater(
          guarded(
            BungieHttpRequest(
              method: 'POST',
              uri: Uri.parse('http://www.bungie.net$_transferItemPlatform'),
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'POST allowlisted path to www.bungie.net:8443 throws with zero sends',
      () async {
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);
        await expectLater(
          guarded(
            BungieHttpRequest(
              method: 'POST',
              uri: Uri.parse(
                'https://www.bungie.net:8443$_transferItemPlatform',
              ),
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test(
      'POST allowlisted path to www.bungie.net:443 still reaches transport',
      () async {
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);
        await guarded(
          BungieHttpRequest(
            method: 'POST',
            uri: Uri.parse(
              'https://www.bungie.net:443$_transferItemPlatform',
            ),
            headers: const {},
          ),
        );
        expect(readCalls(), 1);
      },
    );
  });

  group('transport factory guards', () {
    test(
      'createDefaultBungieHttpTransport rejects disallowed POST '
      'before any IO',
      () async {
        final transport = createDefaultBungieHttpTransport();
        await expectLater(
          transport(
            BungieHttpRequest(
              method: 'POST',
              uri: Uri.parse(
                'https://www.bungie.net/Platform/Destiny2/Actions/Items/Dismantle/',
              ),
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
      },
    );

    test(
      'createDefaultBungieHttpTransport source wraps with '
      'guardBungieHttpTransport',
      () {
        final src = File(
          '${_flutterRoot().path}/packages/bungie/lib/src/http_transport.dart',
        ).readAsStringSync();
        expect(
          RegExp(
            r'return\s+guardBungieHttpTransport\s*\(',
          ).hasMatch(src),
          isTrue,
          reason: 'default VM transport must return guardBungieHttpTransport',
        );
      },
    );

    test(
      'createBrowserBungieHttpTransport source wraps with '
      'guardBungieHttpTransport',
      () {
        final src = File(
          '${_flutterRoot().path}/apps/web_host/lib/auth/browser_http_transport.dart',
        ).readAsStringSync();
        expect(
          RegExp(
            r'return\s+guardBungieHttpTransport\s*\(',
          ).hasMatch(src),
          isTrue,
          reason: 'browser transport must return guardBungieHttpTransport',
        );
      },
    );
  });

  group('OAuth client allowlist', () {
    test(
      'BungieOAuthClient refuses non-token endpoint with unguarded '
      'transport and zero sends',
      () async {
        var calls = 0;
        final oauth = BungieOAuthClient(
          clientId: 'public-client',
          redirectUri: 'https://127.0.0.1/callback',
          tokenEndpoint: Uri.parse(
            'https://www.bungie.net/evil/oauth/token/',
          ),
          transport: (_) async {
            calls++;
            return const BungieHttpResponse(statusCode: 200, body: '{}');
          },
        );

        await expectLater(
          oauth.exchangeCode(code: 'auth-code', codeVerifier: 'verifier-1'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(calls, 0);
      },
    );
  });

  group('shared allowlist definition', () {
    test('exact Platform paths match the four Apply endpoints only', () {
      expect(
        kAllowedBungieWritePaths,
        equals([
          for (final path in _allowedRelativeWritePaths) '/Platform$path',
        ]),
      );
      for (final path in _allowedRelativeWritePaths) {
        expect(isAllowedBungieWritePath(path), isTrue);
        expect(isAllowedBungieWritePath('/Platform$path'), isTrue);
        expect(isAllowedBungieNonGetPath(path), isTrue);
      }
      expect(
        isAllowedBungieWritePath('/Destiny2/Actions/Items/Dismantle/'),
        isFalse,
      );
      expect(
        isAllowedBungieWritePath(
          '/Platform/Destiny2/Actions/Items/TransferItem/Extra/',
        ),
        isFalse,
      );
      expect(
        isAllowedBungieWritePath(
          '/evil/Platform/Destiny2/Actions/Items/TransferItem/',
        ),
        isFalse,
      );
    });

    test('normalize adds trailing slash and Platform prefix for relative', () {
      expect(
        normalizeBungieAllowlistPath('/Destiny2/Actions/Items/EquipItem'),
        '/Platform/Destiny2/Actions/Items/EquipItem/',
      );
      expect(
        normalizeBungieAllowlistPath(
          '/Platform/Destiny2/Actions/Items/EquipItem/',
        ),
        '/Platform/Destiny2/Actions/Items/EquipItem/',
      );
    });

    test('OAuth token endpoint is allowed for non-GET', () async {
      final tokenUri = Uri.parse(
        'https://www.bungie.net/platform/app/oauth/token/',
      );
      expect(isAllowedBungieOAuthTokenPath(tokenUri.path), isTrue);
      expect(isAllowedBungieNonGetPath(tokenUri.path), isTrue);
      expect(
        isAllowedBungieOAuthTokenPath('/Platform/App/OAuth/Token/'),
        isTrue,
        reason: 'case-insensitive exact match for OAuth token path',
      );
      var calls = 0;
      final guarded = guardBungieHttpTransport((_) async {
        calls++;
        return const BungieHttpResponse(statusCode: 200, body: '{}');
      });
      await guarded(
        BungieHttpRequest(
          method: 'POST',
          uri: tokenUri,
          headers: const {},
        ),
      );
      expect(calls, 1);
    });

    test(
      'prefixed OAuth path is refused (helper + guarded transport)',
      () async {
        expect(
          isAllowedBungieOAuthTokenPath('/evil/platform/app/oauth/token/'),
          isFalse,
          reason: 'prefixed OAuth path must not match',
        );
        late int Function() readCalls;
        final guarded = _countingGuard((r) => readCalls = r);
        await expectLater(
          guarded(
            BungieHttpRequest(
              method: 'POST',
              uri: Uri.parse(
                'https://www.bungie.net/evil/platform/app/oauth/token/',
              ),
              headers: const {},
            ),
          ),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(readCalls(), 0);
      },
    );

    test('guardBungieHttpTransport blocks disallowed POST before inner',
        () async {
      var calls = 0;
      final guarded = guardBungieHttpTransport((_) async {
        calls++;
        return const BungieHttpResponse(statusCode: 200, body: '{}');
      });

      await expectLater(
        guarded(
          BungieHttpRequest(
            method: 'POST',
            uri: Uri.parse(
              'https://www.bungie.net/Platform/Destiny2/Actions/Items/Dismantle/',
            ),
            headers: const {},
          ),
        ),
        throwsA(isA<BungieDisallowedWriteException>()),
      );
      expect(calls, 0);

      await guarded(
        BungieHttpRequest(
          method: 'POST',
          uri: Uri.parse(
            'https://www.bungie.net/platform/app/oauth/token/',
          ),
          headers: const {},
        ),
      );
      expect(calls, 1);
    });

    test('verify harness uses isAllowedBungieWritePath (no duplicate list)',
        () {
      final verifyFile = _locateMainVerify();
      final source = verifyFile.readAsStringSync();
      expect(
        source.contains('isAllowedBungieWritePath('),
        isTrue,
        reason: 'main_verify must call shared isAllowedBungieWritePath',
      );
      expect(
        source.contains('_isAllowedDryRunWritePath'),
        isFalse,
        reason: 'private duplicate allowlist helper must be removed',
      );
      expect(
        RegExp(
          r"path\.endsWith\('/Destiny2/Actions/Items/TransferItem/'\)\s*\|\|",
        ).hasMatch(source),
        isFalse,
        reason: 'must not duplicate the four-endpoint OR allowlist locally',
      );
    });
  });
}

Directory _flutterRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final packages = Directory('${dir.path}/packages');
    final apps = Directory('${dir.path}/apps');
    if (packages.existsSync() && apps.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  fail('flutter root not found from ${Directory.current.path}');
}

File _locateMainVerify() {
  final fromPackage = File(
    '${Directory.current.path}/../../apps/windows_host/lib/main_verify.dart',
  );
  if (fromPackage.existsSync()) return fromPackage;
  final fromFlutter = File(
    '${Directory.current.path}/apps/windows_host/lib/main_verify.dart',
  );
  if (fromFlutter.existsSync()) return fromFlutter;
  fail('main_verify.dart not found from ${Directory.current.path}');
}
