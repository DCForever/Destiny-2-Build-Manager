import 'package:destiny2_bungie/destiny2_bungie.dart';
import 'package:destiny2_windows_host/builds_mock/apply_character_picker_dialog.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_apply.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const warlockA = CharacterSummary(
    characterId: '2305843009264904821',
    classType: 'Warlock',
    light: 2010,
  );
  const warlockB = CharacterSummary(
    characterId: '2305843009264909999',
    classType: 'Warlock',
    light: 2010,
  );
  const membership = DestinyMembership(
    membershipType: 3,
    membershipId: 'destiny-1',
    displayName: 'Guardian',
  );
  final candidates = [
    const BuildsMockApplyTarget(membership: membership, character: warlockA),
    const BuildsMockApplyTarget(membership: membership, character: warlockB),
  ];

  testWidgets(
    'BUG-20261224-009: picker lists both Warlocks; tap returns choice',
    (tester) async {
      BuildsMockApplyTarget? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  key: const Key('open_picker'),
                  onPressed: () async {
                    picked = await showApplyCharacterPickerDialog(
                      context: context,
                      candidates: candidates,
                    );
                  },
                  child: const Text('Open'),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_picker')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('apply_character_picker')), findsOneWidget);
      expect(find.text(kApplyCharacterPickerTitle), findsOneWidget);
      expect(
        find.byKey(Key('apply_character_picker_${warlockA.characterId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('apply_character_picker_${warlockB.characterId}')),
        findsOneWidget,
      );
      expect(find.text('Warlock 2010 · …4821'), findsOneWidget);
      expect(find.text('Warlock 2010 · …9999'), findsOneWidget);

      await tester.tap(
        find.byKey(Key('apply_character_picker_${warlockB.characterId}')),
      );
      await tester.pumpAndSettle();

      expect(picked?.characterId, warlockB.characterId);
      // Dialog dismissed after a choice (distinct from cancel assert below).
      expect(find.text(kApplyCharacterPickerTitle), findsNothing);
    },
  );

  testWidgets(
    'BUG-20261224-009: cancel leaves Apply without a character',
    (tester) async {
      BuildsMockApplyTarget? picked = candidates.first;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  key: const Key('open_picker'),
                  onPressed: () async {
                    picked = await showApplyCharacterPickerDialog(
                      context: context,
                      candidates: candidates,
                    );
                  },
                  child: const Text('Open'),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('apply_character_picker_cancel')));
      await tester.pumpAndSettle();

      expect(picked, isNull);
      expect(find.byKey(const Key('apply_character_picker')), findsNothing);
      expect(find.byKey(const Key('open_picker')), findsOneWidget);
    },
  );
}
