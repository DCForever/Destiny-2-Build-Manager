import 'http_transport_stub.dart'
    if (dart.library.io) 'http_transport_io.dart' as impl;
import 'write/bungie_write_allowlist.dart';

/// Outgoing Platform request (absolute URI + headers + optional body).
class BungieHttpRequest {
  const BungieHttpRequest({
    required this.method,
    required this.uri,
    required this.headers,
    this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
}

/// Raw HTTP response used by [BungieHttpTransport].
class BungieHttpResponse {
  const BungieHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
  });

  final int statusCode;
  final String body;

  /// Response headers (keys may be lowercased by default transport).
  final Map<String, String> headers;
}

/// Injectable HTTP function for tests and hosts.
typedef BungieHttpTransport = Future<BungieHttpResponse> Function(
  BungieHttpRequest request,
);

/// Wraps [inner] so non-GET requests are allowlist-checked before I/O.
///
/// Used by the default VM transport and by browser hosts that inject fetch.
BungieHttpTransport guardBungieHttpTransport(BungieHttpTransport inner) {
  return (BungieHttpRequest request) async {
    assertAllowedBungieNonGet(
      method: request.method,
      path: request.uri.path,
    );
    return inner(request);
  };
}

/// Default transport: [HttpClient] on VM/native; unsupported stub on web.
///
/// Web hosts (DART-045) must inject a fetch-based [BungieHttpTransport]
/// (preferably via [guardBungieHttpTransport]).
BungieHttpTransport createDefaultBungieHttpTransport({Object? client}) {
  return guardBungieHttpTransport(
    impl.createDefaultBungieHttpTransport(client: client),
  );
}
