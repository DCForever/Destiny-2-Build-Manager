#!/usr/bin/env node
/** CI entry: size/risk labels. */
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  isExcludedFromProduction,
  isMarkdownProsePath,
  isTestPath,
  measureSizeRisk,
  refuseIfMergeBaseEqualsHeadUnlessEmpty,
  resolveBase,
  resolveMergeBase,
  SMALL,
} from "./measure-size-risk-lib.mjs";
import { main as checkBenchmarkOutWriters } from "./check-benchmark-out-writers.mjs";
import { main as checkNewUiGuards } from "./check-new-ui-guards.mjs";

const preferred = process.argv[2] || process.env.BASE_REF || "origin/main";
const preferredResolved = resolveBase(preferred);
// Bundled synergy CSV/JSON diffs exceed Node's default 1 MiB maxBuffer.
const sh = (c) =>
  execSync(c, { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }).trim();
// Measure against merge-base so stacked / squash history does not pull in
// other PRs' production lines.
const headSha = sh("git rev-parse HEAD");
const base = resolveMergeBase(preferredResolved, { sh });
const numstat = sh(`git diff --numstat ${base}...HEAD`);
const nameStatus = sh(`git diff --name-status ${base}...HEAD`);
try {
  refuseIfMergeBaseEqualsHeadUnlessEmpty({
    mergeBase: base,
    headSha,
    nameStatus,
  });
} catch (err) {
  console.error(err instanceof Error ? err.message : String(err));
  process.exit(1);
}
const allPaths = [];
for (const line of nameStatus.split("\n")) {
  if (!line.trim()) continue;
  const parts = line.split("\t");
  // Renames: check both from and to columns for gate paths.
  for (let i = 1; i < parts.length; i++) allPaths.push(parts[i]);
}
const uniquePaths = [...new Set(allPaths)];
const prodPaths = uniquePaths.filter((p) => !isExcludedFromProduction(p));
// Markdown is excluded from ADDED but still content-scanned for auth-secrets /
// network-bind (deletes/dest-write ignore md inside measureSizeRisk).
const markdownPaths = uniquePaths.filter((p) => isMarkdownProsePath(p));
const contentPaths = [...new Set([...prodPaths, ...markdownPaths])];
const testPaths = uniquePaths.filter((p) => isTestPath(p));
const prodPatch = contentPaths.length
  ? sh(`git diff ${base}...HEAD -- ${contentPaths.map((p) => JSON.stringify(p)).join(" ")}`)
  : "";
const testPatch = testPaths.length
  ? sh(`git diff ${base}...HEAD -- ${testPaths.map((p) => JSON.stringify(p)).join(" ")}`)
  : "";
const { added, deleted, prod, flags, size, reviewRequired } = measureSizeRisk({
  numstat,
  nameStatus,
  prodPatch,
  testPatch,
  allPaths: uniquePaths,
});
const labels = [`size/${size.toLowerCase()}`, ...flags.map((f) => `risk/${f}`)];
const summary = [
  "## Size / risk labels",
  "",
  `Base: \`${base}\` (merge-base of HEAD and \`${preferredResolved}\`)`,
  "",
  `- Production added lines (exclude tests + docs): **${added}**`,
  `- Production deleted lines: **${deleted}**`,
  `- Size: **${size}** (Small ≤ ${SMALL}; otherwise Large — honest count)`,
  `- Flags: ${flags.length ? flags.map((f) => `\`${f}\``).join(", ") : "_none_"}`,
  `- Label hints: ${labels.map((l) => `\`${l}\``).join(", ")}`,
  `- Review required: **${reviewRequired ? "yes" : "no"}**`,
  "",
  prod.length
    ? `Production files (${prod.length}):\n${prod.map((f) => `- \`${f}\``).join("\n")}`
    : "No production files in diff.",
  "",
].join("\n");
if (process.env.GITHUB_STEP_SUMMARY) {
  writeFileSync(process.env.GITHUB_STEP_SUMMARY, summary, { flag: "a" });
}
console.log(summary);
console.log(`SIZE=${size}`);
console.log(`ADDED=${added}`);
console.log(`FLAGS=${flags.join(",")}`);
console.log(`LABELS=${labels.join(",")}`);
console.log(`REVIEW_REQUIRED=${reviewRequired}`);
if (reviewRequired) {
  console.log(
    `REVIEW_REQUIRED_REASON=size=${size};flags=${flags.length ? flags.join(",") : "none"}`,
  );
}

// Piggyback (no .github edit): fail closed when bin/scripts writers skip the
// shared out-path guard.
checkBenchmarkOutWriters();

// Piggyback (no .github edit): new-UI boundary / golden lock / credential ban.
// Self-tests run here so required CI stays green without a .github edit.
// SKIP_NEW_UI_GUARD_SELF_TEST avoids recursion when the self-test spawns this
// script end-to-end with NEW_UI_GUARDS_SEED_FAIL.
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
if (!process.env.SKIP_NEW_UI_GUARD_SELF_TEST) {
  execSync("node test/ci/check-new-ui-guards.self-test.mjs", {
    cwd: repoRoot,
    stdio: "inherit",
  });
}
checkNewUiGuards();
