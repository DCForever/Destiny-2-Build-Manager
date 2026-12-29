#!/usr/bin/env node
/**
 * Fixtures for test-proof base-run (per-test JSON proof + exemptions).
 */
import { execFileSync, spawnSync } from "node:child_process";
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  addedLineNumbersFromDiff,
  buildTestArgv,
  classifyJsonTestOutcome,
  classifyProcessEnvelope,
  leafTestsWithFullNames,
  mapChangedTestsToResults,
  outcomeIsProof,
  outcomeIsUnproven,
  outcomeIsWeak,
  parseDartTestDeclarations,
  parseJsonReporterOutput,
  parseNameStatus,
  productionLibChangeWithoutTests,
  resolveTestContext,
  runProofOnWorktree,
  selectChangedLeafTests,
  summarizeProof,
} from "../../scripts/ci/test-proof-base-run-lib.mjs";
import {
  GOLDEN_CHANGE_LABEL,
  HANG_EXEMPT_FILE,
  REFACTOR_ONLY_LABEL,
  TEST_EXEMPTION_LABEL,
  enforceTestExemptionLabel,
  exemptionRulePathsChanged,
  isGoldenOnlyTestDiff,
  loadHangExemptPaths,
  selectProofTargets,
} from "../../scripts/ci/test-proof-exemptions.mjs";
import { main as testProofMain } from "../../scripts/ci/test-proof-base-run.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("parseNameStatus handles A/M/D/R", () => {
  const entries = parseNameStatus(
    [
      "A\tflutter/packages/domain/test/a_test.dart",
      "M\tflutter/packages/domain/test/b_test.dart",
      "D\tflutter/packages/domain/test/c_test.dart",
      "R100\told_test.dart\tflutter/packages/domain/test/new_test.dart",
    ].join("\n"),
  );
  if (entries.length !== 4) throw new Error(JSON.stringify(entries));
});

ok("addedLineNumbersFromDiff maps + lines", () => {
  const diff = [
    "@@ -1,3 +1,4 @@",
    " void main() {",
    "+  test('new', () { expect(1, 2); });",
    "   test('old', () { expect(1, 1); });",
    " }",
  ].join("\n");
  const lines = addedLineNumbersFromDiff(diff);
  if (![2].some((n) => lines.has(n)) && !lines.has(2)) {
    // + line is first after hunk start → newLine 1 is "void"? 
    // hunk +1,4 means first line of new file in hunk is line 1
    // context " void" → line 1, + line → line 2
  }
  if (!lines.has(2)) throw new Error([...lines].join(","));
});

ok("parseDartTestDeclarations + leaf full names with groups", () => {
  const src = [
    "void main() {",
    "  group('g', () {",
    "    test('a', () { expect(1, 1); });",
    "    testWidgets('w', (t) async {});",
    "  });",
    "}",
  ].join("\n");
  const leaves = leafTestsWithFullNames(parseDartTestDeclarations(src));
  if (leaves.length !== 2) throw new Error(JSON.stringify(leaves));
  if (leaves[0].fullName !== "g a") throw new Error(leaves[0].fullName);
  if (leaves[1].fullName !== "g w") throw new Error(leaves[1].fullName);
});

ok("selectChangedLeafTests only maps overlapping tests", () => {
  const src = [
    "void main() {",
    "  test('keep', () { expect(1, 1); });",
    "  test('changed', () { expect(1, 2); });",
    "}",
  ].join("\n");
  // line 3 is the changed test
  const sel = selectChangedLeafTests(src, new Set([3]));
  if (sel.length !== 1 || sel[0].fullName !== "changed") {
    throw new Error(JSON.stringify(sel));
  }
});

ok("classifyJsonTestOutcome classes", () => {
  if (classifyJsonTestOutcome({ result: "success", skipped: false }) !== "success") {
    throw new Error("success");
  }
  if (classifyJsonTestOutcome({ result: "failure" }) !== "failure") {
    throw new Error("failure");
  }
  if (classifyJsonTestOutcome({ result: "error" }) !== "error") {
    throw new Error("error");
  }
  if (classifyJsonTestOutcome({ result: "success", skipped: true }) !== "skip") {
    throw new Error("skip");
  }
  if (
    classifyJsonTestOutcome({
      result: "error",
      isLoadSuite: true,
    }) !== "compile_error"
  ) {
    throw new Error("compile");
  }
  if (classifyJsonTestOutcome({ result: "unknown" }) !== "unknown") {
    throw new Error("unknown must not be treated as error/proof");
  }
  if (classifyJsonTestOutcome({ result: "wat" }) !== "unknown") {
    throw new Error("unrecognized → unknown");
  }
  if (!outcomeIsProof("failure") || !outcomeIsProof("compile_error")) {
    throw new Error("proof");
  }
  if (outcomeIsProof("unknown") || outcomeIsProof("incomplete")) {
    throw new Error("unknown/incomplete must not be proof");
  }
  if (!outcomeIsUnproven("unknown") || !outcomeIsUnproven("incomplete")) {
    throw new Error("unproven helpers");
  }
  if (!outcomeIsWeak("success") || outcomeIsWeak("skip")) {
    throw new Error("weak");
  }
});

ok("classifyProcessEnvelope fail-closed classes", () => {
  const cases = [
    [{ timedOut: true, status: null }, "timeout"],
    [{ status: null, signal: "SIGKILL" }, "signal"],
    [{ status: null, error: { code: "ENOENT", message: "spawn dart ENOENT" } }, "missing"],
    [{ status: null }, "null"],
  ];
  for (const [input, label] of cases) {
    const r = classifyProcessEnvelope(input);
    if (r.ok || !r.failClosed) throw new Error(label);
  }
  if (!classifyProcessEnvelope({ status: 1 }).ok) throw new Error("status1");
});

ok("parseJsonReporterOutput success/failure/skip/compile", () => {
  const mixed = [
    '{"type":"start"}',
    '{"type":"testStart","test":{"id":1,"name":"loading test/a.dart","line":null}}',
    '{"type":"testDone","testID":1,"result":"success","skipped":false,"hidden":true}',
    '{"type":"testStart","test":{"id":2,"name":"ok","line":3}}',
    '{"type":"testDone","testID":2,"result":"success","skipped":false,"hidden":false}',
    '{"type":"testStart","test":{"id":3,"name":"bad","line":4}}',
    '{"type":"testDone","testID":3,"result":"failure","skipped":false,"hidden":false}',
    '{"type":"testStart","test":{"id":4,"name":"skippy","line":5}}',
    '{"type":"testDone","testID":4,"result":"success","skipped":true,"hidden":false}',
    '{"type":"done","success":false}',
  ].join("\n");
  const p = parseJsonReporterOutput(mixed);
  if (!p.ok) throw new Error(p.reason);
  const by = Object.fromEntries(p.tests.map((t) => [t.name, t.classification]));
  if (by.ok !== "success" || by.bad !== "failure" || by.skippy !== "skip") {
    throw new Error(JSON.stringify(by));
  }

  const compile = [
    '{"type":"start"}',
    '{"type":"testStart","test":{"id":1,"name":"loading test/b.dart"}}',
    '{"type":"error","testID":1,"isFailure":false,"error":"Failed to load"}',
    '{"type":"testDone","testID":1,"result":"error","skipped":false,"hidden":false}',
    '{"type":"done","success":false}',
  ].join("\n");
  const c = parseJsonReporterOutput(compile);
  if (!c.compileError) throw new Error("compileError flag");
  if (c.tests[0].classification !== "compile_error") {
    throw new Error(c.tests[0].classification);
  }

  const empty = parseJsonReporterOutput("");
  if (empty.ok) throw new Error("empty should fail");
});

ok("mapChangedTestsToResults: weak + proved; skip/missing fail-closed", () => {
  const json = parseJsonReporterOutput(
    [
      '{"type":"start"}',
      '{"type":"testStart","test":{"id":1,"name":"loading x"}}',
      '{"type":"testDone","testID":1,"result":"success","hidden":true}',
      '{"type":"testStart","test":{"id":2,"name":"weak one"}}',
      '{"type":"testDone","testID":2,"result":"success","skipped":false}',
      '{"type":"testStart","test":{"id":3,"name":"strong one"}}',
      '{"type":"testDone","testID":3,"result":"failure","skipped":false}',
      '{"type":"done"}',
    ].join("\n"),
  );
  const mapped = mapChangedTestsToResults({
    repoTestPath: "flutter/packages/domain/test/x_test.dart",
    changedTests: [
      { fullName: "weak one", startLine: 1, endLine: 2 },
      { fullName: "strong one", startLine: 3, endLine: 4 },
    ],
    json,
  });
  if (!mapped.ok) throw new Error(mapped.reason);
  const sum = summarizeProof(mapped.results);
  if (sum.ok) throw new Error("must fail on weak");
  if (!sum.message.includes("weak one")) throw new Error(sum.message);

  const skipped = mapChangedTestsToResults({
    repoTestPath: "t.dart",
    changedTests: [{ fullName: "s", startLine: 1, endLine: 1 }],
    json: parseJsonReporterOutput(
      [
        '{"type":"start"}',
        '{"type":"testStart","test":{"id":1,"name":"s"}}',
        '{"type":"testDone","testID":1,"result":"success","skipped":true}',
        '{"type":"done"}',
      ].join("\n"),
    ),
  });
  if (skipped.ok || !skipped.failClosed) throw new Error("skip must fail closed");
});

ok("hang exempt uses full repo paths from JSON file", () => {
  const hang = loadHangExemptPaths(
    JSON.stringify([
      "flutter/packages/ui_flutter/test/entity_info_capture_canvas_test.dart",
    ]),
  );
  const r = selectProofTargets({
    entries: [
      {
        status: "M",
        path: "flutter/packages/ui_flutter/test/entity_info_capture_canvas_test.dart",
      },
      {
        status: "M",
        path: "flutter/packages/ui_flutter/test/other_test.dart",
      },
    ],
    labels: [],
    hangExemptPaths: hang,
  });
  if (r.testFiles.length !== 1 || !r.testFiles[0].endsWith("other_test.dart")) {
    throw new Error(JSON.stringify(r));
  }
  if (!r.exemptionsUsed.some((u) => u.startsWith("hang-list:"))) {
    throw new Error(JSON.stringify(r.exemptionsUsed));
  }
});

ok("golden-only requires golden APIs — bare .png is not enough", () => {
  if (
    isGoldenOnlyTestDiff(
      ["@@ -1 +1 @@", "-foo.png", "+bar.png"].join("\n"),
    )
  ) {
    throw new Error("bare png must not exempt");
  }
  if (
    !isGoldenOnlyTestDiff(
      [
        "@@ -1 +1 @@",
        "-matchesGoldenFile('goldens/a.png');",
        "+matchesGoldenFile('goldens/b.png');",
      ].join("\n"),
    )
  ) {
    throw new Error("golden API should exempt");
  }
});

ok("selectProofTargets: refactor-only / golden-change exemptions", () => {
  const ref = selectProofTargets({
    entries: [{ status: "A", path: "flutter/packages/domain/test/a_test.dart" }],
    labels: [REFACTOR_ONLY_LABEL],
  });
  if (!ref.skip || !ref.exemptionsUsed.length) throw new Error("refactor");

  const path = "flutter/packages/ui_flutter/test/pixel_test.dart";
  const g = selectProofTargets({
    entries: [{ status: "M", path }],
    labels: [GOLDEN_CHANGE_LABEL],
    readFileDiff: () =>
      [
        "@@ -1 +1 @@",
        "-matchesGoldenFile('goldens/a.png');",
        "+matchesGoldenFile('goldens/b.png');",
      ].join("\n"),
  });
  if (!g.skip) throw new Error(JSON.stringify(g));
});

ok("enforceTestExemptionLabel requires risk/test-exemption", () => {
  const missing = enforceTestExemptionLabel({
    exemptionsUsed: ["hang-list:x"],
    rulePathsChanged: [],
    labels: [],
  });
  if (missing.ok) throw new Error("must require label");

  const okLabel = enforceTestExemptionLabel({
    exemptionsUsed: ["hang-list:x"],
    rulePathsChanged: [],
    labels: [TEST_EXEMPTION_LABEL],
    emitWarning: () => {},
  });
  if (!okLabel.ok || !okLabel.required) throw new Error("with label");

  const hangEdit = exemptionRulePathsChanged([
    { status: "M", path: HANG_EXEMPT_FILE },
  ]);
  if (!hangEdit.includes(HANG_EXEMPT_FILE)) throw new Error("hang edit");

  const rules = enforceTestExemptionLabel({
    exemptionsUsed: [],
    rulePathsChanged: hangEdit,
    labels: [],
  });
  if (rules.ok) throw new Error("hang list edit requires label");
});

ok("productionLibChangeWithoutTests warning predicate", () => {
  if (
    !productionLibChangeWithoutTests([
      { status: "M", path: "flutter/packages/domain/lib/foo.dart" },
    ])
  ) {
    throw new Error("lib only");
  }
  if (
    productionLibChangeWithoutTests([
      { status: "M", path: "flutter/packages/domain/lib/foo.dart" },
      { status: "A", path: "flutter/packages/domain/test/foo_test.dart" },
    ])
  ) {
    throw new Error("with test");
  }
});

ok("buildTestArgv includes --reporter json", () => {
  const a = buildTestArgv({ kind: "dart", testArgs: ["test/a_test.dart"] });
  if (!a.includes("json")) throw new Error(a.join(" "));
});

ok("resolveTestContext domain/tool", () => {
  const d = resolveTestContext("flutter/packages/domain/test/a_test.dart", {
    readPubspec: () => "dependencies: {}\n",
  });
  if (d.kind !== "dart") throw new Error(JSON.stringify(d));
});

/** Minimal dart package fixture for e2e proof. */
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

  mkdirSync(join(dir, "scripts/ci"), { recursive: true });
  for (const f of [
    "test-proof-base-run.mjs",
    "test-proof-base-run-lib.mjs",
    "test-proof-exemptions.mjs",
    "test-proof-hang-exempt.json",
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
  sh(["branch", "-f", "main", base]);
  sh(["checkout", "-B", "feature"]);

  if (kind === "weak") {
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
  } else if (kind === "mixed") {
    // One red-first (fails on base) + one weak (passes on base) in same file.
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
        "  test('multiply 2*3 is 6 (fails on base add)', () {",
        "    expect(add(2, 3), 6);",
        "  });",
        "  test('trivial passes on base (weak)', () {",
        "    expect(1 + 1, 2);",
        "  });",
        "}",
        "",
      ].join("\n"),
    );
  } else if (kind === "red-first") {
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
  } else if (kind === "lib-only") {
    write(
      "flutter/packages/demo/lib/demo.dart",
      ["int add(int a, int b) => a * b;", ""].join("\n"),
    );
  } else {
    throw new Error(`unknown kind ${kind}`);
  }

  sh(["add", "-A"]);
  sh(["commit", "-m", kind]);
  return { dir, base, sh };
}

ok("e2e: mixed file names the weak test (failing sibling does not hide it)", () => {
  const { dir } = buildFixtureRepo("mixed");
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
    if (r.status === 0) {
      throw new Error(`must fail;\n${r.stdout}\n${r.stderr}`);
    }
    const out = `${r.stdout || ""}\n${r.stderr || ""}`;
    if (!/trivial passes on base \(weak\)/i.test(out)) {
      throw new Error(`must name weak test;\n${out}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("e2e: weak-only fails; red-first passes", () => {
  const weak = buildFixtureRepo("weak");
  try {
    const r = spawnSync(
      process.execPath,
      ["scripts/ci/test-proof-base-run.mjs", "main"],
      {
        cwd: weak.dir,
        encoding: "utf8",
        env: {
          ...process.env,
          GITHUB_EVENT_NAME: "pull_request",
          PR_LABELS: "",
        },
      },
    );
    if (r.status === 0) throw new Error(`weak must fail\n${r.stdout}`);
  } finally {
    rmSync(weak.dir, { recursive: true, force: true });
  }

  const strong = buildFixtureRepo("red-first");
  try {
    const r = spawnSync(
      process.execPath,
      ["scripts/ci/test-proof-base-run.mjs", "main"],
      {
        cwd: strong.dir,
        encoding: "utf8",
        env: {
          ...process.env,
          GITHUB_EVENT_NAME: "pull_request",
          PR_LABELS: "",
        },
      },
    );
    if (r.status !== 0) {
      throw new Error(`red-first must pass\n${r.stdout}\n${r.stderr}`);
    }
  } finally {
    rmSync(strong.dir, { recursive: true, force: true });
  }
});

ok("CLI: lib-only change warns; push skips; refactor-only needs exemption label", () => {
  const lib = buildFixtureRepo("lib-only");
  try {
    const r = testProofMain({
      eventName: "pull_request",
      repoRoot: lib.dir,
      preferredBase: "main",
      labels: [],
      skipPubGet: true,
      throwOnFail: true,
      git: (args, cwd = lib.dir) =>
        execFileSync("git", args, {
          cwd,
          encoding: "utf8",
          maxBuffer: 16 * 1024 * 1024,
        }).trim(),
    });
    if (!r.skipped) throw new Error("lib-only should skip proof targets");
  } finally {
    rmSync(lib.dir, { recursive: true, force: true });
  }

  const push = testProofMain({
    eventName: "push",
    repoRoot: REPO_ROOT,
    throwOnFail: true,
  });
  if (!push.skipped) throw new Error("push skip");

  const ref = buildFixtureRepo("weak");
  try {
    let threw = false;
    try {
      testProofMain({
        eventName: "pull_request",
        repoRoot: ref.dir,
        preferredBase: "main",
        labels: [REFACTOR_ONLY_LABEL],
        skipPubGet: true,
        throwOnFail: true,
        git: (args, cwd = ref.dir) =>
          execFileSync("git", args, {
            cwd,
            encoding: "utf8",
            maxBuffer: 16 * 1024 * 1024,
          }).trim(),
      });
    } catch {
      threw = true;
    }
    if (!threw) throw new Error("refactor-only without exemption label must fail");

    const withLabel = testProofMain({
      eventName: "pull_request",
      repoRoot: ref.dir,
      preferredBase: "main",
      labels: [REFACTOR_ONLY_LABEL, TEST_EXEMPTION_LABEL],
      skipPubGet: true,
      throwOnFail: true,
      git: (args, cwd = ref.dir) =>
        execFileSync("git", args, {
          cwd,
          encoding: "utf8",
          maxBuffer: 16 * 1024 * 1024,
        }).trim(),
    });
    if (!withLabel.skipped) throw new Error("refactor+label should skip");
  } finally {
    rmSync(ref.dir, { recursive: true, force: true });
  }
});

ok("hang-list self-edit requires risk/test-exemption", () => {
  const hang = loadHangExemptPaths(readFileSync(join(REPO_ROOT, HANG_EXEMPT_FILE), "utf8"));
  const path = [...hang][0];
  const selected = selectProofTargets({
    entries: [
      { status: "M", path },
      { status: "M", path: HANG_EXEMPT_FILE },
    ],
    labels: [],
    hangExemptPaths: hang,
  });
  const gate = enforceTestExemptionLabel({
    exemptionsUsed: selected.exemptionsUsed,
    rulePathsChanged: exemptionRulePathsChanged([
      { status: "M", path: HANG_EXEMPT_FILE },
    ]),
    labels: [],
  });
  if (gate.ok) throw new Error("must fail without label when hang list edited");
});

ok("runProofOnWorktree timeout/envelope fail-closed via injected runner", () => {
  const src = "void main() { test('a', () {}); }\n";
  const r = runProofOnWorktree({
    testFiles: ["flutter/packages/domain/test/a_test.dart"],
    worktreeRoot: "/tmp/unused",
    readHeadSource: () => src,
    readFileDiff: () =>
      ["@@ -0,0 +1,1 @@", "+void main() { test('a', () {}); }"].join("\n"),
    isNewFile: () => true,
    readPubspec: () => "dependencies: {}\n",
    runInPackage: () => ({
      status: null,
      timedOut: true,
      stdout: "",
    }),
  });
  if (r.ok || !r.failClosed) throw new Error(JSON.stringify(r));
  if (!/timeout/i.test(r.message)) throw new Error(r.message);
});

ok("mapChangedTestsToResults: incomplete (testStart, no testDone) fail-closed unproven", () => {
  const json = parseJsonReporterOutput(
    [
      '{"type":"start"}',
      '{"type":"testStart","test":{"id":1,"name":"loading x"}}',
      '{"type":"testDone","testID":1,"result":"success","hidden":true}',
      '{"type":"testStart","test":{"id":2,"name":"never finishes"}}',
      '{"type":"done"}',
    ].join("\n"),
  );
  const mapped = mapChangedTestsToResults({
    repoTestPath: "flutter/packages/domain/test/x_test.dart",
    changedTests: [
      { fullName: "never finishes", startLine: 1, endLine: 2 },
    ],
    json,
  });
  if (mapped.ok || !mapped.failClosed) throw new Error(JSON.stringify(mapped));
  if (!/unproven.*incomplete/i.test(mapped.reason || "")) {
    throw new Error(mapped.reason);
  }
  if (!mapped.reason.includes("never finishes")) {
    throw new Error(`must name test: ${mapped.reason}`);
  }
});

ok("mapChangedTestsToResults: unknown testDone result fail-closed unproven", () => {
  const json = parseJsonReporterOutput(
    [
      '{"type":"start"}',
      '{"type":"testStart","test":{"id":1,"name":"loading x"}}',
      '{"type":"testDone","testID":1,"result":"success","hidden":true}',
      '{"type":"testStart","test":{"id":2,"name":"weird result"}}',
      '{"type":"testDone","testID":2,"result":"unknown","skipped":false}',
      '{"type":"done"}',
    ].join("\n"),
  );
  const mapped = mapChangedTestsToResults({
    repoTestPath: "flutter/packages/domain/test/x_test.dart",
    changedTests: [{ fullName: "weird result", startLine: 1, endLine: 2 }],
    json,
  });
  if (mapped.ok || !mapped.failClosed) throw new Error(JSON.stringify(mapped));
  if (!/unproven.*unknown/i.test(mapped.reason || "")) {
    throw new Error(mapped.reason);
  }
  if (!mapped.reason.includes("weird result")) {
    throw new Error(`must name test: ${mapped.reason}`);
  }
});

/** CLI fixture: inject JSON reporter stdout for incomplete / unknown. */
function cliUnprovenFixture(kind) {
  const { dir } = buildFixtureRepo("weak");
  const testName = "add 1+1 is 2 (passes on base — weak)";
  const jsonIncomplete = [
    '{"type":"start"}',
    '{"type":"testStart","test":{"id":1,"name":"loading test/add_test.dart"}}',
    '{"type":"testDone","testID":1,"result":"success","hidden":true}',
    `{"type":"testStart","test":{"id":2,"name":"${testName}"}}`,
    '{"type":"done"}',
  ].join("\n");
  const jsonUnknown = [
    '{"type":"start"}',
    '{"type":"testStart","test":{"id":1,"name":"loading test/add_test.dart"}}',
    '{"type":"testDone","testID":1,"result":"success","hidden":true}',
    `{"type":"testStart","test":{"id":2,"name":"${testName}"}}`,
    '{"type":"testDone","testID":2,"result":"unknown","skipped":false}',
    '{"type":"done"}',
  ].join("\n");
  const stdout = kind === "incomplete" ? jsonIncomplete : jsonUnknown;
  try {
    let threw = null;
    try {
      testProofMain({
        eventName: "pull_request",
        repoRoot: dir,
        preferredBase: "main",
        labels: [],
        skipPubGet: true,
        throwOnFail: true,
        runTimeoutMs: 5000,
        git: (args, cwd = dir) =>
          execFileSync("git", args, {
            cwd,
            encoding: "utf8",
            maxBuffer: 16 * 1024 * 1024,
          }).trim(),
        runTests: () => ({
          status: 1,
          signal: null,
          error: null,
          timedOut: false,
          stdout,
          stderr: "",
        }),
      });
    } catch (e) {
      threw = e;
    }
    if (!threw) throw new Error(`${kind} CLI must exit nonzero`);
    const msg = String(threw.message || threw);
    if (!/unproven/i.test(msg)) throw new Error(`must say unproven: ${msg}`);
    if (!msg.includes(testName)) {
      throw new Error(`must name test: ${msg}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

ok("CLI fixture: testStart without testDone → unproven (nonzero)", () => {
  cliUnprovenFixture("incomplete");
});

ok("CLI fixture: testDone result unknown → unproven (nonzero)", () => {
  cliUnprovenFixture("unknown");
});

console.log("\nAll test-proof self-tests passed.");
