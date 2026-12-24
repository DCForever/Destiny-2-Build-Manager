/// Structural baseline for modularization work (post audit implementation).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Directory get _workspaceRoot {
  Directory dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final pubspec = File(p.join(dir.path, 'pubspec.yaml'));
    final packages = Directory(p.join(dir.path, 'packages'));
    final apps = Directory(p.join(dir.path, 'apps'));
    if (pubspec.existsSync() && packages.existsSync() && apps.existsSync()) {
      final text = pubspec.readAsStringSync();
      if (text.contains('destiny2_build_creator_workspace') ||
          text.contains('workspace:')) {
        return dir;
      }
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  final scriptDir = File.fromUri(Platform.script).parent;
  return scriptDir.parent.parent;
}

String _read(String relative) {
  final f = File(p.join(_workspaceRoot.path, relative));
  expect(f.existsSync(), isTrue, reason: 'missing $relative');
  return f.readAsStringSync();
}

void main() {
  final root = _workspaceRoot;

  test('workspace root contains packages and three hosts', () {
    expect(Directory(p.join(root.path, 'packages')).existsSync(), isTrue);
    expect(
      Directory(p.join(root.path, 'apps', 'windows_host')).existsSync(),
      isTrue,
    );
    expect(
      Directory(p.join(root.path, 'apps', 'mobile_host')).existsSync(),
      isTrue,
    );
    expect(
      Directory(p.join(root.path, 'apps', 'web_host')).existsSync(),
      isTrue,
    );
  });

  group('M1: shared formatters live in destiny2_app', () {
    test('package owns soft guidance + apply outcome formatter', () {
      final soft = _read(
        'packages/app/lib/src/presentation/soft_guidance_format.dart',
      );
      expect(soft, contains('kSoftGuidanceAdvisoryCaption'));
      expect(soft, contains('coverageTierToneKey'));
      final equip =
          _read('packages/app/lib/src/presentation/equip_format.dart');
      expect(equip, contains('formatApplyOutcomeLabel'));
      expect(equip.contains('canEnableEquipCta'), isFalse);
      expect(equip.contains('formatEquipStepReportLine'), isFalse);
      final barrel = _read('packages/app/lib/destiny2_app.dart');
      expect(barrel.contains('equip_session'), isFalse);
      expect(barrel.contains('dim_export_format'), isFalse);
      expect(barrel.contains('dim_export_session'), isFalse);
      expect(barrel, contains('apply_to_character'));
    });

    test('host soft_guidance files re-export package (not independent impl)',
        () {
      // Windows unmounted Builds library (and its soft_guidance re-export) removed
      // in FEAT-20261224-002; mobile/web hosts still re-export the package.
      for (final path in [
        'apps/web_host/lib/compose/soft_guidance_format.dart',
        'apps/mobile_host/lib/builds/soft_guidance_format.dart',
      ]) {
        final src = _read(path);
        expect(src, contains("export 'package:destiny2_app/destiny2_app.dart'"));
        expect(src.contains('coverageTierToneKey('), isFalse,
            reason: 'no local function body in $path');
      }
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/builds/soft_guidance_format.dart',
          ),
        ).existsSync(),
        isFalse,
        reason: 'Windows Builds library soft_guidance re-export deleted',
      );
    });
  });

  group('M2: apply-to-character shared core', () {
    test('applyToCharacter lives in package app equip layer', () {
      final apply = _read('packages/app/lib/src/equip/apply_to_character.dart');
      expect(apply, contains('applyToCharacter'));
      expect(apply, contains('formatApplyOutcomeLabel'));
      expect(
        File(p.join(root.path, 'packages/app/lib/src/equip/equip_session.dart'))
            .existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(root.path, 'packages/app/lib/src/dim_export/dim_export_session.dart'),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(
            root.path,
            'packages/app/lib/src/presentation/dim_export_format.dart',
          ),
        ).existsSync(),
        isFalse,
      );
    });
  });

  group('U1/U2: UI kit placement', () {
    test('ItemRichnessPanel lives in ui_flutter', () {
      final panel =
          _read('packages/ui_flutter/lib/src/item_richness.dart');
      expect(panel, contains('class ItemRichnessPanel'));
      final catalog = _read('apps/windows_host/lib/catalog/catalog_page.dart');
      expect(catalog, contains('ItemRichnessPanel'));
    });

    test('LibraryWorkspace used by Sets library page', () {
      final kit =
          _read('packages/ui_flutter/lib/src/library_workspace.dart');
      expect(kit, contains('class LibraryWorkspace'));
      // BuildsLibraryPage + SynergiesLibraryPage deleted (FEAT-20261224-002);
      // Sets library remains mounted on the Windows shell.
      expect(
        _read('apps/windows_host/lib/sets/sets_library_page.dart'),
        contains('LibraryWorkspace'),
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/builds/builds_library_page.dart',
          ),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/builds/builds_library_page_rail.dart',
          ),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/builds/builds_library_page_compose.dart',
          ),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/builds/builds_library_page_detail.dart',
          ),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/synergies/synergies_library_page.dart',
          ),
        ).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/synergies/synergy_designation.dart',
          ),
        ).existsSync(),
        isFalse,
      );
    });

    test('Windows synergy ranking host kept for optimize controllers', () {
      // Live optimize path still imports SynergyRankingHost; do not delete
      // lib/synergy with the unmounted library pages (FEAT-20261224-002).
      final ranking =
          _read('apps/windows_host/lib/synergy/synergy_ranking_host.dart');
      expect(ranking, contains('class SynergyRankingHost'));
      expect(ranking, contains("import 'synergy_asset_reader.dart'"));
      final reader =
          _read('apps/windows_host/lib/synergy/synergy_asset_reader.dart');
      expect(reader, contains('readBundledSynergyAsset'));
      final optimize = _read(
        'apps/windows_host/lib/optimize/builds_optimize_controller.dart',
      );
      expect(optimize, contains('synergy_ranking_host.dart'));
      final optimizer =
          _read('apps/windows_host/lib/optimizer/optimizer_controller.dart');
      expect(optimizer, contains('synergy_ranking_host.dart'));
    });
  });

  group('compose session', () {
    test('BuildsComposeSession exported from package', () {
      final src =
          _read('packages/app/lib/src/builds/builds_compose_session.dart');
      expect(src, contains('class BuildsComposeSession'));
      expect(src, contains('attachSet'));
      expect(src, contains('pinSlot'));
      expect(src, contains('refreshSoftCoverage'));
      expect(src, contains('saveSoftStatTargets'));
      expect(src, contains('selectVariant'));
    });

    test('mobile/web thin-wrap BuildsComposeSession for compose', () {
      // Windows BuildsLibraryController deleted with unmounted library UI
      // (FEAT-20261224-002). Shared session stays in destiny2_app; mobile/web
      // hosts still thin-wrap it. Live Windows Builds path is BuildsMockPage.
      final mobile =
          _read('apps/mobile_host/lib/builds/builds_controller.dart');
      final web = _read('apps/web_host/lib/builds/builds_controller.dart');
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/builds/builds_library_controller.dart',
          ),
        ).existsSync(),
        isFalse,
      );

      for (final entry in {
        'mobile': mobile,
        'web': web,
      }.entries) {
        final src = entry.value;
        final host = entry.key;
        expect(src, contains('BuildsComposeSession'), reason: host);
        expect(src, contains('core.attachSet'), reason: host);
        expect(src, contains('core.pinSlot'), reason: host);
        expect(src, contains('core.refreshSoftCoverage'), reason: host);
        expect(src, contains('core.saveSoftStatTargets'), reason: host);
        expect(src, contains('core.selectVariant'), reason: host);
        // Compose state machine must not be reimplemented with private fields.
        expect(src, isNot(contains('List<AttachmentView> _attachments')),
            reason: host);
        expect(src, isNot(contains('List<SlotPinView> _slotPins')),
            reason: host);
        expect(src, isNot(contains('CoverageQueryResult? _coverage')),
            reason: host);
      }

      // View models live in package code; hosts re-export, not redefine.
      expect(mobile, isNot(contains('class DraftSynergyType')));
      expect(web, isNot(contains('class DraftSynergyType')));
      expect(mobile, isNot(contains('class SlotPinView')));
      expect(web, isNot(contains('class SlotPinView')));
      expect(mobile, isNot(contains('class AttachmentView {')));
      expect(web, isNot(contains('class AttachmentView {')));
    });
  });
}
