import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'AUDIT-20261231-BUG-50 WM_FONTCHANGE null-checks flutter_controller_ and engine() before ReloadSystemFonts',
    () {
      final cpp = File('windows/runner/flutter_window.cpp').readAsStringSync();
      final match = RegExp(
        r'case\s+WM_FONTCHANGE\s*:(.*?)break;',
        dotAll: true,
      ).firstMatch(cpp);
      expect(
        match,
        isNotNull,
        reason: 'Expected case WM_FONTCHANGE block in flutter_window.cpp',
      );
      final body = match!.group(1)!;
      expect(
        body,
        contains('ReloadSystemFonts()'),
      );
      expect(
        RegExp(
          r'if\s*\(\s*flutter_controller_\s*&&\s*flutter_controller_->engine\(\)\s*\)',
        ).hasMatch(body),
        isTrue,
        reason:
            'WM_FONTCHANGE must guard flutter_controller_ && flutter_controller_->engine() before ReloadSystemFonts()',
      );
    },
  );
}
