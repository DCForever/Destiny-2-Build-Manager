import 'dart:convert';
import 'dart:io';

import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_driver/driver_extension.dart';

import 'app.dart';
import 'auth/token_store.dart';
import 'auth/windows_oauth_session.dart';
import 'host_bootstrap.dart';
import 'theme/bundled_font_licenses.dart';
import 'theme/flap_theme.dart';

/// Verification-only entrypoint for `.cursor/skills/verify-destiny-flutter/`.
///
/// Always enables Flutter Driver and enforces strict offline / dry-run safety:
/// - [HttpOverrides.global] fails closed on any non-loopback outbound HTTP.
/// - [BungieHttpTransport] intercepts all Bungie Platform reads (served from
///   `VERIFY_PROFILE_FIXTURE`) and writes (`TransferItem`, `EquipItem`,
///   `EquipItems`, `InsertSocketPlugFree`), logging each dry-run payload to
///   `VERIFY_AUDIT_LOG` with `network_sent: false` and never opening a socket.
/// - Storage is isolated to `VERIFY_DATA_DIR` via [StorageRoot].
/// - Auth uses in-memory [MemoryTokenStore] only (never touches OS keyring).
///
/// Do not ship this entrypoint as production `main.dart`.
Future<void> main() async {
  enableFlutterDriverExtension();
  WidgetsFlutterBinding.ensureInitialized();
  // Offline fonts only — Inter/JetBrains from assets/google_fonts/; Orbitron
  // from destiny2_ui_flutter fonts:. Blocks fonts.gstatic.com fetch attempts.
  configureOfflineNeonFonts();
  registerBundledFontLicenses();

  final env = Platform.environment;
  final dataDir = (env['VERIFY_DATA_DIR'] ?? '').trim();
  final expectedSessionId = (env['VERIFY_SESSION_ID'] ?? '').trim();
  final auditLogPath = (env['VERIFY_AUDIT_LOG'] ?? '').trim();
  final fixturePath = (env['VERIFY_PROFILE_FIXTURE'] ?? '').trim();
  final useFixtureSession = _isTruthy(env['VERIFY_FIXTURE_SESSION']);

  final audit = _VerifyAuditLog(auditLogPath.isEmpty ? null : auditLogPath);
  HttpOverrides.global = _VerifyOfflineHttpOverrides(audit);

  if (dataDir.isEmpty) {
    runApp(
      const _VerifyConfigErrorApp(
        message: 'VERIFY_DATA_DIR must be set to an isolated temp directory.',
      ),
    );
    return;
  }

  final markerError = _validateOwnedDataDir(
    dataDir: dataDir,
    expectedSessionId: expectedSessionId,
  );
  if (markerError != null) {
    runApp(_VerifyConfigErrorApp(message: markerError));
    return;
  }

  final fixture = _loadProfileFixture(fixturePath);
  final tokenStore = MemoryTokenStore();
  if (useFixtureSession) {
    final now = DateTime.now().toUtc();
    await tokenStore.write(
      BungieTokens(
        accessToken: 'dry-run',
        refreshToken: '',
        expiresAt: now.add(const Duration(hours: 2)),
        refreshExpiresAt: now.add(const Duration(hours: 2)),
        bungieMembershipId: '00000001',
      ),
    );
  }

  final transport = _buildDryRunTransport(fixture: fixture, audit: audit);
  final bungieHttp = BungieHttpClient(
    apiKey: 'dry-run',
    transport: transport,
  );

  try {
    final services = await HostBootstrap.open(
      storageRoot: StorageRoot(basePath: dataDir),
      tokenStore: tokenStore,
      credentialStore: MemoryClientCredentialStore(),
      profileClient: HttpBungieProfileClient(http: bungieHttp),
      writeClient: HttpBungieWriteClient(http: bungieHttp),
      clientId: '',
    );
    audit.write({
      'event': 'verify_boot_ready',
      'data_dir': dataDir,
      'fixture_session': useFixtureSession,
      'fixture_loaded': fixture != null,
      'network_sent': false,
    });
    debugPrint(
      'main_verify: ready dataDir=$dataDir fixtureSession=$useFixtureSession',
    );
    runApp(Destiny2WindowsApp(services: services));
  } catch (e, st) {
    debugPrint('main_verify bootstrap failed: $e\n$st');
    runApp(_VerifyConfigErrorApp(message: 'Verify bootstrap failed:\n$e'));
  }
}

bool _isTruthy(String? raw) {
  final v = (raw ?? '').trim().toLowerCase();
  return v == '1' || v == 'true' || v == 'yes';
}

const String _verifyOwnershipMarkerName = '.verify-destiny-owned';

String? _validateOwnedDataDir({
  required String dataDir,
  required String expectedSessionId,
}) {
  final dirType = FileSystemEntity.typeSync(dataDir, followLinks: false);
  if (dirType != FileSystemEntityType.directory) {
    return 'Refusing VERIFY_DATA_DIR "$dataDir": must be a real directory '
        '(not missing or a symlink).';
  }
  final sep = Platform.pathSeparator;
  final normalized = dataDir.endsWith(sep)
      ? dataDir.substring(0, dataDir.length - sep.length)
      : dataDir;
  final markerPath = '$normalized$sep$_verifyOwnershipMarkerName';
  final markerType = FileSystemEntity.typeSync(markerPath, followLinks: false);
  if (markerType != FileSystemEntityType.file) {
    return 'Refusing VERIFY_DATA_DIR "$dataDir": missing ownership marker '
        '$_verifyOwnershipMarkerName. Launch via launch.sh.';
  }
  final markerValue = File(markerPath).readAsStringSync().trim();
  if (markerValue.isEmpty) {
    return 'Refusing VERIFY_DATA_DIR "$dataDir": ownership marker '
        '$_verifyOwnershipMarkerName is empty.';
  }
  if (expectedSessionId.isNotEmpty && markerValue != expectedSessionId) {
    return 'Refusing VERIFY_DATA_DIR "$dataDir": ownership marker session '
        'mismatch.';
  }
  return null;
}

Map<String, dynamic>? _loadProfileFixture(String path) {
  if (path.isEmpty) return null;
  final file = File(path);
  if (!file.existsSync()) return null;
  final decoded = jsonDecode(file.readAsStringSync());
  return decoded is Map<String, dynamic> ? decoded : null;
}

BungieHttpTransport _buildDryRunTransport({
  required Map<String, dynamic>? fixture,
  required _VerifyAuditLog audit,
}) {
  return (BungieHttpRequest request) async {
    final path = request.uri.path;
    final method = request.method.toUpperCase();
    final query = request.uri.queryParameters;

    if (method == 'GET') {
      return _handleFixtureGet(
        path: path,
        query: query,
        fixture: fixture,
        audit: audit,
      );
    }

    if (method == 'POST' && isAllowedBungieWritePath(path)) {
      return _handleDryRunWrite(
        path: path,
        rawBody: request.body,
        audit: audit,
      );
    }

    audit.write({
      'event': 'blocked_unknown_bungie_call',
      'method': method,
      'path': path,
      'network_sent': false,
    });
    return _bungieErrorResponse(
      statusCode: 500,
      errorCode: 1601,
      message: 'Blocked unexpected endpoint in verify dry-run mode: $path',
    );
  };
}

BungieHttpResponse _handleFixtureGet({
  required String path,
  required Map<String, String> query,
  required Map<String, dynamic>? fixture,
  required _VerifyAuditLog audit,
}) {
  if (fixture == null) {
    audit.write({
      'event': 'fixture_read_missing',
      'method': 'GET',
      'path': path,
      'network_sent': false,
    });
    return _bungieErrorResponse(
      statusCode: 503,
      errorCode: 5,
      message: 'No VERIFY_PROFILE_FIXTURE configured.',
    );
  }

  Object? payload;
  String? route;
  if (path.endsWith('/User/GetMembershipsForCurrentUser/')) {
    payload = fixture['memberships'];
    route = 'memberships';
  } else if (path.contains('/Profile/') && query['components'] == '200') {
    payload = fixture['characters'];
    route = 'characters';
  } else if (path.contains('/Profile/')) {
    payload = fixture['inventory'];
    route = 'inventory';
  }

  if (payload == null) {
    audit.write({
      'event': 'blocked_unknown_bungie_get',
      'method': 'GET',
      'path': path,
      'components': query['components'],
      'network_sent': false,
    });
    return _bungieErrorResponse(
      statusCode: 404,
      errorCode: 1601,
      message: 'No fixture route for GET $path',
    );
  }

  audit.write({
    'event': 'fixture_read',
    'route': route,
    'method': 'GET',
    'path': path,
    'components': query['components'],
    'network_sent': false,
  });
  return BungieHttpResponse(
    statusCode: 200,
    body: jsonEncode({
      'Response': payload,
      'ErrorCode': 1,
      'ThrottleSeconds': 0,
      'ErrorStatus': 'Success',
      'Message': 'Ok',
    }),
  );
}

BungieHttpResponse _handleDryRunWrite({
  required String path,
  required String? rawBody,
  required _VerifyAuditLog audit,
}) {
  Object? decodedBody;
  if (rawBody != null && rawBody.isNotEmpty) {
    try {
      decodedBody = jsonDecode(rawBody);
    } catch (_) {
      decodedBody = rawBody;
    }
  }

  audit.write({
    'event': 'dry_run_write_intercepted',
    'method': 'POST',
    'path': path,
    'body': decodedBody,
    'network_sent': false,
  });

  Object responsePayload = 0;
  if (path.endsWith('/Destiny2/Actions/Items/EquipItems/') &&
      decodedBody is Map) {
    final ids = decodedBody['itemIds'];
    if (ids is List) {
      responsePayload = {
        'equipResults': [
          for (final id in ids)
            {'itemInstanceId': '$id', 'equipStatus': 1},
        ],
      };
    }
  }

  return BungieHttpResponse(
    statusCode: 200,
    body: jsonEncode({
      'Response': responsePayload,
      'ErrorCode': 1,
      'ThrottleSeconds': 0,
      'ErrorStatus': 'Success',
      'Message': 'Dry-run intercepted (no network call)',
    }),
  );
}

BungieHttpResponse _bungieErrorResponse({
  required int statusCode,
  required int errorCode,
  required String message,
}) {
  return BungieHttpResponse(
    statusCode: statusCode,
    body: jsonEncode({
      'ErrorCode': errorCode,
      'ThrottleSeconds': 0,
      'ErrorStatus': 'VerifyDryRunBlocked',
      'Message': message,
    }),
  );
}

class _VerifyAuditLog {
  _VerifyAuditLog(this.path);

  final String? path;

  void write(Map<String, Object?> entry) {
    final target = path;
    if (target == null || target.isEmpty) return;
    final file = File(target);
    file.parent.createSync(recursive: true);
    final payload = <String, Object?>{
      'ts': DateTime.now().toUtc().toIso8601String(),
      ...entry,
    };
    file.writeAsStringSync('${jsonEncode(payload)}\n', mode: FileMode.append);
  }
}

/// Blocks any outbound HTTP connection to non-loopback hosts during verify.
class _VerifyOfflineHttpOverrides extends HttpOverrides {
  _VerifyOfflineHttpOverrides(this._audit);

  final _VerifyAuditLog _audit;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = super.createHttpClient(context);
    return _LoopbackOnlyHttpClient(inner, _audit);
  }
}

class _LoopbackOnlyHttpClient implements HttpClient {
  _LoopbackOnlyHttpClient(this._inner, this._audit);

  final HttpClient _inner;
  final _VerifyAuditLog _audit;

  void _guardHost(String host, int port, String op) {
    final lower = host.toLowerCase();
    final isLoopback = lower == '127.0.0.1' ||
        lower == 'localhost' ||
        lower == '::1';
    if (isLoopback) return;
    _audit.write({
      'event': 'blocked_external_http',
      'op': op,
      'host': host,
      'port': port,
      'network_sent': false,
    });
    throw SocketException(
      'Verify dry-run blocked external HTTP $op to $host:$port',
    );
  }

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) async {
    _guardHost(host, port, method);
    final req = await _inner.open(method, host, port, path);
    return _NoRedirectHttpClientRequest(req);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    _guardHost(url.host, url.port, method);
    final req = await _inner.openUrl(method, url);
    return _NoRedirectHttpClientRequest(req);
  }

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);

  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Function.apply(_forwardUnsupported, [invocation]);

  static Never _forwardUnsupported(Invocation invocation) {
    throw UnsupportedError('Unexpected HttpClient call: ${invocation.memberName}');
  }

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;
  @override
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? f,
  ) =>
      _inner.authenticate = f;
  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
        f,
  ) =>
      _inner.authenticateProxy = f;
  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) =>
      _inner.badCertificateCallback = callback;
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )? f,
  ) =>
      _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;
  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) =>
      _inner.addCredentials(url, realm, credentials);
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) =>
      _inner.addProxyCredentials(host, port, realm, credentials);
}

/// Wraps loopback [HttpClientRequest]s so redirects can never escape loopback,
/// even if a client library (such as `package:http`) tries to re-enable them.
class _NoRedirectHttpClientRequest implements HttpClientRequest {
  _NoRedirectHttpClientRequest(this._inner) {
    _inner.followRedirects = false;
    _inner.maxRedirects = 0;
  }

  final HttpClientRequest _inner;

  @override
  bool get followRedirects => false;

  @override
  set followRedirects(bool value) {
    _inner.followRedirects = false;
  }

  @override
  int get maxRedirects => 0;

  @override
  set maxRedirects(int value) {
    _inner.maxRedirects = 0;
  }

  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;
  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int value) => _inner.contentLength = value;
  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  Future<HttpClientResponse> get done => _inner.done;
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  String get method => _inner.method;
  @override
  Uri get uri => _inner.uri;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) =>
      _inner.abort(exception, stackTrace);
  @override
  void add(List<int> data) => _inner.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);
  @override
  Future<dynamic> addStream(Stream<List<int>> stream) =>
      _inner.addStream(stream);
  @override
  Future<HttpClientResponse> close() {
    _inner.followRedirects = false;
    _inner.maxRedirects = 0;
    return _inner.close();
  }

  @override
  Future<dynamic> flush() => _inner.flush();
  @override
  void write(Object? object) => _inner.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _inner.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _inner.writeln(object);
}

class _VerifyConfigErrorApp extends StatelessWidget {
  const _VerifyConfigErrorApp({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Destiny 2 Build Creator (Verify)',
      theme: buildFlapTheme(brightness: Brightness.light),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              message,
              key: const Key('verify_config_error'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
