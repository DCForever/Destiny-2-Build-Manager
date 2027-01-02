import 'dart:convert';

import 'package:destiny2_storage/destiny2_storage.dart';

import 'http_client.dart';
import 'io/text_file.dart' as text_file;
import 'types/services.dart';
import 'types/stores.dart';

const kManifestUrl = 'https://www.bungie.net/Platform/Destiny2/Manifest/';
const kBungieBaseUrl = 'https://www.bungie.net';

const kMissingApiKeyMessage =
    'BUNGIE_API_KEY is required to download manifest data';

/// Stage 1: versioned download of raw manifest tables under [StorageRoot].
///
/// Port of product `BungieManifestService` for Windows / pure Dart hosts
/// (DART-018). Paths use [StorageRoot], not repo `.cache`.
/// File IO is conditional — web uses prebuilt entity bundles (DART-044).
class BungieManifestService {
  BungieManifestService({
    required this.storageRoot,
    required this.apiKey,
    ManifestHttpGet? httpGet,
    this.cacheRawTables = true,
    List<String>? tablesToDownload,
  })  : httpGet = httpGet ?? createUtf8ManifestHttpGet(),
        tablesToDownload = tablesToDownload ?? downloadRawTables;

  final StorageRoot storageRoot;

  /// Public Bungie API key only — never a client secret.
  final String? apiKey;

  final ManifestHttpGet httpGet;

  /// In-process memo of parsed raw tables.
  final bool cacheRawTables;

  /// Tables downloaded by [ensureCurrent] (default: product [downloadRawTables]).
  final List<String> tablesToDownload;

  final Map<String, Future<RawTable>> _rawTableCache = {};

  /// Settings-friendly status: cached / remote / stale / entity meta.
  Future<ManifestStatus> getStatus() async {
    final cachedVersion = await readCurrentVersion();
    final remoteVersion = await fetchRemoteVersion();
    final entityCache = cachedVersion == null
        ? null
        : await readEntityCacheMeta(cachedVersion);

    return ManifestStatus(
      cachedVersion: cachedVersion,
      remoteVersion: remoteVersion,
      isStale: computeIsStale(cachedVersion, remoteVersion),
      entityCache: entityCache,
    );
  }

  /// Downloads tables for the latest remote version.
  ///
  /// Does **not** stamp [writeCurrentVersion] — callers that rebuild entity
  /// stores (e.g. [WindowsManifestRefresh.refresh]) must write the version
  /// only after a successful rebuild so a failed refresh stays fail-closed.
  Future<String> ensureCurrent({bool forceFullDownload = false}) async {
    final key = apiKey;
    if (key == null || key.isEmpty) {
      throw ManifestServiceException(kMissingApiKeyMessage);
    }

    final metadata = await fetchManifestMetadata(key);
    await downloadTables(
      metadata,
      forceFullDownload: forceFullDownload,
    );
    _rawTableCache.clear();
    return metadata.version;
  }

  /// Loads one raw table for a downloaded [version] from disk.
  Future<RawTable> loadRawTable(String version, String table) async {
    final cacheKey = '$version::$table';
    if (cacheRawTables) {
      final hit = _rawTableCache[cacheKey];
      if (hit != null) return hit;
    }

    final loadPromise = _readAndParseRawTable(version, table);
    if (cacheRawTables) {
      _rawTableCache[cacheKey] = loadPromise;
      loadPromise.then<void>(
        (_) {},
        onError: (Object _, StackTrace __) {
          if (identical(_rawTableCache[cacheKey], loadPromise)) {
            _rawTableCache.remove(cacheKey);
          }
        },
      );
    }
    return loadPromise;
  }

  Future<RawTable> _readAndParseRawTable(String version, String table) async {
    final filePath = storageRoot.rawTablePath(version, table);
    final content = await text_file.readTextFile(filePath);
    if (content == null) {
      throw ManifestServiceException(
        'Raw table "$table" for version "$version" is not on disk. '
        'Call ensureCurrent() to download manifest tables.',
      );
    }
    final parsed = jsonDecode(content);
    if (parsed is! Map) {
      throw ManifestServiceException(
        'Raw table "$table" for version "$version" is not a valid JSON object.',
      );
    }
    // Prefer the decoded map as-is — Map.from on DestinyInventoryItemDefinition
    // (~190MB JSON) roughly doubles peak memory and can OOM Windows hosts.
    if (parsed is Map<String, dynamic>) return parsed;
    return Map<String, dynamic>.from(parsed);
  }

  Future<String?> readCurrentVersion() async {
    final text = await text_file.readTextFile(storageRoot.currentVersionPath);
    if (text == null) return null;
    try {
      final json = jsonDecode(text);
      if (json is Map && json['version'] is String) {
        return json['version'] as String;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<void> writeCurrentVersion(String version) async {
    await text_file.writeTextFile(
      storageRoot.currentVersionPath,
      jsonEncode({'version': version}),
    );
  }

  Future<EntityCacheMeta?> readEntityCacheMeta(String version) async {
    final text =
        await text_file.readTextFile(storageRoot.entityCacheMetaPath(version));
    if (text == null) return null;
    try {
      return EntityCacheMeta.fromJson(
        Map<String, dynamic>.from(jsonDecode(text) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> fetchRemoteVersion() async {
    final key = apiKey;
    if (key == null || key.isEmpty) return null;
    try {
      final metadata = await fetchManifestMetadata(key);
      return metadata.version;
    } catch (_) {
      return null;
    }
  }

  Future<ManifestMetadata> fetchManifestMetadata(String apiKey) async {
    final response = await httpGet(
      Uri.parse(kManifestUrl),
      headers: {'X-API-Key': apiKey},
    );
    if (!response.ok) {
      throw ManifestServiceException(
        'Manifest version check failed with status ${response.statusCode}',
      );
    }
    return parseManifestResponse(jsonDecode(response.body));
  }

  Future<void> downloadTables(
    ManifestMetadata metadata, {
    required bool forceFullDownload,
  }) async {
    final key = apiKey;
    if (key == null || key.isEmpty) {
      throw ManifestServiceException(kMissingApiKeyMessage);
    }

    for (final table in tablesToDownload) {
      final destination = storageRoot.rawTablePath(metadata.version, table);
      if (!forceFullDownload && await _rawTableFileIsValid(destination)) {
        continue;
      }
      await downloadTable(key, metadata, table, destination);
    }
  }

  /// Existing raw table files count as present only when they parse as a JSON
  /// object — truncated or corrupt files are re-fetched.
  ///
  /// Uses a zero-allocation structural scanner so checking ~190 MB tables like
  /// DestinyInventoryItemDefinition does not materialize a second object graph.
  Future<bool> _rawTableFileIsValid(String path) async {
    if (!await text_file.textFileExists(path)) return false;
    final content = await text_file.readTextFile(path);
    if (content == null) return false;
    return isValidJsonObjectText(content);
  }

  Future<void> downloadTable(
    String apiKey,
    ManifestMetadata metadata,
    String table,
    String destination,
  ) async {
    final relativePath = metadata.tablePaths[table];
    if (relativePath == null || relativePath.isEmpty) {
      throw ManifestServiceException(
        'Manifest response missing download path for $table',
      );
    }

    final url = Uri.parse('$kBungieBaseUrl$relativePath');
    final response = await httpGet(
      url,
      headers: {'X-API-Key': apiKey},
    );
    if (!response.ok) {
      throw ManifestServiceException(
        'Failed to download $table: HTTP ${response.statusCode}',
      );
    }

    if (!isValidJsonObjectText(response.body)) {
      throw ManifestServiceException(
        'Downloaded $table is not a valid JSON object',
      );
    }

    await text_file.writeTextFile(destination, response.body);
  }
}

/// Parse Bungie Platform Destiny2/Manifest JSON body.
ManifestMetadata parseManifestResponse(Object? json) {
  if (json is! Map) {
    throw ManifestServiceException('Unexpected Bungie manifest response shape');
  }
  final response = json['Response'];
  if (response is! Map) {
    throw ManifestServiceException('Unexpected Bungie manifest response shape');
  }
  final version = response['version'];
  if (version is! String) {
    throw ManifestServiceException('Manifest response missing version');
  }

  final pathsRoot = response['jsonWorldComponentContentPaths'];
  if (pathsRoot is! Map) {
    throw ManifestServiceException(
      'Manifest response missing English table paths',
    );
  }
  final en = pathsRoot['en'];
  if (en is! Map) {
    throw ManifestServiceException(
      'Manifest response missing English table paths',
    );
  }

  final tablePaths = <String, String>{};
  for (final entry in en.entries) {
    if (entry.value is String) {
      tablePaths[entry.key.toString()] = entry.value as String;
    }
  }

  return ManifestMetadata(version: version, tablePaths: tablePaths);
}

const int _kJsonContainerObject = 0;
const int _kJsonContainerArray = 1;
const int _kJsonExpectObjKeyOrEnd = 0;
const int _kJsonExpectObjKey = 1;
const int _kJsonExpectArrValOrEnd = 2;
const int _kJsonExpectValue = 3;
const int _kJsonExpectAfterValue = 4;

bool _isJsonHexDigit(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x46) ||
    (c >= 0x61 && c <= 0x66);

/// Validates RFC 8259 JSON object syntax in O(nesting depth) memory without
/// allocating Dart maps, lists, or strings.
bool isValidJsonObjectText(String s) {
  final n = s.length;
  var i = 0;

  void skipWs() {
    while (i < n) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        i++;
      } else {
        break;
      }
    }
  }

  bool scanString() {
    if (i >= n || s.codeUnitAt(i) != 0x22) return false;
    i++;
    while (i < n) {
      final c = s.codeUnitAt(i++);
      if (c == 0x22) return true;
      if (c < 0x20) return false;
      if (c == 0x5C) {
        if (i >= n) return false;
        final esc = s.codeUnitAt(i++);
        switch (esc) {
          case 0x22:
          case 0x5C:
          case 0x2F:
          case 0x62:
          case 0x66:
          case 0x6E:
          case 0x72:
          case 0x74:
            continue;
          case 0x75:
            if (i + 4 > n) return false;
            if (!_isJsonHexDigit(s.codeUnitAt(i)) ||
                !_isJsonHexDigit(s.codeUnitAt(i + 1)) ||
                !_isJsonHexDigit(s.codeUnitAt(i + 2)) ||
                !_isJsonHexDigit(s.codeUnitAt(i + 3))) {
              return false;
            }
            i += 4;
            continue;
          default:
            return false;
        }
      }
    }
    return false;
  }

  bool scanNumber() {
    if (i < n && s.codeUnitAt(i) == 0x2D) i++;
    if (i >= n) return false;
    final first = s.codeUnitAt(i);
    if (first == 0x30) {
      i++;
    } else if (first >= 0x31 && first <= 0x39) {
      i++;
      while (i < n) {
        final d = s.codeUnitAt(i);
        if (d >= 0x30 && d <= 0x39) {
          i++;
        } else {
          break;
        }
      }
    } else {
      return false;
    }
    if (i < n && s.codeUnitAt(i) == 0x2E) {
      i++;
      if (i >= n) return false;
      final d0 = s.codeUnitAt(i);
      if (d0 < 0x30 || d0 > 0x39) return false;
      i++;
      while (i < n) {
        final d = s.codeUnitAt(i);
        if (d >= 0x30 && d <= 0x39) {
          i++;
        } else {
          break;
        }
      }
    }
    if (i < n) {
      final e = s.codeUnitAt(i);
      if (e == 0x65 || e == 0x45) {
        i++;
        if (i < n) {
          final sign = s.codeUnitAt(i);
          if (sign == 0x2B || sign == 0x2D) i++;
        }
        if (i >= n) return false;
        final d0 = s.codeUnitAt(i);
        if (d0 < 0x30 || d0 > 0x39) return false;
        i++;
        while (i < n) {
          final d = s.codeUnitAt(i);
          if (d >= 0x30 && d <= 0x39) {
            i++;
          } else {
            break;
          }
        }
      }
    }
    return true;
  }

  bool scanLiteral(String lit) {
    final len = lit.length;
    if (i + len > n) return false;
    for (var j = 0; j < len; j++) {
      if (s.codeUnitAt(i + j) != lit.codeUnitAt(j)) return false;
    }
    i += len;
    return true;
  }

  skipWs();
  if (i >= n || s.codeUnitAt(i) != 0x7B) return false;
  i++;

  final stack = <int>[_kJsonContainerObject];
  var expect = _kJsonExpectObjKeyOrEnd;

  while (true) {
    skipWs();
    if (expect == _kJsonExpectAfterValue) {
      if (stack.isEmpty) break;
      if (i >= n) return false;
      final c = s.codeUnitAt(i);
      final top = stack.last;
      if (top == _kJsonContainerObject) {
        if (c == 0x2C) {
          i++;
          expect = _kJsonExpectObjKey;
        } else if (c == 0x7D) {
          i++;
          stack.removeLast();
        } else {
          return false;
        }
      } else {
        if (c == 0x2C) {
          i++;
          expect = _kJsonExpectValue;
        } else if (c == 0x5D) {
          i++;
          stack.removeLast();
        } else {
          return false;
        }
      }
      continue;
    }

    if (i >= n) return false;
    final c = s.codeUnitAt(i);

    if (expect == _kJsonExpectObjKeyOrEnd) {
      if (c == 0x7D) {
        i++;
        stack.removeLast();
        expect = _kJsonExpectAfterValue;
        continue;
      }
      if (!scanString()) return false;
      skipWs();
      if (i >= n || s.codeUnitAt(i) != 0x3A) return false;
      i++;
      expect = _kJsonExpectValue;
      continue;
    }

    if (expect == _kJsonExpectObjKey) {
      if (!scanString()) return false;
      skipWs();
      if (i >= n || s.codeUnitAt(i) != 0x3A) return false;
      i++;
      expect = _kJsonExpectValue;
      continue;
    }

    if (expect == _kJsonExpectArrValOrEnd && c == 0x5D) {
      i++;
      stack.removeLast();
      expect = _kJsonExpectAfterValue;
      continue;
    }

    // Expect a JSON value.
    if (c == 0x7B) {
      i++;
      stack.add(_kJsonContainerObject);
      expect = _kJsonExpectObjKeyOrEnd;
    } else if (c == 0x5B) {
      i++;
      stack.add(_kJsonContainerArray);
      expect = _kJsonExpectArrValOrEnd;
    } else if (c == 0x22) {
      if (!scanString()) return false;
      expect = _kJsonExpectAfterValue;
    } else if (c == 0x74) {
      if (!scanLiteral('true')) return false;
      expect = _kJsonExpectAfterValue;
    } else if (c == 0x66) {
      if (!scanLiteral('false')) return false;
      expect = _kJsonExpectAfterValue;
    } else if (c == 0x6E) {
      if (!scanLiteral('null')) return false;
      expect = _kJsonExpectAfterValue;
    } else {
      if (!scanNumber()) return false;
      expect = _kJsonExpectAfterValue;
    }
  }

  skipWs();
  return i == n;
}
