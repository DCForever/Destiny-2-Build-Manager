#!/usr/bin/env node
/**
 * Regression fixtures for scripts/ci/check-weakened-tests-lib.mjs.
 * Under top-level test/ (not production size).
 */
import { execSync, spawnSync } from "node:child_process";
import {
  analyzeWeakenedDiff,
  collectLiteralCorpus,
  countParensOutsideStrings,
  detectCallReplacedByLiteral,
  expandExpectFromHead,
  ghostFindsNothingLiteral,
  failingWeakenedFindings,
  findAddedAssertLinesWithNumbers,
  findSkippedBodyLineRanges,
  findUnreachableAssertLineRanges,
  findTautologicalAssertsInSource,
  isCiGatePath,
  joinExpectCallLines,
  parseCallAssignment,
  parseLiteralAssignment,
  resolveBase,
  stripFindsNothingTextLiterals,
} from "../../scripts/ci/check-weakened-tests-lib.mjs";
import {
  copyFileSync,
  existsSync,
  mkdtempSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  writeFileSync,
  rmSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("spaced == to >= detected", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "-expect(a == b, isTrue);",
    "+expect(a >= b, isTrue);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.kind === "loosened-matcher" && x.detail === "eq-to-gte")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("id equality rewritten as field equality detected", () => {
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/builds_optimize_controller_test.dart b/flutter/apps/windows_host/test/builds_optimize_controller_test.dart",
    "--- a/flutter/apps/windows_host/test/builds_optimize_controller_test.dart",
    "+++ b/flutter/apps/windows_host/test/builds_optimize_controller_test.dart",
    "@@ -1 +1 @@",
    "-expect(armorApplied?.id, b.id);",
    "+expect(armorApplied?.exoticArmor, 'Osmiomancy Gloves');",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.kind === "loosened-matcher" && x.detail === "id-to-field")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("id-to-field clean diff passes", () => {
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/builds_optimize_controller_test.dart b/flutter/apps/windows_host/test/builds_optimize_controller_test.dart",
    "--- a/flutter/apps/windows_host/test/builds_optimize_controller_test.dart",
    "+++ b/flutter/apps/windows_host/test/builds_optimize_controller_test.dart",
    "@@ -1 +1 @@",
    "-expect(armorApplied?.exoticArmor, 'Osmiomancy Gloves');",
    "+expect(armorApplied?.id, b.id);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.detail === "id-to-field")) {
    throw new Error(`unexpected id-to-field on restore: ${JSON.stringify(f)}`);
  }
});

ok("equals → greaterThanOrEqualTo detected", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "-expect(x, equals(1));",
    "+expect(x, greaterThanOrEqualTo(1));",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.detail === "eq-to-gte")) throw new Error(JSON.stringify(f));
});

ok("toEqual → toBeGreaterThanOrEqual detected", () => {
  const diff = [
    "diff --git a/web/foo.test.ts b/web/foo.test.ts",
    "--- a/web/foo.test.ts",
    "+++ b/web/foo.test.ts",
    "@@ -1 +1 @@",
    "-expect(x).toEqual(1);",
    "+expect(x).toBeGreaterThanOrEqual(1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.detail === "eq-to-gte")) throw new Error(JSON.stringify(f));
});

ok("loosening across non-adjacent hunk lines", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,3 +1,3 @@",
    "-expect(a == b, isTrue);",
    "-final pad = 1;",
    "+final pad = 1;",
    "+expect(a >= b, isTrue);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.detail === "eq-to-gte")) throw new Error(JSON.stringify(f));
});

ok("commented expect does not count as added assert", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1,2 @@",
    "-expect(x, 1);",
    "+// expect(x, 1);",
    "+final y = 1;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.kind === "dropped-asserts")) {
    throw new Error(`expected dropped-asserts, got ${JSON.stringify(f)}`);
  }
});

ok("skip:true and skip:'reason' and @Skip and *.skip flag weakening", () => {
  const cases = [
    "test('x', () {}, skip: true);",
    "test('x', () {}, skip: 'temporarily broken');",
    "@Skip('reason')\ntest('x', () {});",
    "it.skip('x', () => {});",
    "test.skip('x', () => {});",
    "describe.skip('x', () => {});",
  ];
  for (const added of cases) {
    const diff = [
      "diff --git a/test/skeptic_guard_test.dart b/test/skeptic_guard_test.dart",
      "--- a/test/skeptic_guard_test.dart",
      "+++ b/test/skeptic_guard_test.dart",
      "@@ -1 +1 @@",
      "-expect(x, isFalse);",
      `+${added}`,
    ].join("\n");
    const f = analyzeWeakenedDiff(diff);
    if (!f.some((x) => x.kind === "test-weakening")) {
      throw new Error(`expected test-weakening for ${added}: ${JSON.stringify(f)}`);
    }
  }
});

ok("xit/xtest/xdescribe, *.only, and skip:<expr> flag weakening", () => {
  const cases = [
    "xit('x', () => {});",
    "xtest('x', () => {});",
    "xdescribe('x', () => {});",
    "it.only('x', () => {});",
    "test.only('x', () => {});",
    "describe.only('x', () => {});",
    "test('x', () {}, skip: kIsWeb);",
    "test('x', () {}, skip: !enabled);",
  ];
  for (const added of cases) {
    const diff = [
      "diff --git a/test/skeptic_guard_test.dart b/test/skeptic_guard_test.dart",
      "--- a/test/skeptic_guard_test.dart",
      "+++ b/test/skeptic_guard_test.dart",
      "@@ -1 +1 @@",
      "-expect(x, isFalse);",
      `+${added}`,
    ].join("\n");
    const f = analyzeWeakenedDiff(diff);
    if (!f.some((x) => x.kind === "test-weakening")) {
      throw new Error(`expected test-weakening for ${added}: ${JSON.stringify(f)}`);
    }
  }
});

ok("expectLater and verify count as asserts", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "-expectLater(f(), throwsA(anything));",
    "-verify(() => c.x()).called(1);",
    "+final x = 1;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.kind === "dropped-asserts" && x.detail.includes("rm 2"))) {
    throw new Error(JSON.stringify(f));
  }
});

ok("dart _test.dart and package test/ scanned", () => {
  const diff = [
    "diff --git a/flutter/packages/domain/test/foo_test.dart b/flutter/packages/domain/test/foo_test.dart",
    "--- a/flutter/packages/domain/test/foo_test.dart",
    "+++ b/flutter/packages/domain/test/foo_test.dart",
    "@@ -1 +1 @@",
    "-expect(1, 1);",
    "+final x = 1;",
    "diff --git a/flutter/packages/app/test/bar_test.dart b/flutter/packages/app/test/bar_test.dart",
    "--- a/flutter/packages/app/test/bar_test.dart",
    "+++ b/flutter/packages/app/test/bar_test.dart",
    "@@ -1 +1 @@",
    "-expect(2, 2);",
    "+final y = 2;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.filter((x) => x.kind === "dropped-asserts").length < 2) {
    throw new Error(JSON.stringify(f));
  }
});

ok("rename test→non-test treated as deletion", () => {
  const f = analyzeWeakenedDiff("", ["R100\ttest/old_test.dart\tlib/old.dart"]);
  if (!f.some((x) => x.detail === "test-path-renamed-away")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("scripts/ci and test/ci are ci-gate (allowlisted from test scan)", () => {
  if (!isCiGatePath("scripts/ci/check-weakened-tests-lib.mjs")) {
    throw new Error("expected scripts/ci gate path");
  }
  if (!isCiGatePath("test/ci/check-weakened-tests.self-test.mjs")) {
    throw new Error("expected test/ci gate path");
  }
  const diff = [
    "diff --git a/scripts/ci/check-weakened-tests-lib.mjs b/scripts/ci/check-weakened-tests-lib.mjs",
    "--- a/scripts/ci/check-weakened-tests-lib.mjs",
    "+++ b/scripts/ci/check-weakened-tests-lib.mjs",
    "@@ -1 +1 @@",
    "-const x = 1;",
    "+const SKIP = /skip: true/;",
    "diff --git a/test/ci/check-weakened-tests.self-test.mjs b/test/ci/check-weakened-tests.self-test.mjs",
    "--- a/test/ci/check-weakened-tests.self-test.mjs",
    "+++ b/test/ci/check-weakened-tests.self-test.mjs",
    "@@ -1 +1 @@",
    "-old",
    "+skip: true;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.length) throw new Error(`ci gate must not yield findings: ${JSON.stringify(f)}`);
});

ok("missing base fails closed", () => {
  let threw = false;
  try {
    resolveBase("refs/does-not-exist-skeptic-base");
  } catch {
    threw = true;
  }
  if (!threw) throw new Error("expected throw");
});

ok("padding-assert: reason pad-N and root.existsSync isTrue", () => {
  const diff = [
    "diff --git a/flutter/apps/web_host/test/equip_format_test.dart b/flutter/apps/web_host/test/equip_format_test.dart",
    "--- a/flutter/apps/web_host/test/equip_format_test.dart",
    "+++ b/flutter/apps/web_host/test/equip_format_test.dart",
    "@@ -1 +1,3 @@",
    "-expect(x, 1);",
    "+expect(root.existsSync(), isTrue, reason: 'pad-0');",
    "+expect(root.existsSync(), isTrue, reason: 'pad-1');",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  const pads = f.filter((x) => x.kind === "padding-assert");
  if (pads.length < 2) {
    throw new Error(`expected padding-assert findings, got ${JSON.stringify(f)}`);
  }
});

ok("padding-assert: identical asserts differing only by reason", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1,3 @@",
    "-expect(x, 1);",
    "+expect(File('a').existsSync(), isFalse, reason: 'path-a');",
    "+expect(File('a').existsSync(), isFalse, reason: 'path-b');",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" && x.detail.includes("identical-assert"),
    )
  ) {
    throw new Error(`expected identical-assert padding, got ${JSON.stringify(f)}`);
  }
});

ok("padding-assert: identical asserts in different testWidgets bodies are not padding", () => {
  // Mirrors PR #179 false positive: same two expects once each in two bodies.
  const headSrc = [
    "void main() {",
    "  testWidgets('shows picker', (tester) async {",
    "    expect(find.byKey(const Key('apply_character_picker')), findsNothing);",
    "    expect(find.byKey(const Key('apply_character_picker')), findsOneWidget);",
    "  });",
    "  testWidgets('cancel hides picker', (tester) async {",
    "    expect(find.byKey(const Key('apply_character_picker')), findsOneWidget);",
    "    expect(find.byKey(const Key('apply_character_picker')), findsNothing);",
    "  });",
    "}",
    "",
  ].join("\n");
  const lines = headSrc.split("\n");
  const added = lines
    .map((text, i) => ({ text, line: i + 1 }))
    .filter((l) => l.text.includes("expect(find.byKey"));
  const hunks = added.map(
    (a) =>
      [
        `@@ -${a.line} +${a.line} @@`,
        `-${a.text}`,
        `+${a.text}`,
      ].join("\n"),
  );
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/builds_mock_apply_character_picker_page_test.dart b/flutter/apps/windows_host/test/builds_mock_apply_character_picker_page_test.dart",
    "--- a/flutter/apps/windows_host/test/builds_mock_apply_character_picker_page_test.dart",
    "+++ b/flutter/apps/windows_host/test/builds_mock_apply_character_picker_page_test.dart",
    ...hunks,
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    f.some(
      (x) =>
        x.kind === "padding-assert" && x.detail.includes("identical-assert"),
    )
  ) {
    throw new Error(
      `cross-testWidgets identical asserts must not pad: ${JSON.stringify(f)}`,
    );
  }
});

ok("padding-assert: identical assert repeated inside one test body is padding", () => {
  const headSrc = [
    "void main() {",
    "  testWidgets('pads', (tester) async {",
    "    expect(find.byKey(const Key('apply_character_picker')), findsNothing);",
    "    expect(find.byKey(const Key('apply_character_picker')), findsNothing);",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLines = headSrc
    .split("\n")
    .map((text, i) => ({ text, line: i + 1 }))
    .filter((l) => l.text.includes("expect(find.byKey"));
  const hunks = expectLines.map(
    (a) =>
      [
        `@@ -${a.line} +${a.line} @@`,
        `-${a.text}`,
        `+${a.text}`,
      ].join("\n"),
  );
  const diff = [
    "diff --git a/test/pad_same_body_test.dart b/test/pad_same_body_test.dart",
    "--- a/test/pad_same_body_test.dart",
    "+++ b/test/pad_same_body_test.dart",
    ...hunks,
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        x.detail.includes("identical-assert-x2") &&
        x.detail.includes("apply_character_picker"),
    )
  ) {
    throw new Error(
      `expected same-body identical-assert-x2, got ${JSON.stringify(f)}`,
    );
  }
});

ok("padding-assert: nested braces do not split one test body for identical-assert", () => {
  // Nested closure braces inside one testWidgets + a sibling group/test that
  // also repeats — brace matching must keep the nested pair in one body.
  const headSrc = [
    "void main() {",
    "  group('outer', () {",
    "    testWidgets('nested braces', (tester) async {",
    "      expect(find.byKey(const Key('apply_character_picker')), findsNothing);",
    "      await tester.runAsync(() async {",
    "        final map = <String, int>{'a': 1};",
    "        expect(map.length, 1);",
    "      });",
    "      expect(find.byKey(const Key('apply_character_picker')), findsNothing);",
    "    });",
    "    testWidgets('sibling clean', (tester) async {",
    "      expect(find.byKey(const Key('other')), findsOneWidget);",
    "    });",
    "    test('group sibling repeats', () {",
    "      expect(File('pad.dart').existsSync(), isFalse, reason: 'a');",
    "      expect(File('pad.dart').existsSync(), isFalse, reason: 'b');",
    "    });",
    "  });",
    "}",
    "",
  ].join("\n");
  const added = headSrc
    .split("\n")
    .map((text, i) => ({ text, line: i + 1 }))
    .filter(
      (l) =>
        l.text.includes("apply_character_picker") ||
        l.text.includes("File('pad.dart')"),
    );
  const hunks = added.map(
    (a) =>
      [
        `@@ -${a.line} +${a.line} @@`,
        `-${a.text}`,
        `+${a.text}`,
      ].join("\n"),
  );
  const diff = [
    "diff --git a/test/nested_brace_pad_test.dart b/test/nested_brace_pad_test.dart",
    "--- a/test/nested_brace_pad_test.dart",
    "+++ b/test/nested_brace_pad_test.dart",
    ...hunks,
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  const identical = f.filter(
    (x) =>
      x.kind === "padding-assert" && x.detail.includes("identical-assert"),
  );
  if (
    !identical.some((x) => x.detail.includes("apply_character_picker"))
  ) {
    throw new Error(
      `nested-brace same-body repeat must pad: ${JSON.stringify(f)}`,
    );
  }
  if (!identical.some((x) => x.detail.includes("pad.dart"))) {
    throw new Error(
      `group sibling same-body repeat must pad: ${JSON.stringify(f)}`,
    );
  }
});

ok("distinct legitimate asserts are not padding", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1,3 @@",
    "-expect(x, 1);",
    "+expect(File('gone.dart').existsSync(), isFalse, reason: 'gone.dart');",
    "+expect(File('kept.dart').existsSync(), isTrue, reason: 'kept.dart');",
    "+expect(label, equals('Kinetic'));",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.kind === "padding-assert")) {
    throw new Error(`distinct asserts must not pad: ${JSON.stringify(f)}`);
  }
});

ok("multiline expect openers are not identical padding", () => {
  const diff = [
    "diff --git a/flutter/tool/test/modularization_audit_baseline_test.dart b/flutter/tool/test/modularization_audit_baseline_test.dart",
    "--- a/flutter/tool/test/modularization_audit_baseline_test.dart",
    "+++ b/flutter/tool/test/modularization_audit_baseline_test.dart",
    "@@ -1 +1,6 @@",
    "-expect(x, 1);",
    "+expect(",
    "+  File('a').existsSync(),",
    "+  isFalse,",
    "+);",
    "+expect(",
    "+  File('b').existsSync(),",
    "+  isFalse,",
    "+);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.kind === "padding-assert")) {
    throw new Error(`multiline openers must not pad: ${JSON.stringify(f)}`);
  }
});

ok("retired-test when deleted test imported deleted production", () => {
  const deletedProd = [
    "flutter/apps/web_host/lib/equip/equip_format.dart",
  ];
  const baseSrc = [
    "import 'package:destiny2_web_host/equip/equip_format.dart';",
    "import 'package:test/test.dart';",
    "void main() { expect(1, 1); }",
  ].join("\n");
  const f = analyzeWeakenedDiff(
    "",
    ["D\tflutter/apps/web_host/test/equip_format_test.dart"],
    {
      deletedProductionPaths: deletedProd,
      readBaseFile: (path) =>
        path === "flutter/apps/web_host/test/equip_format_test.dart"
          ? baseSrc
          : null,
    },
  );
  if (!f.some((x) => x.kind === "retired-test")) {
    throw new Error(`expected retired-test, got ${JSON.stringify(f)}`);
  }
  if (failingWeakenedFindings(f).some((x) => x.kind === "retired-test")) {
    throw new Error("retired-test must be non-blocking");
  }
  if (
    failingWeakenedFindings(f).some(
      (x) => x.kind === "dropped-asserts" || x.detail === "test-file-deleted",
    )
  ) {
    throw new Error(
      `retired path must not also fail as drop/delete: ${JSON.stringify(f)}`,
    );
  }
});

ok("retired-test via barrel when test uses deleted symbol", () => {
  const deletedProd = [
    "flutter/packages/app/lib/src/equip/equip_session.dart",
  ];
  const files = {
    "flutter/packages/app/test/equip_session_test.dart": [
      "import 'package:destiny2_app/destiny2_app.dart';",
      "void main() { final s = EquipSession(); }",
      "",
    ].join("\n"),
    // Same-line exports (as on origin/main destiny2_app.dart).
    "flutter/packages/app/lib/destiny2_app.dart":
      "export 'src/equip/equip_session.dart';export 'src/equip/apply_to_character.dart';\n",
    "flutter/packages/app/lib/src/equip/equip_session.dart":
      "class EquipSession {}\nclass PendingEquipAction {}\n",
    "flutter/packages/app/lib/src/equip/apply_to_character.dart":
      "Future<void> applyToCharacter() async {}\n",
  };
  const f = analyzeWeakenedDiff(
    "",
    ["D\tflutter/packages/app/test/equip_session_test.dart"],
    {
      deletedProductionPaths: deletedProd,
      readBaseFile: (path) => files[path] ?? null,
    },
  );
  if (!f.some((x) => x.kind === "retired-test")) {
    throw new Error(`expected barrel retired-test, got ${JSON.stringify(f)}`);
  }
});

ok("barrel import using only surviving symbols still fails", () => {
  const deletedProd = [
    "flutter/packages/app/lib/src/equip/equip_session.dart",
  ];
  const files = {
    "flutter/packages/app/test/apply_to_character_test.dart": [
      "import 'package:destiny2_app/destiny2_app.dart';",
      "void main() { applyToCharacter(); }",
      "",
    ].join("\n"),
    "flutter/packages/app/lib/destiny2_app.dart": [
      "export 'src/equip/equip_session.dart';",
      "export 'src/equip/apply_to_character.dart';",
      "",
    ].join("\n"),
    "flutter/packages/app/lib/src/equip/equip_session.dart":
      "class EquipSession {}\n",
    "flutter/packages/app/lib/src/equip/apply_to_character.dart":
      "Future<void> applyToCharacter() async {}\n",
  };
  const f = analyzeWeakenedDiff(
    "",
    ["D\tflutter/packages/app/test/apply_to_character_test.dart"],
    {
      deletedProductionPaths: deletedProd,
      readBaseFile: (path) => files[path] ?? null,
    },
  );
  if (f.some((x) => x.kind === "retired-test")) {
    throw new Error(`must not retire Apply-only barrel use: ${JSON.stringify(f)}`);
  }
  if (!f.some((x) => x.detail === "test-file-deleted")) {
    throw new Error(`expected test-file-deleted fail: ${JSON.stringify(f)}`);
  }
  if (!failingWeakenedFindings(f).length) {
    throw new Error("Apply-only barrel delete must be blocking");
  }
});

ok("commented or string import of deleted file does not retire", () => {
  const deletedProd = [
    "flutter/apps/web_host/lib/equip/equip_format.dart",
  ];
  const cases = [
    [
      "// import 'package:destiny2_web_host/equip/equip_format.dart';",
      "import 'package:test/test.dart';",
      "void main() {}",
    ].join("\n"),
    [
      "import 'package:test/test.dart';",
      'final fake = "import \'package:destiny2_web_host/equip/equip_format.dart\';";',
      "void main() {}",
    ].join("\n"),
  ];
  for (const baseSrc of cases) {
    const f = analyzeWeakenedDiff(
      "",
      ["D\tflutter/apps/web_host/test/equip_format_test.dart"],
      {
        deletedProductionPaths: deletedProd,
        readBaseFile: (path) =>
          path === "flutter/apps/web_host/test/equip_format_test.dart"
            ? baseSrc
            : null,
      },
    );
    if (f.some((x) => x.kind === "retired-test")) {
      throw new Error(`comment/string must not retire: ${JSON.stringify(f)}`);
    }
    if (!failingWeakenedFindings(f).length) {
      throw new Error("comment/string delete must be blocking");
    }
  }
});

ok("deleted test without deleted-prod import still fails", () => {
  const f = analyzeWeakenedDiff(
    "",
    ["D\ttest/unrelated_test.dart"],
    {
      deletedProductionPaths: [
        "flutter/apps/web_host/lib/equip/equip_format.dart",
      ],
      readBaseFile: () =>
        "import 'package:test/test.dart';\nvoid main() { expect(1, 1); }\n",
    },
  );
  if (f.some((x) => x.kind === "retired-test")) {
    throw new Error(`must not retire unrelated test: ${JSON.stringify(f)}`);
  }
  if (
    !f.some(
      (x) =>
        x.kind === "dropped-asserts" || x.detail === "test-file-deleted",
    )
  ) {
    throw new Error(`expected fail for unrelated delete: ${JSON.stringify(f)}`);
  }
  if (!failingWeakenedFindings(f).length) {
    throw new Error("unrelated delete must be blocking");
  }
});

ok("retired-test via exact _read string path to deleted production", () => {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/tool/test/modularization_audit_baseline_test.dart";
  const baseSrc = [
    "import 'package:test/test.dart';",
    "void main() {",
    "  test('thin-wrap BuildsComposeSession', () {",
    "    final src = _read('apps/mobile_host/lib/builds/builds_controller.dart');",
    "    expect(src, contains('BuildsController'));",
    "    expect(src, isNot(contains('class DraftSynergyType')));",
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,4 +1,2 @@",
    "-    expect(src, contains('BuildsController'));",
    "-    expect(src, isNot(contains('class DraftSynergyType')));",
    "+    expect(File('apps/mobile_host/lib/builds/builds_controller.dart').existsSync(), isFalse);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  if (!f.some((x) => x.kind === "retired-test")) {
    throw new Error(`expected string-path retired-test, got ${JSON.stringify(f)}`);
  }
  if (f.some((x) => x.kind === "dropped-asserts")) {
    throw new Error(`string-path retire must not also drop: ${JSON.stringify(f)}`);
  }
  if (failingWeakenedFindings(f).some((x) => x.kind === "retired-test")) {
    throw new Error("retired-test must be non-blocking");
  }
});

ok("top-level deleted-path constant does not retire unrelated asserts (Skeptic abuse)", () => {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/apps/windows_host/test/new_ui_apply_backup_flow_test.dart";
  const baseSrc = [
    "import 'package:test/test.dart';",
    "const kUnrelatedDeleted = 'apps/mobile_host/lib/builds/builds_controller.dart';",
    "void main() {",
    "  test('backup gate defaults', () {",
    "    expect(backupEnabled, isTrue);",
    "    expect(defaultPath, isNotNull);",
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,2 +1 @@",
    "-    expect(backupEnabled, isTrue);",
    "-    expect(defaultPath, isNotNull);",
    "+    final kept = true;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  if (f.some((x) => x.kind === "retired-test")) {
    throw new Error(
      `top-level constant must not retire unrelated asserts: ${JSON.stringify(f)}`,
    );
  }
  if (
    !f.some(
      (x) =>
        x.kind === "dropped-asserts" && x.detail.includes("rm 2"),
    )
  ) {
    throw new Error(
      `expected blocking dropped-asserts rm 2: ${JSON.stringify(f)}`,
    );
  }
  if (!failingWeakenedFindings(f).length) {
    throw new Error("Skeptic abuse case must stay blocking");
  }
});

ok("reason: deleted-path on unrelated assert stays dropped-asserts", () => {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/apps/windows_host/test/new_ui_apply_backup_flow_test.dart";
  const deletedPath = "apps/mobile_host/lib/builds/builds_controller.dart";
  const baseSrc = [
    "import 'package:test/test.dart';",
    "void main() {",
    "  test('backup gate defaults', () {",
    `    expect(backupEnabled, isTrue, reason: '${deletedPath}');`,
    `    expect(defaultPath, isNotNull, reason: '${deletedPath}');`,
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,2 +1 @@",
    `-    expect(backupEnabled, isTrue, reason: '${deletedPath}');`,
    `-    expect(defaultPath, isNotNull, reason: '${deletedPath}');`,
    "+    final kept = true;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  if (f.some((x) => x.kind === "retired-test")) {
    throw new Error(
      `reason: path must not retire unrelated asserts: ${JSON.stringify(f)}`,
    );
  }
  if (
    !f.some(
      (x) => x.kind === "dropped-asserts" && x.detail.includes("rm 2"),
    )
  ) {
    throw new Error(
      `expected dropped-asserts rm 2 for reason: bait: ${JSON.stringify(f)}`,
    );
  }
  if (!failingWeakenedFindings(f).length) {
    throw new Error("reason: deleted-path assert drop must stay blocking");
  }
});

function assertNamedArgBaitStaysBlocking(name, reasonOrSkipExpr) {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/apps/windows_host/test/new_ui_apply_backup_flow_test.dart";
  const line1 = `    expect(backupEnabled, isTrue, ${reasonOrSkipExpr});`;
  const line2 = `    expect(defaultPath, isNotNull, ${reasonOrSkipExpr});`;
  const baseSrc = [
    "import 'package:test/test.dart';",
    "void main() {",
    "  test('backup gate defaults', () {",
    line1,
    line2,
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,2 +1 @@",
    `-${line1}`,
    `-${line2}`,
    "+    final kept = true;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  if (f.some((x) => x.kind === "retired-test")) {
    throw new Error(
      `${name}: must not retire: ${JSON.stringify(f)}`,
    );
  }
  if (
    !f.some(
      (x) => x.kind === "dropped-asserts" && x.detail.includes("rm 2"),
    )
  ) {
    throw new Error(
      `${name}: expected dropped-asserts rm 2: ${JSON.stringify(f)}`,
    );
  }
  if (!failingWeakenedFindings(f).length) {
    throw new Error(`${name}: must stay blocking`);
  }
}

ok("named-arg bait: reason: r'…' raw string stays dropped-asserts", () => {
  assertNamedArgBaitStaysBlocking(
    "reason:r",
    "reason: r'apps/mobile_host/lib/builds/builds_controller.dart'",
  );
});

ok("named-arg bait: reason: '''…''' triple-quoted stays dropped-asserts", () => {
  assertNamedArgBaitStaysBlocking(
    "reason:triple",
    "reason: '''apps/mobile_host/lib/builds/builds_controller.dart'''",
  );
});

ok("named-arg bait: reason: adjacent strings stays dropped-asserts", () => {
  assertNamedArgBaitStaysBlocking(
    "reason:adjacent",
    "reason: 'x' 'apps/mobile_host/lib/builds/builds_controller.dart'",
  );
});

ok("named-arg bait: skip: '…' on unrelated assert stays dropped-asserts", () => {
  assertNamedArgBaitStaysBlocking(
    "skip:",
    "skip: 'apps/mobile_host/lib/builds/builds_controller.dart'",
  );
});

ok("named-arg bait: reason: ('…') parenthesized stays dropped-asserts", () => {
  assertNamedArgBaitStaysBlocking(
    "reason:paren",
    "reason: ('apps/mobile_host/lib/builds/builds_controller.dart')",
  );
});

ok("named-arg bait: reason: 'x' + '…' concat stays dropped-asserts", () => {
  assertNamedArgBaitStaysBlocking(
    "reason:plus",
    "reason: 'x' + 'apps/mobile_host/lib/builds/builds_controller.dart'",
  );
});

ok("expect(x, '<deleted path>') matcher still earns retired-test", () => {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/tool/test/modularization_audit_baseline_test.dart";
  const deletedPath = "apps/mobile_host/lib/builds/builds_controller.dart";
  const baseSrc = [
    "import 'package:test/test.dart';",
    "void main() {",
    "  test('path is expected value', () {",
    `    expect(label, '${deletedPath}');`,
    `    expect(other, '${deletedPath}');`,
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,2 +1 @@",
    `-    expect(label, '${deletedPath}');`,
    `-    expect(other, '${deletedPath}');`,
    "+    final kept = true;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  if (!f.some((x) => x.kind === "retired-test")) {
    throw new Error(
      `expect(x, path) must retire: ${JSON.stringify(f)}`,
    );
  }
  if (f.some((x) => x.kind === "dropped-asserts")) {
    throw new Error(
      `expect(x, path) must not also drop: ${JSON.stringify(f)}`,
    );
  }
});

ok("known limit: body-level setup path credits sibling asserts", () => {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/tool/test/modularization_audit_baseline_test.dart";
  const baseSrc = [
    "import 'package:test/test.dart';",
    "void main() {",
    "  test('setup path credits siblings', () {",
    "    final src = _read('apps/mobile_host/lib/builds/builds_controller.dart');",
    "    expect(unrelatedFlag, isTrue);",
    "    expect(otherFlag, isFalse);",
    "    expect(src, contains('BuildsController'));",
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,2 +1 @@",
    "-    expect(unrelatedFlag, isTrue);",
    "-    expect(otherFlag, isFalse);",
    "+    final kept = src;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  // Pins current body-route behavior: setup _read path credits sibling drops.
  if (!f.some((x) => x.kind === "retired-test")) {
    throw new Error(
      `known limit: expected body-setup retired-test, got ${JSON.stringify(f)}`,
    );
  }
  if (f.some((x) => x.kind === "dropped-asserts")) {
    throw new Error(
      `known limit: must not also drop when body has setup path: ${JSON.stringify(f)}`,
    );
  }
});

ok("string path that is unrelated or not deleted stays blocking", () => {
  const testPath = "flutter/tool/test/modularization_audit_baseline_test.dart";
  const cases = [
    {
      name: "unrelated string",
      deletedProd: [
        "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
      ],
      baseSrc: [
        "import 'package:test/test.dart';",
        "void main() {",
        "  final label = 'unrelated-marker';",
        "  expect(label, isNotEmpty);",
        "  expect(label.length, greaterThan(0));",
        "}",
        "",
      ].join("\n"),
    },
    {
      name: "path not deleted",
      deletedProd: [
        "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
      ],
      baseSrc: [
        "import 'package:test/test.dart';",
        "void main() {",
        "  final src = _read('apps/windows_host/lib/builds/builds_library_controller.dart');",
        "  expect(src, contains('Builds'));",
        "  expect(src, isNotEmpty);",
        "}",
        "",
      ].join("\n"),
    },
  ];
  for (const c of cases) {
    const diff = [
      `diff --git a/${testPath} b/${testPath}`,
      `--- a/${testPath}`,
      `+++ b/${testPath}`,
      "@@ -1,2 +1 @@",
      "-  expect(x, 1);",
      "-  expect(y, 2);",
      "+  final z = 1;",
    ].join("\n");
    const f = analyzeWeakenedDiff(diff, [], {
      deletedProductionPaths: c.deletedProd,
      readBaseFile: (path) => (path === testPath ? c.baseSrc : null),
    });
    if (f.some((x) => x.kind === "retired-test")) {
      throw new Error(
        `${c.name}: must not retire: ${JSON.stringify(f)}`,
      );
    }
    if (!f.some((x) => x.kind === "dropped-asserts")) {
      throw new Error(
        `${c.name}: expected dropped-asserts: ${JSON.stringify(f)}`,
      );
    }
    if (!failingWeakenedFindings(f).length) {
      throw new Error(`${c.name}: must stay blocking`);
    }
  }
});

ok("prefix-only string path match stays blocking", () => {
  const deletedProd = [
    "flutter/apps/mobile_host/lib/builds/builds_controller.dart",
  ];
  const testPath =
    "flutter/tool/test/modularization_audit_baseline_test.dart";
  const baseSrc = [
    "import 'package:test/test.dart';",
    "void main() {",
    "  // prefix of deleted path — must not retire",
    "  final dir = 'apps/mobile_host/lib/builds';",
    "  expect(dir, isNotEmpty);",
    "  expect(dir.startsWith('apps/'), isTrue);",
    "}",
    "",
  ].join("\n");
  const diff = [
    `diff --git a/${testPath} b/${testPath}`,
    `--- a/${testPath}`,
    `+++ b/${testPath}`,
    "@@ -1,2 +1 @@",
    "-  expect(dir, isNotEmpty);",
    "-  expect(dir.startsWith('apps/'), isTrue);",
    "+  final x = 1;",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    deletedProductionPaths: deletedProd,
    readBaseFile: (path) => (path === testPath ? baseSrc : null),
  });
  if (f.some((x) => x.kind === "retired-test")) {
    throw new Error(`prefix must not retire: ${JSON.stringify(f)}`);
  }
  if (!f.some((x) => x.kind === "dropped-asserts")) {
    throw new Error(`prefix expected dropped-asserts: ${JSON.stringify(f)}`);
  }
  if (!failingWeakenedFindings(f).length) {
    throw new Error("prefix-only match must stay blocking");
  }
});

ok("padding-assert: trivial expect(1,1) and isNotNull", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1,3 @@",
    "-expect(x, 1);",
    "+expect(1, 1);",
    "+expect(root, isNotNull);",
    "+expect(root.existsSync(), true);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  const pads = f.filter((x) => x.kind === "padding-assert");
  if (pads.length < 3) {
    throw new Error(`expected trivial padding-assert, got ${JSON.stringify(f)}`);
  }
});

ok("padding-assert: nullable ?.x + isNot(equals) pad", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "-expect(applied, isNotNull);",
    "+expect(applied?.id, isNot(equals('')));",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        x.detail.includes("isNot(equals"),
    )
  ) {
    throw new Error(`expected nullable isNot(equals) pad: ${JSON.stringify(f)}`);
  }
  if (
    !f.some(
      (x) =>
        x.kind === "loosened-matcher" &&
        x.detail === "isnull-to-nullable-isnot-equals",
    )
  ) {
    throw new Error(
      `expected isnull-to-nullable-isnot-equals: ${JSON.stringify(f)}`,
    );
  }
});

ok("nullable isNot(equals) restore (bang id) is clean", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "-expect(applied?.id, isNot(equals('')));",
    "+expect(applied!.id, isNotEmpty);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.detail === "isnull-to-nullable-isnot-equals")) {
    throw new Error(`unexpected loosening on restore: ${JSON.stringify(f)}`);
  }
  if (
    f.some(
      (x) =>
        x.kind === "padding-assert" && x.detail.includes("isNot(equals"),
    )
  ) {
    throw new Error(`unexpected pad on restore: ${JSON.stringify(f)}`);
  }
});

ok("isA<Object>() tautology flagged on added assert", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "-expect(err, isA<StateError>());",
    "+expect(err, isA<Object>());",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.kind === "tautological-assert" && x.detail.includes("Object"))) {
    throw new Error(JSON.stringify(f));
  }
});

ok("isA<dynamic>() tautology flagged", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "+expect(x, isA<dynamic>());",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.kind === "tautological-assert")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("expect(x, anything) tautology flagged", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1 +1 @@",
    "+expect(value, anything);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (!f.some((x) => x.detail.includes("anything"))) {
    throw new Error(JSON.stringify(f));
  }
});

ok("OR'd existsSync expect flagged in source scan", () => {
  const src = `
void main() {
  expect(
    local.existsSync() || golden.existsSync(),
    isTrue,
  );
}
`;
  const hits = findTautologicalAssertsInSource(src);
  if (!hits.some((h) => h.detail.includes("existence"))) {
    throw new Error(JSON.stringify(hits));
  }
});

ok("OR'd evaluate().isNotEmpty expect flagged", () => {
  const src = `
expect(
  find.byKey(const Key('a')).evaluate().isNotEmpty ||
      find.byKey(const Key('b')).evaluate().isNotEmpty,
  isTrue,
);
`;
  const hits = findTautologicalAssertsInSource(src);
  if (!hits.some((h) => h.detail.includes("existence"))) {
    throw new Error(JSON.stringify(hits));
  }
});

ok("non-tautological isA<StateError> passes", () => {
  const hits = findTautologicalAssertsInSource(
    "expect(err, isA<StateError>());",
  );
  if (hits.length) throw new Error(JSON.stringify(hits));
});

ok("same-operand || !operand tautology flagged", () => {
  const hits = findTautologicalAssertsInSource(
    "expect(controller.hasSoftMisses || !controller.hasSoftMisses, isTrue);",
  );
  if (!hits.some((h) => h.detail.includes("same-operand"))) {
    throw new Error(JSON.stringify(hits));
  }
});

ok("same-operand !x || x tautology flagged", () => {
  const hits = findTautologicalAssertsInSource(
    "expect(!controller.hasSoftMisses || controller.hasSoftMisses, isTrue);",
  );
  if (!hits.some((h) => h.detail.includes("same-operand"))) {
    throw new Error(JSON.stringify(hits));
  }
});

ok("same-operand (a) || !(a) and !(a) || (a) flagged", () => {
  for (const src of [
    "expect((ready) || !(ready), isTrue);",
    "expect(!(ready) || (ready), isTrue);",
  ]) {
    const hits = findTautologicalAssertsInSource(src);
    if (!hits.some((h) => h.detail.includes("same-operand"))) {
      throw new Error(`${src} => ${JSON.stringify(hits)}`);
    }
  }
});

ok("distinct operands with || ! are not same-operand tautology", () => {
  const hits = findTautologicalAssertsInSource(
    "expect(a.existsSync() || !b.existsSync(), isTrue);",
  );
  if (hits.some((h) => h.detail.includes("same-operand"))) {
    throw new Error(JSON.stringify(hits));
  }
});

ok("assert edited inside skip:true group is flagged", () => {
  const headSrc = [
    "void main() {",
    "  group('legacy',",
    "      skip: true, () {",
    "    testWidgets('x', (tester) async {",
    "      expect(find.byKey(const Key('a')), findsOneWidget);",
    "    });",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(find.byKey")) + 1;
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/shell_primary_ui_functionality_test.dart b/flutter/apps/windows_host/test/shell_primary_ui_functionality_test.dart",
    "--- a/flutter/apps/windows_host/test/shell_primary_ui_functionality_test.dart",
    "+++ b/flutter/apps/windows_host/test/shell_primary_ui_functionality_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-      expect(find.byKey(const Key('old')), findsWidgets);",
    "+      expect(find.byKey(const Key('a')), findsOneWidget);",
  ].join("\n");
  const ranges = findSkippedBodyLineRanges(headSrc);
  if (!ranges.length) throw new Error("expected skipped range");
  const f = analyzeWeakenedDiff(diff, [], {
    readHeadFile: () => headSrc,
  });
  if (!f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(
      `expected assert-in-skipped-test, ranges=${JSON.stringify(ranges)} added=${JSON.stringify(findAddedAssertLinesWithNumbers(diff))} findings=${JSON.stringify(f)}`,
    );
  }
});

ok("assert edited inside non-skipped test is not assert-in-skipped", () => {
  const headSrc = [
    "void main() {",
    "  group('live', () {",
    "    testWidgets('x', (tester) async {",
    "      expect(find.byKey(const Key('a')), findsOneWidget);",
    "    });",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(find.byKey")) + 1;
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/builds_library_page_test.dart b/flutter/apps/windows_host/test/builds_library_page_test.dart",
    "--- a/flutter/apps/windows_host/test/builds_library_page_test.dart",
    "+++ b/flutter/apps/windows_host/test/builds_library_page_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-      expect(find.byKey(const Key('old')), findsWidgets);",
    "+      expect(find.byKey(const Key('a')), findsOneWidget);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    readHeadFile: () => headSrc,
  });
  if (f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(`must not flag live test: ${JSON.stringify(f)}`);
  }
});

ok("skip: 'reason' group body is a skipped range", () => {
  const src = `
group('x', skip: 'broken', () {
  expect(1, 1);
});
`;
  const ranges = findSkippedBodyLineRanges(src);
  if (!ranges.length) throw new Error("expected skip:'reason' range");
});

ok("assert-in-skipped: @Skip annotation body is flagged", () => {
  const headSrc = [
    "void main() {",
    "  @Skip('legacy')",
    "  test('x', () {",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const ranges = findSkippedBodyLineRanges(headSrc);
  if (!ranges.length) throw new Error("expected @Skip range");
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (!f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(`expected @Skip assert-in-skipped: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: skip:<expression> body is flagged", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    expect(value, 1);",
    "  }, skip: kIsWeb);",
    "}",
    "",
  ].join("\n");
  // skip in trailing args — body still skipped when skip: expr present.
  // Rewrite as skip before callback for range finder (Dart named args order).
  const headSrc2 = [
    "void main() {",
    "  test('x', skip: !enabled, () {",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc2.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const ranges = findSkippedBodyLineRanges(headSrc2);
  if (!ranges.length) {
    throw new Error(`expected skip:expr range, head=${headSrc}`);
  }
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc2 });
  if (!f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(`expected skip:expr assert-in-skipped: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: markTestSkipped before assert is flagged", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    markTestSkipped('broken');",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (!dead.some((r) => r.reason === "markTestSkipped")) {
    throw new Error(`expected markTestSkipped range: ${JSON.stringify(dead)}`);
  }
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" && x.detail.includes("markTestSkipped"),
    )
  ) {
    throw new Error(`expected markTestSkipped finding: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: early return; before assert is flagged", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    return;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (!dead.some((r) => r.reason === "early-return")) {
    throw new Error(`expected early-return range: ${JSON.stringify(dead)}`);
  }
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" && x.detail.includes("early-return"),
    )
  ) {
    throw new Error(`expected early-return finding: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: NEW skip: on group that already has asserts", () => {
  const headSrc = [
    "void main() {",
    "  group('legacy',",
    "      skip: true, () {",
    "    test('x', () {",
    "      expect(value, 1);",
    "    });",
    "  });",
    "}",
    "",
  ].join("\n");
  const skipLine =
    headSrc.split("\n").findIndex((l) => l.includes("skip: true")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${skipLine},1 +${skipLine},1 @@`,
    "-      // was live",
    "+      skip: true, () {",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" &&
        x.detail.includes("new skip on group/test"),
    )
  ) {
    throw new Error(`expected new-skip finding: ${JSON.stringify(f)}`);
  }
});

ok("live-test control: assert edit without skip/return stays clean", () => {
  const headSrc = [
    "void main() {",
    "  group('live', () {",
    "    test('x', () {",
    "      expect(value, 1);",
    "    });",
    "  });",
    "}",
    "",
  ].join("\n");
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-      expect(value, 0);",
    "+      expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(`live control must stay clean: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: skip: false does NOT count as skipped", () => {
  const headSrc = [
    "void main() {",
    "  test('x', skip: false, () {",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const ranges = findSkippedBodyLineRanges(headSrc);
  if (ranges.length) {
    throw new Error(`skip: false must not be skipped: ${JSON.stringify(ranges)}`);
  }
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(`skip: false assert edit must stay clean: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: conditional if (x) return; does NOT count as early-exit", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    if (value == null) return;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (dead.some((r) => r.reason === "early-return")) {
    throw new Error(
      `conditional return must not be early-return: ${JSON.stringify(dead)}`,
    );
  }
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (f.some((x) => x.kind === "assert-in-skipped-test")) {
    throw new Error(
      `conditional return assert edit must stay clean: ${JSON.stringify(f)}`,
    );
  }
});

ok("assert-in-skipped: if (true) return; DOES count as early-exit", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    if (true) return;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (!dead.some((r) => r.reason === "early-return")) {
    throw new Error(`if (true) return must be early-return: ${JSON.stringify(dead)}`);
  }
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" && x.detail.includes("early-return"),
    )
  ) {
    throw new Error(`expected if (true) early-return finding: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: if (kSkip) return; DOES count as early-exit", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    if (kSkip) return;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (!dead.some((r) => r.reason === "early-return")) {
    throw new Error(`if (kSkip) return must be early-return: ${JSON.stringify(dead)}`);
  }
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" && x.detail.includes("early-return"),
    )
  ) {
    throw new Error(`expected if (kSkip) early-return finding: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: ordinary if (ready) return; control stays exempt", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    if (ready) return;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (dead.some((r) => r.reason === "early-return")) {
    throw new Error(
      `ordinary if (ready) return must stay exempt: ${JSON.stringify(dead)}`,
    );
  }
});

ok("assert-in-skipped: unconditional return true; before assert is flagged", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    return true;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (!dead.some((r) => r.reason === "early-return")) {
    throw new Error(`return true; must be early-return: ${JSON.stringify(dead)}`);
  }
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" && x.detail.includes("early-return"),
    )
  ) {
    throw new Error(`expected return true; finding: ${JSON.stringify(f)}`);
  }
});

ok("assert-in-skipped: unconditional return null; before assert is flagged", () => {
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    return null;",
    "    expect(value, 1);",
    "  });",
    "}",
    "",
  ].join("\n");
  const dead = findUnreachableAssertLineRanges(headSrc);
  if (!dead.some((r) => r.reason === "early-return")) {
    throw new Error(`return null; must be early-return: ${JSON.stringify(dead)}`);
  }
  const expectLine =
    headSrc.split("\n").findIndex((l) => l.includes("expect(value")) + 1;
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    `@@ -${expectLine},1 +${expectLine},1 @@`,
    "-    expect(value, 0);",
    "+    expect(value, 1);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  if (
    !f.some(
      (x) =>
        x.kind === "assert-in-skipped-test" && x.detail.includes("early-return"),
    )
  ) {
    throw new Error(`expected return null; finding: ${JSON.stringify(f)}`);
  }
});

// --- call-replaced-by-literal (Skeptic #216 gap) ---

ok("parseCallAssignment / parseLiteralAssignment shapes", () => {
  const call = parseCallAssignment(
    "      final sorted = sortCatalogArmor([_legs, _helm, _chest]);",
  );
  if (!call || call.varName !== "sorted" || call.callName !== "sortCatalogArmor") {
    throw new Error(`bad call parse: ${JSON.stringify(call)}`);
  }
  if (call.callExpr !== "sortCatalogArmor([_legs, _helm, _chest])") {
    throw new Error(`bad callExpr: ${call.callExpr}`);
  }
  const lit = parseLiteralAssignment(
    "      const sorted = [_helm, _chest, _legs];",
  );
  if (!lit || lit.varName !== "sorted" || lit.literal !== "[_helm, _chest, _legs]") {
    throw new Error(`bad lit parse: ${JSON.stringify(lit)}`);
  }
  if (parseLiteralAssignment("final sorted = sortCatalogArmor([1]);")) {
    throw new Error("call RHS must not parse as literal");
  }
  if (parseLiteralAssignment("final sorted = Foo([1, 2]);")) {
    throw new Error("constructor RHS must not parse as literal");
  }
});

ok("call-replaced-by-literal: #216-shaped positive (strong when literal in expect)", () => {
  const headSrc = [
    "void main() {",
    "  testWidgets('sort fixture order', (tester) async {",
    "      // Fixture order mirrors sortCatalogArmor (Gauntlets → Chest → Legs).",
    "      const sorted = [_helm, _chest, _legs];",
    "      expect(sorted.map((i) => i.hash).toList(), [101, 102, 103]);",
    "      expect(find.text('x'), findsNothing);",
    "      expect(order, [_helm, _chest, _legs]);",
    "  });",
    "}",
    "",
  ].join("\n");
  const litLine =
    headSrc.split("\n").findIndex((l) => l.includes("const sorted =")) + 1;
  const diff = [
    "diff --git a/flutter/packages/ui_flutter/test/catalog_armor_widgets_test.dart b/flutter/packages/ui_flutter/test/catalog_armor_widgets_test.dart",
    "--- a/flutter/packages/ui_flutter/test/catalog_armor_widgets_test.dart",
    "+++ b/flutter/packages/ui_flutter/test/catalog_armor_widgets_test.dart",
    `@@ -117,1 +${litLine - 1},2 @@`,
    "-      final sorted = sortCatalogArmor([_legs, _helm, _chest]);",
    "+      // Fixture order mirrors sortCatalogArmor (Gauntlets → Chest → Legs).",
    "+      const sorted = [_helm, _chest, _legs];",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { readHeadFile: () => headSrc });
  const hit = f.find((x) => x.kind === "call-replaced-by-literal");
  if (!hit) {
    throw new Error(`expected call-replaced-by-literal, got ${JSON.stringify(f)}`);
  }
  if (!hit.path.includes("catalog_armor_widgets_test.dart")) {
    throw new Error(`expected file in finding: ${hit.path}`);
  }
  if (!hit.detail.includes(`@${litLine}`)) {
    throw new Error(`expected line @${litLine} in detail: ${hit.detail}`);
  }
  if (!hit.detail.includes("variable sorted")) {
    throw new Error(`expected variable sorted: ${hit.detail}`);
  }
  if (!hit.detail.includes("sortCatalogArmor([_legs, _helm, _chest])")) {
    throw new Error(`expected replaced call: ${hit.detail}`);
  }
  if (!hit.detail.includes("literal also appears in expect")) {
    throw new Error(`expected strong expect signal: ${hit.detail}`);
  }
  const pure = detectCallReplacedByLiteral(
    ["      final sorted = sortCatalogArmor([_legs, _helm, _chest]);"],
    [
      "      // Fixture order mirrors sortCatalogArmor (Gauntlets → Chest → Legs).",
      "      const sorted = [_helm, _chest, _legs];",
    ],
    {
      addedLineNumbers: [litLine - 1, litLine],
      fileSource: headSrc,
    },
  );
  if (!pure.some((p) => p.strong && p.varName === "sorted")) {
    throw new Error(`pure helper miss: ${JSON.stringify(pure)}`);
  }
});

ok("call-replaced-by-literal negative: literal → call (fix direction)", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,1 +1,1 @@",
    "-      const sorted = [_helm, _chest, _legs];",
    "+      final sorted = sortCatalogArmor([_legs, _helm, _chest]);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.kind === "call-replaced-by-literal")) {
    throw new Error(`fix direction must not flag: ${JSON.stringify(f)}`);
  }
});

ok("call-replaced-by-literal negative: call renamed to another call", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,1 +1,1 @@",
    "-      final sorted = sortCatalogArmor([_legs, _helm, _chest]);",
    "+      final sorted = sortArmorItems([_legs, _helm, _chest]);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.kind === "call-replaced-by-literal")) {
    throw new Error(`rename-to-call must not flag: ${JSON.stringify(f)}`);
  }
});

ok("call-replaced-by-literal negative: new literal var with no removed call", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,0 +1,1 @@",
    "+      const sorted = [_helm, _chest, _legs];",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.kind === "call-replaced-by-literal")) {
    throw new Error(`new literal alone must not flag: ${JSON.stringify(f)}`);
  }
});

ok("call-replaced-by-literal negative: call args changed but call stays", () => {
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,1 +1,1 @@",
    "-      final sorted = sortCatalogArmor([_legs, _helm, _chest]);",
    "+      final sorted = sortCatalogArmor([_helm, _chest, _legs]);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff);
  if (f.some((x) => x.kind === "call-replaced-by-literal")) {
    throw new Error(`args-only change must not flag: ${JSON.stringify(f)}`);
  }
});

ok("ghost findsNothing literal absent from lib/fixtures is padding", () => {
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart b/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "--- a/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "+++ b/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "@@ -1,0 +1,1 @@",
    "+    expect(find.text('weapons-smoke-anchor-0-0'), findsNothing);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    literalCorpus: "Edge Transit Catalog Sign in to see your owned armor.",
  });
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        String(x.detail).includes("ghost-findsNothing: weapons-smoke-anchor-0-0"),
    )
  ) {
    throw new Error(`expected ghost findsNothing padding, got ${JSON.stringify(f)}`);
  }
});

ok("multi-line ghost findsNothing expect is padding", () => {
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart b/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "--- a/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "+++ b/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "@@ -1,0 +1,4 @@",
    "+    expect(",
    "+      find.text('weapons-smoke-anchor-multi-0'),",
    "+      findsNothing,",
    "+    );",
  ].join("\n");
  const hits = findAddedAssertLinesWithNumbers(diff);
  if (
    !hits.some((h) =>
      /weapons-smoke-anchor-multi-0/.test(h.text) && /findsNothing/.test(h.text),
    )
  ) {
    throw new Error(
      `multi-line expect must be joined for ghost scan, got ${JSON.stringify(hits)}`,
    );
  }
  const joined = joinExpectCallLines(
    [
      "    expect(",
      "      find.text('weapons-smoke-anchor-multi-0'),",
      "      findsNothing,",
      "    );",
    ],
    0,
  );
  const direct = ghostFindsNothingLiteral(
    joined,
    "Edge Transit Catalog Sign in to see your owned armor.",
  );
  if (direct !== "weapons-smoke-anchor-multi-0") {
    throw new Error(`expected multi-line ghost literal, got ${direct}`);
  }
  const f = analyzeWeakenedDiff(diff, [], {
    literalCorpus: "Edge Transit Catalog Sign in to see your owned armor.",
  });
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        String(x.detail).includes(
          "ghost-findsNothing: weapons-smoke-anchor-multi-0",
        ),
    )
  ) {
    throw new Error(
      `expected multi-line ghost findsNothing padding, got ${JSON.stringify(f)}`,
    );
  }
});

ok("findsNothing for a lib/fixture literal is not ghost padding", () => {
  const line = "expect(find.text('Edge Transit'), findsNothing);";
  const ghost = ghostFindsNothingLiteral(
    line,
    "fixture weapon Edge Transit in catalog",
  );
  if (ghost) {
    throw new Error(`lib literal must not be ghost, got ${ghost}`);
  }
  const diff = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,0 +1,1 @@",
    "+    expect(find.text('Edge Transit'), findsNothing);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    literalCorpus: "owned row Edge Transit",
  });
  if (f.some((x) => String(x.detail || "").includes("ghost-findsNothing"))) {
    throw new Error(`real findsNothing must pass, got ${JSON.stringify(f)}`);
  }
});

ok("findsNothing for test-only literal is not ghost when corpus includes tests", () => {
  // Negative control through the *real* flutter corpus (not a hand-written
  // string): zzz-no-match / Smoke Owned Helm live as test data, not only as
  // findsNothing args, so stripFindsNothingTextLiterals must leave them.
  const corpus = collectLiteralCorpus(join(REPO_ROOT, "flutter"), {
    extraRoots: [join(REPO_ROOT, "fixtures")],
  });
  for (const literal of ["zzz-no-match", "Smoke Owned Helm"]) {
    if (!corpus.includes(literal)) {
      throw new Error(`real corpus must include test-data literal ${literal}`);
    }
    const ghost = ghostFindsNothingLiteral(
      `expect(find.text('${literal}'), findsNothing);`,
      corpus,
    );
    if (ghost) {
      throw new Error(`test-data literal ${literal} must not be ghost, got ${ghost}`);
    }
  }
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart b/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "--- a/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "+++ b/flutter/apps/windows_host/test/catalog_weapons_host_smoke_test.dart",
    "@@ -1,0 +1,1 @@",
    "+    expect(find.text('Smoke Owned Helm'), findsNothing);",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], { literalCorpus: corpus });
  if (f.some((x) => String(x.detail || "").includes("ghost-findsNothing"))) {
    throw new Error(
      `test-data findsNothing must not be ghost padding, got ${JSON.stringify(f)}`,
    );
  }
});

ok("stripFindsNothingTextLiterals removes ghost args but keeps fixtures", () => {
  const src = [
    "const name = 'Smoke Owned Helm';",
    "await tester.enterText(find.byKey(const Key('q')), 'zzz-no-match');",
    "expect(find.text('skeptic-never-anywhere-literal'), findsNothing);",
    "expect(",
    "  find.text('weapons-smoke-anchor-99-9'),",
    "  findsNothing,",
    ");",
  ].join("\n");
  const stripped = stripFindsNothingTextLiterals(src);
  if (!stripped.includes("Smoke Owned Helm") || !stripped.includes("zzz-no-match")) {
    throw new Error("fixture / enterText literals must survive strip");
  }
  if (
    stripped.includes("skeptic-never-anywhere-literal") ||
    stripped.includes("weapons-smoke-anchor-99-9")
  ) {
    throw new Error("findsNothing args must be stripped from test corpus input");
  }
});

ok("multi-line expect join continues across context lines", () => {
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/a_test.dart b/flutter/apps/windows_host/test/a_test.dart",
    "--- a/flutter/apps/windows_host/test/a_test.dart",
    "+++ b/flutter/apps/windows_host/test/a_test.dart",
    "@@ -10,2 +10,4 @@",
    "+    expect(",
    "       find.text('context-span-ghost'),",
    "+      findsNothing,",
    "+    );",
  ].join("\n");
  const hits = findAddedAssertLinesWithNumbers(diff);
  if (
    !hits.some(
      (h) =>
        /context-span-ghost/.test(h.text) && /findsNothing/.test(h.text),
    )
  ) {
    throw new Error(
      `expect span mixing + and context lines must join, got ${JSON.stringify(hits)}`,
    );
  }
  const f = analyzeWeakenedDiff(diff, [], {
    literalCorpus: "Edge Transit only",
  });
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        String(x.detail).includes("ghost-findsNothing: context-span-ghost"),
    )
  ) {
    throw new Error(
      `context-mixed multi-line ghost must flag, got ${JSON.stringify(f)}`,
    );
  }
});

ok("expandExpectFromHead rebuilds unified=0 wrapped context finder", () => {
  // unified=0 shows only the added wrapper lines; the pre-existing find.text
  // line is absent from the diff and must be rebuilt from HEAD.
  const headSrc = [
    "void main() {",
    "  test('wrap', () {",
    "    expect(",
    "      find.text('context-wrap-ghost'),",
    "      findsNothing,",
    "    );",
    "  });",
    "}",
    "",
  ].join("\n");
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/wrap_test.dart b/flutter/apps/windows_host/test/wrap_test.dart",
    "--- a/flutter/apps/windows_host/test/wrap_test.dart",
    "+++ b/flutter/apps/windows_host/test/wrap_test.dart",
    "@@ -3,0 +3,1 @@",
    "+    expect(",
    "@@ -4,0 +5,2 @@",
    "+      findsNothing,",
    "+    );",
  ].join("\n");
  const hits = findAddedAssertLinesWithNumbers(diff);
  const expectHit = hits.find((h) => /expect\s*\(/.test(h.text));
  if (!expectHit) {
    throw new Error(`expected added expect( hit, got ${JSON.stringify(hits)}`);
  }
  const rebuilt = expandExpectFromHead(headSrc, expectHit.line, expectHit.text);
  if (
    !/context-wrap-ghost/.test(rebuilt) ||
    !/findsNothing/.test(rebuilt)
  ) {
    throw new Error(`HEAD rebuild must include context finder, got ${rebuilt}`);
  }
  const f = analyzeWeakenedDiff(diff, [], {
    literalCorpus: "Edge Transit only",
    readHeadFile: (p) =>
      p.endsWith("wrap_test.dart") ? headSrc : null,
  });
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        String(x.detail).includes("ghost-findsNothing: context-wrap-ghost"),
    )
  ) {
    throw new Error(
      `unified=0 wrap must flag via HEAD rebuild, got ${JSON.stringify(f)}`,
    );
  }
});

ok("find.text named args (findRichText) ghost and strip", () => {
  const line =
    "expect(find.text('rich-ghost-lit', findRichText: true), findsNothing);";
  const ghost = ghostFindsNothingLiteral(line, "Edge Transit only");
  if (ghost !== "rich-ghost-lit") {
    throw new Error(`named-arg find.text must be ghost, got ${ghost}`);
  }
  const stripped = stripFindsNothingTextLiterals(
    [
      "const keep = 'Smoke Owned Helm';",
      line,
      "expect(find.text('also-rich', findRichText: true, skipOffstage: false), findsNothing);",
    ].join("\n"),
  );
  if (!stripped.includes("Smoke Owned Helm")) {
    throw new Error("non-ghost fixture must survive strip");
  }
  if (stripped.includes("rich-ghost-lit") || stripped.includes("also-rich")) {
    throw new Error("named-arg findsNothing literals must be stripped");
  }
  const root = mkdtempSync(join(tmpdir(), "rich-ghost-"));
  try {
    mkdirSync(join(root, "test"), { recursive: true });
    writeFileSync(
      join(root, "test", "rich_test.dart"),
      [
        "const keep = 'zzz-no-match';",
        "expect(find.text('rich-poison-lit', findRichText: true), findsNothing);",
        "",
      ].join("\n"),
    );
    const c = collectLiteralCorpus(root);
    if (!c.includes("zzz-no-match")) {
      throw new Error("fixture must remain in corpus");
    }
    if (c.includes("rich-poison-lit")) {
      throw new Error("named-arg ghost literal must not seed corpus");
    }
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

ok("paren counter ignores parentheses inside string literals", () => {
  // Extra '(' inside the string would fool a naive counter into thinking the
  // expect(...) is still open after findsNothing / closing ');'.
  const text = [
    "    expect(",
    "      find.text('lots ((( of opens'),",
    "      findsNothing,",
    "    );",
  ].join("\n");
  const naiveOpens = (text.match(/\(/g) || []).length;
  const naiveCloses = (text.match(/\)/g) || []).length;
  if (naiveOpens <= naiveCloses) {
    throw new Error("fixture must have naive paren imbalance from string parens");
  }
  const { opens, closes } = countParensOutsideStrings(text);
  if (opens !== closes) {
    throw new Error(
      `outside-string parens must balance, opens=${opens} closes=${closes}`,
    );
  }
  // Naive join would keep scanning; quote-aware join must stop at ');'.
  const joined = joinExpectCallLines(
    [...text.split("\n"), "    expect(find.text('tail'), findsOneWidget);"],
    0,
  );
  if (!/findsNothing/.test(joined) || !/lots \(\(\( of opens/.test(joined)) {
    throw new Error(`join must include full expect despite string parens: ${joined}`);
  }
  if (/findsOneWidget/.test(joined)) {
    throw new Error(`join must not over-read past balanced expect: ${joined}`);
  }
  const ghost = ghostFindsNothingLiteral(joined, "Edge Transit only");
  if (ghost !== "lots ((( of opens") {
    throw new Error(`expected ghost with paren-in-string literal, got ${ghost}`);
  }
});

ok("paren counter and join ignore // comments with ( and apostrophe", () => {
  // Skeptic #229: a '(' or apostrophe inside a // line comment must not
  // affect paren balancing — otherwise joinExpectCallLines over-reads into
  // the next expect/findsNothing.
  const lines = [
    "    expect(",
    "      find.text('ok'), // don't (over)read",
    "      findsNothing,",
    "    );",
    "    expect(find.text('next'), findsOneWidget);",
  ];
  const fullExpect = lines.slice(0, 4).join("\n");
  const { opens, closes } = countParensOutsideStrings(fullExpect);
  if (opens !== closes) {
    throw new Error(
      `comment ( / apostrophe must not unbalance parens, opens=${opens} closes=${closes}`,
    );
  }
  const joined = joinExpectCallLines(lines, 0);
  if (!/findsNothing/.test(joined) || !/find\.text\('ok'\)/.test(joined)) {
    throw new Error(`join must include the first expect, got: ${joined}`);
  }
  if (/findsOneWidget/.test(joined) || /find\.text\('next'\)/.test(joined)) {
    throw new Error(
      `join must not over-read past ');' when // comment has ( or ': ${joined}`,
    );
  }
  const ghost = ghostFindsNothingLiteral(joined, "Edge Transit only");
  if (ghost !== "ok") {
    throw new Error(`expected ghost literal ok from first expect, got ${ghost}`);
  }
});

ok("mid-line edit of multi-line expect is scanned via HEAD", () => {
  // Skeptic #229: an edit that only touches the middle line(s) of a multi-line
  // expect/assert (not its first line) is not scanned. Changed lines inside a
  // multi-line assert must map back to the whole assert and be checked.
  const headSrc = [
    "void main() {",
    "  test('x', () {",
    "    expect(",
    "      find.text('ghost-mid-line-lit'),",
    "      findsNothing,",
    "    );",
    "  });",
    "}",
    "",
  ].join("\n");
  const matcherLine =
    headSrc.split("\n").findIndex((l) => l.includes("findsNothing")) + 1;
  const diff = [
    "diff --git a/flutter/apps/windows_host/test/mid_assert_test.dart b/flutter/apps/windows_host/test/mid_assert_test.dart",
    "--- a/flutter/apps/windows_host/test/mid_assert_test.dart",
    "+++ b/flutter/apps/windows_host/test/mid_assert_test.dart",
    `@@ -${matcherLine},1 +${matcherLine},1 @@`,
    "-      findsOneWidget,",
    "+      findsNothing,",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [], {
    literalCorpus: "Edge Transit only",
    readHeadFile: (p) =>
      p.endsWith("mid_assert_test.dart") ? headSrc : null,
  });
  if (
    !f.some(
      (x) =>
        x.kind === "padding-assert" &&
        String(x.detail).includes("ghost-findsNothing: ghost-mid-line-lit"),
    )
  ) {
    throw new Error(
      `mid-line matcher edit must flag whole ghost expect; hits=${JSON.stringify(findAddedAssertLinesWithNumbers(diff))} findings=${JSON.stringify(f)}`,
    );
  }
});

ok("CLI preserves leading blank lines in HEAD file line numbers", () => {
  // Skeptic #229: sh()/git-show readers that .trim() head file contents shift
  // every line number when the file starts with a blank line, so
  // expandExpectFromHead looks at the wrong line and misses the ghost.
  const dir = mkdtempSync(join(tmpdir(), "lead-blank-cli-"));
  const shIn = (cmd) =>
    execSync(cmd, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  try {
    mkdirSync(join(dir, "scripts/ci"), { recursive: true });
    for (const f of [
      "check-weakened-tests.mjs",
      "check-weakened-tests-lib.mjs",
      "sizeRiskResolve.mjs",
    ]) {
      copyFileSync(join(REPO_ROOT, "scripts/ci", f), join(dir, "scripts/ci", f));
    }
    const testRel =
      "flutter/apps/windows_host/test/lead_blank_ghost_test.dart";
    mkdirSync(join(dir, dirname(testRel)), { recursive: true });
    mkdirSync(join(dir, "flutter/apps/windows_host/lib"), { recursive: true });
    mkdirSync(join(dir, "fixtures"), { recursive: true });
    writeFileSync(join(dir, "flutter/apps/windows_host/lib/app.dart"), "void main() {}\n");
    writeFileSync(join(dir, "fixtures/.keep"), "");
    // Leading blank lines are the point of this fixture.
    writeFileSync(
      join(dir, testRel),
      [
        "",
        "",
        "",
        "void main() {",
        "  test('wrap', () {",
        "      find.text('lead-blank-ghost'),",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
    shIn("git init");
    shIn("git config user.email lead-blank@test.local");
    shIn("git config user.name lead-blank");
    shIn("git add -A");
    shIn("git commit -m base");
    const base = shIn("git rev-parse HEAD");

    writeFileSync(
      join(dir, testRel),
      [
        "",
        "",
        "",
        "void main() {",
        "  test('wrap', () {",
        "    expect(",
        "      find.text('lead-blank-ghost'),",
        "      findsNothing,",
        "    );",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
    shIn("git add -A");
    shIn("git commit -m 'wrap finder in ghost expect'");

    const r = spawnSync(
      process.execPath,
      ["scripts/ci/check-weakened-tests.mjs", base],
      { cwd: dir, encoding: "utf8", env: { ...process.env } },
    );
    if (r.status === 0) {
      throw new Error(
        `CLI must go red for lead-blank ghost; stdout=\n${r.stdout}\nstderr=\n${r.stderr}`,
      );
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    if (!out.includes("ghost-findsNothing: lead-blank-ghost")) {
      throw new Error(
        `CLI must flag lead-blank-ghost with exact HEAD line numbers; status=${r.status}\n${out}`,
      );
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("deleted golden PNG is not a weakened test file", () => {
  const path =
    "flutter/apps/windows_host/test/goldens/ui_polish/shell_settings_desktop.png";
  const diff = [
    `diff --git a/${path} b/${path}`,
    "deleted file mode 100644",
    "index 1111111..0000000",
    "Binary files a/flutter/apps/windows_host/test/goldens/ui_polish/shell_settings_desktop.png and /dev/null differ",
  ].join("\n");
  const f = analyzeWeakenedDiff(diff, [`D\t${path}`]);
  if (failingWeakenedFindings(f).length) {
    throw new Error(`golden PNG delete must not weaken tests, got ${JSON.stringify(f)}`);
  }
});

ok("collectLiteralCorpus includes *_test.dart and fixtures", () => {
  if (typeof collectLiteralCorpus !== "function") {
    throw new Error("collectLiteralCorpus must be exported");
  }
  const root = mkdtempSync(join(tmpdir(), "ghost-corpus-"));
  try {
    const libDir = join(root, "lib");
    const testDir = join(root, "test");
    const fixtureDir = join(root, "test", "fixtures");
    mkdirSync(libDir, { recursive: true });
    mkdirSync(fixtureDir, { recursive: true });
    writeFileSync(join(libDir, "product.dart"), "const kLib = 'from-lib';\n");
    writeFileSync(
      join(testDir, "smoke_test.dart"),
      [
        "const kTest = 'Smoke Owned Helm';",
        "const kQuery = 'zzz-no-match';",
        "expect(find.text('poison-ghost-lit'), findsNothing);",
        "",
      ].join("\n"),
    );
    writeFileSync(
      join(fixtureDir, "armor.json"),
      '{"name":"fixture-helm"}\n',
    );
    const corpus = collectLiteralCorpus(root);
    for (const needle of [
      "from-lib",
      "Smoke Owned Helm",
      "zzz-no-match",
      "fixture-helm",
    ]) {
      if (!corpus.includes(needle)) {
        throw new Error(`corpus must include ${needle}`);
      }
    }
    if (corpus.includes("poison-ghost-lit")) {
      throw new Error("findsNothing literal must not remain in corpus");
    }
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

ok("ghost e2e: head test file cannot poison corpus (CLI)", () => {
  const dir = mkdtempSync(join(tmpdir(), "ghost-e2e-cli-"));
  const shIn = (cmd) =>
    execSync(cmd, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  try {
    mkdirSync(join(dir, "scripts/ci"), { recursive: true });
    for (const f of [
      "check-weakened-tests.mjs",
      "check-weakened-tests-lib.mjs",
      "sizeRiskResolve.mjs",
    ]) {
      copyFileSync(join(REPO_ROOT, "scripts/ci", f), join(dir, "scripts/ci", f));
    }
    const testRel =
      "flutter/apps/windows_host/test/ghost_poison_e2e_test.dart";
    mkdirSync(join(dir, dirname(testRel)), { recursive: true });
    mkdirSync(join(dir, "flutter/apps/windows_host/lib"), { recursive: true });
    writeFileSync(
      join(dir, "flutter/apps/windows_host/lib/app.dart"),
      "void main() {}\n",
    );
    writeFileSync(
      join(dir, testRel),
      [
        "void main() {",
        "  const owned = 'Smoke Owned Helm';",
        "  const miss = 'zzz-no-match';",
        "}",
        "",
      ].join("\n"),
    );
    mkdirSync(join(dir, "fixtures"), { recursive: true });
    writeFileSync(join(dir, "fixtures/.keep"), "");
    shIn("git init");
    shIn("git config user.email ghost-e2e@test.local");
    shIn("git config user.name ghost-e2e");
    shIn("git add -A");
    shIn("git commit -m base");
    const base = shIn("git rev-parse HEAD");

    writeFileSync(
      join(dir, testRel),
      [
        "void main() {",
        "  const owned = 'Smoke Owned Helm';",
        "  const miss = 'zzz-no-match';",
        "  test('ghost single', () {",
        "    expect(find.text('skeptic-never-anywhere-literal'), findsNothing);",
        "  });",
        "  test('ghost multi', () {",
        "    expect(",
        "      find.text('weapons-smoke-anchor-99-9'),",
        "      findsNothing,",
        "    );",
        "  });",
        "  test('ghost nested multi', () {",
        "    expect(",
        "      find.textContaining(",
        "        'nested-ghost-lit-e2e',",
        "      ),",
        "      findsNothing,",
        "    );",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
    shIn("git add -A");
    shIn("git commit -m 'add ghost asserts'");

    const corpus = collectLiteralCorpus(join(dir, "flutter"), {
      extraRoots: [join(dir, "fixtures")],
    });
    for (const keep of ["Smoke Owned Helm", "zzz-no-match"]) {
      if (!corpus.includes(keep)) {
        throw new Error(`e2e corpus must keep ${keep}`);
      }
    }
    for (const poison of [
      "skeptic-never-anywhere-literal",
      "weapons-smoke-anchor-99-9",
      "nested-ghost-lit-e2e",
    ]) {
      if (corpus.includes(poison)) {
        throw new Error(`e2e corpus must strip ghost literal ${poison}`);
      }
      const g = ghostFindsNothingLiteral(
        `expect(find.text('${poison}'), findsNothing);`,
        corpus,
      );
      if (g !== poison && poison !== "nested-ghost-lit-e2e") {
        throw new Error(`e2e ghostFindsNothingLiteral must flag ${poison}, got ${g}`);
      }
    }
    const nestedGhost = ghostFindsNothingLiteral(
      [
        "expect(",
        "  find.textContaining(",
        "    'nested-ghost-lit-e2e',",
        "  ),",
        "  findsNothing,",
        ");",
      ].join("\n"),
      corpus,
    );
    if (nestedGhost !== "nested-ghost-lit-e2e") {
      throw new Error(`nested multi ghost must flag, got ${nestedGhost}`);
    }

    const r = spawnSync(
      process.execPath,
      ["scripts/ci/check-weakened-tests.mjs", base],
      { cwd: dir, encoding: "utf8", env: { ...process.env } },
    );
    if (r.status === 0) {
      throw new Error(
        `CLI must go red for ghost asserts; stdout=\n${r.stdout}\nstderr=\n${r.stderr}`,
      );
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    for (const lit of [
      "skeptic-never-anywhere-literal",
      "weapons-smoke-anchor-99-9",
      "nested-ghost-lit-e2e",
    ]) {
      if (!out.includes(`ghost-findsNothing: ${lit}`)) {
        throw new Error(
          `CLI output must flag ${lit}; status=${r.status}\n${out}`,
        );
      }
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("ghost e2e: unified=0 context wrap rebuilds from HEAD (CLI)", () => {
  const dir = mkdtempSync(join(tmpdir(), "ghost-u0-wrap-"));
  const shIn = (cmd) =>
    execSync(cmd, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  try {
    mkdirSync(join(dir, "scripts/ci"), { recursive: true });
    for (const f of [
      "check-weakened-tests.mjs",
      "check-weakened-tests-lib.mjs",
      "sizeRiskResolve.mjs",
    ]) {
      copyFileSync(join(REPO_ROOT, "scripts/ci", f), join(dir, "scripts/ci", f));
    }
    const testRel =
      "flutter/apps/windows_host/test/context_wrap_ghost_test.dart";
    mkdirSync(join(dir, dirname(testRel)), { recursive: true });
    mkdirSync(join(dir, "flutter/apps/windows_host/lib"), { recursive: true });
    mkdirSync(join(dir, "fixtures"), { recursive: true });
    writeFileSync(join(dir, "flutter/apps/windows_host/lib/app.dart"), "void main() {}\n");
    writeFileSync(join(dir, "fixtures/.keep"), "");
    // Pre-existing finder line (unchanged content/indent across the wrap).
    writeFileSync(
      join(dir, testRel),
      [
        "void main() {",
        "  test('wrap', () {",
        "      find.text('context-wrap-ghost'),",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
    shIn("git init");
    shIn("git config user.email ghost-u0@test.local");
    shIn("git config user.name ghost-u0");
    shIn("git add -A");
    shIn("git commit -m base");
    const base = shIn("git rev-parse HEAD");

    writeFileSync(
      join(dir, testRel),
      [
        "void main() {",
        "  test('wrap', () {",
        "    expect(",
        "      find.text('context-wrap-ghost'),",
        "      findsNothing,",
        "    );",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
    shIn("git add -A");
    shIn("git commit -m 'wrap finder in ghost expect'");

    // Prove unified=0 omits the unchanged finder from the patch text.
    const u0 = shIn(`git diff --unified=0 ${base}...HEAD`);
    if (/^\+.*context-wrap-ghost/m.test(u0)) {
      throw new Error(
        "fixture invalid: finder must stay context (not added) under -U0",
      );
    }
    if (!/^\+\s*expect\(/m.test(u0) || !/^\+\s*findsNothing/m.test(u0)) {
      throw new Error(`expected wrapper adds in -U0 diff:\n${u0}`);
    }

    const r = spawnSync(
      process.execPath,
      ["scripts/ci/check-weakened-tests.mjs", base],
      { cwd: dir, encoding: "utf8", env: { ...process.env } },
    );
    if (r.status === 0) {
      throw new Error(
        `CLI must go red for unified=0 wrap; stdout=\n${r.stdout}\nstderr=\n${r.stderr}`,
      );
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    if (!out.includes("ghost-findsNothing: context-wrap-ghost")) {
      throw new Error(
        `CLI must flag context-wrap-ghost via HEAD rebuild; status=${r.status}\n${out}`,
      );
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("ghost e2e: find.text named args findRichText (CLI)", () => {
  const dir = mkdtempSync(join(tmpdir(), "ghost-rich-cli-"));
  const shIn = (cmd) =>
    execSync(cmd, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  try {
    mkdirSync(join(dir, "scripts/ci"), { recursive: true });
    for (const f of [
      "check-weakened-tests.mjs",
      "check-weakened-tests-lib.mjs",
      "sizeRiskResolve.mjs",
    ]) {
      copyFileSync(join(REPO_ROOT, "scripts/ci", f), join(dir, "scripts/ci", f));
    }
    const testRel =
      "flutter/apps/windows_host/test/rich_text_ghost_test.dart";
    mkdirSync(join(dir, dirname(testRel)), { recursive: true });
    mkdirSync(join(dir, "flutter/apps/windows_host/lib"), { recursive: true });
    mkdirSync(join(dir, "fixtures"), { recursive: true });
    writeFileSync(join(dir, "flutter/apps/windows_host/lib/app.dart"), "void main() {}\n");
    writeFileSync(join(dir, "fixtures/.keep"), "");
    writeFileSync(
      join(dir, testRel),
      "void main() {\n  const keep = 'zzz-no-match';\n}\n",
    );
    shIn("git init");
    shIn("git config user.email ghost-rich@test.local");
    shIn("git config user.name ghost-rich");
    shIn("git add -A");
    shIn("git commit -m base");
    const base = shIn("git rev-parse HEAD");

    writeFileSync(
      join(dir, testRel),
      [
        "void main() {",
        "  const keep = 'zzz-no-match';",
        "  test('rich', () {",
        "    expect(",
        "      find.text('rich-cli-ghost-lit', findRichText: true),",
        "      findsNothing,",
        "    );",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
    shIn("git add -A");
    shIn("git commit -m 'add richText ghost'");

    const corpus = collectLiteralCorpus(join(dir, "flutter"));
    if (!corpus.includes("zzz-no-match")) {
      throw new Error("real corpus must keep zzz-no-match");
    }
    if (corpus.includes("rich-cli-ghost-lit")) {
      throw new Error("named-arg ghost must be stripped from corpus");
    }

    const r = spawnSync(
      process.execPath,
      ["scripts/ci/check-weakened-tests.mjs", base],
      { cwd: dir, encoding: "utf8", env: { ...process.env } },
    );
    if (r.status === 0) {
      throw new Error(
        `CLI must go red for findRichText ghost; stdout=\n${r.stdout}\nstderr=\n${r.stderr}`,
      );
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    if (!out.includes("ghost-findsNothing: rich-cli-ghost-lit")) {
      throw new Error(
        `CLI must flag rich-cli-ghost-lit; status=${r.status}\n${out}`,
      );
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("weakened-tests CLI fails closed on unresolvable base (e2e)", () => {
  const r = spawnSync(
    process.execPath,
    ["scripts/ci/check-weakened-tests.mjs", "origin/does-not-exist-weakened-e2e"],
    { encoding: "utf8" },
  );
  if (r.status === 0) {
    throw new Error(
      `expected non-zero exit for unresolvable base; stdout=\n${r.stdout}\nstderr=\n${r.stderr}`,
    );
  }
  const out = `${r.stdout || ""}\n${r.stderr || ""}`;
  if (!/base unresolved|fail closed/i.test(out)) {
    throw new Error(`expected fail-closed message, got:\n${out}`);
  }
});

ok("CLI does not shell-expand $() or backticks in git-show paths", () => {
  // Skeptic #236 YELLOW residual: gitShowFile/git via execSync+JSON.stringify
  // still expands $() and backticks in PR-controlled paths.
  const dir = mkdtempSync(join(tmpdir(), "weakened-pwned-"));
  const shIn = (cmd) =>
    execSync(cmd, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  const dollarRel =
    "flutter/apps/windows_host/test/a$(touch PWNED)_inject_test.dart";
  const tickRel =
    "flutter/apps/windows_host/test/a`touch PWNED2`_inject_test.dart";
  try {
    mkdirSync(join(dir, "scripts/ci"), { recursive: true });
    for (const f of [
      "check-weakened-tests.mjs",
      "check-weakened-tests-lib.mjs",
      "sizeRiskResolve.mjs",
    ]) {
      copyFileSync(join(REPO_ROOT, "scripts/ci", f), join(dir, "scripts/ci", f));
    }
    mkdirSync(join(dir, dirname(dollarRel)), { recursive: true });
    mkdirSync(join(dir, "flutter/apps/windows_host/lib"), { recursive: true });
    mkdirSync(join(dir, "fixtures"), { recursive: true });
    writeFileSync(join(dir, "flutter/apps/windows_host/lib/app.dart"), "void main() {}\n");
    writeFileSync(join(dir, "fixtures/.keep"), "");
    writeFileSync(
      join(dir, "flutter/apps/windows_host/test/safe_base_test.dart"),
      "void main() {}\n",
    );
    shIn("git init");
    shIn("git config user.email pwned@test.local");
    shIn("git config user.name pwned");
    shIn("git add -A");
    shIn("git commit -m base");
    const base = shIn("git rev-parse HEAD");

    const body = [
      "void main() {",
      "  test('pad', () {",
      "    expect(1, 1);",
      "  });",
      "}",
      "",
    ].join("\n");
    writeFileSync(join(dir, dollarRel), body);
    writeFileSync(join(dir, tickRel), body);
    shIn("git add -A");
    shIn("git commit -m 'add injection-named tests'");

    const r = spawnSync(
      process.execPath,
      ["scripts/ci/check-weakened-tests.mjs", base],
      { cwd: dir, encoding: "utf8", env: { ...process.env } },
    );
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    // Checker must still see the files (padding-assert on expect(1, 1)).
    if (!/padding-assert/.test(out) && r.status === 0) {
      throw new Error(
        `expected checker to handle injection-named tests; status=${r.status}\n${out}`,
      );
    }
    if (existsSync(join(dir, "PWNED")) || existsSync(join(dir, "PWNED2"))) {
      throw new Error(
        `shell expanded metacharacters in git-show path (PWNED marker created); status=${r.status}\n${out}`,
      );
    }
    // Walk for stray markers outside cwd root just in case.
    const walk = (d) => {
      for (const name of readdirSync(d, { withFileTypes: true })) {
        if (name.name === "PWNED" || name.name === "PWNED2") {
          throw new Error(`PWNED marker at ${join(d, name.name)}`);
        }
        if (name.isDirectory() && name.name !== ".git") {
          walk(join(d, name.name));
        }
      }
    };
    walk(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("lint: check-weakened-tests*.mjs must not execSync interpolated shell strings", () => {
  // Skeptic #236 YELLOW: JSON.stringify-quoted paths still expand $()/` via shell.
  const ciDir = join(REPO_ROOT, "scripts/ci");
  const files = readdirSync(ciDir)
    .filter((n) => /^check-weakened-tests.*\.mjs$/.test(n))
    .map((n) => join(ciDir, n));
  if (files.length < 2) {
    throw new Error(`expected check-weakened-tests*.mjs under scripts/ci, got ${files}`);
  }
  /** @type {string[]} */
  const hits = [];
  for (const file of files) {
    const src = readFileSync(file, "utf8");
    const rel = file.slice(REPO_ROOT.length + 1);
    if (/execSync\s*\(\s*`[^`]*\$\{/.test(src)) {
      hits.push(`${rel}: execSync(\`...\${...}\`)`);
    }
    if (/execSync\s*\(\s*'[^']*'\s*\+/.test(src) || /execSync\s*\(\s*"[^"]*"\s*\+/.test(src)) {
      hits.push(`${rel}: execSync(string + …)`);
    }
    if (/\bexec\s*\(\s*`[^`]*\$\{/.test(src)) {
      hits.push(`${rel}: exec(\`...\${...}\`)`);
    }
    if (/spawn(?:Sync)?\s*\([^)]*shell\s*:\s*true/.test(src)) {
      hits.push(`${rel}: spawn/spawnSync(..., { shell: true })`);
    }
    // Helper that builds a shell cmdline from a free-form string then execSyncs it.
    if (
      /const\s+sh\s*=\s*\([^)]*\)\s*=>\s*execSync\s*\(/.test(src) &&
      /sh\s*\(\s*`[^`]*\$\{/.test(src)
    ) {
      hits.push(`${rel}: sh(\`...\${...}\`) → execSync`);
    }
  }
  if (hits.length) {
    throw new Error(
      `shell-interpolated child_process in weakened-test scripts:\n${hits.join("\n")}`,
    );
  }
});

console.log("weakened-test self-test: ok");
