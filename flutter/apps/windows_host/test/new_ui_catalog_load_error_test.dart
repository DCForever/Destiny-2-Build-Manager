/// FEAT-20261224-044: New UI Catalog load failures use plain copy + CTAs.
library;

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_page.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/new_ui/widgets/new_ui_empty_state.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fixture-only poison string: looks like an exception / OAuth URL / membership.
const _poisonError =
    'Exception: load failed https://www.bungie.net/oauth?code=sekrit&membershipId=4611686018';

Future<void> _pump(
  WidgetTester tester, {
  required String? error,
  VoidCallback? onReload,
  VoidCallback? onOpenSettings,
}) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final base = buildFlapTheme(brightness: Brightness.dark);
  final flap = base.extension<FlapPalette>()!;
  final query = TextEditingController();
  addTearDown(query.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: base.colorScheme,
        extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
      ),
      home: Scaffold(
        body: NewUiCatalogPage(
          rows: const [],
          collections: const [],
          savedFilterCollectionsEnabled: false,
          queryController: query,
          onQueryChanged: (_) {},
          error: error,
          onReload: onReload,
          onOpenSettings: onOpenSettings,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sanitizeCatalogLoadErrorForDebug redacts query strings and membership', () {
    final cleaned = sanitizeCatalogLoadErrorForDebug(_poisonError);
    expect(cleaned.contains('sekrit'), isFalse);
    expect(cleaned.contains('4611686018'), isFalse);
    expect(cleaned.contains('?[redacted]'), isTrue);
    expect(cleaned.toLowerCase().contains('exception'), isTrue);
  });

  testWidgets(
    'New UI Catalog load error shows plain copy + reload/Settings, not exception text',
    (tester) async {
      var reloaded = false;
      var openedSettings = false;

      await _pump(
        tester,
        error: _poisonError,
        onReload: () => reloaded = true,
        onOpenSettings: () => openedSettings = true,
      );

      expect(find.textContaining('Exception'), findsNothing);
      expect(find.textContaining('membershipId'), findsNothing);
      expect(find.textContaining('oauth'), findsNothing);
      expect(find.textContaining('sekrit'), findsNothing);
      expect(find.textContaining('bungie.net'), findsNothing);

      expect(
        find.text('Catalog failed to load. Try again.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new_ui_catalog_error_message')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new_ui_catalog_error_reload')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new_ui_catalog_error_settings')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('new_ui_catalog_error_reload')));
      await tester.pump();
      expect(reloaded, isTrue);

      await tester.tap(find.byKey(const Key('new_ui_catalog_error_settings')));
      await tester.pump();
      expect(openedSettings, isTrue);
    },
  );

  testWidgets(
    'New UI Catalog without error does not show load-error CTAs',
    (tester) async {
      await _pump(tester, error: null);

      expect(
        find.byKey(const Key('new_ui_catalog_error_message')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('new_ui_catalog_error_reload')),
        findsNothing,
      );
      expect(find.text('Catalog failed to load. Try again.'), findsNothing);
    },
  );
}
