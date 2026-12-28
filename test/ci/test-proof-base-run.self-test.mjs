#!/usr/bin/env node
/**
 * Fixtures for scripts/ci/test-proof-base-run{,-lib}.mjs.
 * Includes a temp-git e2e with real `dart test` proving:
 *   - weak test (passes on base) → CLI red
 *   - red-first test (fails on base) → CLI green
 */
import { execFileSync, execSync, spawnSync } from "node:child_process";
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  GOLDEN_CHANGE_LABEL,
  HANG_EXEMPT_TEST_BASENAMES,
  REFACTOR_ONLY_LABEL,
  buildTestArgv,
  groupTestsByPackage,
  hasLabel,
  interpretProofResult,
  isDartTestFile,
  isGoldenOnlyTestDiff,
  isTestSupportPath,
  parseNameStatus,
  resolveTestContext,
  runProofOnWorktree,
  selectProofTargets,
  summarizeProof,
} from "../../scripts/ci/test-proof-base-run-lib.mjs";
import { main as testProofMain } from "../../scripts/ci/test-proof-base-run.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("hasLabel matches case-insensitively", () => {
  if (!hasLabel(["Refactor-Only"], REFACTOR_ONLY_LABEL)) {
    throw new Error("expected refactor-only");
  }
  if (hasLabel(["other"], REFACTOR_ONLY_LABEL)) {
    throw new Error("unexpected match");
  }
});

ok("parseNameStatus handles A/M/D/R", () => {
  const entries = parseNameStatus(
    [
      "A\tflutter/packages/domain/test/a_test.dart",
      "M\tflutter/packages/domain/test/b_test.dart",
      "D\tflutter/packages/domain/test/c_test.dart",
      "R100\tflutter/packages/domain/test/old_test.dart\tflutter/packages/domain/test/new_test.dart",
    ].join("\n"),
  );
  if (entries.length !== 4) throw new Error(JSON.stringify(entries));
  if (entries[3].path !== "flutter/packages/domain/test/new_test.dart") {
    throw new Error(JSON.stringify(entries[3]));
  }
});

ok("isDartTestFile / isTestSupportPath", () => {
  if (!isDartTestFile("flutter/packages/domain/test/foo_test.dart")) {
    throw new Error("test file");
  }
  if (isDartTestFile("flutter/packages/domain/lib/foo.dart")) {
    throw new Error("not a test");
  }
  if (
    !isTestSupportPath("flutter/packages/domain/test/helpers/fixture.dart")
  ) {
    throw new Error("support");
  }
  if (isTestSupportPath("flutter/packages/domain/test/foo_test.dart")) {
    throw new Error("test file is not support");
  }
});

ok("isGoldenOnlyTestDiff detects golden-only hunks", () => {
  const diff = [
    "diff --git a/flutter/packages/ui_flutter/test/x_test.dart b/flutter/packages/ui_flutter/test/x_test.dart",
    "--- a/flutter/packages/ui_flutter/test/x_test.dart",
    "+++ b/flutter/packages/ui_flutter/test/x_test.dart",
    "@@ -1,2 +1,2 @@",
    "-    await expectLater(find.byType(Foo), matchesGoldenFile('goldens/a.png'));",
    "+    await expectLater(find.byType(Foo), matchesGoldenFile('goldens/b.png'));",
  ].join("\n");
  if (!isGoldenOnlyTestDiff(diff)) throw new Error("expected golden-only");
  const mixed = [
    "@@ -1,2 +1,2 @@",
    "-    expect(x, 1);",
    "+    expect(x, 2);",
  ].join("\n");
  if (isGoldenOnlyTestDiff(mixed)) throw new Error("not golden-only");
});

ok("selectProofTargets: refactor-only skips", () => {
  const r = selectProofTargets({
    entries: [
      { status: "A", path: "flutter/packages/domain/test/a_test.dart" },
    ],
    labels: [REFACTOR_ONLY_LABEL],
  });
  if (!r.skip || !String(r.reason).includes(REFACTOR_ONLY_LABEL)) {
    throw new Error(JSON.stringify(r));
  }
});

ok("selectProofTargets: deleted tests ignored; no targets → skip", () => {
  const r = selectProofTargets({
    entries: [
      { status: "D", path: "flutter/packages/domain/test/a_test.dart" },
    ],
    labels: [],
  });
  if (!r.skip) throw new Error(JSON.stringify(r));
});

ok("selectProofTargets: hang-exempt excluded", () => {
  const name = [...HANG_EXEMPT_TEST_BASENAMES][0];
  const r = selectProofTargets({
    entries: [
      {
        status: "M",
        path: `flutter/packages/ui_flutter/test/${name}`,
      },
    ],
    labels: [],
  });
  if (!r.skip) throw new Error("hang-only should skip");
  if (!r.exemptFiles.some((e) => e.path.endsWith(name))) {
    throw new Error(JSON.stringify(r.exemptFiles));
  }
});

ok("selectProofTargets: golden-only + golden-change exempt", () => {
  const path = "flutter/packages/ui_flutter/test/pixel_test.dart";
  const r = selectProofTargets({
    entries: [{ status: "M", path }],
    labels: [GOLDEN_CHANGE_LABEL],
    readFileDiff: () =>
      [
        "@@ -1 +1 @@",
        "-matchesGoldenFile('goldens/a.png');",
        "+matchesGoldenFile('goldens/b.png');",
      ].join("\n"),
  });
  if (!r.skip) throw new Error(JSON.stringify(r));
  if (!r.exemptFiles.some((e) => e.path === path)) {
    throw new Error(JSON.stringify(r.exemptFiles));
  }
});

ok("selectProofTargets: added test is a proof target", () => {
  const path = "flutter/packages/domain/test/new_feature_test.dart";
  const r = selectProofTargets({
    entries: [
      { status: "A", path },
      {
        status: "A",
        path: "flutter/packages/domain/test/helpers/new_helper.dart",
      },
    ],
    labels: [],
  });
  if (r.skip) throw new Error(JSON.stringify(r));
  if (!r.testFiles.includes(path)) throw new Error(JSON.stringify(r));
  if (
    !r.supportFiles.includes(
      "flutter/packages/domain/test/helpers/new_helper.dart",
    )
  ) {
    throw new Error(JSON.stringify(r.supportFiles));
  }
});

ok("resolveTestContext: domain → dart; ui_flutter → flutter; tool → dart", () => {
  const d = resolveTestContext("flutter/packages/domain/test/a_test.dart", {
    readPubspec: () => "name: x\ndependencies: {}\n",
  });
  if (d.kind !== "dart" || d.packageCwd !== "flutter/packages/domain") {
    throw new Error(JSON.stringify(d));
  }
  const f = resolveTestContext(
    "flutter/packages/ui_flutter/test/a_test.dart",
    {
      readPubspec: () => "dependencies:\n  flutter:\n    sdk: flutter\n",
    },
  );
  if (f.kind !== "flutter") throw new Error(JSON.stringify(f));
  const t = resolveTestContext("flutter/tool/test/scan_test.dart");
  if (t.packageCwd !== "flutter" || t.kind !== "dart") {
    throw new Error(JSON.stringify(t));
  }
});

ok("buildTestArgv / interpretProofResult / summarizeProof", () => {
  const argv = buildTestArgv({
    kind: "dart",
    testArgs: ["test/a_test.dart"],
  });
  if (argv.join(" ") !== "dart test test/a_test.dart") {
    throw new Error(argv.join(" "));
  }
  if (!interpretProofResult({ status: 1 }).proved) {
    throw new Error("compile/fail should prove");
  }
  if (!interpretProofResult({ status: 0 }).passedOnBase) {
    throw new Error("pass on base is weak");
  }
  const s = summarizeProof([
    { path: "a_test.dart", passedOnBase: true },
    { path: "b_test.dart", passedOnBase: false },
  ]);
  if (s.ok || s.weak.length !== 1) throw new Error(JSON.stringify(s));
});

ok("runProofOnWorktree names weak files", () => {
  const summary = runProofOnWorktree({
    testFiles: [
      "flutter/packages/domain/test/weak_test.dart",
      "flutter/packages/domain/test/strong_test.dart",
    ],
    worktreeRoot: "/tmp/unused",
    readPubspec: () => "dependencies: {}\n",
    runInPackage: ({ repoTestPath }) => ({
      status: repoTestPath.includes("weak") ? 0 : 1,
    }),
  });
  if (summary.ok) throw new Error("expected fail");
  if (!summary.message.includes("weak_test.dart")) {
    throw new Error(summary.message);
  }
  if (!summary.message.includes("passed on base")) {
    throw new Error(summary.message);
  }
});

ok("groupTestsByPackage groups by package", () => {
  const g = groupTestsByPackage(
    [
      "flutter/packages/domain/test/a_test.dart",
      "flutter/packages/domain/test/b_test.dart",
    ],
    { readPubspec: () => "dependencies: {}\n" },
  );
  if (g.length !== 1 || g[0].testArgs.length !== 2) {
    throw new Error(JSON.stringify(g));
  }
});

/** Build a minimal dart package git repo for e2e proof. */
function buildFixtureRepo(kind) {
  const dir = mkdtempSync(join(tmpdir(), `test-proof-${kind}-`));
  const sh = (args) =>
    execFileSync("git", args, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 16 * 1024 * 1024,
    }).trim();
  const write = (rel, body) => {
    const abs = join(dir, rel);
    mkdirSync(dirname(abs), { recursive: true });
    writeFileSync(abs, body);
  };

  // Copy resolve + proof scripts so CLI can run inside the fixture.
  mkdirSync(join(dir, "scripts/ci"), { recursive: true });
  for (const f of [
    "test-proof-base-run.mjs",
    "test-proof-base-run-lib.mjs",
    "sizeRiskResolve.mjs",
  ]) {
    copyFileSync(join(REPO_ROOT, "scripts/ci", f), join(dir, "scripts/ci", f));
  }

  write(
    "flutter/pubspec.yaml",
    [
      "name: fixture_workspace",
      "publish_to: none",
      "environment:",
      "  sdk: ^3.5.0",
      "workspace:",
      "  - packages/demo",
      "",
    ].join("\n"),
  );
  write(
    "flutter/packages/demo/pubspec.yaml",
    [
      "name: demo",
      "publish_to: none",
      "resolution: workspace",
      "environment:",
      "  sdk: ^3.5.0",
      "dependencies: {}",
      "dev_dependencies:",
      "  test: ^1.25.0",
      "",
    ].join("\n"),
  );
  write(
    "flutter/packages/demo/lib/demo.dart",
    ["int add(int a, int b) => a + b;", ""].join("\n"),
  );
  write("flutter/packages/demo/test/.gitkeep", "");

  sh(["init"]);
  sh(["config", "user.email", "test-proof@test.local"]);
  sh(["config", "user.name", "test-proof"]);
  sh(["add", "-A"]);
  sh(["commit", "-m", "base"]);
  const base = sh(["rev-parse", "HEAD"]);
  // Simulate origin/main at the base commit; feature commits advance HEAD.
  sh(["branch", "-f", "main", base]);
  sh(["checkout", "-B", "feature"]);

  if (kind === "weak") {
    // Test that ALREADY holds on base production → must turn job red.
    write(
      "flutter/packages/demo/test/add_test.dart",
      [
        "import 'package:demo/demo.dart';",
        "import 'package:test/test.dart';",
        "",
        "void main() {",
        "  test('add 1+1 is 2 (passes on base — weak)', () {",
        "    expect(add(1, 1), 2);",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
  } else if (kind === "red-first") {
    // Production change + test that fails on base add().
    write(
      "flutter/packages/demo/lib/demo.dart",
      ["int add(int a, int b) => a * b;", ""].join("\n"),
    );
    write(
      "flutter/packages/demo/test/add_test.dart",
      [
        "import 'package:demo/demo.dart';",
        "import 'package:test/test.dart';",
        "",
        "void main() {",
        "  test('add becomes multiply (fails on base)', () {",
        "    expect(add(2, 3), 6);",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
  } else {
    throw new Error(`unknown kind ${kind}`);
  }

  sh(["add", "-A"]);
  sh(["commit", "-m", kind]);
  return { dir, base, sh };
}

ok("e2e: weak test that passes on base turns CLI red", () => {
  const { dir } = buildFixtureRepo("weak");
  try {
    // Pub get runs inside the base worktree via the CLI (do not skip).
    const r = spawnSync(
      process.execPath,
      ["scripts/ci/test-proof-base-run.mjs", "main"],
      {
        cwd: dir,
        encoding: "utf8",
        env: {
          ...process.env,
          GITHUB_EVENT_NAME: "pull_request",
          PR_LABELS: "",
        },
      },
    );
    if (r.status === 0) {
      throw new Error(
        `weak fixture must exit non-zero;\nstdout=${r.stdout}\nstderr=${r.stderr}`,
      );
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    if (!/passed on base/i.test(out) && !/FAIL/i.test(out)) {
      throw new Error(`expected fail message;\n${out}`);
    }
    if (!out.includes("add_test.dart")) {
      throw new Error(`must name weak file;\n${out}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("e2e: red-first test that fails on base turns CLI green", () => {
  const { dir } = buildFixtureRepo("red-first");
  try {
    const r = spawnSync(
      process.execPath,
      ["scripts/ci/test-proof-base-run.mjs", "main"],
      {
        cwd: dir,
        encoding: "utf8",
        env: {
          ...process.env,
          GITHUB_EVENT_NAME: "pull_request",
          PR_LABELS: "",
        },
      },
    );
    if (r.status !== 0) {
      throw new Error(
        `red-first fixture must exit 0;\nstatus=${r.status}\nstdout=${r.stdout}\nstderr=${r.stderr}`,
      );
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    if (!/OK/i.test(out) && !/failed on base/i.test(out)) {
      throw new Error(`expected OK proof message;\n${out}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("CLI skips on non-pull_request events", () => {
  const r = testProofMain({
    eventName: "push",
    repoRoot: REPO_ROOT,
    throwOnFail: true,
  });
  if (!r.skipped) throw new Error(JSON.stringify(r));
});

ok("CLI refactor-only label skips without worktree", () => {
  const { dir } = buildFixtureRepo("weak");
  try {
    const result = testProofMain({
      eventName: "pull_request",
      repoRoot: dir,
      preferredBase: "main",
      labels: [REFACTOR_ONLY_LABEL],
      skipPubGet: true,
      throwOnFail: true,
      git: (args, cwd = dir) =>
        execFileSync("git", args, {
          cwd,
          encoding: "utf8",
          maxBuffer: 16 * 1024 * 1024,
        }).trim(),
    });
    if (!result.skipped) throw new Error(JSON.stringify(result));
    if (!String(result.reason).includes(REFACTOR_ONLY_LABEL)) {
      throw new Error(JSON.stringify(result));
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

console.log("\nAll test-proof self-tests passed.");
