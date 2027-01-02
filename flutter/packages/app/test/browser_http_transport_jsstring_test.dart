import 'dart:io';

import 'package:test/test.dart';

/// BUG-20261224-008 / AUDIT-BUG-008: `response.text().toDart` is a [JSString].
/// [BungieHttpResponse.body] requires a Dart [String], so the value passed as
/// `body:` must apply `.toDart` (same pattern as `bundle_fetch_web.dart`).
final RegExp _bungieHttpResponseBody = RegExp(
  r'BungieHttpResponse\s*\(\s*[^;]*?\bbody:\s*([^,\)]+)',
  dotAll: true,
);

void main() {
  test(
    'browser_http_transport converts fetch text JSString before BungieHttpResponse.body',
    () {
      final flutterRoot = _findFlutterRoot();
      final file = File(
        '${flutterRoot.path}/apps/web_host/lib/auth/browser_http_transport.dart',
      );
      if (!file.existsSync()) {
        fail('missing browser_http_transport.dart at ${file.path}');
      }

      final match = _bungieHttpResponseBody.firstMatch(file.readAsStringSync());
      if (match == null) {
        fail('BungieHttpResponse(… body: …) not found in browser_http_transport.dart');
      }
      final bodyExpr = match.group(1)!.trim();
      expect(
        bodyExpr,
        contains('.toDart'),
        reason: 'BungieHttpResponse.body must convert JSString via .toDart '
            '(argument_type_not_assignable otherwise). Got: $bodyExpr',
      );
    },
  );

  test(
    'AUDIT-20261231-BUG-25 browser_http_transport forwards Retry-After response header',
    () {
      final flutterRoot = _findFlutterRoot();
      final file = File(
        '${flutterRoot.path}/apps/web_host/lib/auth/browser_http_transport.dart',
      );
      final source = file.readAsStringSync();
      expect(source, contains("response.headers.get('retry-after')"));
      expect(source, contains("headerMap['retry-after']"));
    },
  );
}

Directory _findFlutterRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final marker = File(
      '${dir.path}/apps/web_host/lib/auth/browser_http_transport.dart',
    );
    if (marker.existsSync()) return dir;
    final nested = File(
      '${dir.path}/flutter/apps/web_host/lib/auth/browser_http_transport.dart',
    );
    if (nested.existsSync()) return Directory('${dir.path}/flutter');
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('flutter/ root not found from ${Directory.current.path}');
}
