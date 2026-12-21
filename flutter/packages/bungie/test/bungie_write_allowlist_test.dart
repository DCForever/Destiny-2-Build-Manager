import 'dart:convert';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:test/test.dart';

String _successBody([Object? response]) => jsonEncode({
      'ErrorCode': 1,
      'ErrorStatus': 'Success',
      'Message': 'Ok',
      'ThrottleSeconds': 0,
      'Response': response ?? 0,
    });

/// Matches the production exception type once the allowlist lands; keeps the
/// red commit compilable on main without importing a type that does not exist
/// yet.
final Matcher _throwsDisallowedWrite = throwsA(
  predicate(
    (Object e) =>
        e.runtimeType.toString() == 'BungieDisallowedWriteException',
    'BungieDisallowedWriteException',
  ),
);

/// Red-then-green: production [BungieHttpClient.postJson] must refuse
/// non-allowlisted write paths before any transport I/O (Skeptic audit
/// 2026-12-07 item 2). On current main these asserts fail because
/// `postJson` forwards any path to the injected transport.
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
          _throwsDisallowedWrite,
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
          _throwsDisallowedWrite,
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
          _throwsDisallowedWrite,
        );
        expect(
          calls,
          0,
          reason: 'SetLockState must not reach transport',
        );
      },
    );
  });
}
