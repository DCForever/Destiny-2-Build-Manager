/// FEAT-20261224-042: New UI layout extents vs design/tokens/lengths.elyx.
///
/// Asserts rail width, Builds title size, no duplicate AppBar/Cap under New UI,
/// and catalog check column is a 14×14 outline (not Material checkbox icon).
library;

import 'dart:io';

import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_controller.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_page.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_models.dart';
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_table.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

ThemeData _theme() {
  return buildFlapTheme(brightness: Brightness.dark).copyWith(
    extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
  );
}

BuildsMockController _emptyBuildsController() {
  return BuildsMockController(
    fixture: const BuildsMockFixture(
      sets: [],
      builds: [],
      held: [],
      swaps: [],
    ),
    showMockBanner: false,
  );
}

/// Load the google_fonts family names neonBody resolves to (offline assets).
Future<void> _loadNeonBodyFonts(WidgetTester tester) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final gf = '${Directory.current.path}/assets/google_fonts';
  Future<void> load(String family, String path) async {
    final loader = FontLoader(family);
    final bytes = await tester.runAsync(() => File(path).readAsBytes());
    loader.addFont(Future.value(ByteData.view(bytes!.buffer)));
    await loader.load();
  }

  // neonBody w400 → Inter_regular; w500+ → Inter_500 (bundled Medium).
  await load('Inter_regular', '$gf/Inter-Regular.ttf');
  await load('Inter_500', '$gf/Inter-Medium.ttf');
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required Widget child,
}) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: _theme(),
      home: Scaffold(
        body: NewUiShell(
          selectedIndex: 2,
          onDestinationSelected: (_) {},
          child: child,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('nav rail width equals design railWidth (80)', (tester) async {
    await _pumpShell(tester, child: const Text('body'));

    final rail = find.byKey(const Key('new_ui_nav_rail'));
    expect(rail, findsOneWidget);
    expect(NewUiTokens.railWidth, 80);
    expect(
      tester.getSize(rail).width,
      NewUiTokens.railWidth,
      reason: 'NavigationRail must match lengths.elyx railWidth',
    );
  });

  testWidgets('nav rail labels are Inter, single-line, no overflow at railWidth',
      (tester) async {
    await _loadNeonBodyFonts(tester);
    await _pumpShell(tester, child: const Text('body'));

    expect(tester.takeException(), isNull);

    for (final label in NewUiShell.navLabels) {
      final textFinder = find.descendant(
        of: find.byKey(const Key('new_ui_nav_rail')),
        matching: find.text(label),
      );
      expect(textFinder, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(textFinder);
      final family = paragraph.text.style?.fontFamily;
      expect(
        family,
        anyOf(equals(neonBodyFontFamily), equals('Inter_500')),
        reason: 'rail label "$label" must resolve neonBody Inter, got $family',
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: 'rail label "$label" must not exceed max lines',
      );
      // One line at fontSize 12 ≈ height 12; wrapped Ahem was height 24.
      expect(
        paragraph.size.height,
        lessThanOrEqualTo(16),
        reason: 'rail label "$label" must stay on one line at width 80 '
            '(got height ${paragraph.size.height})',
      );
    }
  });

  testWidgets('Builds browse title is titleLg 16', (tester) async {
    await _pumpShell(
      tester,
      child: BuildsMockPage(
        controller: _emptyBuildsController(),
        newUiEnabled: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final title = find.descendant(
      of: find.byKey(const Key('new_ui_builds_browse')),
      matching: find.text('Builds'),
    );
    expect(title, findsOneWidget);
    final style = tester.widget<Text>(title).style;
    expect(style?.fontSize, 16);
  });

  testWidgets('newUiEnabled hides AppBar and Cap; body Builds title remains',
      (tester) async {
    await _pumpShell(
      tester,
      child: BuildsMockPage(
        controller: _emptyBuildsController(),
        newUiEnabled: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Cap'), findsNothing);
    expect(find.byKey(const Key('builds_mock_cap')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('new_ui_builds_browse')),
        matching: find.text('Builds'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('legacy newUiEnabled false keeps AppBar Cap', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: _theme(),
        home: Scaffold(
          body: BuildsMockPage(
            controller: _emptyBuildsController(),
            newUiEnabled: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Cap'), findsOneWidget);
    expect(find.byKey(const Key('builds_mock_cap')), findsOneWidget);
  });

  testWidgets('catalog row uses 14x14 outline, not checkbox icon',
      (tester) async {
    const rows = <NewUiCatalogOwnedRow>[
      NewUiCatalogOwnedRow(
        hash: 1,
        itemName: 'Fixture Cowl',
        slot: 'Helmet',
        setName: 'CODA',
        topStat: 'Health +10',
        ownedCount: 1,
      ),
    ];
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: _theme(),
        home: const Scaffold(
          body: NewUiCatalogTable(rows: rows),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.check_box_outline_blank), findsNothing);
    expect(find.byIcon(Icons.check_box), findsNothing);
    expect(find.byIcon(Icons.check_box_outlined), findsNothing);

    final outline = find.byKey(const Key('new_ui_catalog_check_outline'));
    expect(outline, findsWidgets);
    final size = tester.getSize(outline.first);
    expect(size.width, 14);
    expect(size.height, 14);
  });
}
