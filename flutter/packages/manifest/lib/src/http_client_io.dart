import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'types/services.dart';

/// Default [ManifestHttpGet] using [HttpClient] with UTF-8 body decode.
ManifestHttpGet createUtf8ManifestHttpGet({
  Object? client,
  Duration connectionTimeout = const Duration(seconds: 30),
  Duration requestTimeout = const Duration(seconds: 120),
}) {
  final injected = client is HttpClient ? client : null;
  return (Uri uri, {Map<String, String>? headers}) async {
    final ownsClient = injected == null;
    final http = injected ?? HttpClient();
    http.connectionTimeout = connectionTimeout;
    http.idleTimeout = connectionTimeout;
    HttpClientRequest? request;
    try {
      request = await http.getUrl(uri).timeout(requestTimeout);
      if (headers != null) {
        headers.forEach(request.headers.set);
      }
      final response = await request.close().timeout(requestTimeout);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(requestTimeout)) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      return ManifestHttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(bytes),
      );
    } on TimeoutException {
      request?.abort();
      rethrow;
    } finally {
      if (ownsClient) {
        http.close(force: true);
      }
    }
  };
}
