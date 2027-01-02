import 'dart:convert';
import 'dart:io';

import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_manifest/src/raw/raw_types.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:test/test.dart';

const testVersion = 'test.manifest.version';
const otherVersion = 'other.manifest.version';
const tableFixture = {'123': {'hash': 123}};

Map<String, dynamic> buildManifestResponse(
  String version, {
  List<String>? tables,
}) {
  final list = tables ?? downloadRawTables;
  final en = <String, String>{
    for (final t in list) t: '/common/destiny2/content/json/en/$t.json',
  };
  return {
    'Response': {
      'version': version,
      'jsonWorldComponentContentPaths': {'en': en},
    },
  };
}

ManifestHttpGet createTableFetchMock(
  String version, {
  List<String>? tables,
  void Function(String url)? onCall,
}) {
  final tableList = tables ?? downloadRawTables;
  return (Uri uri, {Map<String, String>? headers}) async {
    onCall?.call(uri.toString());
    final url = uri.toString();
    if (url == kManifestUrl || url.contains('/Platform/Destiny2/Manifest')) {
      return ManifestHttpResponse(
        statusCode: 200,
        body: jsonEncode(buildManifestResponse(version, tables: tableList)),
      );
    }
    for (final table in tableList) {
      if (url.endsWith('$table.json')) {
        return ManifestHttpResponse(
          statusCode: 200,
          body: jsonEncode(tableFixture),
        );
      }
    }
    return const ManifestHttpResponse(statusCode: 404, body: 'not found');
  };
}

void main() {
  late Directory tmp;
  late StorageRoot root;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('dart-018-manifest-');
    root = StorageRoot(basePath: tmp.path);
    await root.ensureLayout();
  });

  tearDown(() async {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  group('BungieManifestService ensureCurrent', () {
    test('downloads all tables and returns version without stamping', () async {
      final urls = <String>[];
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'test-api-key',
        httpGet: createTableFetchMock(testVersion, onCall: urls.add),
      );

      final version = await service.ensureCurrent();
      expect(version, testVersion);

      // 1 metadata + N tables
      expect(urls.length, 1 + downloadRawTables.length);

      for (final table in downloadRawTables) {
        final file = File(root.rawTablePath(testVersion, table));
        expect(await file.exists(), isTrue, reason: table);
        expect(jsonDecode(await file.readAsString()), tableFixture);
      }

      // Version is stamped by refresh after a successful rebuild, not here.
      expect(await File(root.currentVersionPath).exists(), isFalse);
    });

    test('partial skips tables already on disk', () async {
      for (final table in downloadRawTables) {
        final path = root.rawTablePath(testVersion, table);
        await File(path).parent.create(recursive: true);
        await File(path).writeAsString(jsonEncode(tableFixture));
      }

      var calls = 0;
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'test-api-key',
        httpGet: (uri, {headers}) async {
          calls++;
          return ManifestHttpResponse(
            statusCode: 200,
            body: jsonEncode(buildManifestResponse(testVersion)),
          );
        },
      );

      final version = await service.ensureCurrent();
      expect(version, testVersion);
      expect(calls, 1); // metadata only
    });

    test('full re-download overwrites existing tables', () async {
      for (final table in downloadRawTables) {
        final path = root.rawTablePath(testVersion, table);
        await File(path).parent.create(recursive: true);
        await File(path).writeAsString(jsonEncode({'old': true}));
      }

      var tableDownloads = 0;
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'test-api-key',
        httpGet: (uri, {headers}) async {
          final url = uri.toString();
          if (url.contains('/Platform/Destiny2/Manifest')) {
            return ManifestHttpResponse(
              statusCode: 200,
              body: jsonEncode(buildManifestResponse(testVersion)),
            );
          }
          tableDownloads++;
          return ManifestHttpResponse(
            statusCode: 200,
            body: jsonEncode(tableFixture),
          );
        },
      );

      await service.ensureCurrent(forceFullDownload: true);
      expect(tableDownloads, downloadRawTables.length);
      final sample = jsonDecode(
        await File(
          root.rawTablePath(testVersion, downloadRawTables.first),
        ).readAsString(),
      );
      expect(sample, tableFixture);
    });

    test('throws without apiKey', () async {
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: null,
      );
      expect(
        () => service.ensureCurrent(),
        throwsA(
          isA<ManifestServiceException>().having(
            (e) => e.message,
            'message',
            contains('BUNGIE_API_KEY'),
          ),
        ),
      );
    });
  });

  group('BungieManifestService getStatus', () {
    test('isStale=true when versions differ', () async {
      await File(root.currentVersionPath).writeAsString(
        jsonEncode({'version': testVersion}),
      );
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        httpGet: createTableFetchMock(otherVersion),
      );
      final status = await service.getStatus();
      expect(status.cachedVersion, testVersion);
      expect(status.remoteVersion, otherVersion);
      expect(status.isStale, isTrue);
    });

    test('isStale=true when nothing is cached', () async {
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        httpGet: createTableFetchMock(testVersion),
      );
      final status = await service.getStatus();
      expect(status.cachedVersion, isNull);
      expect(status.remoteVersion, testVersion);
      expect(status.isStale, isTrue);
    });

    test('isStale=false when versions match', () async {
      await File(root.currentVersionPath).writeAsString(
        jsonEncode({'version': testVersion}),
      );
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        httpGet: createTableFetchMock(testVersion),
      );
      final status = await service.getStatus();
      expect(status.isStale, isFalse);
    });

    test('remoteVersion null when fetch rejects; no cache → still stale',
        () async {
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        httpGet: (uri, {headers}) async {
          throw Exception('network down');
        },
      );
      final status = await service.getStatus();
      expect(status.remoteVersion, isNull);
      expect(status.cachedVersion, isNull);
      expect(status.isStale, isTrue);
    });

    test('remoteVersion null with cache → isStale false', () async {
      await File(root.currentVersionPath).writeAsString(
        jsonEncode({'version': testVersion}),
      );
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        httpGet: (uri, {headers}) async {
          throw Exception('network down');
        },
      );
      final status = await service.getStatus();
      expect(status.remoteVersion, isNull);
      expect(status.cachedVersion, testVersion);
      expect(status.isStale, isFalse);
    });

    test('returns entity cache meta when present', () async {
      await File(root.currentVersionPath).writeAsString(
        jsonEncode({'version': testVersion}),
      );
      final metaPath = root.entityCacheMetaPath(testVersion);
      await File(metaPath).parent.create(recursive: true);
      await File(metaPath).writeAsString(
        jsonEncode({
          'manifestVersion': testVersion,
          'builtAt': '2026-06-12T00:00:00.000Z',
          'counts': {'weapons': 3, 'aspects': 7},
        }),
      );
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        httpGet: createTableFetchMock(testVersion),
      );
      final status = await service.getStatus();
      expect(status.entityCache?.manifestVersion, testVersion);
      expect(status.entityCache?.counts['weapons'], 3);
    });
  });

  group('loadRawTable', () {
    test('round-trips written JSON', () async {
      final table = downloadRawTables.first;
      final path = root.rawTablePath(testVersion, table);
      await File(path).parent.create(recursive: true);
      await File(path).writeAsString(jsonEncode(tableFixture));

      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
      );
      final loaded = await service.loadRawTable(testVersion, table);
      expect(loaded, tableFixture);
    });

    test('memoizes within a service instance', () async {
      final table = downloadRawTables.first;
      final path = root.rawTablePath(testVersion, table);
      await File(path).parent.create(recursive: true);
      await File(path).writeAsString(jsonEncode(tableFixture));

      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
      );
      final a = await service.loadRawTable(testVersion, table);
      final b = await service.loadRawTable(testVersion, table);
      expect(identical(a, b), isTrue);
    });

    test('throws when file missing', () async {
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
      );
      expect(
        () => service.loadRawTable(testVersion, downloadRawTables.first),
        throwsA(
          isA<ManifestServiceException>().having(
            (e) => e.message,
            'message',
            contains('ensureCurrent()'),
          ),
        ),
      );
    });
  });

  group('computeIsStale', () {
    test('rules', () {
      expect(computeIsStale(null, 'v'), isTrue);
      expect(computeIsStale(null, null), isTrue);
      expect(computeIsStale('v1', null), isFalse);
      expect(computeIsStale('v1', 'v1'), isFalse);
      expect(computeIsStale('v1', 'v2'), isTrue);
    });
  });

  group('AUDIT-20261231-BUG-08 manifest memory amplification', () {
    test('downloadTable writes raw body verbatim without jsonEncode re-serialization', () async {
      const prettyBody = '{\n  "123" : { "hash" : 123, "ok" : true }\n}';
      final table = downloadRawTables.first;
      final service = BungieManifestService(
        storageRoot: root,
        apiKey: 'k',
        tablesToDownload: [table],
        httpGet: (Uri uri, {Map<String, String>? headers}) async {
          if (uri.toString().contains('/Platform/Destiny2/Manifest')) {
            return ManifestHttpResponse(
              statusCode: 200,
              body: jsonEncode(buildManifestResponse(testVersion, tables: [table])),
            );
          }
          return const ManifestHttpResponse(statusCode: 200, body: prettyBody);
        },
      );

      await service.ensureCurrent();
      final saved = await File(root.rawTablePath(testVersion, table)).readAsString();
      expect(
        saved,
        prettyBody,
        reason: 'downloadTable must write response.body directly instead of jsonEncode(parsed)',
      );
    });

    test('downloadTable still rejects non-object and malformed JSON payloads', () async {
      final table = downloadRawTables.first;
      for (final bad in const ['[]', '"str"', '123', '{truncated', '{"a": 1,}', '{"a": 1} extra']) {
        final service = BungieManifestService(
          storageRoot: root,
          apiKey: 'k',
          tablesToDownload: [table],
          httpGet: (Uri uri, {Map<String, String>? headers}) async {
            if (uri.toString().contains('/Platform/Destiny2/Manifest')) {
              return ManifestHttpResponse(
                statusCode: 200,
                body: jsonEncode(buildManifestResponse(testVersion, tables: [table])),
              );
            }
            return ManifestHttpResponse(statusCode: 200, body: bad);
          },
        );

        await expectLater(
          service.ensureCurrent(forceFullDownload: true),
          throwsA(isA<ManifestServiceException>()),
          reason: 'payload "$bad" must be rejected',
        );
      }
    });

    test('RawInventoryItem reuses Map<String, dynamic> sub-maps without cloning', () {
      final invMap = <String, dynamic>{'tierType': 6};
      final equipMap = <String, dynamic>{'equipmentSlotTypeHash': 1};
      final plugMap = <String, dynamic>{'plugCategoryIdentifier': 'intrinsics'};
      final socketsMap = <String, dynamic>{'socketEntries': <dynamic>[], 'socketCategories': <dynamic>[]};
      final perkMap = <String, dynamic>{'perkHash': 10};
      final tipMap = <String, dynamic>{'displayString': 'tip'};
      final rawMap = <String, dynamic>{
        'hash': 42,
        'displayProperties': <String, dynamic>{'name': 'Test', 'description': ''},
        'inventory': invMap,
        'equippingBlock': equipMap,
        'plug': plugMap,
        'sockets': socketsMap,
        'perks': <dynamic>[perkMap],
        'tooltipNotifications': <dynamic>[tipMap],
      };

      final item = RawInventoryItem.tryParse(rawMap)!;
      expect(identical(item.raw, rawMap), isTrue);
      expect(identical(item.inventory, invMap), isTrue);
      expect(identical(item.equippingBlock, equipMap), isTrue);
      expect(identical(item.plug, plugMap), isTrue);
      expect(identical(item.sockets, socketsMap), isTrue);
      expect(identical(item.perks.single, perkMap), isTrue);
      expect(identical(item.tooltipNotifications.single, tipMap), isTrue);
    });

    test('isolate_rebuild_io and http_client_io avoid unconditional full-table copies', () {
      final isolateSrc =
          File('lib/src/isolate_rebuild_io.dart').readAsStringSync();
      expect(
        isolateSrc,
        contains('if (parsed is Map<String, dynamic>) return parsed;'),
        reason: 'isolate_rebuild_io must avoid Map.from copy on Map<String, dynamic>',
      );
      final httpSrc = File('lib/src/http_client_io.dart').readAsStringSync();
      expect(
        httpSrc,
        isNot(contains('Uint8List.fromList(builder.takeBytes())')),
        reason: 'http_client_io must not duplicate builder.takeBytes() Uint8List',
      );
    });
  });
}
