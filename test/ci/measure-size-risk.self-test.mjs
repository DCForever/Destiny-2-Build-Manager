#!/usr/bin/env node
/**
 * Regression fixtures for scripts/ci/measure-size-risk-lib.mjs.
 * Under top-level test/ci/ (gate path → ci-runner; excluded from production size).
 */
import {
  AUTH_SECRETS_RE,
  DEST_DRIVE_RE,
  DELETE_API_RE,
  addedOrRemovedBodies,
  extractExpectFinder,
  hasSameFinderOneToWidgetsDowngrade,
  isCiGatePath,
  isExcludedFromProduction,
  isMarkdownProsePath,
  isNonMarkdownToMarkdownMove,
  isRootCursorSkillsPath,
  isSkillOrMarkdownProsePath,
  measureSizeRisk,
  parseNumstatRenamePath,
  refuseIfMergeBaseEqualsHeadUnlessEmpty,
  resolveBase,
  resolveMergeBase,
  stripCiGateHunks,
  stripMarkdownProseHunks,
  stripSkillOrMarkdownHunks,
} from "../../scripts/ci/measure-size-risk-lib.mjs";
import { spawnSync, execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("ci-runner on .github without runs-on", () => {
  const r = measureSizeRisk({
    numstat: "1\t0\t.github/workflows/ci.yml",
    nameStatus: "M\t.github/workflows/ci.yml",
    prodPatch: "name: CI\n",
    testPatch: "",
    allPaths: [".github/workflows/ci.yml"],
  });
  if (!r.flags.includes("ci-runner")) throw new Error(JSON.stringify(r));
  if (!r.reviewRequired) throw new Error("expected REVIEW_REQUIRED");
});

ok("ci-runner on scripts/ci libs", () => {
  const r = measureSizeRisk({
    numstat: "10\t0\tscripts/ci/check-weakened-tests-lib.mjs",
    nameStatus: "A\tscripts/ci/check-weakened-tests-lib.mjs",
    prodPatch: "const SKIP = /skip: true/;\n",
    testPatch: "",
    allPaths: ["scripts/ci/check-weakened-tests-lib.mjs"],
  });
  if (!r.flags.includes("ci-runner")) throw new Error(JSON.stringify(r));
});

ok("ci-runner on test/ci self-tests (gate path)", () => {
  if (!isCiGatePath("test/ci/measure-size-risk.self-test.mjs")) {
    throw new Error("test/ci must be a ci gate path");
  }
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/ci/measure-size-risk.self-test.mjs",
    prodPatch: "void f() {}",
    testPatch: "",
    allPaths: ["lib/x.dart", "test/ci/measure-size-risk.self-test.mjs"],
  });
  if (!r.flags.includes("ci-runner")) throw new Error(JSON.stringify(r));
});

ok("auth-secrets patterns", () => {
  const r = measureSizeRisk({
    numstat: "1\t0\tsrc/auth.ts",
    nameStatus: "M\tsrc/auth.ts",
    prodPatch: "const refresh_token = store.read();\nconst CLIENT_SECRET = env;\n",
    testPatch: "",
    allPaths: ["src/auth.ts"],
  });
  if (!r.flags.includes("auth-secrets")) throw new Error(JSON.stringify(r));
});

ok("auth-secrets flags quoted secret keys in runtime (Skeptic REWORK)", () => {
  // Fake key names only — never real secrets.
  const samples = [
    ["flutter/packages/bungie/lib/oauth.dart", "final t = json['refresh_token'];"],
    ["flutter/packages/bungie/lib/oauth.dart", 'final t = json["access_token"];'],
    ["flutter/packages/storage/lib/prefs.dart", "prefs.remove('refresh_token');"],
    [
      "flutter/packages/bungie/lib/env.dart",
      "final s = Platform.environment['CLIENT_SECRET'];",
    ],
    [
      "flutter/packages/bungie/lib/env.dart",
      "const s = String.fromEnvironment('CLIENT_SECRET');",
    ],
    ["scripts/tool.mjs", "const s = process.env['SESSION_SECRET'];"],
    ["flutter/packages/storage/lib/box.dart", "box.get('token_store');"],
  ];
  for (const [path, line] of samples) {
    const r = measureSizeRisk({
      numstat: `1\t0\t${path}`,
      nameStatus: `M\t${path}`,
      prodPatch: `${line}\n`,
      testPatch: "",
      allPaths: [path],
    });
    if (!r.flags.includes("auth-secrets")) {
      throw new Error(`auth-secrets missed for ${line}: ${JSON.stringify(r)}`);
    }
  }
  const jsonAuth = measureSizeRisk({
    numstat: "1\t0\tflutter/config/auth.json",
    nameStatus: "A\tflutter/config/auth.json",
    // Key name only — value must stay short so gitleaks bungie-client-secret
    // rule (requires ≥12-char secret-looking value) does not fire.
    prodPatch: '{\n  "client_secret": "x"\n}\n',
    testPatch: "",
    allPaths: ["flutter/config/auth.json"],
  });
  if (!jsonAuth.flags.includes("auth-secrets")) {
    throw new Error(
      `auth.json client_secret must flag auth-secrets: ${JSON.stringify(jsonAuth)}`,
    );
  }
});

ok("network-bind includes HttpServer.bind", () => {
  const r = measureSizeRisk({
    numstat: "1\t0\tsrc/server.dart",
    nameStatus: "M\tsrc/server.dart",
    prodPatch: "await HttpServer.bind('127.0.0.1', 0);\n",
    testPatch: "",
    allPaths: ["src/server.dart"],
  });
  if (!r.flags.includes("network-bind")) throw new Error(JSON.stringify(r));
});

ok("dest-write covers Bungie write APIs", () => {
  const r = measureSizeRisk({
    numstat: "1\t0\tsrc/apply.dart",
    nameStatus: "M\tsrc/apply.dart",
    prodPatch: "client.equipItems(...); TransferItem; InsertSocketPlugFree\n",
    testPatch: "",
    allPaths: ["src/apply.dart"],
  });
  if (!r.flags.includes("dest-write")) throw new Error(JSON.stringify(r));
});

ok("dest-write flags any protected-root path in runtime (main rule restored)", () => {
  // Skeptic REWORK: no write-callee required — bare protected roots flag.
  const samples = [
    '"D:\\\\Rips"',
    '"E:\\\\Rips"',
    '"Z:\\\\Media"',
    'r"E:\\Rips"',
    '"E:/Rips"',
    'Directory("D:/RippedDiscs")',
    "'Z:/Media'",
  ];
  for (const s of samples) {
    if (!DEST_DRIVE_RE.test(s) && !/Directory\(/.test(s) && !/^r"/.test(s)) {
      throw new Error(`DEST_DRIVE_RE missed: ${s}`);
    }
    const r = measureSizeRisk({
      numstat: "1\t0\tsrc/path.dart",
      nameStatus: "M\tsrc/path.dart",
      prodPatch: `final p = ${s};\n`,
      testPatch: "",
      allPaths: ["src/path.dart"],
    });
    if (!r.flags.includes("dest-write")) {
      throw new Error(`dest-write missed for ${s}: ${JSON.stringify(r)}`);
    }
  }
});

ok("dest-write covers receiver openWrite + copy callees (Skeptic misses)", () => {
  const samples = [
    "File(r'D:\\\\backup\\\\x').openWrite()",
    "await File('E:/out').copy(dest)",
    "file.copySync(other)",
    "robocopy D:\\\\src D:\\\\dst /MIR",
    "cp -r /Volumes/Media/a /Volumes/Media/b",
    "rsync -a /Volumes/a/ /Volumes/b/",
    "xcopy E:\\\\in E:\\\\out /E",
    "shutil.copy(src, 'Z:/out/x')",
  ];
  for (const s of samples) {
    const r = measureSizeRisk({
      numstat: "1\t0\tsrc/io.dart",
      nameStatus: "M\tsrc/io.dart",
      prodPatch: `${s}\n`,
      testPatch: "",
      allPaths: ["src/io.dart"],
    });
    if (!r.flags.includes("dest-write")) {
      throw new Error(`dest-write missed for ${s}: ${JSON.stringify(r)}`);
    }
  }
});

ok("deletes flag matches .delete / .deleteSync / .rename / .renameSync", () => {
  const samples = [
    "await file.delete();",
    "file.deleteSync();",
    "await file.rename(other);",
    "file.renameSync(other);",
  ];
  for (const s of samples) {
    if (!DELETE_API_RE.test(s)) throw new Error(`DELETE_API_RE missed: ${s}`);
    const r = measureSizeRisk({
      numstat: "1\t0\tsrc/io.dart",
      nameStatus: "M\tsrc/io.dart",
      prodPatch: `${s}\n`,
      testPatch: "",
      allPaths: ["src/io.dart"],
    });
    if (!r.flags.includes("deletes")) {
      throw new Error(`deletes missed for ${s}: ${JSON.stringify(r)}`);
    }
  }
});

ok("deletes flags rm -v -rf / find -exec rm / rimraf.sync (Skeptic gaps)", () => {
  const samples = [
    'rm -v -rf "$target"',
    "rm -rf /tmp/x",
    'find "$dir" -type f -exec rm {} +',
    "rimraf.sync(outDir)",
  ];
  for (const s of samples) {
    const r = measureSizeRisk({
      numstat: "1\t0\tscripts/clean.sh",
      nameStatus: "M\tscripts/clean.sh",
      prodPatch: `${s}\n`,
      testPatch: "",
      allPaths: ["scripts/clean.sh"],
    });
    if (!r.flags.includes("deletes")) {
      throw new Error(`deletes missed for ${s}: ${JSON.stringify(r)}`);
    }
  }
});

ok("LOC alone is Small; any flag sets Medium + reviewRequired (Large reserved)", () => {
  // Stronger than old LOC→Large: Measure 1 never auto-assigns Large from LOC.
  const big = measureSizeRisk({
    numstat: "400\t0\tlib/big.dart",
    nameStatus: "A\tlib/big.dart",
    prodPatch: "x\n",
    testPatch: "",
    allPaths: ["lib/big.dart"],
  });
  if (big.size === "Large") {
    throw new Error(`Large must stay reserved: ${JSON.stringify(big)}`);
  }
  if (big.size !== "Small" || big.reviewRequired) {
    throw new Error(`LOC-only must be Small: ${JSON.stringify(big)}`);
  }
  const flagged = measureSizeRisk({
    numstat: "1\t0\t.github/workflows/ci.yml",
    nameStatus: "M\t.github/workflows/ci.yml",
    prodPatch: "name: CI\n",
    testPatch: "",
    allPaths: [".github/workflows/ci.yml"],
  });
  if (flagged.size !== "Medium" || !flagged.reviewRequired) {
    throw new Error(`flag must be Medium + reviewRequired: ${JSON.stringify(flagged)}`);
  }
});

ok("test-weakening scans +/- lines only (not context)", () => {
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch: [
      "diff --git a/test/a_test.dart b/test/a_test.dart",
      "--- a/test/a_test.dart",
      "+++ b/test/a_test.dart",
      "@@ -1,3 +1,3 @@",
      " expect(find.byType(X), findsOneWidget);",
      "-const a = 1;",
      "+const a = 2;",
      " // context still has findsWidgets nearby in real files sometimes",
    ].join("\n"),
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (r.flags.includes("test-weakening")) {
    throw new Error(`context-only must not flag: ${JSON.stringify(r)}`);
  }
});

ok("test-weakening detects same-finder findsOneWidget→findsWidgets downgrade", () => {
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch: [
      "diff --git a/test/a_test.dart b/test/a_test.dart",
      "--- a/test/a_test.dart",
      "+++ b/test/a_test.dart",
      "@@ -1,1 +1,1 @@",
      "-expect(find.text('X'), findsOneWidget);",
      "+expect(find.text('X'), findsWidgets);",
    ].join("\n"),
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (!r.flags.includes("test-weakening")) throw new Error(JSON.stringify(r));
});

ok("test-weakening does not flag new test file that uses both matchers", () => {
  const testPatch = [
    "diff --git a/test/new_ui_auto_backup_cleanup_ui_test.dart b/test/new_ui_auto_backup_cleanup_ui_test.dart",
    "new file mode 100644",
    "--- /dev/null",
    "+++ b/test/new_ui_auto_backup_cleanup_ui_test.dart",
    "@@ -0,0 +1,4 @@",
    "+expect(find.byKey(cardKey), findsOneWidget);",
    "+expect(find.text('Backup name'), findsWidgets);",
    "+expect(find.byType(ListTile), findsOneWidget);",
    "+expect(find.textContaining('keep'), findsWidgets);",
  ].join("\n");
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nA\ttest/new_ui_auto_backup_cleanup_ui_test.dart",
    prodPatch: "void f() {}",
    testPatch,
    allPaths: ["lib/x.dart", "test/new_ui_auto_backup_cleanup_ui_test.dart"],
  });
  if (r.flags.includes("test-weakening")) {
    throw new Error(`new-file both matchers must not flag: ${JSON.stringify(r)}`);
  }
  if (hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("helper must not treat new-file co-occurrence as downgrade");
  }
});

ok("test-weakening does not flag different finders one→widgets in same hunk", () => {
  // Finder A loses findsOneWidget without a same-finder widgets/nothing add;
  // finder B gains findsWidgets without a same-finder findsOneWidget remove.
  const testPatch = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,2 +1,2 @@",
    "-expect(find.byKey(cardKey), findsOneWidget);",
    "-expect(find.text('Name'), findsNWidgets(2));",
    "+expect(find.byKey(cardKey), findsNWidgets(2));",
    "+expect(find.text('Name'), findsWidgets);",
  ].join("\n");
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch,
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (r.flags.includes("test-weakening")) {
    throw new Error(`different finders must not flag: ${JSON.stringify(r)}`);
  }
  if (hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("helper flagged different-finder swap");
  }
  if (
    extractExpectFinder("expect(find.text('X'), findsOneWidget);", "findsOneWidget") !==
    "find.text('X')"
  ) {
    throw new Error("extractExpectFinder failed for findsOneWidget");
  }
  if (
    extractExpectFinder("expect(find.text('X'), findsWidgets);", "findsWidgets") !==
    "find.text('X')"
  ) {
    throw new Error("extractExpectFinder failed for findsWidgets");
  }
});

ok("test-weakening (a) multi-line expect one→widgets is flagged", () => {
  const testPatch = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,4 +1,4 @@",
    "-expect(",
    "-  find.text('X'),",
    "-  findsOneWidget,",
    "-);",
    "+expect(",
    "+  find.text('X'),",
    "+  findsWidgets,",
    "+);",
  ].join("\n");
  if (!hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("multi-line expect downgrade must flag");
  }
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch,
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (!r.flags.includes("test-weakening")) throw new Error(JSON.stringify(r));
});

ok("test-weakening (b) expect with reason: one→widgets is flagged", () => {
  const testPatch = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,1 +1,1 @@",
    "-expect(find.text('X'), findsOneWidget, reason: 'exact once');",
    "+expect(find.text('X'), findsWidgets, reason: 'at least one');",
  ].join("\n");
  if (!hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("reason: expect downgrade must flag");
  }
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch,
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (!r.flags.includes("test-weakening")) throw new Error(JSON.stringify(r));
});

ok("test-weakening (c) whitespace-only finder differences still flag", () => {
  const testPatch = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,1 +1,1 @@",
    "-expect(find.text( 'X' ), findsOneWidget);",
    "+expect(find.text('X'), findsWidgets);",
  ].join("\n");
  if (!hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("whitespace-normalized finder downgrade must flag");
  }
});

ok("test-weakening (d) same finder across two hunks is flagged", () => {
  const testPatch = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -10,1 +10,0 @@",
    "-expect(find.text('X'), findsOneWidget);",
    "@@ -40,0 +39,1 @@",
    "+expect(find.text('X'), findsWidgets);",
  ].join("\n");
  if (!hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("cross-hunk same-finder downgrade must flag");
  }
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch,
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (!r.flags.includes("test-weakening")) throw new Error(JSON.stringify(r));
});

ok("test-weakening (e) same-finder findsOneWidget→findsNothing is flagged", () => {
  const testPatch = [
    "diff --git a/test/a_test.dart b/test/a_test.dart",
    "--- a/test/a_test.dart",
    "+++ b/test/a_test.dart",
    "@@ -1,1 +1,1 @@",
    "-expect(find.text('X'), findsOneWidget);",
    "+expect(find.text('X'), findsNothing);",
  ].join("\n");
  if (!hasSameFinderOneToWidgetsDowngrade(testPatch)) {
    throw new Error("one→nothing downgrade must flag");
  }
  const r = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/a_test.dart",
    prodPatch: "void f() {}",
    testPatch,
    allPaths: ["lib/x.dart", "test/a_test.dart"],
  });
  if (!r.flags.includes("test-weakening")) throw new Error(JSON.stringify(r));
});

ok("Skeptic MUST1 a–d are red on 51ba4d3e lib and green with fix", () => {
  const cases = {
    multiline: [
      "diff --git a/test/a_test.dart b/test/a_test.dart",
      "--- a/test/a_test.dart",
      "+++ b/test/a_test.dart",
      "@@ -1,4 +1,4 @@",
      "-expect(",
      "-  find.text('X'),",
      "-  findsOneWidget,",
      "-);",
      "+expect(",
      "+  find.text('X'),",
      "+  findsWidgets,",
      "+);",
    ].join("\n"),
    reason: [
      "diff --git a/test/a_test.dart b/test/a_test.dart",
      "--- a/test/a_test.dart",
      "+++ b/test/a_test.dart",
      "@@ -1,1 +1,1 @@",
      "-expect(find.text('X'), findsOneWidget, reason: 'once');",
      "+expect(find.text('X'), findsWidgets, reason: 'any');",
    ].join("\n"),
    whitespace: [
      "diff --git a/test/a_test.dart b/test/a_test.dart",
      "--- a/test/a_test.dart",
      "+++ b/test/a_test.dart",
      "@@ -1,1 +1,1 @@",
      "-expect(find.text( 'X' ), findsOneWidget);",
      "+expect(find.text('X'), findsWidgets);",
    ].join("\n"),
    crossHunk: [
      "diff --git a/test/a_test.dart b/test/a_test.dart",
      "--- a/test/a_test.dart",
      "+++ b/test/a_test.dart",
      "@@ -10,1 +10,0 @@",
      "-expect(find.text('X'), findsOneWidget);",
      "@@ -40,0 +39,1 @@",
      "+expect(find.text('X'), findsWidgets);",
    ].join("\n"),
  };
  for (const [name, patch] of Object.entries(cases)) {
    if (!hasSameFinderOneToWidgetsDowngrade(patch)) {
      throw new Error(`fixed lib missed ${name}`);
    }
  }
  // Inline fixture of pre-fix hasSameFinderOneToWidgetsDowngrade (PR #123 tip
  // 51ba4d3e). That SHA was squash-merged and is unreachable from main / fresh
  // clones, so git show 51ba4d3e:… fails under Actions fetch-depth:0.
  const preFixSameFinderLib = `
export function extractExpectFinder(line, matcher) {
  if (!line || (matcher !== "findsOneWidget" && matcher !== "findsWidgets")) {
    return null;
  }
  const re = new RegExp(
    String.raw\`\\bexpect\\s*\\(\\s*(.+)\\s*,\\s*\${matcher}\\s*\\)\`,
  );
  const m = String(line).match(re);
  if (!m) return null;
  return m[1].replace(/\\s+/g, " ").trim();
}

export function hasSameFinderOneToWidgetsDowngrade(patch) {
  if (!patch) return false;
  let inHunk = false;
  let removed = [];
  let added = [];

  const flush = () => {
    if (!removed.length || !added.length) {
      removed = [];
      added = [];
      return false;
    }
    const oneFinders = new Set();
    for (const line of removed) {
      const f = extractExpectFinder(line, "findsOneWidget");
      if (f) oneFinders.add(f);
    }
    if (!oneFinders.size) {
      removed = [];
      added = [];
      return false;
    }
    for (const line of added) {
      const f = extractExpectFinder(line, "findsWidgets");
      if (f && oneFinders.has(f)) {
        removed = [];
        added = [];
        return true;
      }
    }
    removed = [];
    added = [];
    return false;
  };

  for (const line of patch.split("\\n")) {
    if (/^diff --git /.test(line) || line.startsWith("@@")) {
      if (inHunk && flush()) return true;
      inHunk = line.startsWith("@@");
      continue;
    }
    if (!inHunk) continue;
    if (line.startsWith("---") || line.startsWith("+++")) continue;
    if (line.startsWith("-")) removed.push(line.slice(1));
    else if (line.startsWith("+")) added.push(line.slice(1));
  }
  return inHunk && flush();
}
`.trim();
  const tmp = mkdtempSync(join(tmpdir(), "msr-must1-"));
  try {
    const oldLib = join(tmp, "measure-size-risk-lib.mjs");
    writeFileSync(oldLib, preFixSameFinderLib);
    for (const [name, patch] of Object.entries(cases)) {
      const probe = join(tmp, `probe-${name}.mjs`);
      writeFileSync(
        probe,
        [
          "import { hasSameFinderOneToWidgetsDowngrade } from './measure-size-risk-lib.mjs';",
          `const patch = ${JSON.stringify(patch)};`,
          "const hit = hasSameFinderOneToWidgetsDowngrade(patch);",
          "if (hit) {",
          `  console.error('51ba4d3e must MISS ${name} (red expected)');`,
          "  process.exit(1);",
          "}",
          `console.log('RED 51ba4d3e missed ${name} as expected');`,
        ].join("\n"),
      );
      const red = spawnSync(process.execPath, [probe], {
        encoding: "utf8",
        cwd: tmp,
      });
      if (red.status !== 0) {
        throw new Error(
          `red proof ${name} failed: status=${red.status}\n${red.stdout}\n${red.stderr}`,
        );
      }
    }
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
});

// Pin pre-#123 tip: after #123 merged, origin/main no longer flags new-file
// co-occurrence, so origin/main cannot serve as the red baseline.
ok("new-file both-matchers is red on de1a6f0f lib and green with fix", () => {
  const newFilePatch = [
    "diff --git a/test/brand_new_test.dart b/test/brand_new_test.dart",
    "new file mode 100644",
    "--- /dev/null",
    "+++ b/test/brand_new_test.dart",
    "@@ -0,0 +1,2 @@",
    "+expect(find.byKey(cardKey), findsOneWidget);",
    "+expect(find.text('Backup'), findsWidgets);",
  ].join("\n");
  const input = {
    numstat: "1\t0\tlib/x.dart",
    nameStatus: "M\tlib/x.dart\nA\ttest/brand_new_test.dart",
    prodPatch: "void f() {}",
    testPatch: newFilePatch,
    allPaths: ["lib/x.dart", "test/brand_new_test.dart"],
  };

  const fixed = measureSizeRisk(input);
  if (fixed.flags.includes("test-weakening")) {
    throw new Error(`fixed lib must not flag new file: ${JSON.stringify(fixed)}`);
  }

  const tmp = mkdtempSync(join(tmpdir(), "msr-redgreen-"));
  try {
    const redSrc = execFileSync(
      "git",
      ["show", "de1a6f0f:scripts/ci/measure-size-risk-lib.mjs"],
      { encoding: "utf8" },
    );
    const redLib = join(tmp, "measure-size-risk-lib.mjs");
    const probe = join(tmp, "probe.mjs");
    writeFileSync(redLib, redSrc);
    writeFileSync(
      probe,
      [
        "import { measureSizeRisk } from './measure-size-risk-lib.mjs';",
        `const r = measureSizeRisk(${JSON.stringify(input)});`,
        'if (!r.flags.includes("test-weakening")) {',
        '  console.error("de1a6f0f lib must flag new-file co-occurrence (red expected)");',
        "  console.error(JSON.stringify(r));",
        "  process.exit(1);",
        "}",
        'console.log("RED de1a6f0f flagged test-weakening as expected");',
      ].join("\n"),
    );
    const red = spawnSync(process.execPath, [probe], {
      encoding: "utf8",
      cwd: tmp,
    });
    if (red.status !== 0) {
      throw new Error(
        `red proof failed: status=${red.status}\n${red.stdout}\n${red.stderr}`,
      );
    }
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
});

ok("test-weakening flags deleted test files", () => {
  const r = measureSizeRisk({
    numstat: "0\t10\tlib/x.dart\n0\t20\ttest/old_test.dart",
    nameStatus: "M\tlib/x.dart\nD\ttest/old_test.dart",
    prodPatch: "void f() {}",
    testPatch: "",
    allPaths: ["lib/x.dart", "test/old_test.dart"],
  });
  if (!r.flags.includes("test-weakening")) throw new Error(JSON.stringify(r));
});

ok("migrations scans added and removed lines in non-test prod patch", () => {
  const removedOnly = measureSizeRisk({
    numstat: "0\t1\tlib/store.dart",
    nameStatus: "M\tlib/store.dart",
    prodPatch: [
      "diff --git a/lib/store.dart b/lib/store.dart",
      "--- a/lib/store.dart",
      "+++ b/lib/store.dart",
      "@@ -1 +1 @@",
      '-const schemaVersion = 1;',
      "+const unrelated = 1;",
    ].join("\n"),
    testPatch: "",
    allPaths: ["lib/store.dart"],
  });
  if (!removedOnly.flags.includes("migrations")) {
    throw new Error(`removed schemaVersion must flag: ${JSON.stringify(removedOnly)}`);
  }

  const addedHit = measureSizeRisk({
    numstat: "1\t0\tlib/store.dart",
    nameStatus: "M\tlib/store.dart",
    prodPatch: [
      "diff --git a/lib/store.dart b/lib/store.dart",
      "--- a/lib/store.dart",
      "+++ b/lib/store.dart",
      "@@ -1 +1 @@",
      "-const unrelated = 1;",
      "+const schemaVersion = 2;",
    ].join("\n"),
    testPatch: "",
    allPaths: ["lib/store.dart"],
  });
  if (!addedHit.flags.includes("migrations")) {
    throw new Error(`added schemaVersion must flag: ${JSON.stringify(addedHit)}`);
  }

  const contextOnly = measureSizeRisk({
    numstat: "1\t0\tlib/store.dart",
    nameStatus: "M\tlib/store.dart",
    prodPatch: [
      "diff --git a/lib/store.dart b/lib/store.dart",
      "--- a/lib/store.dart",
      "+++ b/lib/store.dart",
      "@@ -1,3 +1,3 @@",
      " const schemaVersion = 1;",
      "-const a = 1;",
      "+const a = 2;",
    ].join("\n"),
    testPatch: "",
    allPaths: ["lib/store.dart"],
  });
  if (contextOnly.flags.includes("migrations")) {
    throw new Error(`context-only schemaVersion must not flag: ${JSON.stringify(contextOnly)}`);
  }

  const testOnly = measureSizeRisk({
    numstat: "1\t0\tlib/x.dart\n2\t0\ttest/store_test.dart",
    nameStatus: "M\tlib/x.dart\nM\ttest/store_test.dart",
    prodPatch: "void f() { const ok = 1; }\n",
    testPatch: "+expect(schemaVersion, 2);\n+ALTER TABLE foo;\n",
    allPaths: ["lib/x.dart", "test/store_test.dart"],
  });
  if (testOnly.flags.includes("migrations")) {
    throw new Error(`test-only schemaVersion must not flag: ${JSON.stringify(testOnly)}`);
  }

  const bodies = addedOrRemovedBodies(
    "+schemaVersion = 1;\n-migration gone;\n context schemaVersion\n",
  );
  if (!bodies.includes("schemaVersion = 1;")) {
    throw new Error("addedOrRemovedBodies missed + line");
  }
  if (!bodies.includes("migration gone")) {
    throw new Error("addedOrRemovedBodies missed removed line");
  }
  if (bodies.includes("context schemaVersion")) {
    throw new Error("addedOrRemovedBodies kept context line");
  }
});

ok("ci-gate hunks stripped from weakening scan", () => {
  const patch = [
    "diff --git a/scripts/ci/measure-size-risk-lib.mjs b/scripts/ci/measure-size-risk-lib.mjs",
    "--- a/scripts/ci/measure-size-risk-lib.mjs",
    "+++ b/scripts/ci/measure-size-risk-lib.mjs",
    "@@ -1 +1 @@",
    "-old",
    "+skip: true findsOneWidget findsWidgets == >=",
  ].join("\n");
  const stripped = stripCiGateHunks(patch);
  if (stripped.includes("skip: true")) throw new Error("gate hunk not stripped");
  const bodies = addedOrRemovedBodies(stripped);
  if (bodies.includes("skip: true")) throw new Error("bodies still have skip");
});

ok("nested paths must not hide production", () => {
  // Markdown prose is excluded (skill/docs prose is not production code).
  if (!isExcludedFromProduction("flutter/packages/app/README.md")) {
    throw new Error("nested README.md should be excluded as markdown prose");
  }
  if (!isExcludedFromProduction("docs/README.md")) {
    throw new Error("docs/README.md should be excluded");
  }
  if (isExcludedFromProduction("packages/foo/fixtures/loader.dart")) {
    throw new Error("nested fixtures must not hide production");
  }
  // Nested docs/ directories must not hide non-markdown production sources.
  if (isExcludedFromProduction("flutter/packages/app/docs/loader.dart")) {
    throw new Error("nested docs/*.dart must not hide production");
  }
  if (!isExcludedFromProduction("flutter/packages/app/docs/note.md")) {
    throw new Error("nested docs/*.md should be excluded as markdown prose");
  }
  if (isExcludedFromProduction("flutter/packages/app/test/helpers/util.dart")) {
    throw new Error("nested test/ helper without _test suffix must not hide production");
  }
  if (!isExcludedFromProduction("flutter/packages/app/test/foo_test.dart")) {
    throw new Error("named *_test.dart should still be excluded");
  }
});

ok("skill-doc prose with InsertSocketPlugFree / dismantle sets NO write flags", () => {
  const skillPath =
    ".cursor/skills/verify-destiny-flutter/SKILL.md";
  if (!isRootCursorSkillsPath(skillPath)) {
    throw new Error("skill md must be under repo-root .cursor/skills");
  }
  if (!isMarkdownProsePath(skillPath) || !isSkillOrMarkdownProsePath(skillPath)) {
    throw new Error("skill md must be markdown prose");
  }
  if (!isExcludedFromProduction(skillPath)) {
    throw new Error("skill md must be excluded from production ADDED");
  }
  const skillPatch = [
    `diff --git a/${skillPath} b/${skillPath}`,
    `--- a/${skillPath}`,
    `+++ b/${skillPath}`,
    "@@ -1,0 +1,3 @@",
    "+Use InsertSocketPlugFree only.",
    "+Assert no dismantle/delete kinds.",
    "+DeleteItem is banned.",
  ].join("\n");
  const stripped = stripMarkdownProseHunks(skillPatch);
  if (stripped.includes("InsertSocketPlugFree")) {
    throw new Error("skill md hunk must be stripped from write/delete scan");
  }
  if (stripSkillOrMarkdownHunks(skillPatch).includes("InsertSocketPlugFree")) {
    throw new Error("alias stripSkillOrMarkdownHunks must strip skill md");
  }
  const r = measureSizeRisk({
    numstat: `12\t0\t${skillPath}`,
    nameStatus: `M\t${skillPath}`,
    prodPatch: skillPatch,
    testPatch: "",
    allPaths: [skillPath],
  });
  if (r.added !== 0) {
    throw new Error(`skill docs must not count as ADDED: ${JSON.stringify(r)}`);
  }
  if (r.flags.includes("dest-write") || r.flags.includes("deletes")) {
    throw new Error(
      `skill-doc InsertSocketPlugFree/dismantle must set NO write flags: ${JSON.stringify(r)}`,
    );
  }
});

ok("lib Dart with same InsertSocketPlugFree / dismantle tokens still flags", () => {
  const libPath = "flutter/packages/app/lib/src/equip/apply_to_character.dart";
  if (isMarkdownProsePath(libPath) || isSkillOrMarkdownProsePath(libPath)) {
    throw new Error("lib Dart must not be markdown prose");
  }
  if (isExcludedFromProduction(libPath)) {
    throw new Error("lib Dart must count as production");
  }
  const r = measureSizeRisk({
    numstat: `3\t0\t${libPath}`,
    nameStatus: `M\t${libPath}`,
    prodPatch: [
      `diff --git a/${libPath} b/${libPath}`,
      `--- a/${libPath}`,
      `+++ b/${libPath}`,
      "@@ -1,0 +1,3 @@",
      "+Use InsertSocketPlugFree only.",
      "+Assert no dismantle/delete kinds.",
      "+DeleteItem is banned.",
    ].join("\n"),
    testPatch: "",
    allPaths: [libPath],
  });
  if (r.added !== 3) {
    throw new Error(`lib Dart must count ADDED: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("dest-write")) {
    throw new Error(`lib InsertSocketPlugFree must set dest-write: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("deletes")) {
    throw new Error(`lib dismantle/DeleteItem must set deletes: ${JSON.stringify(r)}`);
  }
});

ok("nested lib/.cursor/skills Dart still flags write/delete and counts ADDED", () => {
  // Root-anchor: only ^\.cursor/skills(/|$) — nested paths are production.
  const nested = "lib/.cursor/skills/x.dart";
  if (isRootCursorSkillsPath(nested)) {
    throw new Error("nested lib/.cursor/skills must NOT match root skills path");
  }
  if (isMarkdownProsePath(nested) || isExcludedFromProduction(nested)) {
    throw new Error("nested skills Dart must count as production");
  }
  const r = measureSizeRisk({
    numstat: `2\t0\t${nested}`,
    nameStatus: `M\t${nested}`,
    prodPatch: [
      `diff --git a/${nested} b/${nested}`,
      `--- a/${nested}`,
      `+++ b/${nested}`,
      "@@ -1,0 +1,2 @@",
      "+InsertSocketPlugFree();",
      "+dismantle();",
    ].join("\n"),
    testPatch: "",
    allPaths: [nested],
  });
  if (r.added !== 2) {
    throw new Error(`nested skills Dart must count ADDED: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("dest-write")) {
    throw new Error(`nested skills Dart must set dest-write: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("deletes")) {
    throw new Error(`nested skills Dart must set deletes: ${JSON.stringify(r)}`);
  }
});

ok("skill scripts (.sh) still set dest-write and count ADDED", () => {
  const scriptPath = ".cursor/skills/x/scripts/cleanup.sh";
  if (!isRootCursorSkillsPath(scriptPath)) {
    throw new Error("skill script must be under repo-root .cursor/skills");
  }
  if (isMarkdownProsePath(scriptPath)) {
    throw new Error("skill .sh must not be markdown prose");
  }
  if (isExcludedFromProduction(scriptPath)) {
    throw new Error("skill .sh must count as production ADDED");
  }
  const r = measureSizeRisk({
    numstat: `2\t0\t${scriptPath}`,
    nameStatus: `M\t${scriptPath}`,
    prodPatch: [
      `diff --git a/${scriptPath} b/${scriptPath}`,
      `--- a/${scriptPath}`,
      `+++ b/${scriptPath}`,
      "@@ -1,0 +1,2 @@",
      "+TransferItem vault_pull",
      '+ROOT="D:/verify"',
    ].join("\n"),
    testPatch: "",
    allPaths: [scriptPath],
  });
  if (r.added !== 2) {
    throw new Error(`skill script must count ADDED: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("dest-write")) {
    throw new Error(`skill script TransferItem/D:/ must set dest-write: ${JSON.stringify(r)}`);
  }
});

ok("deleted non-md skill script sets deletes", () => {
  const scriptPath = ".cursor/skills/foo/scripts/cleanup.sh";
  if (isMarkdownProsePath(scriptPath)) {
    throw new Error("cleanup.sh must not be treated as markdown");
  }
  const r = measureSizeRisk({
    numstat: `0\t5\t${scriptPath}`,
    nameStatus: `D\t${scriptPath}`,
    prodPatch: "",
    testPatch: "",
    allPaths: [scriptPath],
  });
  if (!r.flags.includes("deletes")) {
    throw new Error(
      `D\\t skill script must set deletes (gone must not use isExcludedFromProduction): ${JSON.stringify(r)}`,
    );
  }
});

ok("rename lib→skills non-md hunk still sets dest-write", () => {
  // Skip prose hunks only when BOTH a-path and b-path are markdown.
  const patch = [
    "diff --git a/lib/foo.dart b/.cursor/skills/foo.dart",
    "--- a/lib/foo.dart",
    "+++ b/.cursor/skills/foo.dart",
    "@@ -1,0 +1,1 @@",
    "+TransferItem(",
  ].join("\n");
  const stripped = stripMarkdownProseHunks(patch);
  if (!stripped.includes("TransferItem")) {
    throw new Error("rename to non-md skills path must not strip hunk");
  }
  const r = measureSizeRisk({
    numstat: "1\t0\t.cursor/skills/foo.dart",
    nameStatus: "R100\tlib/foo.dart\t.cursor/skills/foo.dart",
    prodPatch: patch,
    testPatch: "",
    allPaths: ["lib/foo.dart", ".cursor/skills/foo.dart"],
  });
  if (!r.flags.includes("dest-write")) {
    throw new Error(`rename lib→skills TransferItem must set dest-write: ${JSON.stringify(r)}`);
  }
});

ok("mixed lib Dart + skill md patch still flags lib dest-write", () => {
  const libPath = "lib/apply.dart";
  const skillMd = ".cursor/skills/verify/SKILL.md";
  const patch = [
    `diff --git a/${libPath} b/${libPath}`,
    `--- a/${libPath}`,
    `+++ b/${libPath}`,
    "@@ -1,0 +1,1 @@",
    "+TransferItem(",
    `diff --git a/${skillMd} b/${skillMd}`,
    `--- a/${skillMd}`,
    `+++ b/${skillMd}`,
    "@@ -1,0 +1,2 @@",
    "+InsertSocketPlugFree only.",
    "+no dismantle/delete.",
  ].join("\n");
  const r = measureSizeRisk({
    numstat: `1\t0\t${libPath}\n2\t0\t${skillMd}`,
    nameStatus: `M\t${libPath}\nM\t${skillMd}`,
    prodPatch: patch,
    testPatch: "",
    allPaths: [libPath, skillMd],
  });
  if (r.added !== 1) {
    throw new Error(`only lib lines count as ADDED: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("dest-write")) {
    throw new Error(`mixed patch must keep lib TransferItem dest-write: ${JSON.stringify(r)}`);
  }
  // Negative: skill md dismantle must be stripped from write/delete scan.
  if (r.flags.includes("deletes")) {
    throw new Error(`skill md dismantle must not set deletes: ${JSON.stringify(r)}`);
  }
});

ok("README Bearer prose does NOT set auth-secrets (Measure 1); runtime still does", () => {
  // Stronger than old md-scan: prose cannot false-flag (Destiny #153 / Measure 1).
  const readme = "README.md";
  if (!isMarkdownProsePath(readme)) throw new Error("README must be markdown");
  if (!isExcludedFromProduction(readme)) {
    throw new Error("README must be excluded from ADDED");
  }
  const mdOnly = measureSizeRisk({
    numstat: `1\t0\t${readme}`,
    nameStatus: `M\t${readme}`,
    prodPatch: [
      `diff --git a/${readme} b/${readme}`,
      `--- a/${readme}`,
      `+++ b/${readme}`,
      "@@ -1,0 +1,1 @@",
      "+Authorization: Bearer abc",
    ].join("\n"),
    testPatch: "",
    allPaths: [readme],
  });
  if (mdOnly.added !== 0) {
    throw new Error(`README must not count ADDED: ${JSON.stringify(mdOnly)}`);
  }
  if (mdOnly.flags.includes("auth-secrets")) {
    throw new Error(
      `README Bearer prose must not set auth-secrets: ${JSON.stringify(mdOnly)}`,
    );
  }
  const runtime = measureSizeRisk({
    numstat: "1\t0\tflutter/packages/bungie/lib/oauth.dart",
    nameStatus: "M\tflutter/packages/bungie/lib/oauth.dart",
    prodPatch: "const refresh_token = raw.refreshToken;\n",
    testPatch: "",
    allPaths: ["flutter/packages/bungie/lib/oauth.dart"],
  });
  if (!runtime.flags.includes("auth-secrets")) {
    throw new Error(
      `runtime refresh_token must still set auth-secrets: ${JSON.stringify(runtime)}`,
    );
  }
});

ok("skill md MemoryTokenStore sets nothing", () => {
  const skillPath = ".cursor/skills/verify-destiny-flutter/SKILL.md";
  if (AUTH_SECRETS_RE.test("MemoryTokenStore + MemoryClientCredentialStore")) {
    throw new Error("MemoryTokenStore must not match AUTH_SECRETS_RE");
  }
  if (!AUTH_SECRETS_RE.test("token_store path") || !AUTH_SECRETS_RE.test("Bearer abc")) {
    throw new Error("AUTH_SECRETS_RE must still match token_store / Bearer");
  }
  const r = measureSizeRisk({
    numstat: `2\t0\t${skillPath}`,
    nameStatus: `M\t${skillPath}`,
    prodPatch: [
      `diff --git a/${skillPath} b/${skillPath}`,
      `--- a/${skillPath}`,
      `+++ b/${skillPath}`,
      "@@ -1,0 +1,2 @@",
      "+Auth uses in-memory MemoryTokenStore.",
      "+Also MemoryClientCredentialStore with synthetic tokens.",
    ].join("\n"),
    testPatch: "",
    allPaths: [skillPath],
  });
  if (r.added !== 0) {
    throw new Error(`skill md must not count ADDED: ${JSON.stringify(r)}`);
  }
  if (r.flags.length !== 0) {
    throw new Error(
      `skill md MemoryTokenStore must set nothing: ${JSON.stringify(r)}`,
    );
  }
});

ok("rename lib→skill md (no write tokens) sets deletes + reviewRequired", () => {
  // (a) R100\tlib/foo.dart\t.cursor/skills/foo.md — hide-in-prose move.
  const oldPath = "lib/foo.dart";
  const newPath = ".cursor/skills/foo.md";
  if (!isNonMarkdownToMarkdownMove(oldPath, newPath)) {
    throw new Error("non-md→skill-md must be detected as hide-in-prose move");
  }
  const parsed = parseNumstatRenamePath(`${oldPath} => ${newPath}`);
  if (!parsed || parsed[0] !== oldPath || parsed[1] !== newPath) {
    throw new Error(`parseNumstatRenamePath failed: ${JSON.stringify(parsed)}`);
  }
  const brace = parseNumstatRenamePath("lib/{foo.dart => bar.md}");
  if (!brace || brace[0] !== "lib/foo.dart" || brace[1] !== "lib/bar.md") {
    throw new Error(`brace rename parse failed: ${JSON.stringify(brace)}`);
  }
  const r = measureSizeRisk({
    numstat: `0\t0\t${oldPath} => ${newPath}`,
    nameStatus: `R100\t${oldPath}\t${newPath}`,
    prodPatch: "", // no write tokens
    testPatch: "",
    allPaths: [oldPath, newPath],
  });
  if (r.added !== 0) {
    throw new Error(`hide-in-prose rename must not count ADDED: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("deletes")) {
    throw new Error(`R100 lib→skill md must set deletes: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error(`R100 lib→skill md must set reviewRequired: ${JSON.stringify(r)}`);
  }
  // Negative: no dest-write without write tokens.
  if (r.flags.includes("dest-write")) {
    throw new Error(`tokenless rename must not set dest-write: ${JSON.stringify(r)}`);
  }
});

ok("rename lib→docs md (no write tokens) sets deletes + reviewRequired", () => {
  // (b) R100\tlib/foo.dart\tdocs/foo.md
  const oldPath = "lib/foo.dart";
  const newPath = "docs/foo.md";
  const r = measureSizeRisk({
    numstat: `0\t0\t${oldPath} => ${newPath}`,
    nameStatus: `R100\t${oldPath}\t${newPath}`,
    prodPatch: "",
    testPatch: "",
    allPaths: [oldPath, newPath],
  });
  if (r.added !== 0) {
    throw new Error(`lib→docs md must not count ADDED: ${JSON.stringify(r)}`);
  }
  if (!r.flags.includes("deletes")) {
    throw new Error(`R100 lib→docs md must set deletes: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error(`R100 lib→docs md must set reviewRequired: ${JSON.stringify(r)}`);
  }
});

ok("md→md rename sets no deletes (negative control)", () => {
  // R100\tdocs/a.md\tdocs/b.md — prose-to-prose is not a hidden code delete.
  const oldPath = "docs/a.md";
  const newPath = "docs/b.md";
  if (isNonMarkdownToMarkdownMove(oldPath, newPath)) {
    throw new Error("md→md must not be treated as non-md→md move");
  }
  const r = measureSizeRisk({
    numstat: `0\t0\t${oldPath} => ${newPath}`,
    nameStatus: `R100\t${oldPath}\t${newPath}`,
    prodPatch: "",
    testPatch: "",
    allPaths: [oldPath, newPath],
  });
  if (r.flags.includes("deletes")) {
    throw new Error(`md→md rename must set no deletes: ${JSON.stringify(r)}`);
  }
  if (r.reviewRequired) {
    throw new Error(`md→md rename must not require review: ${JSON.stringify(r)}`);
  }
});

ok("brace-form numstat rename lib→md (no write tokens) sets deletes + reviewRequired", () => {
  // Numstat brace path only — isolate parseNumstatRenamePath → gone.
  // lib/{foo.dart => foo.md} → old lib/foo.dart (non-md), new lib/foo.md.
  const braceField = "lib/{foo.dart => foo.md}";
  const parsed = parseNumstatRenamePath(braceField);
  if (!parsed || parsed[0] !== "lib/foo.dart" || parsed[1] !== "lib/foo.md") {
    throw new Error(`brace numstat parse failed: ${JSON.stringify(parsed)}`);
  }
  if (!isNonMarkdownToMarkdownMove(parsed[0], parsed[1])) {
    throw new Error("brace rename must be non-md→md");
  }
  const r = measureSizeRisk({
    numstat: `0\t0\t${braceField}`,
    nameStatus: "",
    prodPatch: "",
    testPatch: "",
    allPaths: parsed,
  });
  if (!r.flags.includes("deletes")) {
    throw new Error(`brace numstat lib→md must set deletes: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error(`brace numstat lib→md must set reviewRequired: ${JSON.stringify(r)}`);
  }
  if (r.flags.includes("dest-write")) {
    throw new Error(`tokenless brace rename must not set dest-write: ${JSON.stringify(r)}`);
  }
});

ok("R096 name-status rename lib→docs md (no write tokens) sets deletes + reviewRequired", () => {
  // Score under 100 — name-status R### branch (numstat has no => rename).
  const oldPath = "lib/foo.dart";
  const newPath = "docs/foo.md";
  const r = measureSizeRisk({
    numstat: `0\t0\t${newPath}`,
    nameStatus: `R096\t${oldPath}\t${newPath}`,
    prodPatch: "",
    testPatch: "",
    allPaths: [oldPath, newPath],
  });
  if (!r.flags.includes("deletes")) {
    throw new Error(`R096 lib→docs md must set deletes: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error(`R096 lib→docs md must set reviewRequired: ${JSON.stringify(r)}`);
  }
  if (r.flags.includes("dest-write")) {
    throw new Error(`tokenless R096 rename must not set dest-write: ${JSON.stringify(r)}`);
  }
});

ok("R096 md→md rename sets no deletes (negative control)", () => {
  const oldPath = "docs/a.md";
  const newPath = "docs/b.md";
  if (isNonMarkdownToMarkdownMove(oldPath, newPath)) {
    throw new Error("R096 md→md must not be treated as non-md→md move");
  }
  const r = measureSizeRisk({
    numstat: `0\t0\t${newPath}`,
    nameStatus: `R096\t${oldPath}\t${newPath}`,
    prodPatch: "",
    testPatch: "",
    allPaths: [oldPath, newPath],
  });
  if (r.flags.includes("deletes")) {
    throw new Error(`R096 md→md rename must set no deletes: ${JSON.stringify(r)}`);
  }
  if (r.reviewRequired) {
    throw new Error(`R096 md→md rename must not require review: ${JSON.stringify(r)}`);
  }
});

ok("missing base fails closed", () => {
  let threw = false;
  try {
    resolveBase("refs/does-not-exist-size-risk");
  } catch {
    threw = true;
  }
  if (!threw) throw new Error("expected throw");
});

ok("resolveMergeBase uses git merge-base(HEAD, preferred)", () => {
  const calls = [];
  const sha = resolveMergeBase("origin/main", {
    sh: (c) => {
      calls.push(c);
      if (c.startsWith("git rev-parse --verify")) return "origin/main";
      if (c.startsWith("git merge-base")) return "abc123mergebase";
      throw new Error(`unexpected sh: ${c}`);
    },
    head: "HEAD",
  });
  if (sha !== "abc123mergebase") throw new Error(`got ${sha}`);
  if (!calls.some((c) => c === "git merge-base HEAD origin/main")) {
    throw new Error(`merge-base not called: ${JSON.stringify(calls)}`);
  }
});

ok("resolveMergeBase fails closed when merge-base missing", () => {
  let threw = false;
  try {
    resolveMergeBase("origin/main", {
      sh: (c) => {
        if (c.startsWith("git rev-parse --verify")) return "origin/main";
        throw new Error("no merge-base");
      },
    });
  } catch {
    threw = true;
  }
  if (!threw) throw new Error("expected throw");
});

ok("refuse when merge-base equals HEAD and PR diff is non-empty", () => {
  const sha = "abc111same";
  let threw = false;
  let message = "";
  try {
    refuseIfMergeBaseEqualsHeadUnlessEmpty({
      mergeBase: sha,
      headSha: sha,
      nameStatus: "M\tlib/foo.dart",
    });
  } catch (err) {
    threw = true;
    message = err instanceof Error ? err.message : String(err);
  }
  if (!threw) throw new Error("expected refuse for non-empty PR");
  if (!message.includes("merge-base equals HEAD")) {
    throw new Error(`message missing refuse reason: ${message}`);
  }
  // Negative: distinct merge-base must not refuse.
  refuseIfMergeBaseEqualsHeadUnlessEmpty({
    mergeBase: "aaa",
    headSha: "bbb",
    nameStatus: "M\tlib/foo.dart",
  });
});

ok("allow empty PR when merge-base equals HEAD", () => {
  const sha = "abc222empty";
  refuseIfMergeBaseEqualsHeadUnlessEmpty({
    mergeBase: sha,
    headSha: sha,
    nameStatus: "",
  });
  refuseIfMergeBaseEqualsHeadUnlessEmpty({
    mergeBase: sha,
    headSha: sha,
    nameStatus: "   \n",
  });
  // Negative: whitespace-only is empty; a real path must still refuse.
  let threw = false;
  try {
    refuseIfMergeBaseEqualsHeadUnlessEmpty({
      mergeBase: sha,
      headSha: sha,
      nameStatus: "A\tdocs/note.md",
    });
  } catch {
    threw = true;
  }
  if (!threw) throw new Error("expected refuse for non-empty name-status");
});

ok("test-exemption + REVIEW_REQUIRED when refactor-only used (prod+test)", () => {
  const hang = new Set([
    "flutter/packages/ui_flutter/test/entity_info_capture_canvas_test.dart",
  ]);
  const r = measureSizeRisk({
    numstat:
      "2\t0\tflutter/packages/domain/lib/foo.dart\n1\t1\tflutter/packages/domain/test/foo_test.dart",
    nameStatus:
      "M\tflutter/packages/domain/lib/foo.dart\nM\tflutter/packages/domain/test/foo_test.dart",
    prodPatch: "+int x = 1;\n",
    testPatch: "-expect(1, 1);\n+expect(1, 2);\n",
    allPaths: [
      "flutter/packages/domain/lib/foo.dart",
      "flutter/packages/domain/test/foo_test.dart",
    ],
    labels: ["refactor-only", "risk/test-exemption"],
    hangExemptPaths: hang,
  });
  if (!r.flags.includes("test-exemption")) {
    throw new Error(`expected test-exemption in FLAGS: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error("refactor-only exemption must set REVIEW_REQUIRED=true");
  }
});

ok("test-exemption + REVIEW_REQUIRED when golden-change exemption used", () => {
  const testPath =
    "flutter/packages/ui_flutter/test/pixel_test.dart";
  const r = measureSizeRisk({
    numstat: `1\t0\tflutter/packages/domain/lib/foo.dart\n1\t1\t${testPath}`,
    nameStatus: `M\tflutter/packages/domain/lib/foo.dart\nM\t${testPath}`,
    prodPatch: "+int y = 2;\n",
    testPatch: [
      `diff --git a/${testPath} b/${testPath}`,
      `--- a/${testPath}`,
      `+++ b/${testPath}`,
      "@@ -1 +1 @@",
      "-matchesGoldenFile('goldens/a.png');",
      "+matchesGoldenFile('goldens/b.png');",
    ].join("\n"),
    allPaths: ["flutter/packages/domain/lib/foo.dart", testPath],
    labels: ["golden-change", "risk/test-exemption"],
    hangExemptPaths: new Set(),
  });
  if (!r.flags.includes("test-exemption")) {
    throw new Error(`expected test-exemption: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error("golden-change exemption must set REVIEW_REQUIRED=true");
  }
});

ok("test-exemption + REVIEW_REQUIRED when hang-listed test is changed", () => {
  const hangPath =
    "flutter/packages/ui_flutter/test/entity_info_capture_canvas_test.dart";
  const r = measureSizeRisk({
    numstat: `1\t0\tflutter/packages/domain/lib/foo.dart\n1\t1\t${hangPath}`,
    nameStatus: `M\tflutter/packages/domain/lib/foo.dart\nM\t${hangPath}`,
    prodPatch: "+int z = 3;\n",
    testPatch: `diff --git a/${hangPath} b/${hangPath}\n@@ -1 +1 @@\n-old\n+new\n`,
    allPaths: ["flutter/packages/domain/lib/foo.dart", hangPath],
    labels: ["risk/test-exemption"],
    hangExemptPaths: new Set([hangPath]),
  });
  if (!r.flags.includes("test-exemption")) {
    throw new Error(`expected test-exemption for hang-list: ${JSON.stringify(r)}`);
  }
  if (!r.reviewRequired) {
    throw new Error("hang-listed test change must set REVIEW_REQUIRED=true");
  }
});

// Piggyback (no .github edit): run out-writer guard self-test here.
{
  const r = spawnSync(
    process.execPath,
    ["test/ci/check-benchmark-out-writers.self-test.mjs"],
    { encoding: "utf8" },
  );
  if (r.status !== 0) {
    console.error(r.stdout || "");
    console.error(r.stderr || "");
    throw new Error("check-benchmark-out-writers.self-test failed");
  }
  console.log("PASS nested check-benchmark-out-writers.self-test");
}

// Piggyback (no .github edit): Measure 1 golden cases (DBD-79).
{
  const r = spawnSync(
    process.execPath,
    ["test/ci/measure1-golden.self-test.mjs"],
    { encoding: "utf8" },
  );
  if (r.status !== 0) {
    console.error(r.stdout || "");
    console.error(r.stderr || "");
    throw new Error("measure1-golden.self-test failed");
  }
  console.log("PASS nested measure1-golden.self-test");
}

console.log("size-risk self-test: ok");
