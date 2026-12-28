/**
 * Test-proof base run — prove new/changed Dart tests FAIL on merge-base
 * production code (red-first). Granularity: per test file (v1).
 *
 * Self-tests: test/ci/test-proof-base-run.self-test.mjs
 */
import { basename, dirname, join, posix, relative, sep } from "node:path";

export const REFACTOR_ONLY_LABEL = "refactor-only";
export const GOLDEN_CHANGE_LABEL = "golden-change";

/** Known hang suites excluded from flutter · dart test; skip in proof too. */
export const HANG_EXEMPT_TEST_BASENAMES = new Set([
  "entity_info_capture_canvas_test.dart",
  "entity_info_capture_shots_test.dart",
]);

const GOLDEN_LINE_RE =
  /\b(matchesGoldenFile|goldenFileComparator|updateGoldens|GoldenFileComparator|goldenFail)\b|\/goldens\/|\.png['"]/;

/**
 * @param {string[]|Set<string>|null|undefined} labels
 * @param {string} name
 */
export function hasLabel(labels, name) {
  if (!labels) return false;
  const want = String(name).toLowerCase();
  for (const raw of labels) {
    if (String(raw || "").trim().toLowerCase() === want) return true;
  }
  return false;
}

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

/** Repo-relative path under flutter/ ending in *_test.dart */
export function isDartTestFile(path) {
  if (!path) return false;
  const p = path.replace(/\\/g, "/");
  return p.startsWith("flutter/") && /_test\.dart$/i.test(p);
}

/**
 * New/changed helpers or fixtures under a package test/ tree (not *_test.dart).
 * @param {string} path
 */
export function isTestSupportPath(path) {
  if (!path || isDartTestFile(path)) return false;
  const p = path.replace(/\\/g, "/");
  if (!p.startsWith("flutter/")) return false;
  return /(^|\/)test\//.test(p);
}

/**
 * True when every changed body line in a test diff is golden-related (or blank/comment).
 * @param {string} unifiedDiff
 */
export function isGoldenOnlyTestDiff(unifiedDiff) {
  const bodies = [];
  for (const line of String(unifiedDiff || "").split("\n")) {
    if (line.startsWith("+++") || line.startsWith("---")) continue;
    if (line.startsWith("+") || line.startsWith("-")) {
      bodies.push(line.slice(1));
    }
  }
  if (bodies.length === 0) return false;
  for (const body of bodies) {
    const t = body.trim();
    if (!t) continue;
    if (t.startsWith("//") || t.startsWith("/*") || t.startsWith("*")) continue;
    if (!GOLDEN_LINE_RE.test(t)) return false;
  }
  return true;
}

/**
 * Map a flutter test path to { packageCwd (repo-rel), testArg (cwd-rel), kind }.
 * kind: 'dart' | 'flutter'
 * @param {string} repoRelPath
 * @param {{ readPubspec?: (packageRel: string) => string|null }} [opts]
 */
export function resolveTestContext(repoRelPath, opts = {}) {
  const p = repoRelPath.replace(/\\/g, "/");
  if (!p.startsWith("flutter/")) {
    return null;
  }
  const under = p.slice("flutter/".length);

  // flutter/tool/test/... runs from flutter/ workspace root with dart test.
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
 * @param {string} packageRel repo-relative package root
 * @param {{ readPubspec?: (packageRel: string) => string|null }} opts
 */
export function packageUsesFlutter(packageRel, opts = {}) {
  const read = opts.readPubspec;
  if (!read) {
    // Heuristic when pubspec not available: ui_flutter + apps → flutter.
    const p = packageRel.replace(/\\/g, "/");
    if (p.includes("/ui_flutter") || p.includes("/apps/")) return true;
    return false;
  }
  const src = read(packageRel) || "";
  // Flutter SDK dep (not just flutter_test in dev).
  return /^\s*flutter:\s*$/m.test(src) || /^\s*flutter:\s*\n\s+sdk:\s*flutter/m.test(src);
}

/**
 * Select proof targets from name-status + optional per-file diffs.
 * @param {{
 *   entries: { status: string, path: string, oldPath?: string }[],
 *   labels?: string[],
 *   readFileDiff?: (path: string) => string,
 * }} input
 */
export function selectProofTargets(input) {
  const labels = input.labels || [];
  if (hasLabel(labels, REFACTOR_ONLY_LABEL)) {
    return {
      skip: true,
      reason: `PR labeled \`${REFACTOR_ONLY_LABEL}\` — test-proof skipped`,
      testFiles: [],
      supportFiles: [],
      exemptFiles: [],
    };
  }

  const testFiles = [];
  const supportFiles = [];
  const exemptFiles = [];
  const readDiff = input.readFileDiff || (() => "");

  for (const e of input.entries || []) {
    if (e.status === "D") continue; // deleted tests ignored
    const path = e.path;
    if (!path) continue;

    if (isDartTestFile(path)) {
      const base = basename(path);
      if (HANG_EXEMPT_TEST_BASENAMES.has(base)) {
        exemptFiles.push({ path, reason: "hang-exempt (same as flutter · dart test)" });
        continue;
      }
      if (
        hasLabel(labels, GOLDEN_CHANGE_LABEL) &&
        isGoldenOnlyTestDiff(readDiff(path))
      ) {
        exemptFiles.push({
          path,
          reason: `golden-only diff with \`${GOLDEN_CHANGE_LABEL}\` label`,
        });
        continue;
      }
      testFiles.push(path);
      continue;
    }

    if (isTestSupportPath(path) && (e.status === "A" || e.status === "M" || e.status === "R" || e.status === "C")) {
      supportFiles.push(path);
    }
  }

  // Dedupe
  const uniq = (arr) => [...new Set(arr)];
  const tests = uniq(testFiles);
  const support = uniq(supportFiles);

  if (tests.length === 0) {
    return {
      skip: true,
      reason:
        exemptFiles.length > 0
          ? `No proof targets after exemptions (${exemptFiles.length} exempt); other gates cover missing tests`
          : "No added/changed Dart test files (*_test.dart); other gates cover missing tests",
      testFiles: [],
      supportFiles: support,
      exemptFiles,
    };
  }

  return {
    skip: false,
    reason: null,
    testFiles: tests,
    supportFiles: support,
    exemptFiles,
  };
}

/**
 * Group test files by package for one runner invocation per package.
 * @param {string[]} testFiles
 * @param {{ readPubspec?: (packageRel: string) => string|null }} [opts]
 */
export function groupTestsByPackage(testFiles, opts = {}) {
  /** @type {Map<string, { packageCwd: string, kind: string, testArgs: string[], repoTestPaths: string[] }>} */
  const map = new Map();
  for (const f of testFiles) {
    const ctx = resolveTestContext(f, opts);
    if (!ctx) {
      throw new Error(`test-proof: cannot resolve package for ${f}`);
    }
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
 * Build argv for running selected tests in a package.
 * @param {{ kind: string, testArgs: string[] }} group
 */
export function buildTestArgv(group) {
  if (group.kind === "flutter") {
    return ["flutter", "test", ...group.testArgs];
  }
  return ["dart", "test", ...group.testArgs];
}

/**
 * Interpret a test process result for proof purposes.
 * Non-zero exit (including compile errors) = failed on base = good proof.
 * Zero exit = passed on base = bad (weak test).
 * @param {{ status: number|null, signal?: string|null }} result
 */
export function interpretProofResult(result) {
  const code = result.status;
  if (code === 0) {
    return { passedOnBase: true, proved: false };
  }
  // Any non-zero / signal counts as failure on base (valid proof).
  return { passedOnBase: false, proved: true };
}

/**
 * Summarize per-file / per-group proof outcomes.
 * @param {{ path: string, passedOnBase: boolean }[]} fileResults
 */
export function summarizeProof(fileResults) {
  const weak = fileResults.filter((r) => r.passedOnBase);
  const proved = fileResults.filter((r) => !r.passedOnBase);
  return {
    ok: weak.length === 0 && fileResults.length > 0,
    weak,
    proved,
    message:
      weak.length === 0
        ? `test-proof: OK — ${proved.length} test file(s) failed on base (red-first held)`
        : `test-proof: FAIL — ${weak.length} test file(s) passed on base (not red-first):\n` +
          weak.map((w) => `  - ${w.path}`).join("\n"),
  };
}

/**
 * Resolve PR labels from env / event (same spirit as ci-runner gate).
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
  const readEvent =
    opts.readEvent ||
    (() => {
      const p = env.GITHUB_EVENT_PATH;
      if (!p) return null;
      try {
        // Dynamic import avoided — sync read via caller injection in tests.
        return null;
      } catch {
        return null;
      }
    });
  const event = readEvent();
  const names = event?.pull_request?.labels?.map((l) => l.name) || [];
  return names.filter(Boolean);
}

/**
 * Overlay HEAD blobs into a base worktree for listed paths.
 * @param {{
 *   paths: string[],
 *   worktreeRoot: string,
 *   showHead: (path: string) => string|Buffer,
 *   writeFile: (abs: string, data: string|Buffer) => void,
 *   mkdirp: (abs: string) => void,
 * }} opts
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
 * Run the base-proof algorithm with injected runners (testable).
 *
 * Strategy: for each test file group, run the test command in worktree.
 * v1 reports per file by running one file at a time so weak files are named.
 *
 * @param {{
 *   testFiles: string[],
 *   supportFiles?: string[],
 *   worktreeRoot: string,
 *   runInPackage: (args: {
 *     packageCwdAbs: string,
 *     argv: string[],
 *     repoTestPath: string,
 *   }) => { status: number|null },
 *   readPubspec?: (packageRel: string) => string|null,
 * }} opts
 */
export function runProofOnWorktree(opts) {
  const groups = groupTestsByPackage(opts.testFiles, {
    readPubspec: opts.readPubspec,
  });
  const fileResults = [];

  for (const g of groups) {
    const packageCwdAbs = join(opts.worktreeRoot, ...g.packageCwd.split("/"));
    for (let i = 0; i < g.testArgs.length; i++) {
      const testArg = g.testArgs[i];
      const repoTestPath = g.repoTestPaths[i];
      const argv = buildTestArgv({ kind: g.kind, testArgs: [testArg] });
      const result = opts.runInPackage({
        packageCwdAbs,
        argv,
        repoTestPath,
      });
      const interpreted = interpretProofResult(result);
      fileResults.push({
        path: repoTestPath,
        passedOnBase: interpreted.passedOnBase,
        status: result.status,
      });
    }
  }

  return summarizeProof(fileResults);
}

/** Normalize to posix repo-relative for comparisons. */
export function toPosix(p) {
  return String(p || "").split(sep).join(posix.sep);
}

export function flutterRootFromRepo(repoRoot) {
  return join(repoRoot, "flutter");
}
