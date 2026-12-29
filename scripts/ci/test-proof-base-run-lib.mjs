/**
 * Test-proof base run — prove changed Dart tests FAIL on merge-base production.
 * Granularity: per changed test() / testWidgets() (JSON reporter).
 *
 * Self-tests: test/ci/test-proof-base-run.self-test.mjs
 */
import { dirname, join, posix, sep } from "node:path";
import {
  hasLabel,
  isDartTestFile,
  isTestSupportPath,
} from "./test-proof-exemptions.mjs";

export {
  hasLabel,
  isDartTestFile,
  isTestSupportPath,
} from "./test-proof-exemptions.mjs";

/** Default per-file spawn timeout (ms). Timeout is NOT proof — fail closed. */
export const DEFAULT_RUN_TIMEOUT_MS = 180_000;

/**
 * Parse `git diff --name-status` lines.
 * @param {string} text
 * @returns {{ status: string, path: string, oldPath?: string }[]}
 */
export function parseNameStatus(text) {
  const out = [];
  for (const line of String(text || "").split("\n")) {
    if (!line.trim()) continue;
    const parts = line.split("\t");
    const status = (parts[0] || "").trim();
    if (!status) continue;
    if (status.startsWith("R") || status.startsWith("C")) {
      out.push({
        status: status[0],
        oldPath: parts[1],
        path: parts[2] || parts[1],
      });
      continue;
    }
    out.push({ status: status[0], path: parts[1] });
  }
  return out;
}

/**
 * New-file line numbers that appear as `+` body lines in a unified diff.
 * @param {string} unifiedDiff
 * @returns {Set<number>}
 */
export function addedLineNumbersFromDiff(unifiedDiff) {
  const lines = new Set();
  let newLine = 0;
  for (const raw of String(unifiedDiff || "").split("\n")) {
    const hunk = /^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/.exec(raw);
    if (hunk) {
      newLine = Number(hunk[1]);
      continue;
    }
    if (raw.startsWith("+++") || raw.startsWith("---")) continue;
    if (raw.startsWith("+")) {
      lines.add(newLine);
      newLine += 1;
      continue;
    }
    if (raw.startsWith("-")) continue;
    if (raw.startsWith("\\")) continue;
    // context
    if (raw.startsWith(" ") || raw === "") {
      newLine += 1;
    }
  }
  return lines;
}

/**
 * Index → 1-based line number in source.
 * @param {string} source
 * @param {number} index
 */
export function lineAtIndex(source, index) {
  let line = 1;
  const end = Math.min(index, source.length);
  for (let i = 0; i < end; i++) {
    if (source[i] === "\n") line++;
  }
  return line;
}

/**
 * Match closing paren for a call starting at openParenIndex (`(`).
 * Skips simple quotes; good enough for test/group declarations.
 * @param {string} source
 * @param {number} openParenIndex
 */
export function findMatchingParen(source, openParenIndex) {
  let depth = 0;
  let quote = null;
  for (let i = openParenIndex; i < source.length; i++) {
    const c = source[i];
    if (quote) {
      if (c === "\\" && quote !== "'") {
        i++;
        continue;
      }
      if (c === quote) quote = null;
      continue;
    }
    if (c === "'" || c === '"' || c === "`") {
      quote = c;
      continue;
    }
    if (c === "(") depth++;
    else if (c === ")") {
      depth--;
      if (depth === 0) return i;
    }
  }
  return -1;
}

/**
 * Parse test / testWidgets / group declarations with line ranges.
 * @param {string} source
 * @returns {{ kind: 'test'|'testWidgets'|'group', name: string, start: number, end: number, startLine: number, endLine: number }[]}
 */
export function parseDartTestDeclarations(source) {
  const src = String(source || "");
  const re = /\b(testWidgets|test|group)\s*\(/g;
  const nodes = [];
  let m;
  while ((m = re.exec(src))) {
    const kind = m[1] === "testWidgets" ? "testWidgets" : m[1];
    const open = m.index + m[0].length - 1;
    const close = findMatchingParen(src, open);
    if (close < 0) continue;
    const inside = src.slice(open + 1, close);
    const nameMatch = /^\s*(['"])((?:\\.|(?!\1).)*)\1/.exec(inside);
    if (!nameMatch) continue;
    const name = nameMatch[2].replace(/\\(['"])/g, "$1");
    const start = m.index;
    const end = close;
    nodes.push({
      kind,
      name,
      start,
      end,
      startLine: lineAtIndex(src, start),
      endLine: lineAtIndex(src, end),
    });
  }
  return nodes;
}

/**
 * Leaf tests with fully-qualified names (group path + name).
 * @param {ReturnType<typeof parseDartTestDeclarations>} nodes
 */
export function leafTestsWithFullNames(nodes) {
  const groups = nodes.filter((n) => n.kind === "group");
  const leaves = nodes.filter(
    (n) => n.kind === "test" || n.kind === "testWidgets",
  );
  return leaves.map((t) => {
    const enclosing = groups
      .filter((g) => g.start < t.start && g.end >= t.end)
      .sort((a, b) => a.start - b.start);
    const parts = [...enclosing.map((g) => g.name), t.name].filter(
      (p) => p != null && String(p).length > 0,
    );
    return {
      ...t,
      fullName: parts.join(" "),
    };
  });
}

/**
 * Tests whose declaration range overlaps added lines (or all leaves if new file).
 * @param {string} source
 * @param {Set<number>|number[]} changedLines
 * @param {{ isNewFile?: boolean }} [opts]
 */
export function selectChangedLeafTests(source, changedLines, opts = {}) {
  const leaves = leafTestsWithFullNames(parseDartTestDeclarations(source));
  if (opts.isNewFile) return leaves;
  const set =
    changedLines instanceof Set ? changedLines : new Set(changedLines || []);
  if (set.size === 0) return [];
  return leaves.filter((t) => {
    for (let L = t.startLine; L <= t.endLine; L++) {
      if (set.has(L)) return true;
    }
    return false;
  });
}

/**
 * Map a flutter test path to { packageCwd, testArg, kind }.
 * @param {string} repoRelPath
 * @param {{ readPubspec?: (packageRel: string) => string|null }} [opts]
 */
export function resolveTestContext(repoRelPath, opts = {}) {
  const p = repoRelPath.replace(/\\/g, "/");
  if (!p.startsWith("flutter/")) return null;
  const under = p.slice("flutter/".length);

  if (under.startsWith("tool/")) {
    return {
      packageCwd: "flutter",
      testArg: under,
      kind: "dart",
      repoTestPath: p,
    };
  }

  const mPkg = under.match(/^(packages\/[^/]+)\//);
  const mApp = under.match(/^(apps\/[^/]+)\//);
  const packageRel = mPkg
    ? `flutter/${mPkg[1]}`
    : mApp
      ? `flutter/${mApp[1]}`
      : null;
  if (!packageRel) return null;

  const rest = p.slice(packageRel.length + 1);
  const kind = packageUsesFlutter(packageRel, opts) ? "flutter" : "dart";
  return {
    packageCwd: packageRel,
    testArg: rest,
    kind,
    repoTestPath: p,
  };
}

/**
 * @param {string} packageRel
 * @param {{ readPubspec?: (packageRel: string) => string|null }} opts
 */
export function packageUsesFlutter(packageRel, opts = {}) {
  const read = opts.readPubspec;
  if (!read) {
    const p = packageRel.replace(/\\/g, "/");
    if (p.includes("/ui_flutter") || p.includes("/apps/")) return true;
    return false;
  }
  const src = read(packageRel) || "";
  return (
    /^\s*flutter:\s*$/m.test(src) ||
    /^\s*flutter:\s*\n\s+sdk:\s*flutter/m.test(src)
  );
}

/**
 * @param {string[]} testFiles
 * @param {{ readPubspec?: (packageRel: string) => string|null }} [opts]
 */
export function groupTestsByPackage(testFiles, opts = {}) {
  /** @type {Map<string, { packageCwd: string, kind: string, testArgs: string[], repoTestPaths: string[] }>} */
  const map = new Map();
  for (const f of testFiles) {
    const ctx = resolveTestContext(f, opts);
    if (!ctx) throw new Error(`test-proof: cannot resolve package for ${f}`);
    const key = `${ctx.kind}::${ctx.packageCwd}`;
    let g = map.get(key);
    if (!g) {
      g = {
        packageCwd: ctx.packageCwd,
        kind: ctx.kind,
        testArgs: [],
        repoTestPaths: [],
      };
      map.set(key, g);
    }
    g.testArgs.push(ctx.testArg);
    g.repoTestPaths.push(ctx.repoTestPath);
  }
  return [...map.values()];
}

/**
 * @param {{ kind: string, testArgs: string[] }} group
 */
export function buildTestArgv(group) {
  const reporter = ["--reporter", "json"];
  if (group.kind === "flutter") {
    return ["flutter", "test", ...reporter, ...group.testArgs];
  }
  return ["dart", "test", ...reporter, ...group.testArgs];
}

/**
 * Classify a single JSON-reporter testDone outcome.
 * Unrecognized results are `unknown` (fail closed — not proof).
 * @param {{ result?: string, skipped?: boolean, isLoadSuite?: boolean }} ev
 * @returns {'success'|'failure'|'error'|'skip'|'compile_error'|'unknown'}
 */
export function classifyJsonTestOutcome(ev) {
  if (ev.isLoadSuite && (ev.result === "error" || ev.result === "failure")) {
    return "compile_error";
  }
  if (ev.skipped) return "skip";
  if (ev.result === "success") return "success";
  if (ev.result === "failure") return "failure";
  if (ev.result === "error") {
    if (ev.isLoadSuite) return "compile_error";
    return "error";
  }
  return "unknown";
}

/**
 * Whether a classified outcome proves the test is red on base.
 * Only real failure/error testDone or loadSuite compile_error counts.
 * @param {string} kind
 */
export function outcomeIsProof(kind) {
  return kind === "failure" || kind === "error" || kind === "compile_error";
}

/**
 * Whether a classified outcome is weak (passes on base).
 * @param {string} kind
 */
export function outcomeIsWeak(kind) {
  return kind === "success";
}

/**
 * Outcomes that are unproven — fail closed (not proof).
 * @param {string} kind
 */
export function outcomeIsUnproven(kind) {
  return (
    kind === "unknown" ||
    kind === "incomplete" ||
    kind === "skip" ||
    !kind
  );
}

/**
 * Parse dart/flutter `--reporter json` NDJSON stdout.
 * @param {string} stdout
 * @returns {{
 *   ok: boolean,
 *   reason?: string,
 *   tests: { id: number, name: string, line: number|null, hidden: boolean, isLoadSuite: boolean, result?: string, skipped?: boolean, classification?: string }[],
 *   compileError: boolean,
 * }}
 */
export function parseJsonReporterOutput(stdout) {
  const text = String(stdout || "");
  const lines = text.split("\n").map((l) => l.trim()).filter(Boolean);
  if (lines.length === 0) {
    return {
      ok: false,
      reason: "unparseable JSON reporter output (empty)",
      tests: [],
      compileError: false,
    };
  }

  /** @type {Map<number, any>} */
  const byId = new Map();
  let sawEvent = false;
  let compileError = false;

  for (const line of lines) {
    let ev;
    try {
      ev = JSON.parse(line);
    } catch {
      continue;
    }
    if (!ev || typeof ev !== "object" || !ev.type) continue;
    sawEvent = true;

    if (ev.type === "testStart" && ev.test) {
      const name = String(ev.test.name || "");
      const isLoadSuite = /^loading\s+/i.test(name);
      byId.set(ev.test.id, {
        id: ev.test.id,
        name,
        line: ev.test.line ?? null,
        hidden: false,
        isLoadSuite,
        done: false,
        classification: "incomplete",
      });
      continue;
    }
    if (ev.type === "error" && ev.testID != null) {
      const t = byId.get(ev.testID);
      if (t?.isLoadSuite && ev.isFailure === false) {
        compileError = true;
      }
      continue;
    }
    if (ev.type === "testDone" && ev.testID != null) {
      const t = byId.get(ev.testID) || {
        id: ev.testID,
        name: `test#${ev.testID}`,
        line: null,
        hidden: !!ev.hidden,
        isLoadSuite: false,
        done: false,
        classification: "incomplete",
      };
      t.hidden = !!ev.hidden;
      t.result = ev.result;
      t.skipped = !!ev.skipped;
      t.done = true;
      t.classification = classifyJsonTestOutcome({
        result: ev.result,
        skipped: ev.skipped,
        isLoadSuite: t.isLoadSuite,
      });
      if (t.classification === "compile_error") compileError = true;
      byId.set(t.id, t);
    }
  }

  if (!sawEvent) {
    return {
      ok: false,
      reason: "unparseable JSON reporter output (no events)",
      tests: [],
      compileError: false,
    };
  }

  // testStart without testDone stays classification incomplete.
  for (const t of byId.values()) {
    if (!t.done && !t.isLoadSuite) {
      t.classification = "incomplete";
    }
  }

  return {
    ok: true,
    tests: [...byId.values()],
    compileError,
  };
}

/**
 * Classify the spawnSync process envelope before trusting JSON.
 * @param {{
 *   status: number|null,
 *   signal?: string|null,
 *   error?: { code?: string, message?: string }|null,
 *   timedOut?: boolean,
 *   stdout?: string,
 * }} result
 * @returns {{ ok: true } | { ok: false, failClosed: true, reason: string }}
 */
export function classifyProcessEnvelope(result) {
  if (result.timedOut) {
    return {
      ok: false,
      failClosed: true,
      reason: "spawn timeout (not proof)",
    };
  }
  if (result.signal) {
    return {
      ok: false,
      failClosed: true,
      reason: `process signal ${result.signal} (not proof)`,
    };
  }
  const err = result.error;
  if (err && (err.code === "ENOENT" || /ENOENT/i.test(err.message || ""))) {
    return {
      ok: false,
      failClosed: true,
      reason: "missing flutter/dart binary (not proof)",
    };
  }
  if (result.status === null || result.status === undefined) {
    return {
      ok: false,
      failClosed: true,
      reason: "null process status (not proof)",
    };
  }
  return { ok: true };
}

/**
 * Map JSON results onto changed leaf tests for one file.
 * @param {{
 *   repoTestPath: string,
 *   changedTests: { fullName: string, startLine: number, endLine: number }[],
 *   json: ReturnType<typeof parseJsonReporterOutput>,
 * }} input
 * @returns {{
 *   ok: boolean,
 *   failClosed?: boolean,
 *   reason?: string,
 *   results: { path: string, testName: string, classification: string, proved: boolean, weak: boolean }[],
 * }}
 */
export function mapChangedTestsToResults(input) {
  const { repoTestPath, changedTests, json } = input;
  if (!json.ok) {
    return {
      ok: false,
      failClosed: true,
      reason: json.reason || "unparseable JSON",
      results: [],
    };
  }

  if (json.compileError) {
    // Suite failed to load — compile error proves all in-scope tests.
    return {
      ok: true,
      results: changedTests.map((t) => ({
        path: repoTestPath,
        testName: t.fullName,
        classification: "compile_error",
        proved: true,
        weak: false,
      })),
    };
  }

  const visible = json.tests.filter((t) => !t.isLoadSuite && !t.hidden);
  const byName = new Map(visible.map((t) => [t.name, t]));
  const results = [];

  for (const t of changedTests) {
    const hit = byName.get(t.fullName);
    if (!hit) {
      return {
        ok: false,
        failClosed: true,
        reason: `changed test unproven (missing from JSON results): ${repoTestPath} :: ${t.fullName}`,
        results: [],
      };
    }
    const classification =
      !hit.done && !hit.isLoadSuite
        ? "incomplete"
        : hit.classification || "unknown";
    if (outcomeIsUnproven(classification)) {
      return {
        ok: false,
        failClosed: true,
        reason: `changed test unproven (${classification}): ${repoTestPath} :: ${t.fullName}`,
        results: [],
      };
    }
    results.push({
      path: repoTestPath,
      testName: t.fullName,
      classification,
      proved: outcomeIsProof(classification),
      weak: outcomeIsWeak(classification),
    });
  }

  // All-skipped file with no changed tests selected is handled elsewhere.
  // If every visible test was skipped and we had changed tests, we'd have
  // fail-closed above. If changedTests empty — caller should fail closed.
  if (changedTests.length === 0) {
    return {
      ok: false,
      failClosed: true,
      reason: `no changed tests mapped in ${repoTestPath}`,
      results: [],
    };
  }

  // File where all tests are skipped (and somehow selected) — catch all-skip.
  if (
    visible.length > 0 &&
    visible.every((t) => t.skipped || t.classification === "skip")
  ) {
    return {
      ok: false,
      failClosed: true,
      reason: `all tests skipped in ${repoTestPath} (not proof)`,
      results: [],
    };
  }

  return { ok: true, results };
}

/**
 * Summarize per-test proof outcomes.
 * @param {{ path: string, testName: string, weak: boolean, proved: boolean, classification?: string }[]} testResults
 */
export function summarizeProof(testResults) {
  const weak = testResults.filter((r) => r.weak);
  const proved = testResults.filter((r) => r.proved);
  return {
    ok: weak.length === 0 && testResults.length > 0,
    weak,
    proved,
    message:
      weak.length === 0
        ? `test-proof: OK — ${proved.length} changed test(s) failed on base (red-first held)`
        : `test-proof: FAIL — ${weak.length} changed test(s) passed on base (not red-first):\n` +
          weak
            .map((w) => `  - ${w.path} :: ${w.testName}`)
            .join("\n"),
  };
}

/**
 * Resolve PR labels from env / event.
 * @param {{ env?: NodeJS.ProcessEnv, readEvent?: () => object|null }} [opts]
 */
export function resolveProofLabels(opts = {}) {
  const env = opts.env || process.env;
  if (env.PR_LABELS) {
    return String(env.PR_LABELS)
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean);
  }
  const readEvent = opts.readEvent || (() => null);
  const event = readEvent();
  return (event?.pull_request?.labels?.map((l) => l.name) || []).filter(Boolean);
}

/**
 * Overlay HEAD blobs into a base worktree for listed paths.
 */
export function overlayHeadFiles(opts) {
  for (const rel of opts.paths) {
    const data = opts.showHead(rel);
    const abs = join(opts.worktreeRoot, ...rel.split("/"));
    opts.mkdirp(dirname(abs));
    opts.writeFile(abs, data);
  }
}

/**
 * Production lib/ change without any Dart test change → warning (not failure).
 * @param {{ status: string, path: string }[]} entries
 */
export function productionLibChangeWithoutTests(entries) {
  let lib = false;
  let test = false;
  for (const e of entries || []) {
    if (e.status === "D") continue;
    const p = (e.path || "").replace(/\\/g, "/");
    if (/^flutter\/.+\/lib\//.test(p)) lib = true;
    if (isDartTestFile(p)) test = true;
  }
  return lib && !test;
}

/**
 * Run proof with injected runners. Per changed test via JSON reporter.
 *
 * @param {{
 *   testFiles: string[],
 *   worktreeRoot: string,
 *   readHeadSource: (repoPath: string) => string,
 *   readFileDiff: (repoPath: string) => string,
 *   isNewFile: (repoPath: string) => boolean,
 *   runInPackage: (args: {
 *     packageCwdAbs: string,
 *     argv: string[],
 *     repoTestPath: string,
 *   }) => {
 *     status: number|null,
 *     signal?: string|null,
 *     error?: { code?: string, message?: string }|null,
 *     timedOut?: boolean,
 *     stdout?: string,
 *     stderr?: string,
 *   },
 *   readPubspec?: (packageRel: string) => string|null,
 * }} opts
 */
export function runProofOnWorktree(opts) {
  const groups = groupTestsByPackage(opts.testFiles, {
    readPubspec: opts.readPubspec,
  });
  /** @type {{ path: string, testName: string, weak: boolean, proved: boolean, classification?: string }[]} */
  const allResults = [];

  for (const g of groups) {
    const packageCwdAbs = join(opts.worktreeRoot, ...g.packageCwd.split("/"));
    for (let i = 0; i < g.testArgs.length; i++) {
      const testArg = g.testArgs[i];
      const repoTestPath = g.repoTestPaths[i];
      const source = opts.readHeadSource(repoTestPath);
      const diff = opts.readFileDiff(repoTestPath);
      const changedLines = addedLineNumbersFromDiff(diff);
      const changedTests = selectChangedLeafTests(source, changedLines, {
        isNewFile: opts.isNewFile(repoTestPath),
      });

      if (changedTests.length === 0) {
        return {
          ok: false,
          failClosed: true,
          message: `test-proof: FAIL — no changed test() / testWidgets() mapped in ${repoTestPath}`,
          weak: [],
          proved: [],
        };
      }

      const argv = buildTestArgv({ kind: g.kind, testArgs: [testArg] });
      const result = opts.runInPackage({
        packageCwdAbs,
        argv,
        repoTestPath,
      });

      const envelope = classifyProcessEnvelope(result);
      if (!envelope.ok) {
        return {
          ok: false,
          failClosed: true,
          message: `test-proof: FAIL — ${envelope.reason} (${repoTestPath})`,
          weak: [],
          proved: [],
        };
      }

      const json = parseJsonReporterOutput(result.stdout || "");
      const mapped = mapChangedTestsToResults({
        repoTestPath,
        changedTests,
        json,
      });
      if (!mapped.ok) {
        return {
          ok: false,
          failClosed: true,
          message: `test-proof: FAIL — ${mapped.reason}`,
          weak: [],
          proved: [],
        };
      }
      allResults.push(...mapped.results);
    }
  }

  return summarizeProof(allResults);
}

export function toPosix(p) {
  return String(p || "").split(sep).join(posix.sep);
}

export function flutterRootFromRepo(repoRoot) {
  return join(repoRoot, "flutter");
}
