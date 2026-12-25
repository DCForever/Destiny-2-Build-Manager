/// Widget coverage for Builds new-UI manifest icons + descriptions.
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart' hide CatalogItem;
import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_build_card.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_build_detail_page.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_subclass_tab.dart';
import 'package:destiny2_windows_host/new_ui/detail/subclass_plug_presentation.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/new_ui/widgets/new_ui_bungie_icon.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/new_ui_icon_test_harness.dart';

const _kArmorIcon =
    '/common/destiny2_content/icons/fab506e62fa4f188bfe2fb6d56b39614.png';
const _kWeaponIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_ceb2f6197dccf3958bb31cc783eb97a0.png';
const _kSuperIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_2a1773e10968f2d088b97c22b22bba9e.png';
const _kMeleeIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_ceb2f6197dccf3958bb31cc783eb97a0.png';
const _kGrenadeIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_092d066688b879c807c3b460afdd61e6.png';
const _kAspectIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_b2fe51a94f3533f97079dfa0d27a4096.png';
const _kFragmentIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_530c4c3e7981dc2aefd24fd3293482bf.png';
const _kClassIcon =
    '/common/destiny2_content/icons/fab506e62fa4f188bfe2fb6d56b39614.png';
const _kJumpIcon =
    '/common/destiny2_content/icons/DestinyDamageTypeDefinition_092d066688b879c807c3b460afdd61e6.png';

const _derived = BuildsMockDerivedName(
  classLabel: 'Warlock',
  elementLabel: 'Arc',
  superLabel: 'Chaos Reach',
  exoticArmor: 'Vesper of Radius',
  exoticWeapon: 'Barrow-Dyad',
  synergy: null,
  duplicateSuffix: null,
  sourceName: 'Synth Arc Warlock',
);

MockBuild _arcBuild() {
  return MockBuild(
    id: 'icons-arc-1',
    name: 'Synth Arc Warlock',
    subclass: 'Arc',
    exoticArmor: 'Vesper of Radius',
    exoticWeapon: 'Barrow-Dyad',
    creator: 'synth',
    slots: const [],
    loop: 'Cast Super, shoot, rinse.',
    artifact: const MockArtifact(name: '—', season: '—'),
    setBonuses: const [],
    stats: const [
      MockStatTotal(id: MockStatId.grenade, value: 120),
      MockStatTotal(id: MockStatId.weapons, value: 110),
      MockStatTotal(id: MockStatId.superAbility, value: 90),
      MockStatTotal(id: MockStatId.melee, value: 70),
      MockStatTotal(id: MockStatId.health, value: 60),
      MockStatTotal(id: MockStatId.classAbility, value: 50),
    ],
  );
}

ThemeData _theme() {
  return buildFlapTheme(brightness: Brightness.dark).copyWith(
    extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
  );
}

List<SubclassPlugPresentation> _resolvedAbilities() {
  return resolveSubclassPlugPresentations(
    names: const [
      'Chaos Reach',
      'Healing Rift',
      'Strafe Glide',
      'Ballistic Slam Melee',
      'Pulse Grenade',
    ],
    catalogItems: const [
      CatalogItem(
        hash: 1001,
        name: 'Chaos Reach',
        icon: _kSuperIcon,
        description: 'Hurl a beam of Arc energy.',
        isExotic: false,
        sourceStore: 'abilities',
      ),
      CatalogItem(
        hash: 1002,
        name: 'Healing Rift',
        icon: _kClassIcon,
        description: 'Conjure a well of Light that heals allies.',
        isExotic: false,
        sourceStore: 'abilities',
      ),
      CatalogItem(
        hash: 1003,
        name: 'Strafe Glide',
        icon: _kJumpIcon,
        description: 'Jump while airborne to activate glide.',
        isExotic: false,
        sourceStore: 'abilities',
      ),
      CatalogItem(
        hash: 1004,
        name: 'Ballistic Slam Melee',
        icon: _kMeleeIcon,
        description: 'Slam into the ground dealing Arc damage.',
        isExotic: false,
        sourceStore: 'abilities',
      ),
      CatalogItem(
        hash: 1005,
        name: 'Pulse Grenade',
        icon: _kGrenadeIcon,
        description: 'A grenade that periodically damages enemies.',
        isExotic: false,
        sourceStore: 'abilities',
      ),
    ],
    preferStore: 'abilities',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSyntheticNewUiIcons);

  testWidgets(
    'detail header shows exotic armor icon when path resolves; subclass chip has icon',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrapWithSyntheticNewUiIcons(
          MaterialApp(
            theme: _theme(),
            home: Scaffold(
              body: NewUiBuildDetailPage(
                build: _arcBuild(),
                derivedName: _derived,
                onApply: () {},
                applyEnabled: false,
                exoticArmorIconPath: _kArmorIcon,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_detail_exotic_armor_icon')),
      );
      expect(find.byType(NewUiBungieIcon), findsWidgets);
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_subclass_chip_icon_arc')),
      );
      final arcPath = officialElementVisual('Arc')!.iconPath!;
      expect(
        tester
            .widget<NewUiBungieIcon>(
              find.byKey(const Key('new_ui_subclass_chip_icon_arc')),
            )
            .pathOrUrl,
        arcPath,
      );
    },
  );

  testWidgets(
    'subclass tab shows resolved icons + catalog descriptions for abilities/aspects/fragments',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final abilities = _resolvedAbilities();
      final aspects = resolveSubclassPlugPresentations(
        names: const ['Electrostatic Mind'],
        catalogItems: const [
          CatalogItem(
            hash: 2001,
            name: 'Electrostatic Mind',
            icon: _kAspectIcon,
            description: 'Defeating targets creates Ionic Traces.',
            isExotic: false,
            sourceStore: 'aspects',
          ),
        ],
        preferStore: 'aspects',
      );
      final fragments = resolveSubclassPlugPresentations(
        names: const ['Spark of Discharge'],
        catalogItems: const [
          CatalogItem(
            hash: 3001,
            name: 'Spark of Discharge',
            icon: _kFragmentIcon,
            description: 'Arc weapon final blows create an Ionic Trace.',
            isExotic: false,
            sourceStore: 'fragments',
          ),
        ],
        preferStore: 'fragments',
      );

      await tester.pumpWidget(
        wrapWithSyntheticNewUiIcons(
          MaterialApp(
            theme: _theme(),
            home: Scaffold(
              body: NewUiSubclassTab(
                subclass: 'Arc',
                abilities: abilities,
                aspects: aspects,
                fragments: fragments,
                rankBySynergy: false,
                onSynergyChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      const expectedAbilityDescriptions = <String, String>{
        'super': 'Hurl a beam of Arc energy.',
        'class': 'Conjure a well of Light that heals allies.',
        'jump': 'Jump while airborne to activate glide.',
        'melee': 'Slam into the ground dealing Arc damage.',
        'grenade': 'A grenade that periodically damages enemies.',
      };
      for (final entry in expectedAbilityDescriptions.entries) {
        await expectResolvedIconImage(
          tester,
          find.byKey(Key('new_ui_subclass_slot_icon_${entry.key}')),
        );
        final desc = tester.widget<Text>(
          find.byKey(Key('new_ui_subclass_slot_desc_${entry.key}')),
        );
        expect(desc.data, entry.value);
      }

      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_subclass_aspects_icon_0')),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('new_ui_subclass_aspects_desc_0')),
            )
            .data,
        'Defeating targets creates Ionic Traces.',
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_subclass_fragments_icon_0')),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('new_ui_subclass_fragments_desc_0')),
            )
            .data,
        'Arc weapon final blows create an Ionic Trace.',
      );
    },
  );

  testWidgets(
    'unresolved icons fall back to text without exceptions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: NewUiBuildDetailPage(
              build: _arcBuild(),
              derivedName: _derived,
              onApply: () {},
              applyEnabled: false,
              initialTab: NewUiDetailTab.subclass,
              exoticArmorIconPath: 'https://evil.example/x.png',
              subclassAbilities: subclassPlugsFromNames(const [
                'Chaos Reach',
                'Healing Rift',
                'Strafe Glide',
                'Ballistic Slam',
                'Pulse Grenade',
              ]),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        BungieContentIcon.resolveUrl('https://evil.example/x.png'),
        isNull,
      );
      expect(find.byKey(const Key('new_ui_detail_subclass')), findsOneWidget);
      expect(find.text('Chaos Reach'), findsWidgets);
    },
  );

  testWidgets(
    'grid card shows subclass icon, focus-stat icons, and exotic weapon icon',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrapWithSyntheticNewUiIcons(
          MaterialApp(
            theme: _theme(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 280,
                  child: NewUiBuildCard(
                    loadout: _arcBuild(),
                    derivedName: _derived,
                    exoticArmorIconPath: _kArmorIcon,
                    exoticWeaponIconPath: _kWeaponIcon,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_build_card_subclass_icon_icons-arc-1')),
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_subclass_chip_icon_arc')),
      );
      final arcPath = officialElementVisual('Arc')!.iconPath!;
      expect(
        tester
            .widget<NewUiBungieIcon>(
              find.byKey(
                const Key('new_ui_build_card_subclass_icon_icons-arc-1'),
              ),
            )
            .pathOrUrl,
        arcPath,
      );
      expect(
        tester
            .widget<NewUiBungieIcon>(
              find.byKey(const Key('new_ui_subclass_chip_icon_arc')),
            )
            .pathOrUrl,
        arcPath,
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_focus_stat_icon_grenade')),
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_focus_stat_icon_weapons')),
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_focus_stat_icon_super')),
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_exotic_tile_icon_exotic_armor')),
      );
      await expectResolvedIconImage(
        tester,
        find.byKey(const Key('new_ui_exotic_tile_icon_exotic_weapon')),
      );
      expect(find.text('G'), findsNothing);
      expect(find.text('W'), findsNothing);
      expect(find.text('S'), findsNothing);
    },
  );

  test(
    'resolveSubclassPlugPresentations prefers hash then catalog description',
    () {
      const catalog = <CatalogItem>[
        CatalogItem(
          hash: 501,
          name: 'Pulse Grenade',
          icon: _kGrenadeIcon,
          description:
              'A grenade that periodically damages enemies in an area.',
          isExotic: false,
          sourceStore: 'abilities',
        ),
        CatalogItem(
          hash: 601,
          name: 'Electrostatic Mind',
          icon: _kAspectIcon,
          description: 'Defeating targets creates Ionic Traces.',
          isExotic: false,
          sourceStore: 'aspects',
        ),
      ];
      final resolved = resolveSubclassPlugPresentations(
        names: const ['Pulse Grenade', 'Electrostatic Mind', 'Missing Plug'],
        dimPlugs: const [
          CachedDimNamedHash(
            hash: 501,
            name: 'Pulse Grenade',
            description: 'DIM override grenade text.',
          ),
          CachedDimNamedHash(hash: 601, name: 'Electrostatic Mind'),
        ],
        catalogItems: catalog,
        preferStore: 'abilities',
      );
      expect(resolved, hasLength(3));
      expect(resolved[0].iconPath, _kGrenadeIcon);
      expect(resolved[0].description, 'DIM override grenade text.');
      expect(resolved[1].iconPath, _kAspectIcon);
      expect(
        resolved[1].description,
        'Defeating targets creates Ionic Traces.',
      );
      expect(resolved[2].iconPath, isNull);
      expect(resolved[2].description, isEmpty);
    },
  );
}
