/// Browser fetch-based [BungieHttpTransport] for Public+PKCE token exchange.
library;

import 'dart:js_interop';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:web/web.dart' as web;

/// Creates a transport using `window.fetch` (no dart:io, no client secret).
///
/// Non-GET requests are gated by [guardBungieHttpTransport] (same allowlist
/// as the VM default transport).
BungieHttpTransport createBrowserBungieHttpTransport() {
  return guardBungieHttpTransport((BungieHttpRequest request) async {
    final headers = web.Headers();
    request.headers.forEach((name, value) {
      headers.set(name, value);
    });

    final init = web.RequestInit(
      method: request.method,
      headers: headers,
      body: request.body?.toJS,
    );

    final response = await web.window
        .fetch(request.uri.toString().toJS, init)
        .toDart;
    // response.text().toDart is JSString; BungieHttpResponse.body needs String.
    final jsText = await response.text().toDart;
    final headerMap = <String, String>{};
    // Headers iteration is limited; forward Content-Type and Retry-After.
    final contentType = response.headers.get('content-type');
    if (contentType != null) {
      headerMap['content-type'] = contentType;
    }
    final retryAfter = response.headers.get('retry-after');
    if (retryAfter != null) {
      headerMap['retry-after'] = retryAfter;
    }
    return BungieHttpResponse(
      statusCode: response.status,
      body: jsText.toDart,
      headers: headerMap,
    );
  });
}
