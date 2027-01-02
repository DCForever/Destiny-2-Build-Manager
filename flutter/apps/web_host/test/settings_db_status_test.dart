import 'dart:io';

import 'package:destiny2_web_host/db/web_db_status.dart';
import 'package:destiny2_web_host/pages/settings_page.dart';
import 'package:jaspr_test/jaspr_test.dart';

void main() {
  group('SettingsPage DB status', () {
    testComponents('shows blocked banner and role when blocked', (tester) async {
      tester.pumpComponent(
        const SettingsPage(
          dbStatus: WebDbSessionStatus(
            phase: WebDbPhase.ready,
            role: WebDbRole.blocked,
          ),
        ),
      );

      expect(find.text(SettingsPage.blockedBannerText), findsOneComponent);
      expect(find.textContaining('Role: blocked'), findsOneComponent);
      expect(find.textContaining('another tab holds the writer'), findsOneComponent);
      expect(find.text(SettingsPage.helloText), findsOneComponent);
    });

    testComponents('shows writer ready status and storage', (tester) async {
      tester.pumpComponent(
        const SettingsPage(
          dbStatus: WebDbSessionStatus(
            phase: WebDbPhase.ready,
            role: WebDbRole.writer,
            storageImplementation: 'opfsLocks',
          ),
        ),
      );

      expect(find.text(SettingsPage.writerReadyHint), findsOneComponent);
      expect(find.textContaining('Role: writer'), findsOneComponent);
      expect(find.textContaining('Storage: opfsLocks'), findsOneComponent);
      expect(find.textContaining('ready (writer)'), findsOneComponent);
    });

    testComponents('shows single-tab writer policy copy', (tester) async {
      tester.pumpComponent(
        const SettingsPage(
          dbStatus: WebDbSessionStatus(
            phase: WebDbPhase.ready,
            role: WebDbRole.writer,
            storageImplementation: 'inMemory',
          ),
        ),
      );

      expect(find.textContaining('Single-tab writer'), findsComponents);
      expect(find.textContaining('No Node web runtime dependency'), findsOneComponent);
      expect(find.textContaining('D-WEB-DB'), findsOneComponent);
    });
  });

  group('AUDIT-20261231-BUG-10 root-relative web_host assets on nested routes', () {
    test('index.html defines <base href="/"> and root-relative css/js assets', () {
      final html = File('web/index.html').readAsStringSync();
      expect(
        html,
        contains('<base href="/">'),
        reason: 'nested routes (/auth/callback, /builds/:id) require <base href="/">',
      );
      expect(
        html,
        contains('href="/main.css"'),
        reason: 'stylesheet URL must be root-relative',
      );
      expect(
        html,
        contains('src="/main.client.dart.js"'),
        reason: 'client script URL must be root-relative',
      );
    });

    test('wasm_database_opener defaults resolve from site root on nested routes', () {
      final src = File('lib/db/wasm_database_opener.dart').readAsStringSync();
      final sqliteMatches =
          RegExp(r"sqlite3Uri\s*=\s*'([^']+)'").allMatches(src).toList();
      final workerMatches =
          RegExp(r"driftWorkerUri\s*=\s*'([^']+)'").allMatches(src).toList();
      expect(sqliteMatches, hasLength(2));
      expect(workerMatches, hasLength(2));
      final nestedPage = Uri.parse('https://app.example/auth/callback');
      for (final m in sqliteMatches) {
        expect(
          nestedPage.resolve(m.group(1)!).path,
          '/sqlite3.wasm',
          reason: 'sqlite3Uri default "${m.group(1)}" must resolve to /sqlite3.wasm on nested routes',
        );
      }
      for (final m in workerMatches) {
        expect(
          nestedPage.resolve(m.group(1)!).path,
          '/drift_worker.js',
          reason: 'driftWorkerUri default "${m.group(1)}" must resolve to /drift_worker.js on nested routes',
        );
      }
    });
  });
}
