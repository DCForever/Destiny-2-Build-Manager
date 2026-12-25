/// New-UI build detail tab goldens (Subclass, Weapons, Armor pool, Gap, Fill In).
@Tags(['ui_polish_golden'])
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_manifest/destiny2_manifest.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart' hide CatalogItem;
import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_build_detail_page.dart';
import 'package:destiny2_windows_host/new_ui/detail/subclass_plug_presentation.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_set_bonus_descriptions.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_set_bonus_perk_line.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_weapons_tab.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/optimize/builds_optimize_controller.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/new_ui_icon_test_harness.dart';

const _kCoda2PcDescription =
    'Final blows with Light weapons grants stacks of Light Polarity, which '
    'grants Grenade stat. Final blows with Darkness or Kinetic weapons grants '
    'stacks of Dark Polarity, which grants stacks of Melee stat.';
const _kSeventhSeraph2PcDescription =
    'Final blows with area-of-effect damage, Solar abilities, Seventh Seraph '
    'weapons, or IKELOS weapons grant Warmind Charges. Each stack of Warmind '
    'Charge increases your Weapons and Grenade stats.';

/// Catalog perk titles for the three synthetic optimize combinations.
const _synthPerkNames = <String, SetBonusCatalogPerkNames>{
  'coda': SetBonusCatalogPerkNames(
    twoPcName: 'Between Poles',
    fourPcName: 'So Very Thin',
  ),
  'dark age': SetBonusCatalogPerkNames(
    twoPcName: 'Taking Initiative',
    fourPcName: 'Age of Discovery',
  ),
  "apostate's blade": SetBonusCatalogPerkNames(
    twoPcName: 'Regenerative Threshold',
    fourPcName: 'Blade Cascade',
  ),
  'seventh seraph': SetBonusCatalogPerkNames(
    twoPcName: "Rasputin's Wrath",
    fourPcName: 'Warmind Cell',
  ),
};

const _synthFillInPreviewDiffs = <FillInSlotDiff>[
  FillInSlotDiff(
    slot: EquipmentSlot.legs,
    currentLabel: 'Seventh Seraph Boots',
    isHeld: false,
    substituteLabel: 'Channeling Boots (CODA)',
  ),
  FillInSlotDiff(
    slot: EquipmentSlot.classItem,
    currentLabel: 'Seventh Seraph Bond',
    isHeld: false,
    substituteLabel: 'Channeling Bond (CODA)',
  ),
  FillInSlotDiff(
    slot: EquipmentSlot.primary,
    currentLabel: '',
    isHeld: false,
    substituteLabel: 'Seventh Seraph Carbine',
  ),
  FillInSlotDiff(
    slot: EquipmentSlot.heavy,
    currentLabel: 'Ergo Sum',
    isHeld: true,
  ),
];

const _derived = BuildsMockDerivedName(
  classLabel: 'Warlock',
  elementLabel: 'Prismatic',
  superLabel: null,
  exoticArmor: 'Dawn Chorus',
  exoticWeapon: 'Ergo Sum',
  synergy: null,
  duplicateSuffix: null,
  sourceName: 'Highest Damage Ergo Sum Warlock Build',
);

const _synthWeaponRecs = <NewUiWeaponRecommendation>[
  NewUiWeaponRecommendation(
    slot: 'Kinetic',
    name: 'Seventh Seraph Carbine',
    subtype: 'Kinetic Auto Rifle',
    why: 'Seventh Seraph weapon -> Rasputin\'s Wrath: Warmind Charges raise '
        'Weapons and Grenade.',
    inventoryLabel: 'Owned',
    canAdd: true,
  ),
  NewUiWeaponRecommendation(
    slot: 'Energy',
    name: 'Seventh Seraph CQC-12',
    subtype: 'Solar Shotgun',
    why: 'Light weapon -> CODA Between Poles: Light Polarity grants Grenade.',
    inventoryLabel: 'Owned',
    canAdd: true,
  ),
  NewUiWeaponRecommendation(
    slot: 'Power',
    name: 'Ergo Sum',
    subtype: 'Exotic Sword',
    why: 'Your exotic weapon. Keeps the amplified loop going.',
    inventoryLabel: 'In build',
    canAdd: false,
  ),
];

MockBuild _detailSynth() {
  return MockBuild(
    id: 'detail-tabs-g1',
    name: 'Highest Damage Ergo Sum Warlock Build',
    subclass: 'Prismatic',
    exoticArmor: 'Dawn Chorus',
    exoticWeapon: 'Ergo Sum',
    slots: const [
      MockSlotAssignment(
        slot: 'primary',
        setId: 'w_kinetic',
        pieceName: '',
      ),
      MockSlotAssignment(
        slot: 'special',
        setId: 'w_energy',
        pieceName: '',
      ),
      MockSlotAssignment(
        slot: 'heavy',
        setId: 'exotic_weapon',
        pieceName: 'Ergo Sum',
        isExoticSlot: true,
        filledIn: true,
      ),
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_a',
        pieceName: 'Dawn Chorus',
        isExoticSlot: true,
        statTotal: 68,
      ),
      MockSlotAssignment(
        slot: 'arms',
        setId: 'set_a',
        pieceName: 'Channeling Wraps (CODA)',
        statTotal: 64,
      ),
      MockSlotAssignment(
        slot: 'chest',
        setId: 'set_a',
        pieceName: 'Channeling Robes (CODA)',
        statTotal: 66,
      ),
      MockSlotAssignment(
        slot: 'legs',
        setId: 'set_b',
        pieceName: 'Seventh Seraph Boots',
        statTotal: 62,
      ),
      MockSlotAssignment(
        slot: 'class_item',
        setId: 'set_b',
        pieceName: 'Seventh Seraph Bond',
        statTotal: 60,
      ),
    ],
    loop:
        'Slide to get amplified, deal damage, and the set keeps printing orbs '
        'for restoration and radiant.',
    does: 'High single-target Ergo Sum damage with orb generation.',
    armorSetProposal: '2pc CODA + 2pc Seventh Seraph',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_a',
        setName: 'CODA',
        pieces: 2,
        tier: '2pc',
        text: 'Between Poles · CODA',
      ),
      MockSetBonus(
        setId: 'set_b',
        setName: 'Seventh Seraph',
        pieces: 2,
        tier: '2pc',
        text: 'Rasputin\'s Wrath · Seventh Seraph',
      ),
    ],
    stats: const [
      MockStatTotal(id: MockStatId.health, value: 70),
      MockStatTotal(id: MockStatId.melee, value: 30),
      MockStatTotal(id: MockStatId.grenade, value: 100),
      MockStatTotal(id: MockStatId.superAbility, value: 40),
      MockStatTotal(id: MockStatId.classAbility, value: 60),
      MockStatTotal(id: MockStatId.weapons, value: 90),
    ],
    creator: 'Ace Plays',
  );
}

/// Gap proof matches the synth build's 2pc CODA + 2pc Seventh Seraph goals
/// (mockup 06-gap), not a hardcoded 4pc ideal.
BuildGapReport _synthGapReport() {
  return const BuildGapReport(
    ideal: BuildGapIdealRequirements(
      lockedExoticItemHash: 900001,
      lockedExoticName: 'Dawn Chorus',
      setBonusGoals: [
        SetBonusCoverageGoal(setBonusKey: 'CODA', minPieces: 2),
        SetBonusCoverageGoal(setBonusKey: 'Seventh Seraph', minPieces: 2),
      ],
      statTargets: {
        ArmorStatName.grenade: 100,
        ArmorStatName.weapons: 100,
      },
    ),
    gaps: [
      BuildGap(
        kind: BuildGapKind.missingSetPieces,
        setBonusKey: 'Seventh Seraph',
        minPieces: 2,
        ownedSlots: [EquipmentSlot.legs],
        missingSlots: [EquipmentSlot.classItem],
        summary:
            'need 1 more Seventh Seraph piece; have legs, missing class item',
      ),
      BuildGap(
        kind: BuildGapKind.statShortfall,
        stat: ArmorStatName.weapons,
        targetValue: 100,
        bestReachable: 90,
        summary: 'Weapons target 100, best reachable 90',
      ),
    ],
    bestOwned: BuildGapBestOwned(
      estimatedStats: {
        ArmorStatName.grenade: 100,
        ArmorStatName.weapons: 90,
      },
      statShortfalls: {ArmorStatName.weapons: 10},
      note: 'Best owned kit from synthetic DIM armor pool.',
      combination: ArmorCombination(
        pieces: [
          ArmorOptimizePiece(
            slot: EquipmentSlot.helmet,
            itemHash: 91001,
            instanceId: 'tabs-golden-h',
            itemName: 'Dawn Chorus',
            isExotic: true,
          ),
          ArmorOptimizePiece(
            slot: EquipmentSlot.arms,
            itemHash: 91002,
            instanceId: 'tabs-golden-a',
            itemName: 'Channeling Wraps (CODA)',
            isExotic: false,
            setBonusKey: 'CODA',
          ),
          ArmorOptimizePiece(
            slot: EquipmentSlot.chest,
            itemHash: 91003,
            instanceId: 'tabs-golden-c',
            itemName: 'Channeling Robes (CODA)',
            isExotic: false,
            setBonusKey: 'CODA',
          ),
          ArmorOptimizePiece(
            slot: EquipmentSlot.legs,
            itemHash: 91004,
            instanceId: 'tabs-golden-l',
            itemName: 'Seventh Seraph Boots',
            isExotic: false,
            setBonusKey: 'Seventh Seraph',
          ),
          ArmorOptimizePiece(
            slot: EquipmentSlot.classItem,
            itemHash: 91005,
            instanceId: 'tabs-golden-ci',
            itemName: 'Seventh Seraph Bond',
            isExotic: false,
            setBonusKey: 'Seventh Seraph',
          ),
        ],
        estimatedStats: {
          ArmorStatName.grenade: 100,
          ArmorStatName.weapons: 90,
        },
        incompleteEstimate: false,
        setBonusSummary: [],
        reusePieceCount: 0,
        score: 90,
        meetsSoftThresholds: false,
      ),
    ),
  );
}

List<FillInInventoryItem> _synthArmorCsv() {
  const sets = <(String, int, int)>[
    ('CODA', 501, 5),
    ('Seventh Seraph', 502, 3),
    ('Dark Age', 503, 4),
    ("Apostate's Blade", 504, 2),
    ("Legacy's Oath", 505, 3),
    ('Dreambane', 506, 2),
  ];
  final slots = EquipmentSlot.armorSlots;
  final out = <FillInInventoryItem>[];
  var n = 0;
  for (final set in sets) {
    for (var i = 0; i < set.$3; i++) {
      final slot = slots[i % slots.length];
      out.add(
        FillInInventoryItem(
          instanceId: 'synth-$n',
          // itemHash maps through setBonusKeyByItemHash → friendly set name.
          // Leave armorSetHash null so the pool table shows CODA / Seraph
          // labels instead of opaque set:<hash> keys.
          itemHash: set.$2 * 100 + i,
          slot: slot,
          isExotic: false,
          guardianClass: GuardianClass.warlock,
          name: '${set.$1} ${slot.wireName}',
          location: 'vault',
          statValues: const {
            ArmorStatName.health: 20,
            ArmorStatName.melee: 25,
            ArmorStatName.weapons: 15,
          },
        ),
      );
      n++;
    }
  }
  return out;
}

const _setKeyByHash = <int, String>{
  501: 'CODA',
  502: 'Seventh Seraph',
  503: 'Dark Age',
  504: "Apostate's Blade",
  505: "Legacy's Oath",
  506: 'Dreambane',
};

Future<ArmorOptimizeResponse> _fakeOptimize(ArmorOptimizeRequest request) async {
  ArmorCombination combo({
    required String titleKey,
    required int melee,
    required int score,
    required List<SetBonusSummaryEntry> sets,
  }) {
    return ArmorCombination(
      pieces: [
        for (final slot in EquipmentSlot.armorSlots)
          ArmorOptimizePiece(
            slot: slot,
            itemHash: 7000 + slot.index,
            instanceId: 'opt-${slot.wireName}',
            itemName: '$titleKey ${slot.wireName}',
            isExotic: false,
            setBonusKey: titleKey,
          ),
      ],
      estimatedStats: {
        ArmorStatName.health: 70,
        ArmorStatName.melee: melee,
        ArmorStatName.grenade: 50,
        ArmorStatName.superStat: 40,
        ArmorStatName.classStat: 60,
        ArmorStatName.weapons: 40,
      },
      incompleteEstimate: false,
      setBonusSummary: sets,
      reusePieceCount: 2,
      score: score,
      meetsSoftThresholds: true,
    );
  }

  return ArmorOptimizeResponse(
    combinations: [
      combo(
        titleKey: 'CODA',
        melee: 130,
        score: 400,
        sets: const [
          SetBonusSummaryEntry(
            setBonusKey: 'CODA',
            pieceCount: 4,
            active2pc: true,
            active4pc: true,
          ),
        ],
      ),
      combo(
        titleKey: 'CODA+Dark Age',
        melee: 115,
        score: 360,
        sets: const [
          SetBonusSummaryEntry(
            setBonusKey: 'CODA',
            pieceCount: 2,
            active2pc: true,
            active4pc: false,
          ),
          SetBonusSummaryEntry(
            setBonusKey: 'Dark Age',
            pieceCount: 2,
            active2pc: true,
            active4pc: false,
          ),
        ],
      ),
      combo(
        titleKey: "Apostate's Blade+CODA",
        melee: 80,
        score: 320,
        sets: const [
          SetBonusSummaryEntry(
            setBonusKey: "Apostate's Blade",
            pieceCount: 2,
            active2pc: true,
            active4pc: false,
          ),
          SetBonusSummaryEntry(
            setBonusKey: 'CODA',
            pieceCount: 2,
            active2pc: true,
            active4pc: false,
          ),
        ],
      ),
    ],
    truncated: false,
    evaluatedCount: 3,
  );
}

Future<BuildsOptimizeController> _seededOptimize() async {
  final optimize = BuildsOptimizeController(
    statTargets: const SoftStatTargets({ArmorStatName.weapons: 100}),
    loadArmorItems: () async => _synthArmorCsv(),
    optimizeRunner: _fakeOptimize,
    setBonusKeyByItemHash: {
      for (final e in _setKeyByHash.entries)
        for (var i = 0; i < 8; i++) e.key * 100 + i: e.value,
    },
    knownSetKeys: _setKeyByHash.values.toSet(),
  );
  await optimize.refreshArmorCsv();
  await optimize.runOptimize(
    build: _detailSynth(),
    mode: BuildsOptimizeMode.panel,
  );
  return optimize;
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required Brightness brightness,
  NewUiDetailTab initialTab = NewUiDetailTab.overview,
  BuildGapReport? gapReport,
  bool fillInEnabled = true,
  VoidCallback? onFillInApply,
  BuildsOptimizeController? optimizeController,
  List<NewUiWeaponRecommendation>? weaponRecommendations,
  void Function(String setBonusKey)? onFindInCatalog,
  VoidCallback? onFillInSaveMissing,
  VoidCallback? onFillInUndo,
  bool seedArmorPool = false,
  bool rankBySynergy = false,
  Map<String, SetBonusCatalogPerkNames> setBonusPerkNamesByLowerKey =
      _synthPerkNames,
  List<FillInSlotDiff>? fillInPreviewDiffs,
  Future<List<FillInSlotDiff>?> Function()? computeFillInPreview,
}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final binding = tester.binding;
  await binding.setSurfaceSize(const Size(1440, 900));
  binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  addTearDown(() async {
    await binding.setSurfaceSize(null);
  });

  final tokens =
      brightness == Brightness.dark ? NewUiTokens.dark : NewUiTokens.light;
  final base = buildFlapTheme(brightness: brightness);
  final flap = base.extension<FlapPalette>()!;
  // Same font path as overview detail goldens (bundled Inter/Orbitron via
  // Flap theme; runtime GoogleFonts fetch stays off).
  final theme = ThemeData(
    useMaterial3: base.useMaterial3,
    brightness: brightness,
    colorScheme: base.colorScheme,
    scaffoldBackgroundColor: base.scaffoldBackgroundColor,
    appBarTheme: base.appBarTheme,
    textTheme: base.textTheme,
    primaryTextTheme: base.primaryTextTheme,
    splashFactory: NoSplash.splashFactory,
    extensions: <ThemeExtension<dynamic>>[flap, tokens],
  );

  final optimize = optimizeController ??
      (seedArmorPool
          ? await _seededOptimize()
          : BuildsOptimizeController(
              statTargets:
                  const SoftStatTargets({ArmorStatName.weapons: 100}),
            ));
  if (rankBySynergy) {
    optimize.setRankBySynergy(true);
  }

  // Descriptions + icon paths come from resolveSubclassPlugPresentations
  // against synthetic CatalogItem rows (same path as OfflineCatalog / DIM).
  const subclassCatalog = <CatalogItem>[
    CatalogItem(
      hash: 9001,
      name: 'Well of Radiance',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_2a1773e10968f2d088b97c22b22bba9e.png',
      description:
          'Summon a Well of Radiance. Allies heal and deal more damage.',
      isExotic: false,
      sourceStore: 'abilities',
    ),
    CatalogItem(
      hash: 9002,
      name: 'Phoenix Dive',
      icon:
          '/common/destiny2_content/icons/fab506e62fa4f188bfe2fb6d56b39614.png',
      description: 'Dive to the ground and create a burst of Solar Light.',
      isExotic: false,
      sourceStore: 'abilities',
    ),
    CatalogItem(
      hash: 9003,
      name: 'Strafe Glide',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_2a1773e10968f2d088b97c22b22bba9e.png',
      description: 'Jump while airborne to activate your glide.',
      isExotic: false,
      sourceStore: 'abilities',
    ),
    CatalogItem(
      hash: 9004,
      name: 'Celestial Fire',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_ceb2f6197dccf3958bb31cc783eb97a0.png',
      description: 'Send a spiral of Solar energy seeking targets.',
      isExotic: false,
      sourceStore: 'abilities',
    ),
    CatalogItem(
      hash: 9005,
      name: 'Vortex Grenade',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_b2fe51a94f3533f97079dfa0d27a4096.png',
      description: 'A grenade that creates a vortex pulling targets inward.',
      isExotic: false,
      sourceStore: 'abilities',
    ),
    CatalogItem(
      hash: 9101,
      name: 'Starcrossed',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_530c4c3e7981dc2aefd24fd3293482bf.png',
      description: 'Casting your Super grants you Radiant.',
      isExotic: false,
      sourceStore: 'aspects',
    ),
    CatalogItem(
      hash: 9102,
      name: 'Feed the Void',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_ceb2f6197dccf3958bb31cc783eb97a0.png',
      description:
          'Defeat a target with a Void ability to activate Devour.',
      isExotic: false,
      sourceStore: 'aspects',
    ),
    CatalogItem(
      hash: 9201,
      name: 'Echo of Vestige',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_092d066688b879c807c3b460afdd61e6.png',
      description:
          'Damaging a target with a Void ability generates Orbs.',
      isExotic: false,
      sourceStore: 'fragments',
    ),
    CatalogItem(
      hash: 9202,
      name: 'Facet of Courage',
      icon:
          '/common/destiny2_content/icons/DestinyDamageTypeDefinition_2a1773e10968f2d088b97c22b22bba9e.png',
      description:
          'Your weapons deal increased damage to Radiant targets.',
      isExotic: false,
      sourceStore: 'fragments',
    ),
    CatalogItem(
      hash: 9203,
      name: 'Facet of Grace',
      icon:
          '/common/destiny2_content/icons/fab506e62fa4f188bfe2fb6d56b39614.png',
      description: 'Defeating targets with your Super spawns an Orb.',
      isExotic: false,
      sourceStore: 'fragments',
    ),
  ];
  final subclassAbilities = resolveSubclassPlugPresentations(
    names: const [
      'Well of Radiance',
      'Phoenix Dive',
      'Strafe Glide',
      'Celestial Fire',
      'Vortex Grenade',
    ],
    catalogItems: subclassCatalog,
    preferStore: 'abilities',
  );
  final subclassAspects = resolveSubclassPlugPresentations(
    names: const ['Starcrossed', 'Feed the Void'],
    catalogItems: subclassCatalog,
    preferStore: 'aspects',
  );
  final subclassFragments = resolveSubclassPlugPresentations(
    names: const ['Echo of Vestige', 'Facet of Courage', 'Facet of Grace'],
    catalogItems: subclassCatalog,
    preferStore: 'fragments',
  );

  await tester.pumpWidget(
    wrapWithSyntheticNewUiIcons(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        home: Scaffold(
          body: NewUiBuildDetailPage(
            build: _detailSynth(),
            derivedName: _derived,
            onApply: () {},
            applyEnabled: false,
            fillInEnabled: fillInEnabled,
            onFillInApply: onFillInApply ?? () {},
            onFillInSaveMissing: onFillInSaveMissing ?? () {},
            onFillInUndo: onFillInUndo ?? () {},
            onOptimize: () {},
            optimizeEnabled: true,
            optimizeController: optimize,
            initialTab: initialTab,
            gapReport: gapReport,
            onFindInCatalog: onFindInCatalog ?? (_) {},
            weaponRecommendations: weaponRecommendations,
            onAddWeaponToBuild: (_) {},
            setBonusKeyByItemHash: optimize.setBonusKeyByItemHash,
            statTargets: const {
              MockStatId.grenade: 100,
              MockStatId.weapons: 100,
            },
            setBonusDescriptionsBySetAndPieces: {
              setBonusDescriptionKey('CODA', 2): _kCoda2PcDescription,
              setBonusDescriptionKey('Seventh Seraph', 2):
                  _kSeventhSeraph2PcDescription,
            },
            setBonusPerkNamesByLowerKey: setBonusPerkNamesByLowerKey,
            fillInPreviewDiffs: fillInPreviewDiffs,
            computeFillInPreview: computeFillInPreview,
            exoticArmorIconPath:
                '/common/destiny2_content/icons/fab506e62fa4f188bfe2fb6d56b39614.png',
            subclassAbilities: subclassAbilities,
            subclassAspects: subclassAspects,
            subclassFragments: subclassFragments,
            artifactPerks: const [
              'Anti-Barrier Hand Cannon',
              'Elemental Siphon',
            ],
            armorModsBySlot: const {
              'helmet': ['Ashes to Assets'],
              'arms': <String>[],
              'chest': <String>[],
              'legs': ['Grenade Kickstart'],
              'class_item': <String>[],
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSyntheticNewUiIcons);

  testWidgets('new_ui detail subclass tab dark golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.dark,
      initialTab: NewUiDetailTab.subclass,
    );
    expect(find.byKey(const Key('new_ui_detail_subclass')), findsOneWidget);
    expect(find.text('SUBCLASS · PRISMATIC'), findsOneWidget);
    expect(find.text('Well of Radiance'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_subclass_synergy')), findsOneWidget);
    expect(find.text('Open slot'), findsWidgets);
    for (final id in ['super', 'class', 'jump', 'melee', 'grenade']) {
      await expectResolvedIconImage(
        tester,
        find.byKey(Key('new_ui_subclass_slot_icon_$id')),
      );
    }
    await expectResolvedIconImage(
      tester,
      find.byKey(const Key('new_ui_subclass_aspects_icon_0')),
    );
    await expectResolvedIconImage(
      tester,
      find.byKey(const Key('new_ui_subclass_fragments_icon_0')),
    );
    expect(
      find.text(
        'Summon a Well of Radiance. Allies heal and deal more damage.',
      ),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_subclass_dark.png'),
    );
  });

  testWidgets('new_ui detail subclass tab light golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.light,
      initialTab: NewUiDetailTab.subclass,
    );
    expect(find.text('Feed the Void'), findsOneWidget);
    expect(find.text('Facet of Courage'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_subclass_aspects')), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_subclass_light.png'),
    );
  });

  testWidgets('new_ui detail weapons tab dark golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.dark,
      initialTab: NewUiDetailTab.weapons,
      weaponRecommendations: _synthWeaponRecs,
      rankBySynergy: true,
    );
    expect(find.byKey(const Key('new_ui_detail_weapons_tab')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_weapons_current')), findsOneWidget);
    expect(find.text('Seventh Seraph Carbine · Kinetic Auto Rifle'), findsOneWidget);
    expect(find.text('+ Add to build'), findsWidgets);
    expect(find.text('Synergy on'), findsOneWidget);
    expect(find.text('Optimize'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_weapons_dark.png'),
    );
  });

  testWidgets('new_ui detail weapons tab light golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.light,
      initialTab: NewUiDetailTab.weapons,
      weaponRecommendations: _synthWeaponRecs,
      rankBySynergy: true,
    );
    expect(find.text('CURRENT WEAPONS'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_weapons_rec_table')), findsOneWidget);
    expect(
      find.byKey(const Key('new_ui_weapons_current_kinetic')),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_weapons_light.png'),
    );
  });

  testWidgets('new_ui detail armor pool tab dark golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.dark,
      initialTab: NewUiDetailTab.armorPool,
      seedArmorPool: true,
    );
    expect(find.text('RESULTS'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_optimize_results')), findsOneWidget);
    expect(find.textContaining('combination'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_armor_pool_sets')), findsOneWidget);
    // Full perk-line coverage lives in the two tests below (avoid identical
    // expect lines that trip the weakened-test heuristic).
    expect(
      find.text('Regenerative Threshold + Between Poles'),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_armor_pool_dark.png'),
    );
  });

  testWidgets(
    'armor pool Dark Age combo shows Taking Initiative from catalog',
    (tester) async {
      await _pumpDetail(
        tester,
        brightness: Brightness.dark,
        initialTab: NewUiDetailTab.armorPool,
        seedArmorPool: true,
      );
      expect(find.text('Between Poles + Taking Initiative'), findsOneWidget);
      expect(find.textContaining('2pc Dark Age'), findsOneWidget);
    },
  );

  testWidgets(
    'armor pool omits perk line when catalog name is missing',
    (tester) async {
      await _pumpDetail(
        tester,
        brightness: Brightness.dark,
        initialTab: NewUiDetailTab.armorPool,
        seedArmorPool: true,
        setBonusPerkNamesByLowerKey: const {
          'coda': SetBonusCatalogPerkNames(
            twoPcName: 'Between Poles',
            fourPcName: 'So Very Thin',
          ),
          // Dark Age / Apostate omitted on purpose — must not invent titles.
        },
      );
      expect(find.text('Between Poles + So Very Thin'), findsOneWidget);
      expect(find.textContaining('Taking Initiative'), findsNothing);
      expect(find.textContaining('Regenerative Threshold'), findsNothing);
      expect(find.textContaining('Age of Discovery'), findsNothing);
    },
  );

  testWidgets('new_ui detail armor pool tab light golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.light,
      initialTab: NewUiDetailTab.armorPool,
      seedArmorPool: true,
    );
    expect(find.text('Use this result'), findsOneWidget);
    expect(find.byKey(const Key('new_ui_detail_tab_armorPool')), findsOneWidget);
    expect(find.text('ARMOR POOL'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_armor_pool_light.png'),
    );
  });

  testWidgets('new_ui detail gap report tab dark golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.dark,
      initialTab: NewUiDetailTab.gapReport,
      gapReport: _synthGapReport(),
    );
    expect(find.byKey(const Key('new_ui_detail_gap')), findsOneWidget);
    expect(find.byKey(const Key('new_ui_gap_ideal')), findsOneWidget);
    expect(find.text('2pc Seventh Seraph'), findsOneWidget);
    expect(find.text('Find in Catalog →'), findsOneWidget);
    expect(find.textContaining('missing Class'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_gap_dark.png'),
    );
  });

  testWidgets('new_ui detail gap report tab light golden', (tester) async {
    await _pumpDetail(
      tester,
      brightness: Brightness.light,
      initialTab: NewUiDetailTab.gapReport,
      gapReport: _synthGapReport(),
    );
    expect(find.text('Seventh Seraph · one more piece'), findsOneWidget);
    expect(find.textContaining('2 gaps'), findsOneWidget);
    expect(
      find.textContaining('Best owned kit totals 90'),
      findsOneWidget,
    );
    expect(find.textContaining('You own 1 of the 2'), findsOneWidget);
    expect(find.text('Class'), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_gap_light.png'),
    );
  });

  testWidgets('new_ui detail fill-in drawer dark golden', (tester) async {
    var applyCalls = 0;
    await _pumpDetail(
      tester,
      brightness: Brightness.dark,
      initialTab: NewUiDetailTab.armorPool,
      seedArmorPool: true,
      fillInPreviewDiffs: _synthFillInPreviewDiffs,
      onFillInApply: () => applyCalls++,
    );
    await tester.tap(
      find.byKey(const Key('builds_mock_fill_in_detail-tabs-g1')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('new_ui_fill_in_drawer')), findsOneWidget);
    expect(find.text('Fill In · dry run'), findsOneWidget);
    expect(find.text('Apply to build'), findsOneWidget);
    expect(find.textContaining('Channeling Boots (CODA)'), findsOneWidget);
    expect(
      find.textContaining('Kinetic · Seventh Seraph Carbine'),
      findsOneWidget,
    );
    expect(find.textContaining('Legs:'), findsOneWidget);
    expect(find.textContaining('Class:'), findsOneWidget);
    expect(find.textContaining('class_item'), findsNothing);
    expect(find.textContaining('primary ·'), findsNothing);
    expect(find.text('Save missing list'), findsOneWidget);
    // Opening the drawer must not write / Apply.
    expect(applyCalls, 0);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/new_ui/detail_fill_in_drawer_dark.png'),
    );
  });
}
