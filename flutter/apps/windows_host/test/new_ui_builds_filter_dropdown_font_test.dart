/// Regression: New UI Builds filter dropdowns must keep Inter via neonBody.
///
/// DropdownButtonFormField replaces DefaultTextStyle with its [style]. A bare
/// TextStyle(color/size) drops ThemeData.fontFamily (same bug #217 fixed for
/// Sort in new_ui_builds_browse_toolbar.dart).
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_fixture.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_builds_filters.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

BuildsMockController _controller() {
  return BuildsMockController(
    fixture: const BuildsMockFixture(
      sets: [MockArmorSet(id: 'set_a', name: 'CODA')],
      builds: [],
      held: [],
      swaps: [],
    ),
    showMockBanner: false,
  );
}

Future<void> _pumpFilters(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(480, 320));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final controller = _controller();
  addTearDown(controller.dispose);
  const tokens = NewUiTokens.dark;

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        // Theme ships Inter; bare DropdownButton style must not drop it.
        fontFamily: neonBodyFontFamily,
        extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              newUiFilterRow(
                left: newUiStringFilterDropdown(
                  key: const Key('builds_mock_filter_exotic_armor'),
                  label: 'Exotic armor',
                  value: null,
                  options: const ['Dawn Chorus'],
                  onChanged: (_) {},
                  tokens: tokens,
                ),
                right: newUiStringFilterDropdown(
                  key: const Key('builds_mock_filter_exotic_weapon'),
                  label: 'Exotic weapon',
                  value: null,
                  options: const ['Ergo Sum'],
                  onChanged: (_) {},
                  tokens: tokens,
                ),
              ),
              const SizedBox(height: 8),
              newUiFilterRow(
                left: newUiSetFilterDropdown(
                  controller: controller,
                  tokens: tokens,
                ),
                right: newUiReadinessFilterDropdown(
                  controller: controller,
                  tokens: tokens,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Effective style on the closed-field selected value (DefaultTextStyle path).
TextStyle _selectedValueStyle(WidgetTester tester, Key dropdownKey) {
  final finder = find.descendant(
    of: find.byKey(dropdownKey),
    matching: find.text('Any'),
  );
  expect(finder, findsOneWidget, reason: 'selected value "Any" under $dropdownKey');
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final style = paragraph.text.style;
  expect(style, isNotNull, reason: 'RenderParagraph style under $dropdownKey');
  return style!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'New UI Builds filter dropdown selected values resolve to Inter family',
    (tester) async {
      await _pumpFilters(tester);

      const keys = <Key>[
        Key('builds_mock_filter_exotic_armor'),
        Key('builds_mock_filter_exotic_weapon'),
        Key('builds_mock_filter_set'),
        Key('builds_mock_filter_readiness'),
      ];

      for (final key in keys) {
        final style = _selectedValueStyle(tester, key);
        final family = style.fontFamily ?? '';
        expect(
          family.toLowerCase(),
          contains('inter'),
          reason: 'selected value under $key must keep Inter '
              '(got fontFamily=$family). Bare TextStyle on '
              'DropdownButtonFormField drops ThemeData.fontFamily.',
        );
      }

      // Sanity: neonBody itself names an Inter family (pin target for the fix).
      final pin = neonBody(color: Colors.white, fontSize: 11);
      expect(pin.fontFamily?.toLowerCase(), contains('inter'));
    },
  );
}
