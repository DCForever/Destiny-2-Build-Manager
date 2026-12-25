/// Restores sortCatalogArmor → ui map → CatalogArmorGrid paint order.
///
/// FEAT-20261224-019 follow-up: ui_flutter no longer depends on
/// destiny2_manifest, so the real sort call lives here (host sees both sides).
library;

import 'package:destiny2_manifest/destiny2_manifest.dart' as m;
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:destiny2_windows_host/catalog/catalog_ui_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _helm = m.CatalogItem(
  hash: 101,
  name: 'Synthoceps',
  slot: 'Gauntlets',
  classType: 'Titan',
  isExotic: true,
  owned: true,
  ownedCount: 2,
);

const _chest = m.CatalogItem(
  hash: 102,
  name: 'Field-Tested Plate',
  slot: 'Chest',
  classType: 'Hunter',
  isExotic: false,
  owned: false,
  ownedCount: 0,
);

const _legs = m.CatalogItem(
  hash: 103,
  name: 'Stridehunt',
  slot: 'Legs',
  classType: 'Warlock',
  isExotic: false,
  owned: true,
  ownedCount: 1,
);

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: buildFlapThemeBase(),
    home: Scaffold(body: child),
  );
}

List<int> _paintedHashOrder(WidgetTester tester, List<int> hashes) {
  final entries = <({int hash, double dx, double dy})>[];
  for (final hash in hashes) {
    final box = tester.getRect(find.byKey(Key('catalog_item_$hash')));
    entries.add((hash: hash, dx: box.left, dy: box.top));
  }
  entries.sort((a, b) {
    final byY = a.dy.compareTo(b.dy);
    if (byY != 0) return byY;
    return a.dx.compareTo(b.dx);
  });
  return [for (final e in entries) e.hash];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'sortCatalogArmor(unsorted) → grid paints Gauntlets→Chest→Legs',
    (tester) async {
      final sorted = m.sortCatalogArmor([_legs, _helm, _chest]);
      expect(
        sorted.map((i) => i.hash).toList(),
        [101, 102, 103],
        reason: 'sortCatalogArmor must order Gauntlets→Chest→Legs',
      );

      final uiItems = toUiCatalogItems(sorted);
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 800,
            height: 600,
            child: CatalogArmorGrid(
              items: uiItems,
              showOwned: true,
            ),
          ),
        ),
      );

      expect(
        _paintedHashOrder(tester, [101, 102, 103]),
        [101, 102, 103],
        reason: 'painted card order must follow sortCatalogArmor output',
      );
    },
  );
}
