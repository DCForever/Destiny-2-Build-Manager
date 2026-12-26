/// FEAT-20261224-043: WCAG contrast for New UI text/background token pairs.
///
/// Body text ≥4.5:1; large text / UI graphics (signal) ≥3:1.
library;

import 'package:destiny2_windows_host/new_ui/theme/new_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG relative-luminance contrast ratio (1–21).
double contrastRatio(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  final lighter = a > b ? a : b;
  final darker = a > b ? b : a;
  return (lighter + 0.05) / (darker + 0.05);
}

void _expectPair(
  String face,
  String name,
  Color fg,
  Color bg, {
  required double minRatio,
}) {
  final ratio = contrastRatio(fg, bg);
  expect(
    ratio,
    greaterThanOrEqualTo(minRatio),
    reason: '$face `$name` contrast=$ratio (need ≥$minRatio) '
        'fg=${fg.toARGB32().toRadixString(16)} '
        'bg=${bg.toARGB32().toRadixString(16)}',
  );
}

void _expectFace(String face, NewUiTokens tokens) {
  // Body text on panels.
  _expectPair(
    face,
    'foreground on panel',
    tokens.foreground,
    tokens.panel,
    minRatio: 4.5,
  );
  _expectPair(
    face,
    'foreground on panelRaised',
    tokens.foreground,
    tokens.panelRaised,
    minRatio: 4.5,
  );
  _expectPair(
    face,
    'muted on panel',
    tokens.muted,
    tokens.panel,
    minRatio: 4.5,
  );
  _expectPair(
    face,
    'muted on panelRaised',
    tokens.muted,
    tokens.panelRaised,
    minRatio: 4.5,
  );
  // Signal used as accent / UI graphic on panel (≥3:1).
  _expectPair(
    face,
    'signal on panel',
    tokens.signal,
    tokens.panel,
    minRatio: 3.0,
  );
  // Apply error (danger) is 11px body text → 4.5:1.
  _expectPair(
    face,
    'danger on panel',
    tokens.danger,
    tokens.panel,
    minRatio: 4.5,
  );
}

void main() {
  test('NewUiTokens.dark text/background pairs meet WCAG AA', () {
    _expectFace('dark', NewUiTokens.dark);
  });

  test('NewUiTokens.light text/background pairs meet WCAG AA', () {
    _expectFace('light', NewUiTokens.light);
  });
}
