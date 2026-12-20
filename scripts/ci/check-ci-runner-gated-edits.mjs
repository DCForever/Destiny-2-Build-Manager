#!/usr/bin/env node
/**
 * CI entry: FLAGS include ci-runner ⇒ require risk/ci-runner label.
 * Allowlist detail via base/head blob compare (-U-independent).
 * Self-tests: test/ci/check-ci-runner-gated-edits.self-test.mjs
 */
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import {
  analyzeCiRunnerGatedEdits,
  findAllowlistAdditionsBetween,
  formatCiRunnerGatedSummary,
  isScriptsCiPath,
  resolvePrLabels,
} from "./check-ci-runner-gated-edits-lib.mjs";
import {
  isCiGatePath,
  refuseIfMergeBaseEqualsHeadUnlessEmpty,
  resolveBase,
  resolveMergeBase,
} from "./measure-size-risk-lib.mjs";

function parseAllPaths(nameStatus) {
  const allPaths = [];
  for (const line of nameStatus.split("\n")) {
    if (!line.trim()) continue;
    const parts = line.split("\t");
    for (let i = 1; i < parts.length; i++) allPaths.push(parts[i]);
  }
  return [...new Set(allPaths)];
}

function blobAllowlistAdds(base, allPaths, sh) {
  const findings = [];
  for (const path of allPaths) {
    if (!isScriptsCiPath(path)) continue;
    let baseSrc = "";
    let headSrc = "";
    try {
      baseSrc = sh(`git show ${base}:${path} 2>/dev/null`);
    } catch {
      baseSrc = "";
    }
    try {
      headSrc = sh(`git show HEAD:${path} 2>/dev/null`);
    } catch {
      continue;
    }
    findings.push(...findAllowlistAdditionsBetween(baseSrc, headSrc, path));
  }
  return findings;
}

export function main(opts = {}) {
  const preferred =
    opts.preferredBase || process.argv[2] || process.env.BASE_REF || "origin/main";
  const sh =
    opts.sh ||
    ((c) =>
      execSync(c, { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }).trim());
  const preferredResolved = resolveBase(preferred);
  const base = resolveMergeBase(preferredResolved, { sh });
  const headSha = sh("git rev-parse HEAD");
  const nameStatus = sh(`git diff --name-status ${base}...HEAD`);
  // Same fail-closed rule as measure-size-risk: misconfigured BASE_REF must
  // not quietly yield an empty/wrong gate diff.
  refuseIfMergeBaseEqualsHeadUnlessEmpty({
    mergeBase: base,
    headSha,
    nameStatus,
  });
  const allPaths = parseAllPaths(nameStatus);
  const flags = allPaths.some((p) => isCiGatePath(p)) ? ["ci-runner"] : [];
  // Large context for any remaining hunk-based callers; blob compare is source of truth.
  const scriptPaths = allPaths.filter((p) => isScriptsCiPath(p));
  const patch = scriptPaths.length
    ? sh(
        `git diff -U100000 ${base}...HEAD -- ${scriptPaths
          .map((p) => JSON.stringify(p))
          .join(" ")}`,
      )
    : "";
  const allowlistAdds =
    opts.allowlistAdds || blobAllowlistAdds(base, allPaths, sh);
  const labels = opts.labels || resolvePrLabels({ sh });
  const result = analyzeCiRunnerGatedEdits({
    flags: opts.flags || flags,
    allPaths,
    nameStatus,
    patch,
    allowlistAdds,
    labels,
  });
  const summary = formatCiRunnerGatedSummary(result);
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, summary, { flag: "a" });
  }
  console.log(summary);
  if (!result.ok) {
    console.error(
      "::error::ci-runner FLAG set without risk/ci-runner label",
    );
    if (opts.throwOnFail) {
      const err = new Error("ci-runner-gated-edits: fail");
      err.result = result;
      throw err;
    }
    process.exit(1);
  }
  console.log("ci-runner-gated-edits: ok");
  return result;
}

const isMain =
  process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  main();
}
