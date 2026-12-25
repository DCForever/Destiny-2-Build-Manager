import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// FEAT-20261224-023 follow-up 2: tighten membership-id log privacy guard.
///
/// Inside `_log` / `print` / `debugPrint` calls (multi-line included):
/// - any `bungieMembershipId` / `membershipId` ref except `.length` /
///   `.isNotEmpty` / `.isEmpty` is forbidden;
/// - whole `tokens` / `_tokens` / `this` object logging is forbidden;
/// - locals assigned from membership ids and then logged are forbidden;
/// - aliasing `_log` / `print` / `debugPrint` (assignment or tear-off pass)
///   is forbidden.
///
/// Ticket: FEAT-20261224-023

final _logCallStart = RegExp(r'(?:_log|debugPrint|print)\s*\(');
final _membershipId = RegExp(r'\b(bungieMembershipId|membershipId)\b');
final _allowedMembershipSuffix = RegExp(
  r'^\s*\.(?:length|isNotEmpty|isEmpty)\b',
);
final _localDecl = RegExp(
  r'(?:final|var|late|const)\s+(\w+)\s*=\s*([^;]+);',
);
final _logAliasAssign = RegExp(
  r'(?:final|var|late|const)\s+\w+\s*=\s*(_log|print|debugPrint)\b(?!\s*\()',
);
final _logTearOffArg = RegExp(
  r'[(,]\s*(_log|print|debugPrint)\s*[,)]',
);
final _wholeTokensObject = RegExp(
  r'(?:\$\{(_tokens|tokens|this)\}|\$(?:_tokens|tokens|this)\b|'
  r'\b(_tokens|tokens|this)\.toString\s*\()',
);

class MembershipLogGuardFindings {
  MembershipLogGuardFindings({
    this.forbiddenMembershipInLog = const [],
    this.wholeObjectInLog = const [],
    this.taintedLocalInLog = const [],
    this.logAliases = const [],
  });

  final List<String> forbiddenMembershipInLog;
  final List<String> wholeObjectInLog;
  final List<String> taintedLocalInLog;
  final List<String> logAliases;

  bool get isClean =>
      forbiddenMembershipInLog.isEmpty &&
      wholeObjectInLog.isEmpty &&
      taintedLocalInLog.isEmpty &&
      logAliases.isEmpty;

  List<String> get all {
    return [
      ...forbiddenMembershipInLog,
      ...wholeObjectInLog,
      ...taintedLocalInLog,
      ...logAliases,
    ];
  }
}

File _resolveOauthSessionSource() {
  final candidates = <File>[
    File('lib/auth/windows_oauth_session.dart'),
    File('apps/windows_host/lib/auth/windows_oauth_session.dart'),
    File('${Directory.current.path}/lib/auth/windows_oauth_session.dart'),
  ];
  for (final candidate in candidates) {
    if (candidate.existsSync()) return candidate;
  }
  fail(
    'windows_oauth_session.dart not found from cwd=${Directory.current.path}',
  );
}

/// Paren-balanced contents inside `(` at [openIndex] (excluding the parens).
String? balancedParenContents(String source, int openIndex) {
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
      if (depth == 0) return source.substring(openIndex + 1, i);
    }
  }
  return null;
}

List<String> extractLogCallArguments(String source) {
  final out = <String>[];
  for (final match in _logCallStart.allMatches(source)) {
    final openParen = match.end - 1;
    if (openParen < 0 || source[openParen] != '(') continue;
    final args = balancedParenContents(source, openParen);
    if (args != null) out.add(args);
  }
  return out;
}

bool _isAllowedMembershipAccess(String text, int idEnd) {
  return _allowedMembershipSuffix.hasMatch(text.substring(idEnd));
}

List<String> findForbiddenMembershipRefs(String text) {
  final out = <String>[];
  for (final match in _membershipId.allMatches(text)) {
    if (_isAllowedMembershipAccess(text, match.end)) continue;
    out.add(match.group(0)!);
  }
  return out;
}

Set<String> findMembershipTaintedLocals(String source) {
  final tainted = <String>{};
  for (final match in _localDecl.allMatches(source)) {
    final name = match.group(1)!;
    final rhs = match.group(2)!;
    if (findForbiddenMembershipRefs(rhs).isNotEmpty) {
      tainted.add(name);
    }
  }
  return tainted;
}

List<String> findTaintedLocalsUsedInLog(
  String logArgs,
  Set<String> tainted,
) {
  final out = <String>[];
  for (final name in tainted) {
    final use = RegExp(
      r'(?:\$\{' +
          name +
          r'\}|\$' +
          name +
          r'\b|\b' +
          name +
          r'\b)',
    );
    if (use.hasMatch(logArgs)) out.add(name);
  }
  return out;
}

List<String> findLogAliases(String source) {
  final out = <String>[];
  for (final match in _logAliasAssign.allMatches(source)) {
    out.add(match.group(0)!.trim());
  }
  for (final match in _logTearOffArg.allMatches(source)) {
    out.add(match.group(0)!.trim());
  }
  return out;
}

MembershipLogGuardFindings analyzeMembershipLogSafety(String source) {
  final membershipHits = <String>[];
  final wholeObjectHits = <String>[];
  final taintedHits = <String>[];
  final tainted = findMembershipTaintedLocals(source);

  for (final args in extractLogCallArguments(source)) {
    membershipHits.addAll(findForbiddenMembershipRefs(args));
    for (final match in _wholeTokensObject.allMatches(args)) {
      wholeObjectHits.add(match.group(0)!);
    }
    taintedHits.addAll(findTaintedLocalsUsedInLog(args, tainted));
  }

  return MembershipLogGuardFindings(
    forbiddenMembershipInLog: membershipHits,
    wholeObjectInLog: wholeObjectHits,
    taintedLocalInLog: taintedHits,
    logAliases: findLogAliases(source),
  );
}

void main() {
  group('negative fixtures must be flagged (FEAT-20261224-023 follow-up 2)', () {
    test('local alias then log', () {
      const sample = r'''
final id = tokens.bungieMembershipId;
_log('$id');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.taintedLocalInLog, contains('id'));
      expect(findings.isClean, isFalse);
    });

    test('string concatenation of membership id', () {
      const sample = r'''
_log('m=' + tokens.bungieMembershipId);
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.forbiddenMembershipInLog, isNotEmpty);
    });

    test('membershipId.toString() inside log', () {
      const sample = r'''
_log(tokens.bungieMembershipId.toString());
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.forbiddenMembershipInLog, contains('bungieMembershipId'));
    });

    test('membership id with ?? fallback inside log', () {
      const sample = r'''
_log('${tokens.bungieMembershipId ?? "none"}');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.forbiddenMembershipInLog, contains('bungieMembershipId'));
    });

    test('getter membershipId interpolated in log', () {
      const sample = r'''
_log('id=$membershipId');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.forbiddenMembershipInLog, contains('membershipId'));
    });

    test('whole tokens object short interp', () {
      const sample = r'''
_log('tok=$tokens');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.wholeObjectInLog, isNotEmpty);
    });

    test(r'whole tokens object ${tokens}', () {
      const sample = r'''
_log('${tokens}');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.wholeObjectInLog, contains(r'${tokens}'));
    });

    test('tokens.toString() inside log', () {
      const sample = r'''
_log(tokens.toString());
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.wholeObjectInLog, isNotEmpty);
    });

    test('log function alias assignment', () {
      const sample = r'''
final log = _log;
log('hi');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.logAliases, isNotEmpty);
    });

    test('print tear-off alias assignment', () {
      const sample = r'''
var p = print;
p('hi');
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.logAliases, isNotEmpty);
    });

    test('debugPrint tear-off passed as argument', () {
      const sample = r'''
void take(void Function(String) f) {}
take(debugPrint);
''';
      final findings = analyzeMembershipLogSafety(sample);
      expect(findings.logAliases, isNotEmpty);
    });
  });

  group('allowed fixtures must pass', () {
    test('membershipLen / hasMembership property access', () {
      const sample = r'''
_log(
  'hasMembership=${tokens.bungieMembershipId.isNotEmpty} '
  'membershipLen=${tokens.bungieMembershipId.length} '
  'empty=${tokens.bungieMembershipId.isEmpty}',
);
''';
      expect(analyzeMembershipLogSafety(sample).isClean, isTrue);
    });

    test('length assigned to local then logged is not membership taint', () {
      const sample = r'''
final len = tokens.bungieMembershipId.length;
_log('membershipLen=$len');
''';
      expect(analyzeMembershipLogSafety(sample).isClean, isTrue);
    });
  });

  test(
    'windows_oauth_session.dart passes tightened membership log guard '
    '(FEAT-20261224-023)',
    () {
      final source = _resolveOauthSessionSource().readAsStringSync();
      final findings = analyzeMembershipLogSafety(source);
      expect(
        findings.isClean,
        isTrue,
        reason: 'unexpected guard hits on real file: ${findings.all}',
      );
      expect(
        extractLogCallArguments(source),
        isNotEmpty,
        reason: 'expected at least one _log/print/debugPrint call',
      );
    },
  );
}
