#!/usr/bin/env node
/**
 * CI entry: re-gate test-proof label exemptions without Flutter.
 *
 * Full red-first proof stays in ci.yml (test-proof job). This script only
 * re-checks label-dependent exemption decisions so labeled/unlabeled after
 * open still enforces risk/test-exemption (and related labels) via
 * pr-metadata.yml — without re-running the expensive Flutter proof.
 *
 * Self-tests: test/ci/check-test-proof-exemption-labels.self-test.mjs
 *
 * Env:
 *   BASE_REF / argv[2] — preferred base (default origin/main)
 *   PR_LABELS — optional comma-separated labels (else $GITHUB_EVENT_PATH)
 *   GITHUB_EVENT_NAME — skip body on non-pull_request (still exit 0)
 */
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  BASE_UNRESOLVED_REASON,
  resolveSizeRiskBase,
} from "./sizeRiskResolve.mjs";
import {
  parseNameStatus,
  resolveProofLabels,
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
 *   throwOnFail?: boolean,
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

  const summary = ["## Test-proof exemption labels", ""];

  if (eventName !== "pull_request") {
    const msg = `test-proof-exemption-labels: skip on \`${eventName}\` (PR-only gate)`;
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
    const msg = `test-proof-exemption-labels: FAIL (reason=${resolved.reason || BASE_UNRESOLVED_REASON}; fail closed)`;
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

  const msg = exemptionGate.required
    ? `test-proof-exemption-labels: ok (\`${TEST_EXEMPTION_LABEL}\` present)`
    : "test-proof-exemption-labels: ok (no exemptions)";
  summary.push(`- ${msg}`, "");
  appendSummary(summary);
  console.log(msg);
  return { ok: true, skipped: false, exemptionGate, selected };
}

const isMain =
  process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  main();
}
