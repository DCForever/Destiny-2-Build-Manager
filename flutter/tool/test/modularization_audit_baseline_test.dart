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

    test('host format re-export shims are deleted; callers use destiny2_app',
        () {
      // Windows unmounted Builds library soft_guidance re-export removed in
      // FEAT-20261224-002; mobile Builds soft_guidance removed in
      // FEAT-20261224-004. Remaining web compose re-export shims removed in
      // FEAT-20261224-009 — hosts/tests import destiny2_app directly.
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
      expect(
        File(
          p.join(
            root.path,
            'apps/mobile_host/lib/builds/soft_guidance_format.dart',
          ),
        ).existsSync(),
        isFalse,
        reason: 'mobile Builds soft_guidance re-export deleted',
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/web_host/lib/compose/soft_guidance_format.dart',
          ),
        ).existsSync(),
        isFalse,
        reason: 'web soft_guidance re-export deleted',
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/web_host/lib/compose/finish_gaps_format.dart',
          ),
        ).existsSync(),
        isFalse,
        reason: 'web finish_gaps re-export deleted',
      );
      expect(
        File(
          p.join(
            root.path,
            'apps/web_host/lib/compose/variant_compose_format.dart',
          ),
        ).existsSync(),
        isFalse,
        reason: 'web variant_compose re-export deleted',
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
      // Legacy catalog detail chrome that mounted ItemRichnessPanel was
      // removed with New-UI-only (FEAT-20261224-006). Host must not keep a
      // local duplicate class; New UI catalog is the product path.
      final catalog = _read('apps/windows_host/lib/catalog/catalog_page.dart');
      expect(catalog, isNot(contains('class ItemRichnessPanel')));
      expect(
        File(
          p.join(
            root.path,
            'apps/windows_host/lib/catalog/item_richness.dart',
          ),
        ).existsSync(),
        isFalse,
      );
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

    test('web thin-wrap BuildsComposeSession for compose', () {
      // Windows BuildsLibraryController deleted (FEAT-20261224-002); mobile
      // BuildsController deleted (FEAT-20261224-004). Shared session stays in
      // destiny2_app; web host still thin-wraps it.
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
      expect(
        File(
          p.join(
            root.path,
            'apps/mobile_host/lib/builds/builds_controller.dart',
          ),
        ).existsSync(),
        isFalse,
        reason: 'mobile BuildsController deleted with unmounted Builds UI',
      );

      for (final entry in {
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
      expect(web, isNot(contains('class DraftSynergyType')));
      expect(web, isNot(contains('class SlotPinView')));
      expect(web, isNot(contains('class AttachmentView {')));
    });
  });
}
