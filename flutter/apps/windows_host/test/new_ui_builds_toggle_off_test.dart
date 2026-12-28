import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// New UI is always on: browse mounts New UI keys and legacy cards stay absent.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('always-on New UI mounts browse; legacy cards absent',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: BuildsMockPage(
            controller: BuildsMockController(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('new_ui_builds_browse')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_card_layout')), findsOneWidget);
    // Negative: legacy browse surfaces must not mount now that New UI is only.
    expect(find.byKey(const Key('builds_mock_detail')), findsNothing);
    expect(find.byKey(const Key('builds_mock_card_layout')), findsNothing);
    expect(find.byKey(const Key('new_ui_builds_rail')), findsOneWidget);
  });
}
