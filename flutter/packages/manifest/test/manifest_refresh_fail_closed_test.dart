import 'dart:convert';
import 'dart:io';

import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_manifest/src/io/text_file_io.dart' as text_file;
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:test/test.dart';

/// Skeptic audit 2026-12-07 item 3: atomic, fail-closed manifest refresh.
///
/// These tests encode the required contract on main `9dcf1a41` gaps:
/// in-place writes, version stamped before rebuild, existence-only raw skip,
/// and missing raw tables coerced to `{}`.

const _oldVersion = 'failclosed.old.v1';
const _newVersion = 'failclosed.new.v1';
const _tableFixture = {'123': {'hash': 123}};

Map<String, dynamic> _manifestResponse(
  String version, {
  List<String>? tables,
}) {
  final list = tables ?? downloadRawTables;
  return {
    'Response': {
      'version': version,
      'jsonWorldComponentContentPaths': {
        'en': {
          for (final t in list) t: '/common/destiny2/content/json/en/$t.json',
        },
      },
    },
  };
}

ManifestHttpGet _tableHttpGet(
  String version, {
  List<String>? tables,
  void Function(String table)? onTableFetch,
}) {
  final tableList = tables ?? downloadRawTables;
  return (Uri uri, {Map<String, String>? headers}) async {
    final url = uri.toString();
    if (url.contains('/Platform/Destiny2/Manifest')) {
      return ManifestHttpResponse(
        statusCode: 200,
        body: jsonEncode(_manifestResponse(version, tables: tableList)),
      );
    }
    for (final table in tableList) {
      if (url.endsWith('$table.json')) {
        onTableFetch?.call(table);
        return ManifestHttpResponse(
          statusCode: 200,
          body: jsonEncode(_tableFixture),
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
    tmp = await Directory.systemTemp.createTemp('manifest-fail-closed-');
    root = StorageRoot(basePath: tmp.path);
    await root.ensureLayout();
  });

  tearDown(() async {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  test('interrupted write leaves the old file', () async {
    final path = '${tmp.path}/atomic-target.json';
    const oldContent = '{"keep":true}';
    await File(path).writeAsString(oldContent, flush: true);

    // Atomic writers stage via `$path.tmp` then rename. A canary at the staging
    // path is overwritten by the staging write and removed by the rename.
    final staging = File('$path.tmp');
    await staging.writeAsString('canary', flush: true);

    await text_file.writeTextFile(path, '{"keep":false}');

    expect(
      await staging.exists(),
      isFalse,
      reason: 'write must stage via .tmp then rename (no leftover staging file)',
    );
    expect(await File(path).readAsString(), '{"keep":false}');

    // Failed rename must not clobber the live file (storage-package pattern).
    await File(path).writeAsString(oldContent, flush: true);
    await expectLater(
      text_file.writeTextFile(
        path,
        '{"keep":false}',
        beforeRename: () async {
          throw StateError('simulated interrupt before rename');
        },
      ),
      throwsA(isA<StateError>()),
    );
    expect(await File(path).readAsString(), oldContent);
    expect(await File('$path.tmp').exists(), isFalse);
  });

  test('AUDIT-20261231-BUG-32 writeTextFile removes .tmp if write/flush fails',
      () async {
    final path = '${tmp.path}/write-fail-target.json';
    const oldContent = '{"keep":true}';
    await File(path).writeAsString(oldContent, flush: true);

    await expectLater(
      text_file.writeTextFile(
        path,
        '{"corrupt":true}',
        beforeFlush: () async {
          throw StateError('simulated disk error during write/flush');
        },
      ),
      throwsA(isA<StateError>()),
    );

    expect(await File(path).readAsString(), oldContent);
    expect(await File('$path.tmp').exists(), isFalse);
  });

  test('rebuild failure leaves the old version', () async {
    await File(root.currentVersionPath).writeAsString(
      jsonEncode({'version': _oldVersion}),
      flush: true,
    );

    // Download a non-MVP table only so ensureCurrent can succeed while the
    // entity rebuild is missing every MVP raw table.
    const downloadOnly = ['DestinyLoadoutNameDefinition'];
    final api = WindowsManifestRefresh(
      storageRoot: root,
      apiKey: 'test-key',
      tablesToDownload: downloadOnly,
      httpGet: _tableHttpGet(_newVersion, tables: downloadOnly),
    );

    await expectLater(
      api.refresh(rebuildInIsolate: false),
      throwsA(isA<ManifestServiceException>()),
    );

    final versionJson = jsonDecode(
      await File(root.currentVersionPath).readAsString(),
    ) as Map<String, dynamic>;
    expect(
      versionJson['version'],
      _oldVersion,
      reason: 'failed rebuild must not stamp the new manifest version',
    );
  });

  test('truncated existing file is re-fetched', () async {
    final table = downloadRawTables.first;
    final truncatedPath = root.rawTablePath(_newVersion, table);
    await File(truncatedPath).parent.create(recursive: true);
    await File(truncatedPath).writeAsString('{truncated', flush: true);

    for (final other in downloadRawTables.skip(1)) {
      final path = root.rawTablePath(_newVersion, other);
      await File(path).parent.create(recursive: true);
      await File(path).writeAsString(jsonEncode(_tableFixture), flush: true);
    }

    final fetched = <String>[];
    final service = BungieManifestService(
      storageRoot: root,
      apiKey: 'test-key',
      httpGet: _tableHttpGet(_newVersion, onTableFetch: fetched.add),
    );

    await service.ensureCurrent();

    expect(
      fetched,
      contains(table),
      reason: 'unparseable raw table on disk must be re-downloaded',
    );
    expect(jsonDecode(await File(truncatedPath).readAsString()), _tableFixture);
  });

  test('missing raw table fails and keeps the prior state', () async {
    await File(root.currentVersionPath).writeAsString(
      jsonEncode({'version': _oldVersion}),
      flush: true,
    );
    final oldMetaPath = root.entityCacheMetaPath(_oldVersion);
    await File(oldMetaPath).parent.create(recursive: true);
    await File(oldMetaPath).writeAsString(
      jsonEncode({
        'manifestVersion': _oldVersion,
        'builtAt': '2026-01-01T00:00:00.000Z',
        'counts': {'weapons': 1},
      }),
      flush: true,
    );

    await expectLater(
      rebuildEntityCacheLocal(
        basePath: root.basePath,
        version: _newVersion,
      ),
      throwsA(
        isA<ManifestServiceException>().having(
          (e) => e.message,
          'message',
          contains('missing'),
        ),
      ),
    );

    final versionJson = jsonDecode(
      await File(root.currentVersionPath).readAsString(),
    ) as Map<String, dynamic>;
    expect(versionJson['version'], _oldVersion);
    expect(await File(oldMetaPath).exists(), isTrue);
    final oldMeta = jsonDecode(await File(oldMetaPath).readAsString()) as Map;
    expect(oldMeta['counts']['weapons'], 1);

    // Rebuild must not have written a new-version entity meta from empty maps.
    expect(await File(root.entityCacheMetaPath(_newVersion)).exists(), isFalse);
  });
}
