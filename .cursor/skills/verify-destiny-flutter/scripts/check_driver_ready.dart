import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';

/// Read-only Flutter Driver readiness probe.
///
/// Connects to the running app's Dart VM Service URL, checks Driver health,
/// and verifies the root `new_ui_nav_rail` widget is rendered (usable UI, not
/// just process up).
///
/// Usage (cwd = flutter/apps/windows_host):
///   dart run <path>/check_driver_ready.dart <vm-service-url> [timeout-seconds]
Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('Usage: check_driver_ready.dart <vm-service-url> [timeout-sec]');
    exitCode = 2;
    return;
  }
  var url = args[0].trim();
  if (!url.endsWith('/')) url = '$url/';
  final timeoutSec = args.length > 1 ? (int.tryParse(args[1]) ?? 20) : 20;

  FlutterDriver? driver;
  try {
    final connected = await FlutterDriver.connect(
      dartVmServiceUrl: url,
      timeout: Duration(seconds: timeoutSec),
    );
    driver = connected;
    final health = await connected.checkHealth(
      timeout: Duration(seconds: timeoutSec),
    );
    if (health.status != HealthStatus.ok) {
      stderr.writeln('driver health not ok: ${health.status}');
      exitCode = 1;
      return;
    }
    await connected.runUnsynchronized(() async {
      await connected.waitFor(
        find.byValueKey('new_ui_nav_rail'),
        timeout: Duration(seconds: timeoutSec),
      );
    });
    stdout.writeln('driver_ready: ok (health=ok, new_ui_nav_rail=present)');
  } catch (e) {
    stderr.writeln('driver_ready: failed ($e)');
    exitCode = 1;
  } finally {
    await driver?.close();
  }
}
