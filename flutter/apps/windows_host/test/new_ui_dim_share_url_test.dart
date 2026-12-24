import 'package:destiny2_windows_host/builds_mock/builds_mock_derived_name.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/new_ui/detail/new_ui_build_detail_page.dart';
import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:destiny2_windows_host/new_ui/widgets/dim_share_url.dart';
import 'package:destiny2_windows_host/theme/flap_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockBuild _build({String? dimLink}) {
  return MockBuild(
    id: 'dim-a',
    name: 'Synthetic DIM gate',
    subclass: 'Prismatic',
    exoticArmor: 'Dawn Chorus',
    exoticWeapon: 'Ergo Sum',
    slots: const [],
    loop: 'Synthetic loop',
    artifact: const MockArtifact(name: '—', season: ''),
    setBonuses: const [],
    stats: const [
      MockStatTotal(id: MockStatId.health, value: 70),
    ],
    dimLink: dimLink,
  );
}

const _derived = BuildsMockDerivedName(
  classLabel: 'Warlock',
  elementLabel: 'Prismatic',
  superLabel: null,
  exoticArmor: 'Dawn Chorus',
  exoticWeapon: 'Ergo Sum',
  synergy: null,
  duplicateSuffix: null,
  sourceName: 'Synthetic DIM gate',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('allowedDimShareUri accepts https dim.gg only', () {
    final ok = allowedDimShareUri('https://dim.gg/abc123');
    expect(ok?.scheme, 'https');
    expect(ok?.host, 'dim.gg');
    expect(ok?.path, '/abc123');
    expect(
      allowedDimShareUri('HTTPS://DIM.GG/share')?.host,
      'dim.gg',
    );
  });

  test('allowedDimShareUri rejects unsafe schemes hosts and userinfo', () {
    const rejects = <String?>[
      'http://dim.gg/abc',
      'file:///tmp/x',
      'javascript:alert(1)',
      'intent://dim.gg/#Intent;end',
      'https://dim.gg.example.com/abc',
      'https://user@dim.gg/abc',
      'https://dim.gg./abc',
      'https://notdim.gg/abc',
      'https://www.dim.gg/abc',
      'dim.gg/abc',
      'https://app.destinyitemmanager.com/',
      '',
      null,
      '   ',
    ];
    for (final raw in rejects) {
      expect(
        allowedDimShareUri(raw),
        isNull,
        reason: 'must reject ${raw ?? 'null'}',
      );
    }
  });

  Future<void> pumpDetail(
    WidgetTester tester, {
    required String? dimLink,
    Future<void> Function(Uri uri)? onOpenDimLink,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1100, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildFlapTheme(brightness: Brightness.dark).copyWith(
          extensions: const <ThemeExtension<dynamic>>[NewUiTokens.dark],
        ),
        home: Scaffold(
          body: NewUiBuildDetailPage(
            build: _build(dimLink: dimLink),
            derivedName: _derived,
            onApply: () {},
            applyEnabled: false,
            onOpenDimLink: onOpenDimLink,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('allowed https dim.gg shows DIM link and launches validated URI',
      (tester) async {
    final launched = <Uri>[];
    const raw = 'https://dim.gg/synth-share';
    await pumpDetail(
      tester,
      dimLink: raw,
      onOpenDimLink: (uri) async => launched.add(uri),
    );

    expect(find.byKey(const Key('new_ui_detail_dim_dim-a')), findsOneWidget);
    expect(find.text('DIM link'), findsOneWidget);

    await tester.tap(find.byKey(const Key('new_ui_detail_dim_dim-a')));
    await tester.pump();
    expect(launched, hasLength(1));
    expect(launched.single.toString(), raw);
    expect(launched.single.host, 'dim.gg');
  });

  testWidgets('rejected dimLink values hide button and never launch',
      (tester) async {
    final launched = <Uri>[];
    const cases = <(String, String)>[
      ('http://dim.gg/synth', 'http'),
      ('file:///tmp/dim', 'file'),
      ('javascript:alert(1)', 'javascript'),
      ('https://dim.gg.example.com/synth', 'lookalike'),
    ];
    for (final entry in cases) {
      launched.clear();
      await pumpDetail(
        tester,
        dimLink: entry.$1,
        onOpenDimLink: (uri) async => launched.add(uri),
      );
      expect(
        find.byKey(const Key('new_ui_detail_dim_dim-a')),
        findsNothing,
        reason: 'no DIM button for ${entry.$2}',
      );
      expect(
        find.text('DIM link'),
        findsNothing,
        reason: 'no DIM label for ${entry.$2}',
      );
      expect(
        launched,
        isEmpty,
        reason: 'opener idle for ${entry.$2}',
      );
    }
  });
}
