import 'dart:io';

import 'package:test/test.dart';

/// BUG-20261224-007 / AUDIT-BUG-007: one definition of
/// [kLocalLibraryMembershipId] in destiny2_db; duplicates elsewhere cause
/// ambiguous_import when hosts import both destiny2_app and destiny2_db.
final RegExp _definition = RegExp(
  r'''^\s*const\s+String\s+kLocalLibraryMembershipId\s*=''',
  multiLine: true,
);

void main() {
  test('kLocalLibraryMembershipId is defined once under flutter/', () {
    final flutterRoot = _findFlutterRoot();
    final hits = <String>[];

    for (final rootName in ['packages', 'apps']) {
      final root = Directory('${flutterRoot.path}/$rootName');
      if (!root.existsSync()) continue;
      for (final entity in root.listSync(recursive: true, followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (normalized.contains('/.dart_tool/') ||
            normalized.endsWith('.g.dart') ||
            normalized.contains('/test/')) {
          continue;
        }
        final text = entity.readAsStringSync();
        if (_definition.hasMatch(text)) {
          hits.add(normalized.substring(flutterRoot.path.length + 1));
        }
      }
    }

    expect(
      hits,
      ['packages/db/lib/src/repos/user_repository.dart'],
      reason: 'kLocalLibraryMembershipId must be defined only in destiny2_db '
          '(user_repository.dart). Duplicates cause ambiguous_import. Found:\n'
          '${hits.join('\n')}',
    );
  });
}

Directory _findFlutterRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final marker = File('${dir.path}/packages/db/lib/src/repos/user_repository.dart');
    if (marker.existsSync()) return dir;
    final nested = File(
      '${dir.path}/flutter/packages/db/lib/src/repos/user_repository.dart',
    );
    if (nested.existsSync()) return Directory('${dir.path}/flutter');
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('flutter/ root not found from ${Directory.current.path}');
}
