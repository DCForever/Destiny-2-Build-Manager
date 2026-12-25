/// FEAT-20261224-040: New UI Builds shows empty state on zero-match filters.
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_builds_browse.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockBuild _sampleBuild() {
  return MockBuild(
    id: 'wlk-0104',
    name: 'Dawn Chorus + Ergo Sum · Orbs',
    subclass: 'Prismatic',
    exoticArmor: 'Dawn Chorus',
    exoticWeapon: 'Ergo Sum',
    slots: const [],
    loop: 'Slide to get amplified',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [],
    stats: const [],
    creator: 'Ace Plays',
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required List<MockBuild> builds,
  VoidCallback? onClearFilters,
}) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: base.colorScheme,
        extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
      ),
      home: Scaffold(
        body: NewUiBuildsBrowse(
          builds: builds,
          cardLayout: BuildsMockCardLayout.grid,
          onCardLayoutChanged: (_) {},
          onClearFilters: onClearFilters,
          cardBuilder: (build, {required bool compact}) {
            return Text(
              key: Key('card_${build.id}'),
              build.name,
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'New UI Builds zero-match list shows empty copy, not the card grid',
    (tester) async {
      var cleared = false;
      await _pump(
        tester,
        builds: const [],
        onClearFilters: () => cleared = true,
      );

      expect(find.byKey(const Key('new_ui_builds_empty')), findsOneWidget);
      expect(
        find.byKey(const Key('new_ui_builds_empty_message')),
        findsOneWidget,
      );
      expect(
        find.text('No builds match the current filters.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('new_ui_builds_grid_3')), findsNothing);
      expect(find.byKey(const Key('new_ui_builds_grid_2')), findsNothing);
      expect(
        find.byKey(const Key('new_ui_builds_empty_clear_filters')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('new_ui_builds_empty_clear_filters')),
      );
      await tester.pump();
      expect(cleared, isTrue);
    },
  );

  testWidgets(
    'New UI Builds with matches still shows the card grid (negative)',
    (tester) async {
      final build = _sampleBuild();
      await _pump(tester, builds: [build]);

      expect(find.byKey(const Key('new_ui_builds_empty')), findsNothing);
      expect(find.byKey(const Key('card_wlk-0104')), findsOneWidget);
      expect(find.text(build.name), findsOneWidget);
    },
  );
}
