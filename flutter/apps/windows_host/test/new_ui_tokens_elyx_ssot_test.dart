/// FEAT-20261224-037: NewUiTokens must match `design/tokens/*.elyx` (SSOT).
///
/// Parses .elyx at test time — no hard-coded design hexes in expects.
library;

import 'dart:io';

import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory repoRoot;
  late Map<String, int> darkColors;
  late Map<String, int> lightColors;
  late Map<String, double> lengths;

  setUpAll(() {
    repoRoot = _findRepoRoot();
    darkColors = _parseElyxRgbTokens(
      File('${repoRoot.path}/design/tokens/colors.elyx'),
    );
    lightColors = _parseElyxRgbTokens(
      File('${repoRoot.path}/design/tokens/colors.light.elyx'),
    );
    lengths = _parseElyxNumberTokens(
      File('${repoRoot.path}/design/tokens/lengths.elyx'),
    );
  });

  group('NewUiTokens dark ↔ colors.elyx', () {
    test('panel / signal / ink / tier colors match parsed elyx', () {
      _expectColorMap(NewUiTokens.dark, darkColors, face: 'dark');
    });
  });

  group('NewUiTokens light ↔ colors.light.elyx', () {
    test('panel / signal / ink / tier colors match parsed elyx', () {
      _expectColorMap(NewUiTokens.light, lightColors, face: 'light');
    });
  });

  group('NewUiTokens lengths ↔ lengths.elyx', () {
    test('spacing + rail + card extent match parsed elyx', () {
      expect(NewUiTokens.spaceXs, lengths['spaceXs']);
      expect(NewUiTokens.spaceSm, lengths['spaceSm']);
      expect(NewUiTokens.spaceMd, lengths['spaceMd']);
      expect(NewUiTokens.spaceLg, lengths['spaceLg']);
      expect(NewUiTokens.buildsRailWidth, lengths['filterRailWidth']);
      expect(NewUiTokens.railWidth, lengths['railWidth']);
      expect(NewUiTokens.sidebarRowHeight, lengths['sidebarRowHeight']);
      expect(NewUiTokens.cardGridExtent, lengths['cardGridExtent']);
      expect(NewUiTokens.checkboxSize, lengths['checkboxSize']);
      expect(NewUiTokens.hairlineWidth, lengths['hairline']);
      // numbers.elyx layout.drawerReplace — dual-pane → sheet/drawer.
      expect(NewUiTokens.drawerReplaceWidth, 600);
    });
  });
}

void _expectColorMap(
  NewUiTokens tokens,
  Map<String, int> elyx, {
  required String face,
}) {
  void check(String name, Color actual) {
    if (!elyx.containsKey(name)) {
      fail('$face missing elyx token `$name`');
    }
    final expected = elyx[name]!;
    expect(
      actual.toARGB32(),
      expected,
      reason: '$face `$name` NewUiTokens=${_hex(actual.toARGB32())} '
          'elyx=${_hex(expected)}',
    );
  }

  check('signal', tokens.signal);
  check('signalStrong', tokens.signalStrong);
  check('signalDim', tokens.signalDim);
  check('panel', tokens.panel);
  check('panelRaised', tokens.panelRaised);
  check('hairline', tokens.hairline);
  check('hairlineStrong', tokens.hairlineStrong);
  check('foreground', tokens.foreground);
  check('muted', tokens.muted);
  check('tier100Plus', tokens.tier100Plus);
  check('tier100PlusHatch', tokens.tier100PlusHatch);
  check('danger', tokens.danger);
}

String _hex(int argb) =>
    '0x${argb.toRadixString(16).padLeft(8, '0').toUpperCase()}';

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 12; i++) {
    if (File('${dir.path}/design/tokens/colors.elyx').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'repo root (design/tokens/colors.elyx) not found from '
    '${Directory.current.path}',
  );
}

/// Parses `name: rgb(...)` / `name: .white` entries from an elyx token file.
Map<String, int> _parseElyxRgbTokens(File file) {
  final text = file.readAsStringSync();
  final out = <String, int>{};
  final rgb = RegExp(
    r'(\w+)\s*:\s*rgb\(\s*'
    r'([0-9.]+)%\s*,\s*([0-9.]+)%\s*,\s*([0-9.]+)%'
    r'(?:\s*,\s*([0-9.]+)%)?'
    r'\s*\)',
  );
  for (final m in rgb.allMatches(text)) {
    out[m.group(1)!] = _rgbPercentToArgb(
      double.parse(m.group(2)!),
      double.parse(m.group(3)!),
      double.parse(m.group(4)!),
      m.group(5) == null ? 100.0 : double.parse(m.group(5)!),
    );
  }
  final named = RegExp(r'(\w+)\s*:\s*\.(white|black)\b');
  for (final m in named.allMatches(text)) {
    out[m.group(1)!] = m.group(2) == 'white' ? 0xFFFFFFFF : 0xFF000000;
  }
  if (out.isEmpty) {
    throw StateError('no rgb tokens in ${file.path}');
  }
  return out;
}

int _rgbPercentToArgb(double r, double g, double b, double a) {
  int ch(double pct) => (pct * 255 / 100).round().clamp(0, 255);
  return (ch(a) << 24) | (ch(r) << 16) | (ch(g) << 8) | ch(b);
}

/// Parses `name: <number>` entries inside `export lengths = tokens { ... }`.
Map<String, double> _parseElyxNumberTokens(File file) {
  final text = file.readAsStringSync();
  final block = RegExp(
    r'export\s+lengths\s*=\s*tokens\s*\{([^}]*)\}',
    dotAll: true,
  ).firstMatch(text);
  if (block == null) {
    throw StateError('lengths block missing in ${file.path}');
  }
  final out = <String, double>{};
  final entry = RegExp(r'(\w+)\s*:\s*(-?[0-9]+(?:\.[0-9]+)?)');
  for (final m in entry.allMatches(block.group(1)!)) {
    out[m.group(1)!] = double.parse(m.group(2)!);
  }
  if (out.length < 8) {
    throw StateError(
      'expected ≥8 length tokens in ${file.path}, got ${out.length}',
    );
  }
  return out;
}
