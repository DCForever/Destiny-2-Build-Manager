import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';

/// Drives real user journeys against the running `main_verify.dart` Flutter app
/// using Flutter Driver (Keys / text finders only — no coordinates, no internal
/// setters) and writes screenshots + JSON report into `<evidence-dir>`.
///
/// Usage (via drive.sh, cwd = flutter/apps/windows_host):
///   dart run drive_journey.dart <vm-url> <journey> <data-dir> <evidence-dir> <audit-log>
Future<void> main(List<String> args) async {
  if (args.length < 5) {
    stderr.writeln(
      'Usage: drive_journey.dart <vm-url> <journey> <data-dir> <evidence-dir> <audit-log>',
    );
    exitCode = 2;
    return;
  }

  var vmUrl = args[0].trim();
  if (!vmUrl.endsWith('/')) vmUrl = '$vmUrl/';
  final journey = args[1].trim();
  final dataDir = Directory(args[2]);
  final evidenceDir = Directory(args[3]);
  final auditLogFile = File(args[4]);
  await evidenceDir.create(recursive: true);

  final driver = await FlutterDriver.connect(dartVmServiceUrl: vmUrl);
  try {
    final report = await driver.runUnsynchronized<Map<String, Object?>>(() {
      return switch (journey) {
        'apply-dry-run' => _runApplyDryRun(
            driver: driver,
            dataDir: dataDir,
            evidenceDir: evidenceDir,
            auditLogFile: auditLogFile,
          ),
        'fill-in' => _runFillIn(
            driver: driver,
            dataDir: dataDir,
            evidenceDir: evidenceDir,
            auditLogFile: auditLogFile,
          ),
        'builds-library' => _runBuildsLibrary(
            driver: driver,
            evidenceDir: evidenceDir,
            auditLogFile: auditLogFile,
          ),
        'dim-csv-import' => _runDimCsvImport(
            driver: driver,
            dataDir: dataDir,
            evidenceDir: evidenceDir,
            auditLogFile: auditLogFile,
          ),
        _ => throw ArgumentError('Unknown journey: $journey'),
      };
    });

    final reportFile = File('${evidenceDir.path}/${journey}_report.json');
    await reportFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
      flush: true,
    );
    stdout.writeln('JOURNEY_OK journey=$journey report=${reportFile.path}');
  } catch (e, st) {
    stderr.writeln('JOURNEY_FAIL journey=$journey error=$e\n$st');
    exitCode = 1;
  } finally {
    await driver.close();
  }
}

Future<String> _shot(
  FlutterDriver driver,
  Directory evidenceDir,
  String name,
) async {
  final bytes = await driver.screenshot();
  final path = '${evidenceDir.path}/$name.png';
  await File(path).writeAsBytes(bytes, flush: true);
  stdout.writeln('screenshot: $path (${bytes.length} bytes)');
  return path;
}

Map<String, int> _snapshotFiles(Directory root) {
  final out = <String, int>{};
  if (!root.existsSync()) return out;
  for (final entity in root.listSync(recursive: true)) {
    if (entity is! File) continue;
    final rel = entity.path
        .replaceFirst(root.path, '')
        .replaceFirst(RegExp(r'^/'), '');
    out[rel] = entity.lengthSync();
  }
  return out;
}

List<Map<String, dynamic>> _readAuditEvents(File auditLogFile) {
  if (!auditLogFile.existsSync()) return const [];
  final lines = auditLogFile
      .readAsLinesSync()
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty);
  return [
    for (final line in lines)
      Map<String, dynamic>.from(jsonDecode(line) as Map),
  ];
}

Future<void> _openBuildsTab(FlutterDriver driver) async {
  await driver.waitFor(
    find.byValueKey('new_ui_nav_rail'),
    timeout: const Duration(seconds: 15),
  );
  await driver.tap(
    find.descendant(
      of: find.byValueKey('new_ui_nav_rail'),
      matching: find.text('Builds'),
    ),
  );
  await driver.waitFor(
    find.byValueKey('builds_mock_page'),
    timeout: const Duration(seconds: 15),
  );
  await driver.waitFor(
    find.byValueKey('builds_mock_sidebar_matrix_0'),
    timeout: const Duration(seconds: 15),
  );
}

Future<Map<String, Object?>> _runApplyDryRun({
  required FlutterDriver driver,
  required Directory dataDir,
  required Directory evidenceDir,
  required File auditLogFile,
}) async {
  await _openBuildsTab(driver);
  final buildsListShot = await _shot(driver, evidenceDir, '01_builds_list');

  // Open build matrix_0 (Starfire Solar Verification) via sidebar row.
  await driver.tap(find.byValueKey('builds_mock_sidebar_matrix_0'));
  await driver.waitFor(
    find.byValueKey('builds_mock_build_detail'),
    timeout: const Duration(seconds: 15),
  );

  // Wait for Apply target resolution from fixture profile (Warlock 2010 · …4821).
  await driver.waitFor(
    find.byValueKey('builds_mock_apply_target_matrix_0'),
    timeout: const Duration(seconds: 15),
  );
  final targetLabel = await driver.getText(
    find.byValueKey('builds_mock_apply_target_matrix_0'),
  );
  final beforeShot = await _shot(driver, evidenceDir, '02_apply_before');
  final filesBefore = _snapshotFiles(dataDir);

  // Tap Apply to character (intercepted at BungieHttpTransport in dry-run).
  await driver.tap(find.byValueKey('builds_mock_apply_character_matrix_0'));
  await driver.waitFor(
    find.byValueKey('builds_mock_apply_progress_matrix_0'),
    timeout: const Duration(seconds: 20),
  );

  // Poll until final summary appears ("8 applied, 0 failed").
  String summaryText = '';
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  while (DateTime.now().isBefore(deadline)) {
    summaryText = await driver.getText(
      find.byValueKey('builds_mock_apply_summary_matrix_0'),
    );
    if (summaryText.contains('applied') && summaryText.contains('failed')) {
      break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  if (summaryText != '8 applied, 0 failed') {
    throw StateError(
      'Expected Apply summary "8 applied, 0 failed", got "$summaryText"',
    );
  }

  final afterShot = await _shot(driver, evidenceDir, '03_apply_after');
  final filesAfter = _snapshotFiles(dataDir);

  // Verify dry-run observations: zero real network sends, intercepted writes logged,
  // and no build/CSV/plan files mutated on disk.
  final events = _readAuditEvents(auditLogFile);
  final networkSentEvents =
      events.where((e) => e['network_sent'] == true).toList();
  final blockedExternal =
      events.where((e) => e['event'] == 'blocked_external_http').toList();
  final blockedBungieExternal = blockedExternal
      .where((e) => '${e['host']}'.toLowerCase().contains('bungie'))
      .toList();
  final interceptedWrites =
      events.where((e) => e['event'] == 'dry_run_write_intercepted').toList();
  final transferCalls = interceptedWrites
      .where((e) => '${e['path']}'.endsWith('/TransferItem/'))
      .toList();
  final equipCalls = interceptedWrites
      .where((e) => '${e['path']}'.endsWith('/EquipItems/'))
      .toList();

  if (networkSentEvents.isNotEmpty) {
    throw StateError('Observed network_sent=true events: $networkSentEvents');
  }
  if (blockedBungieExternal.isNotEmpty) {
    throw StateError(
      'Observed direct Bungie external HTTP attempts: $blockedBungieExternal',
    );
  }
  if (transferCalls.length != 2) {
    throw StateError(
      'Expected 2 dry-run TransferItem intercepts (2 vault items), got ${transferCalls.length}',
    );
  }
  if (equipCalls.length != 1) {
    throw StateError(
      'Expected 1 dry-run EquipItems bulk intercept, got ${equipCalls.length}',
    );
  }

  final mutatedFiles = <String>[];
  for (final key in {...filesBefore.keys, ...filesAfter.keys}) {
    if (filesBefore[key] != filesAfter[key]) {
      mutatedFiles.add(key);
    }
  }
  if (mutatedFiles.isNotEmpty) {
    throw StateError('Apply dry-run unexpectedly mutated files: $mutatedFiles');
  }

  return {
    'journey': 'apply-dry-run',
    'status': 'pass',
    'apply_target_label': targetLabel,
    'apply_summary': summaryText,
    'dry_run_observations': {
      'network_sent_count': networkSentEvents.length,
      'blocked_bungie_http_count': blockedBungieExternal.length,
      'blocked_non_bungie_http_hosts': [
        for (final e in blockedExternal) '${e['host']}',
      ].toSet().toList()
        ..sort(),
      'intercepted_transfer_count': transferCalls.length,
      'intercepted_equip_items_count': equipCalls.length,
      'intercepted_writes': interceptedWrites,
      'mutated_data_files': mutatedFiles,
    },
    'screenshots': [buildsListShot, beforeShot, afterShot],
  };
}

Future<Map<String, Object?>> _runFillIn({
  required FlutterDriver driver,
  required Directory dataDir,
  required Directory evidenceDir,
  required File auditLogFile,
}) async {
  await _openBuildsTab(driver);
  await driver.tap(find.byValueKey('builds_mock_sidebar_matrix_0'));
  await driver.waitFor(
    find.byValueKey('builds_mock_build_detail'),
    timeout: const Duration(seconds: 15),
  );
  final beforeShot = await _shot(driver, evidenceDir, '01_fill_in_before');
  final filesBefore = _snapshotFiles(dataDir);

  await driver.tap(find.byValueKey('builds_mock_fill_in_matrix_0'));
  await driver.waitFor(
    find.byValueKey('fill_in_saved_title'),
    timeout: const Duration(seconds: 20),
  );
  final savedTitle =
      await driver.getText(find.byValueKey('fill_in_saved_title'));
  final afterShot = await _shot(driver, evidenceDir, '02_fill_in_after');
  final filesAfter = _snapshotFiles(dataDir);

  final missingPlanFile = File('${dataDir.path}/fill_in/missing_by_build.json');
  if (!missingPlanFile.existsSync()) {
    throw StateError('Fill In did not write fill_in/missing_by_build.json');
  }
  final events = _readAuditEvents(auditLogFile);
  final blockedExternal =
      events.where((e) => e['event'] == 'blocked_external_http').toList();
  final blockedBungieExternal = blockedExternal
      .where((e) => '${e['host']}'.toLowerCase().contains('bungie'))
      .toList();
  final bungieCalls = events
      .where(
        (e) =>
            e['event'] == 'fixture_read' ||
            e['event'] == 'dry_run_write_intercepted',
      )
      .toList();
  if (blockedBungieExternal.isNotEmpty || bungieCalls.isNotEmpty) {
    throw StateError(
      'Fill In must make zero Bungie calls (blockedBungie=$blockedBungieExternal, bungie=$bungieCalls)',
    );
  }

  return {
    'journey': 'fill-in',
    'status': 'pass',
    'saved_title': savedTitle,
    'missing_plan_bytes': missingPlanFile.lengthSync(),
    'files_before': filesBefore.keys.toList()..sort(),
    'files_after': filesAfter.keys.toList()..sort(),
    'bungie_calls': bungieCalls.length,
    'blocked_bungie_http': blockedBungieExternal.length,
    'blocked_non_bungie_http_hosts': [
      for (final e in blockedExternal) '${e['host']}',
    ].toSet().toList()
      ..sort(),
    'screenshots': [beforeShot, afterShot],
  };
}

Future<Map<String, Object?>> _runBuildsLibrary({
  required FlutterDriver driver,
  required Directory evidenceDir,
  required File auditLogFile,
}) async {
  await _openBuildsTab(driver);
  final initialCount =
      await driver.getText(find.byValueKey('builds_mock_count'));
  final gridShot = await _shot(driver, evidenceDir, '01_builds_grid');

  // Filter via search field.
  await driver.tap(find.byValueKey('builds_mock_search'));
  await driver.enterText('Nezarec');
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final filteredCount =
      await driver.getText(find.byValueKey('builds_mock_count'));
  final filteredShot = await _shot(driver, evidenceDir, '02_builds_filtered');

  if (!filteredCount.startsWith('Showing 1 of 3')) {
    throw StateError(
      'Expected filtered count "Showing 1 of 3 builds", got "$filteredCount"',
    );
  }

  // Open detail and return via Back.
  await driver.tap(find.byValueKey('builds_mock_sidebar_matrix_1'));
  await driver.waitFor(
    find.byValueKey('builds_mock_build_detail'),
    timeout: const Duration(seconds: 10),
  );
  final detailShot = await _shot(driver, evidenceDir, '03_build_detail');
  await driver.tap(find.byValueKey('builds_mock_detail_back'));
  await driver.waitFor(
    find.byValueKey('builds_mock_detail'),
    timeout: const Duration(seconds: 10),
  );

  final events = _readAuditEvents(auditLogFile);
  final blockedExternal =
      events.where((e) => e['event'] == 'blocked_external_http').toList();

  return {
    'journey': 'builds-library',
    'status': 'pass',
    'initial_count': initialCount,
    'filtered_count': filteredCount,
    'blocked_external_http': blockedExternal.length,
    'screenshots': [gridShot, filteredShot, detailShot],
  };
}

Future<Map<String, Object?>> _runDimCsvImport({
  required FlutterDriver driver,
  required Directory dataDir,
  required Directory evidenceDir,
  required File auditLogFile,
}) async {
  await driver.waitFor(
    find.byValueKey('new_ui_nav_rail'),
    timeout: const Duration(seconds: 15),
  );
  await driver.tap(
    find.descendant(
      of: find.byValueKey('new_ui_nav_rail'),
      matching: find.text('Settings'),
    ),
  );
  await driver.waitFor(
    find.byValueKey('settings_page'),
    timeout: const Duration(seconds: 15),
  );

  final settingsList = find.descendant(
    of: find.byValueKey('settings_page'),
    matching: find.byType('ListView'),
  );
  // Small dyScroll avoids overshooting past DIM cards in the Settings ListView.
  await driver.scrollUntilVisible(
    settingsList,
    find.byValueKey('dim_armor_csv_import_source_field'),
    dyScroll: -80,
    timeout: const Duration(seconds: 30),
  );
  final beforeStatus =
      await driver.getText(find.byValueKey('dim_armor_csv_import_status'));
  final beforeShot = await _shot(driver, evidenceDir, '01_dim_csv_before');

  final armorCsv = '${dataDir.path}/seed_sources/dim_armor_inventory.csv';
  final weaponsCsv = '${dataDir.path}/seed_sources/dim_weapons_inventory.csv';

  await driver.tap(
    find.byValueKey('dim_armor_csv_import_source_field'),
    timeout: const Duration(seconds: 15),
  );
  await driver.enterText(armorCsv);
  await driver.tap(find.byValueKey('dim_armor_csv_import_import'));
  await Future<void>.delayed(const Duration(milliseconds: 500));
  final armorStatus =
      await driver.getText(find.byValueKey('dim_armor_csv_import_status'));

  await driver.scrollUntilVisible(
    settingsList,
    find.byValueKey('dim_weapons_csv_import_source_field'),
    dyScroll: -80,
    timeout: const Duration(seconds: 30),
  );
  await driver.tap(
    find.byValueKey('dim_weapons_csv_import_source_field'),
    timeout: const Duration(seconds: 15),
  );
  await driver.enterText(weaponsCsv);
  await driver.tap(find.byValueKey('dim_weapons_csv_import_import'));
  await Future<void>.delayed(const Duration(milliseconds: 500));
  final weaponsStatus =
      await driver.getText(find.byValueKey('dim_weapons_csv_import_status'));

  final afterShot = await _shot(driver, evidenceDir, '02_dim_csv_after');

  final armorCache = File('${dataDir.path}/fill_in/dim_armor_inventory.csv');
  final weaponsCache =
      File('${dataDir.path}/fill_in/dim_weapons_inventory.csv');
  if (!armorCache.existsSync() || !weaponsCache.existsSync()) {
    throw StateError('DIM CSV import did not create fill_in cache files');
  }
  if (!File(armorCsv).existsSync() || !File(weaponsCsv).existsSync()) {
    throw StateError('Source CSV files must never be moved or deleted');
  }

  final events = _readAuditEvents(auditLogFile);
  final blockedExternal =
      events.where((e) => e['event'] == 'blocked_external_http').toList();

  return {
    'journey': 'dim-csv-import',
    'status': 'pass',
    'armor_status_before': beforeStatus,
    'armor_status_after': armorStatus,
    'weapons_status_after': weaponsStatus,
    'armor_cache_bytes': armorCache.lengthSync(),
    'weapons_cache_bytes': weaponsCache.lengthSync(),
    'blocked_external_http': blockedExternal.length,
    'screenshots': [beforeShot, afterShot],
  };
}
