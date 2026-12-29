#!/usr/bin/env node
/**
 * CI entry: test-proof base run (per changed test via --reporter json).
 *
 * Self-tests: test/ci/test-proof-base-run.self-test.mjs
 *
 * Env:
 *   BASE_REF / argv[2] — preferred base (default origin/main)
 *   PR_LABELS — comma-separated PR labels
 *   GITHUB_EVENT_NAME — skip proof body on non-pull_request (still exit 0)
 *   TEST_PROOF_SKIP_PUB_GET=1 — skip flutter pub get (fixtures)
 *   TEST_PROOF_WORKTREE — override worktree path
 *   TEST_PROOF_RUN_TIMEOUT_MS — per-file spawn timeout (default 180000)
 */
import { execFileSync, execSync, spawnSync } from "node:child_process";
import {
  existsSync,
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
  BASE_UNRESOLVED_REASON,
  resolveSizeRiskBase,
} from "./sizeRiskResolve.mjs";
import {
  DEFAULT_RUN_TIMEOUT_MS,
  overlayHeadFiles,
  parseNameStatus,
  productionLibChangeWithoutTests,
  resolveProofLabels,
  runProofOnWorktree,
} from "./test-proof-base-run-lib.mjs";
import {
  enforceTestExemptionLabel,
  exemptionRulePathsChanged,
  selectProofTargets,
  TEST_EXEMPTION_LABEL,
} from "./test-proof-exemptions.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

function defaultGit(args, cwd = REPO_ROOT) {
  return execFileSync("git", args, {
    cwd,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
}

function appendSummary(lines) {
  const p = process.env.GITHUB_STEP_SUMMARY;
  if (!p) return;
  writeFileSync(p, `${lines.join("\n")}\n`, { flag: "a" });
}

function ghWarning(msg) {
  console.log(`::warning::${msg}`);
}

function readEventLabels() {
  const p = process.env.GITHUB_EVENT_PATH;
  if (!p || !existsSync(p)) return [];
  try {
    const event = JSON.parse(readFileSync(p, "utf8"));
    return (event?.pull_request?.labels || [])
      .map((l) => l?.name)
      .filter(Boolean);
  } catch {
    return [];
  }
}

/**
 * @param {{
 *   preferredBase?: string,
 *   repoRoot?: string,
 *   git?: (args: string[], cwd?: string) => string,
 *   labels?: string[],
 *   eventName?: string,
 *   runTests?: Function,
 *   skipPubGet?: boolean,
 *   worktreeParent?: string,
 *   throwOnFail?: boolean,
 *   runTimeoutMs?: number,
 * }} [opts]
 */
export function main(opts = {}) {
  const repoRoot = opts.repoRoot || REPO_ROOT;
  const git =
    opts.git ||
    ((args, cwd = repoRoot) => defaultGit(args, cwd));
  const preferred =
    opts.preferredBase || process.argv[2] || process.env.BASE_REF || "origin/main";
  const eventName =
    opts.eventName || process.env.GITHUB_EVENT_NAME || "pull_request";
  const runTimeoutMs =
    opts.runTimeoutMs ??
    Number(process.env.TEST_PROOF_RUN_TIMEOUT_MS || DEFAULT_RUN_TIMEOUT_MS);

  const summary = ["## Test proof · base run", ""];

  if (eventName !== "pull_request") {
    const msg = `test-proof: skip on \`${eventName}\` (PR-only gate)`;
    console.log(msg);
    summary.push(`- ${msg}`, "");
    appendSummary(summary);
    return { ok: true, skipped: true, reason: msg };
  }

  const resolved = resolveSizeRiskBase(
    (args) => git(args, repoRoot),
    preferred,
    "HEAD",
  );
  if (!resolved.ok) {
    const msg = `test-proof: FAIL (reason=${resolved.reason || BASE_UNRESOLVED_REASON}; fail closed)`;
    console.error(msg);
    summary.push(`- **FAIL:** ${BASE_UNRESOLVED_REASON}`, "");
    appendSummary(summary);
    if (opts.throwOnFail) throw new Error(msg);
    process.exit(1);
  }

  const base = resolved.base;
  const nameStatus = git(["diff", "--name-status", `${base}...HEAD`], repoRoot);
  const entries = parseNameStatus(nameStatus);
  const labels =
    opts.labels ||
    resolveProofLabels({
      env: process.env,
      readEvent: () => {
        const names = readEventLabels();
        return { pull_request: { labels: names.map((name) => ({ name })) } };
      },
    });
  const labelSet = [
    ...new Set([
      ...(process.env.PR_LABELS
        ? String(process.env.PR_LABELS)
            .split(",")
            .map((s) => s.trim())
            .filter(Boolean)
        : []),
      ...labels,
    ]),
  ];
  const effectiveLabels = opts.labels || labelSet;

  const readFileDiff = (path) => {
    try {
      return git(["diff", `${base}...HEAD`, "--", path], repoRoot);
    } catch {
      return "";
    }
  };

  const selected = selectProofTargets({
    entries,
    labels: effectiveLabels,
    readFileDiff,
  });

  summary.push(`- Base: \`${base}\``);
  summary.push(
    `- Labels: ${
      effectiveLabels.length
        ? effectiveLabels.map((l) => `\`${l}\``).join(", ")
        : "_none_"
    }`,
  );

  const rulePathsChanged = exemptionRulePathsChanged(entries);
  const exemptionGate = enforceTestExemptionLabel({
    exemptionsUsed: selected.exemptionsUsed || [],
    rulePathsChanged,
    labels: effectiveLabels,
    emitWarning: ghWarning,
    summaryLines: summary,
  });
  if (!exemptionGate.ok) {
    console.error(exemptionGate.message);
    summary.push("", `**FAIL:** missing \`${TEST_EXEMPTION_LABEL}\``, "");
    appendSummary(summary);
    if (opts.throwOnFail) throw new Error(exemptionGate.message);
    process.exit(1);
  }

  if (selected.exemptFiles?.length) {
    summary.push("- Exempt:");
    for (const e of selected.exemptFiles) {
      summary.push(`  - \`${e.path}\` — ${e.reason}`);
    }
  }

  if (productionLibChangeWithoutTests(entries)) {
    const w =
      "test-proof: production flutter/**/lib/ changed with no Dart *_test.dart change";
    ghWarning(w);
    summary.push(`- ⚠️ ${w}`);
    console.log(w);
  }

  if (selected.skip) {
    const msg = `test-proof: ${selected.reason}`;
    console.log(msg);
    summary.push(`- ${selected.reason}`, "");
    appendSummary(summary);
    return { ok: true, skipped: true, reason: selected.reason };
  }

  summary.push(`- Proof targets (${selected.testFiles.length}):`);
  for (const f of selected.testFiles) summary.push(`  - \`${f}\``);
  if (selected.supportFiles.length) {
    summary.push(`- Overlay support files (${selected.supportFiles.length}):`);
    for (const f of selected.supportFiles) summary.push(`  - \`${f}\``);
  }

  const worktreeParent =
    opts.worktreeParent ||
    process.env.TEST_PROOF_WORKTREE ||
    mkdtempSync(join(tmpdir(), "test-proof-wt-"));
  const worktreePath = join(worktreeParent, "tree");
  let createdWorktree = false;

  try {
    if (existsSync(worktreePath)) {
      try {
        git(["worktree", "remove", "--force", worktreePath], repoRoot);
      } catch {
        rmSync(worktreePath, { recursive: true, force: true });
      }
    }
    mkdirSync(worktreeParent, { recursive: true });
    git(["worktree", "add", "--detach", worktreePath, base], repoRoot);
    createdWorktree = true;

    overlayHeadFiles({
      paths: [...selected.testFiles, ...selected.supportFiles],
      worktreeRoot: worktreePath,
      showHead: (path) =>
        execFileSync("git", ["show", `HEAD:${path}`], {
          cwd: repoRoot,
          maxBuffer: 64 * 1024 * 1024,
        }),
      writeFile: (abs, data) => writeFileSync(abs, data),
      mkdirp: (abs) => mkdirSync(abs, { recursive: true }),
    });

    const skipPubGet =
      opts.skipPubGet || process.env.TEST_PROOF_SKIP_PUB_GET === "1";
    if (!skipPubGet) {
      const flutterDir = join(worktreePath, "flutter");
      console.log("test-proof: flutter pub get (base worktree)…");
      execSync("flutter pub get", {
        cwd: flutterDir,
        stdio: "inherit",
        env: process.env,
      });
    }

    const readPubspec = (packageRel) => {
      const abs = join(worktreePath, ...packageRel.split("/"), "pubspec.yaml");
      if (!existsSync(abs)) return null;
      return readFileSync(abs, "utf8");
    };

    const nameStatusSet = new Set(
      entries.filter((e) => e.status === "A").map((e) => e.path),
    );

    const runTests =
      opts.runTests ||
      (({ packageCwdAbs, argv }) => {
        console.log(`test-proof: (cd ${packageCwdAbs}) ${argv.join(" ")}`);
        const r = spawnSync(argv[0], argv.slice(1), {
          cwd: packageCwdAbs,
          encoding: "utf8",
          env: process.env,
          timeout: runTimeoutMs,
          maxBuffer: 64 * 1024 * 1024,
        });
        // Do not dump full JSON to logs (huge); keep stderr for compile errors.
        if (r.stderr) process.stderr.write(r.stderr);
        const timedOut =
          r.error?.code === "ETIMEDOUT" ||
          (r.signal === "SIGTERM" && r.status === null && r.error == null) ||
          !!r.error?.code && String(r.error.code).includes("TIMEOUT");
        // Node sets error.code = 'ETIMEDOUT' when timeout fires.
        return {
          status: r.status,
          signal: r.signal,
          error: r.error
            ? { code: r.error.code, message: r.error.message }
            : null,
          timedOut: timedOut || r.error?.code === "ETIMEDOUT",
          stdout: r.stdout || "",
          stderr: r.stderr || "",
        };
      });

    const summaryResult = runProofOnWorktree({
      testFiles: selected.testFiles,
      worktreeRoot: worktreePath,
      readHeadSource: (repoPath) =>
        readFileSync(join(worktreePath, ...repoPath.split("/")), "utf8"),
      readFileDiff,
      isNewFile: (repoPath) => nameStatusSet.has(repoPath),
      runInPackage: runTests,
      readPubspec,
    });

    console.log(summaryResult.message);
    summary.push("", summaryResult.message, "");
    if (summaryResult.failClosed) {
      summary.push(`- **Fail closed:** ${summaryResult.message}`, "");
    }
    if (summaryResult.weak?.length) {
      summary.push("### Passed on base (must be red-first)", "");
      for (const w of summaryResult.weak) {
        summary.push(`- \`${w.path}\` :: ${w.testName}`);
      }
      summary.push("");
    }
    appendSummary(summary);

    if (!summaryResult.ok) {
      if (opts.throwOnFail) throw new Error(summaryResult.message);
      process.exit(1);
    }
    return { ok: true, skipped: false, summary: summaryResult };
  } finally {
    if (createdWorktree) {
      try {
        git(["worktree", "remove", "--force", worktreePath], repoRoot);
      } catch {
        try {
          rmSync(worktreePath, { recursive: true, force: true });
        } catch {
          /* ignore */
        }
      }
    }
    if (!opts.worktreeParent && !process.env.TEST_PROOF_WORKTREE) {
      try {
        rmSync(worktreeParent, { recursive: true, force: true });
      } catch {
        /* ignore */
      }
    }
  }
}

const isDirect =
  process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];

if (isDirect) {
  main();
}
