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
        var calls = 0;
        final client = BungieHttpClient(
          apiKey: 'k',
          transport: (_) async {
            calls++;
            return BungieHttpResponse(
              statusCode: 200,
              body: _successBody(0),
            );
          },
        );

        await expectLater(
          client.postJson('/Destiny2/Actions/Items/Dismantle/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(
          calls,
          0,
          reason: 'disallowed write must not reach transport',
        );
      },
    );

    test(
      'disallowed POST /Destiny2/Actions/Items/InsertSocketPlug/ (paid) '
      'throws and transport records zero calls',
      () async {
        var calls = 0;
        final client = BungieHttpClient(
          apiKey: 'k',
          transport: (_) async {
            calls++;
            return BungieHttpResponse(
              statusCode: 200,
              body: _successBody(0),
            );
          },
        );

        await expectLater(
          client.postJson('/Destiny2/Actions/Items/InsertSocketPlug/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(
          calls,
          0,
          reason: 'paid InsertSocketPlug must not reach transport',
        );
      },
    );

    test(
      'disallowed POST /Destiny2/Actions/Items/SetLockState/ throws '
      'and transport records zero calls',
      () async {
        var calls = 0;
        final client = BungieHttpClient(
          apiKey: 'k',
          transport: (_) async {
            calls++;
            return BungieHttpResponse(
              statusCode: 200,
              body: _successBody(0),
            );
          },
        );

        await expectLater(
          client.postJson('/Destiny2/Actions/Items/SetLockState/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(
          calls,
          0,
          reason: 'SetLockState must not reach transport',
        );
      },
    );

    test(
      'prefixed POST /evil/Destiny2/Actions/Items/TransferItem/ throws '
      'and transport records zero calls',
      () async {
        var calls = 0;
        final client = BungieHttpClient(
          apiKey: 'k',
          transport: (_) async {
            calls++;
            return BungieHttpResponse(
              statusCode: 200,
              body: _successBody(0),
            );
          },
        );

        await expectLater(
          client.postJson('/evil/Destiny2/Actions/Items/TransferItem/'),
          throwsA(isA<BungieDisallowedWriteException>()),
        );
        expect(
          calls,
          0,
          reason: 'endsWith-style prefix must not bypass the allowlist',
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
            expect(
              normalizeBungieAllowlistPath(request.uri.path),
              expectedPlatformPath,
            );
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
          '/Destiny2/Actions/Items/InsertSocketPlug/',
        ),
        isFalse,
      );
      expect(
        isAllowedBungieWritePath(
          '/evil/Destiny2/Actions/Items/TransferItem/',
        ),
        isFalse,
        reason: 'prefixed path must not match via endsWith',
      );
      expect(
        isAllowedBungieWritePath(
          '/Platform/evil/Destiny2/Actions/Items/TransferItem/',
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
      expect(
        normalizeBungieAllowlistPath(
          '/evil/Destiny2/Actions/Items/TransferItem/',
        ),
        '/evil/Destiny2/Actions/Items/TransferItem/',
      );
    });

    test('OAuth token endpoint is allowed for non-GET', () {
      const tokenPath = '/platform/app/oauth/token/';
      expect(isAllowedBungieOAuthTokenPath(tokenPath), isTrue);
      expect(isAllowedBungieNonGetPath(tokenPath), isTrue);
      expect(
        isAllowedBungieOAuthTokenPath('/Platform/App/OAuth/Token/'),
        isTrue,
        reason: 'case-insensitive exact match for OAuth token path',
      );
      expect(
        isAllowedBungieOAuthTokenPath('/evil/platform/app/oauth/token/'),
        isFalse,
        reason: 'prefixed OAuth path must not match',
      );
      expect(
        () => assertAllowedBungieNonGet(method: 'POST', path: tokenPath),
        returnsNormally,
      );
    });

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

      await expectLater(
        guarded(
          BungieHttpRequest(
            method: 'POST',
            uri: Uri.parse(
              'https://www.bungie.net/Platform/evil/Destiny2/Actions/Items/TransferItem/',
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
      // Allowlist membership must not be re-stated as a local OR of suffixes.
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
