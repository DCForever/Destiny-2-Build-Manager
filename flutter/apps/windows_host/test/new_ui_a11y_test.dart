/// FEAT-20261224-043: New UI accessibility — Apply danger color, text scale,
/// Builds card Semantics, dense hit targets (≥24×24 WCAG 2.2 Target Size).
library;

import 'dart:io';

import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_logic.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_auto_backup_cleanup_banner.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_build_card.dart';
import 'package:destiny2_windows_host/new_ui/builds/new_ui_builds_browse.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_build_detail_page.dart';
import 'package:destiny2_windows_host/new_ui/shell/new_ui_shell.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const _derived = BuildsMockDerivedName(
  classLabel: 'Warlock',
  elementLabel: 'Prismatic',
  superLabel: null,
  exoticArmor: 'Dawn Chorus',
  exoticWeapon: 'Ergo Sum',
  synergy: null,
  duplicateSuffix: null,
  sourceName: 'Synthetic a11y source',
);

MockBuild _build({
  String id = 'a11y-1',
  String armor = 'Dawn Chorus',
  String weapon = 'Ergo Sum',
}) {
  return MockBuild(
    id: id,
    name: '$armor + $weapon',
    subclass: 'Prismatic',
    exoticArmor: armor,
    exoticWeapon: weapon,
    slots: const [
      MockSlotAssignment(
        slot: 'helmet',
        setId: 'set_a',
        pieceName: 'Dawn Chorus',
        isExoticSlot: true,
        statTotal: 68,
      ),
    ],
    loop: 'Synthetic loop for accessibility coverage.',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [
      MockSetBonus(
        setId: 'set_a',
        setName: 'CODA',
        pieces: 2,
        tier: '2pc',
        text: '2pc CODA',
      ),
    ],
    stats: const [
      MockStatTotal(id: MockStatId.health, value: 70),
      MockStatTotal(id: MockStatId.weapons, value: 90),
      MockStatTotal(id: MockStatId.grenade, value: 100),
    ],
    creator: 'Ace Plays',
  );
}

ThemeData _newUiTheme({Brightness brightness = Brightness.dark}) {
  final tokens =
      brightness == Brightness.dark ? NewUiTokens.dark : NewUiTokens.light;
  return buildFlapTheme(brightness: brightness).copyWith(
    // Match New UI shell canvas so light foreground stays readable.
    scaffoldBackgroundColor: tokens.panel,
    canvasColor: tokens.panel,
    extensions: <ThemeExtension<dynamic>>[tokens],
  );
}

bool _rectFullyInside(Rect outer, Rect inner, {double epsilon = 0.5}) {
  return inner.left >= outer.left - epsilon &&
      inner.top >= outer.top - epsilon &&
      inner.right <= outer.right + epsilon &&
      inner.bottom <= outer.bottom + epsilon;
}

/// Load neonBody / display faces so layout measurements are real (not Ahem).
Future<void> _loadRealFonts(WidgetTester tester) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final gf = '${Directory.current.path}/assets/google_fonts';
  Future<void> load(String family, String path) async {
    final loader = FontLoader(family);
    final bytes = await tester.runAsync(() => File(path).readAsBytes());
    loader.addFont(Future.value(ByteData.view(bytes!.buffer)));
    await loader.load();
  }

  await load('Inter_regular', '$gf/Inter-Regular.ttf');
  await load('Inter_500', '$gf/Inter-Medium.ttf');
  await load('Orbitron', '$gf/Orbitron-Medium.ttf');
  await load('monospace', '$gf/JetBrainsMono-Regular.ttf');

  final iconsPath =
      '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(iconsPath).existsSync()) {
    await load('MaterialIcons', iconsPath);
  }
}

Widget _scaleWrap(TextScaler textScaler, Widget child) {
  return Builder(
    builder: (context) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child,
      );
    },
  );
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required String applyError,
  TextScaler textScaler = TextScaler.noScaling,
  Size size = const Size(1440, 900),
  Brightness brightness = Brightness.dark,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: _newUiTheme(brightness: brightness),
      builder: (context, child) => _scaleWrap(textScaler, child!),
      home: Scaffold(
        body: NewUiBuildDetailPage(
          build: _build(),
          derivedName: _derived,
          onApply: () {},
          applyEnabled: true,
          applyError: applyError,
          onFillIn: () {},
          fillInEnabled: true,
          onOptimize: () {},
          optimizeEnabled: true,
          onSaveAsBuild: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpBrowse(
  WidgetTester tester, {
  required List<MockBuild> builds,
  String? selectedId,
  TextScaler textScaler = TextScaler.noScaling,
  Size size = const Size(1440, 900),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final theme = _newUiTheme();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (context, child) => _scaleWrap(textScaler, child!),
      home: Scaffold(
        backgroundColor: NewUiTokens.dark.panel,
        body: NewUiShell(
          selectedIndex: 2,
          onDestinationSelected: (_) {},
          child: ColoredBox(
            color: NewUiTokens.dark.panel,
            child: NewUiBuildsBrowse(
              builds: builds,
              cardLayout: BuildsMockCardLayout.grid,
              onCardLayoutChanged: (_) {},
              cardBuilder: (build, {required bool compact}) {
                final derived = BuildsMockDerivedName(
                  classLabel: 'Warlock',
                  elementLabel: build.subclass,
                  superLabel: null,
                  exoticArmor: build.exoticArmor,
                  exoticWeapon: build.exoticWeapon,
                  synergy: null,
                  duplicateSuffix: null,
                  sourceName: build.name,
                );
                return NewUiBuildCard(
                  loadout: build,
                  derivedName: derived,
                  selected: build.id == selectedId,
                  compact: compact,
                  onSelect: () {},
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void _expectMinTapTarget(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  final size = tester.getSize(finder);
  expect(
    size.width,
    greaterThanOrEqualTo(24),
    reason: '$finder width ${size.width} < 24 (WCAG 2.2 Target Size)',
  );
  expect(
    size.height,
    greaterThanOrEqualTo(24),
    reason: '$finder height ${size.height} < 24 (WCAG 2.2 Target Size)',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Apply error uses NewUiTokens.danger (not Flap colorScheme.error)', () {
    testWidgets('dark face', (tester) async {
      await _pumpDetail(
        tester,
        applyError: 'Apply failed: synthetic dry-run error.',
      );
      final text = tester.widget<Text>(find.byKey(const Key('new_ui_apply_error')));
      expect(text.style?.color, NewUiTokens.dark.danger);
      expect(
        text.style?.color,
        isNot(equals(ThemeData().colorScheme.error)),
      );
      // Distinct from Flap Neon danger used by colorScheme.error.
      expect(text.style?.color?.toARGB32(), isNot(0xFFFF003C));
    });

    testWidgets('light face', (tester) async {
      await _pumpDetail(
        tester,
        applyError: 'Apply failed: synthetic dry-run error.',
        brightness: Brightness.light,
      );
      final text = tester.widget<Text>(find.byKey(const Key('new_ui_apply_error')));
      expect(text.style?.color, NewUiTokens.light.danger);
      expect(text.style?.color?.toARGB32(), isNot(0xFFFF003C));
    });
  });

  group('Text scale 2.0 — no overflow at desktop size', () {
    testWidgets('Builds browse cards', (tester) async {
      await _loadRealFonts(tester);
      final builds = [
        _build(id: 'scale-1', armor: 'Dawn Chorus', weapon: 'Ergo Sum'),
        _build(id: 'scale-2', armor: 'Starfire Protocol', weapon: 'Sunshot'),
        _build(id: 'scale-3', armor: 'Swarmers', weapon: 'Barrow-Dyad'),
      ];
      await _pumpBrowse(
        tester,
        builds: builds,
        textScaler: const TextScaler.linear(2.0),
      );
      expect(find.byKey(const Key('new_ui_build_card_scale-1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Builds card last row (footer) fully visible at text scale 2',
      (tester) async {
        await _loadRealFonts(tester);
        // Rich card: loop + set chips + focus chips + footer — clipped when
        // mainAxisExtent stayed at design cardGridExtent under text scale 2.
        final builds = [
          _build(id: 'clip-1', armor: 'Dawn Chorus', weapon: 'Ergo Sum'),
        ];
        await _pumpBrowse(
          tester,
          builds: builds,
          textScaler: const TextScaler.linear(2.0),
        );

        final card = find.byKey(const Key('new_ui_build_card_clip-1'));
        expect(card, findsOneWidget);
        final cardRect = tester.getRect(card);
        expect(
          cardRect.height,
          closeTo(NewUiTokens.cardGridExtent * 2.0, 0.5),
          reason:
              'grid extent must grow with text scaler '
              '(${NewUiTokens.cardGridExtent}×2)',
        );

        final footer =
            find.byKey(const Key('new_ui_build_card_footer_clip-1'));
        expect(footer, findsOneWidget);
        final footerRect = tester.getRect(footer);
        expect(
          _rectFullyInside(cardRect, footerRect),
          isTrue,
          reason:
              'footer (creator/subclass) must be fully inside the card rect '
              'at text scale 2; was card=$cardRect footer=$footerRect',
        );

        final focus = find.byKey(const Key('new_ui_focus_row_clip-1'));
        expect(focus, findsOneWidget);
        expect(
          _rectFullyInside(cardRect, tester.getRect(focus)),
          isTrue,
          reason: 'focus chip row must be fully inside the card at scale 2',
        );

        final subclass = find.descendant(
          of: footer,
          matching: find.byKey(const Key('new_ui_subclass_chip_prismatic')),
        );
        expect(subclass, findsOneWidget);
        expect(
          _rectFullyInside(cardRect, tester.getRect(subclass)),
          isTrue,
          reason: 'subclass chip must be fully inside the card at scale 2',
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'cardGridExtent stays design token at text scale 1',
      (tester) async {
        await _loadRealFonts(tester);
        await _pumpBrowse(
          tester,
          builds: [_build(id: 'extent-1')],
          textScaler: TextScaler.noScaling,
        );
        final card = find.byKey(const Key('new_ui_build_card_extent-1'));
        expect(tester.getSize(card).height, NewUiTokens.cardGridExtent);
      },
    );

    testWidgets('Build detail with Apply error', (tester) async {
      await _loadRealFonts(tester);
      await _pumpDetail(
        tester,
        applyError:
            'Apply failed: character picker unavailable in dry-run harness.',
        textScaler: const TextScaler.linear(2.0),
      );
      expect(find.byKey(const Key('new_ui_apply_error')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Builds card Semantics', () {
    testWidgets('each card is a button with title label and selected state',
        (tester) async {
      await _loadRealFonts(tester);
      final builds = [
        _build(id: 'sem-1', armor: 'Dawn Chorus', weapon: 'Ergo Sum'),
        _build(id: 'sem-2', armor: 'Starfire Protocol', weapon: 'Sunshot'),
      ];
      await _pumpBrowse(
        tester,
        builds: builds,
        selectedId: 'sem-1',
      );

      final handle = tester.ensureSemantics();
      try {
        for (final build in builds) {
          final title = newUiBuildCardTitle(
            build,
            BuildsMockDerivedName(
              classLabel: 'Warlock',
              elementLabel: build.subclass,
              superLabel: null,
              exoticArmor: build.exoticArmor,
              exoticWeapon: build.exoticWeapon,
              synergy: null,
              duplicateSuffix: null,
              sourceName: build.name,
            ),
          );
          final card = find.byKey(Key('new_ui_build_card_${build.id}'));
          expect(card, findsOneWidget);
          final node = tester.getSemantics(card);
          expect(node.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(
            node.label,
            title,
            reason: 'card ${build.id} semantic label',
          );
          expect(
            node.hasFlag(SemanticsFlag.isSelected),
            build.id == 'sem-1',
            reason: 'card ${build.id} selected flag',
          );
        }
      } finally {
        handle.dispose();
      }
    });
  });

  group('Dense controls meet WCAG 2.2 Target Size (≥24×24)', () {
    testWidgets('detail action buttons height ≥24', (tester) async {
      await _loadRealFonts(tester);
      await _pumpDetail(
        tester,
        applyError: 'unused',
      );
      // applyError still shows; action keys are present.
      _expectMinTapTarget(
        tester,
        find.byKey(const Key('builds_mock_fill_in_a11y-1')),
      );
      _expectMinTapTarget(
        tester,
        find.byKey(const Key('builds_mock_optimize_a11y-1')),
      );
      _expectMinTapTarget(
        tester,
        find.byKey(const Key('builds_mock_apply_character_a11y-1')),
      );
      _expectMinTapTarget(
        tester,
        find.byKey(const Key('new_ui_detail_save_as_build_a11y-1')),
      );
    });

    testWidgets('auto-backup Review button ≥24×24', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: _newUiTheme(),
          home: Scaffold(
            body: NewUiAutoBackupCleanupBanner(
              untouchedCount: 3,
              onReview: () {},
              onNotNow: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      _expectMinTapTarget(
        tester,
        find.byKey(const Key('new_ui_auto_backup_banner_review')),
      );
    });
  });
}
