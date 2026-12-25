import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// FEAT-20261224-023 follow-up: no `_log` / `print` / `debugPrint` call in
/// `windows_oauth_session.dart` may interpolate the raw membership id.
///
/// Allowed: derived properties such as `.length` / `.isNotEmpty` (hasMembership /
/// membershipLen). Forbidden: `${…bungieMembershipId}` or `${…membershipId}`
/// where the expression ends on that identifier.
const _forbiddenMembershipInterp = r'\$\{[^}]*\b(bungieMembershipId|membershipId)\s*\}';

final _logCallStart = RegExp(r'(?:_log|debugPrint|print)\s*\(');

File _resolveOauthSessionSource() {
  final candidates = <File>[
    File('lib/auth/windows_oauth_session.dart'),
    File('apps/windows_host/lib/auth/windows_oauth_session.dart'),
    File(
      '${Directory.current.path}/lib/auth/windows_oauth_session.dart',
    ),
  ];
  for (final candidate in candidates) {
    if (candidate.existsSync()) return candidate;
  }
  fail(
    'windows_oauth_session.dart not found from cwd=${Directory.current.path}',
  );
}

/// Returns each `_log` / `print` / `debugPrint` argument span (paren-balanced,
/// including multi-line calls). Skips non-call occurrences such as field decls.
List<String> extractLogCallArguments(String source) {
  final out = <String>[];
  for (final match in _logCallStart.allMatches(source)) {
    final openParen = match.end - 1;
    if (openParen < 0 || source[openParen] != '(') continue;
    // Field type: `Function(String message) _log` — call site starts after `_log`.
    // Reject if the match sits inside an identifier prefix (already anchored).
    final args = _balancedParenContents(source, openParen);
    if (args == null) continue;
    out.add(args);
  }
  return out;
}

/// Contents inside the `(` at [openIndex], not including the surrounding parens.
String? _balancedParenContents(String source, int openIndex) {
  var depth = 0;
  var inSingle = false;
  var inDouble = false;
  var inRawSingle = false;
  var inRawDouble = false;
  var escaped = false;
  for (var i = openIndex; i < source.length; i++) {
    final ch = source[i];
    if (inSingle || inRawSingle) {
      if (inSingle && escaped) {
        escaped = false;
        continue;
      }
      if (inSingle && ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == "'") {
        inSingle = false;
        inRawSingle = false;
      }
      continue;
    }
    if (inDouble || inRawDouble) {
      if (inDouble && escaped) {
        escaped = false;
        continue;
      }
      if (inDouble && ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == '"') {
        inDouble = false;
        inRawDouble = false;
      }
      continue;
    }
    // Raw string prefixes: r'…' / r"…"
    if (ch == 'r' && i + 1 < source.length) {
      final next = source[i + 1];
      if (next == "'") {
        inRawSingle = true;
        i++;
        continue;
      }
      if (next == '"') {
        inRawDouble = true;
        i++;
        continue;
      }
    }
    if (ch == "'") {
      inSingle = true;
      continue;
    }
    if (ch == '"') {
      inDouble = true;
      continue;
    }
    if (ch == '(') {
      depth++;
      continue;
    }
    if (ch == ')') {
      depth--;
      if (depth == 0) {
        return source.substring(openIndex + 1, i);
      }
    }
  }
  return null;
}

List<RegExpMatch> findForbiddenMembershipInterps(String logArgs) {
  return RegExp(_forbiddenMembershipInterp).allMatches(logArgs).toList();
}

void main() {
  test(
    'windows_oauth_session.dart log calls never interpolate raw membership id '
    '(FEAT-20261224-023)',
    () {
      final file = _resolveOauthSessionSource();
      final source = file.readAsStringSync();
      final callArgs = extractLogCallArguments(source);
      expect(
        callArgs,
        isNotEmpty,
        reason: 'expected at least one _log/print/debugPrint call',
      );

      final offenders = <String>[];
      for (final args in callArgs) {
        for (final hit in findForbiddenMembershipInterps(args)) {
          offenders.add(hit.group(0)!);
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'log/print/debugPrint must not interpolate bungieMembershipId or '
            'membershipId as a raw value (use hasMembership / membershipLen). '
            'Offenders: $offenders',
      );
    },
  );
}
