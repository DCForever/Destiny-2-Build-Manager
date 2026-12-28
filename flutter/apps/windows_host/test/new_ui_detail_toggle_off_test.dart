import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// New UI is always on: detail mounts New UI keys and legacy detail stays absent.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('always-on New UI mounts detail; legacy detail absent',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final controller = BuildsMockController();
    final firstId = controller.fixture.builds.first.id;
    controller.openBuildDetail(firstId);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: BuildsMockPage(
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(Key('new_ui_build_detail_$firstId')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_detail_tabs')), findsOneWidget);
    // Negative: legacy detail surfaces must not mount now that New UI is only.
    expect(find.byKey(const Key('builds_mock_build_detail')), findsNothing);
    expect(find.byKey(const Key('builds_mock_detail_back')), findsNothing);
    expect(find.byKey(const Key('new_ui_detail_back')), findsOneWidget);
  });
}
