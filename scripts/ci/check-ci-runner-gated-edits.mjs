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
  BASE_UNRESOLVED_REASON,
  isCiGatePath,
  resolveSizeRiskBase,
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
  // Prefer injected git; else adapt opts.sh (self-tests); else real git.
  const git =
    opts.git ||
    ((args) => {
      const cmdline = `git ${args.join(" ")}`;
      if (opts.sh) return opts.sh(cmdline);
      return execSync(
        `git ${args.map((a) => JSON.stringify(a)).join(" ")}`,
        { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
      ).trim();
    });
  // Same fail-closed merge-base rule as measure-size-risk / weakened-tests.
  const resolved = resolveSizeRiskBase(git, preferred, "HEAD");
  if (!resolved.ok) {
    const msg =
      `ci-runner-gated-edits: FAIL (reason=${resolved.reason || BASE_UNRESOLVED_REASON}; ` +
      `merge-base unresolved / equals HEAD; fail closed)`;
    console.error(msg);
    if (opts.throwOnFail) {
      throw new Error(msg);
    }
    process.exit(1);
  }
  const base = resolved.base;
  const nameStatus = sh(`git diff --name-status ${base}...HEAD`);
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
