/// Follow-up #1: set chips use text +/− markers, not Material Icons (tofu).
library;

import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart'
    hide FacetFilter, cycleFacetValue;
import 'package:destiny2_windows_host/new_ui/catalog/new_ui_catalog_chips.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'catalog set chips show text +/− markers without Material Icon widgets',
    (tester) async {
      final base = buildFlapTheme(brightness: Brightness.dark);
      final flap = base.extension<FlapPalette>()!;
      var facet = const FacetFilter(include: ['CODA']);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: base.colorScheme,
            extensions: <ThemeExtension<dynamic>>[flap, NewUiTokens.dark],
          ),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return NewUiCatalogChips(
                  labels: const ['CODA', 'Seventh Seraph'],
                  facet: facet,
                  onCycle: (label) {
                    setState(() {
                      facet = cycleFacetValue(facet, label);
                    });
                  },
                  visibleCount: 2,
                  totalCount: 2,
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('+ CODA'), findsOneWidget);
      expect(find.text('Seventh Seraph'), findsOneWidget);
      // Negative: no Material Icon glyphs (tofu source in flutter_tester).
      expect(
        find.descendant(
          of: find.byKey(const Key('new_ui_catalog_chips')),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('new_ui_catalog_chip_CODA')));
      await tester.pump();
      expect(find.text('− CODA'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('new_ui_catalog_chips')),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );
    },
  );
}
