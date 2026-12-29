#!/usr/bin/env node
/**
 * CI entry: size/risk labels via Measure 1 (impact / reversibility).
 * Base: always merge-base(preferred, HEAD) via sizeRiskResolve (fail closed).
 * LOC is informational only; Large is never assigned from LOC/flag count.
 */
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  BASE_UNRESOLVED_REASON,
  isExcludedFromProduction,
  isMarkdownProsePath,
  isTestPath,
  measureSizeRisk,
  resolveSizeRiskBase,
} from "./measure-size-risk-lib.mjs";
import { isRuntimeCodePath } from "./measure1.mjs";
import { main as checkBenchmarkOutWriters } from "./check-benchmark-out-writers.mjs";
import { main as checkNewUiGuards } from "./check-new-ui-guards.mjs";
import { main as checkOrphanGoldens } from "./check-orphan-goldens.mjs";

const preferred = process.argv[2] || process.env.BASE_REF || "origin/main";
// Bundled synergy CSV/JSON diffs exceed Node's default 1 MiB maxBuffer.
const git = (args) =>
  execSync(`git ${args.map((a) => JSON.stringify(a)).join(" ")}`, {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
const sh = (c) =>
  execSync(c, { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }).trim();

const resolved = resolveSizeRiskBase(git, preferred, "HEAD");
if (!resolved.ok) {
  const msg =
    `Refusing size/risk measurement: ${resolved.reason || BASE_UNRESOLVED_REASON} ` +
    `(preferred=${preferred}; fail closed)`;
  console.error(msg);
  // Fail-closed sentinel only (not Measure 1 classification). Exit non-zero.
  console.log(`SIZE=Large`);
  console.log(`ADDED=0`);
  console.log(`FLAGS=`);
  console.log(`LABELS=size/large`);
  console.log(`REVIEW_REQUIRED=true`);
  console.log(`REVIEW_REQUIRED_REASON=${BASE_UNRESOLVED_REASON}`);
  process.exit(1);
}

const base = resolved.base;
const nameStatus = sh(`git diff --name-status ${base}...HEAD`);
const numstat = sh(`git diff --numstat ${base}...HEAD`);
const allPaths = [];
for (const line of nameStatus.split("\n")) {
  if (!line.trim()) continue;
  const parts = line.split("\t");
  for (let i = 1; i < parts.length; i++) allPaths.push(parts[i]);
}
const uniquePaths = [...new Set(allPaths)];
const prodPaths = uniquePaths.filter((p) => !isExcludedFromProduction(p));
const markdownPaths = uniquePaths.filter((p) => isMarkdownProsePath(p));
const contentPaths = [
  ...new Set([
    ...prodPaths,
    ...markdownPaths,
    ...uniquePaths.filter(
      (p) =>
        isRuntimeCodePath(p) ||
        /\.(elyx|svg|css)$/i.test(p),
    ),
  ]),
];
const testPaths = uniquePaths.filter((p) => isTestPath(p));
const prodPatch = contentPaths.length
  ? sh(`git diff ${base}...HEAD -- ${contentPaths.map((p) => JSON.stringify(p)).join(" ")}`)
  : "";
const testPatch = testPaths.length
  ? sh(`git diff ${base}...HEAD -- ${testPaths.map((p) => JSON.stringify(p)).join(" ")}`)
  : "";
const prLabels = String(process.env.PR_LABELS || "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);
const {
  added,
  deleted,
  prod,
  flags,
  size,
  reviewRequired,
  staticOnly,
  newSurfaces,
  labels: measureLabels,
  measure,
} = measureSizeRisk({
  numstat,
  nameStatus,
  prodPatch,
  testPatch,
  allPaths: uniquePaths,
  labels: prLabels,
});
const labels =
  measureLabels && measureLabels.length
    ? measureLabels
    : [`size/${size.toLowerCase()}`, ...flags.map((f) => `risk/${f}`)];
const surfaceLines =
  newSurfaces && newSurfaces.length
    ? newSurfaces.map((s) => `- \`${s.method} ${s.path}\``).join("\n")
    : "_none_";
const summary = [
  "## Size / risk labels (Measure 1)",
  "",
  `Base: \`${base}\` (merge-base of HEAD and \`${preferred}\`)`,
  "",
  `- Measure: **${measure || "measure-1"}**`,
  `- Production added lines (informational; not a size driver): **${added}**`,
  `- Production deleted lines (informational): **${deleted}**`,
  `- Size: **${size}** (Small = no risk flags; Medium = any risk flag; Large reserved)`,
  `- Static-only: **${staticOnly ? "yes" : "no"}**`,
  `- Flags: ${flags.length ? flags.map((f) => `\`${f}\``).join(", ") : "_none_"}`,
  `- Label hints: ${labels.map((l) => `\`${l}\``).join(", ")}`,
  `- New surfaces (informational):`,
  surfaceLines,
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
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
if (!process.env.SKIP_NEW_UI_GUARD_SELF_TEST) {
  execSync("node test/ci/check-new-ui-guards.self-test.mjs", {
    cwd: repoRoot,
    stdio: "inherit",
  });
}
checkNewUiGuards();

// Piggyback (no .github edit): committed golden PNGs must be referenced.
if (!process.env.SKIP_ORPHAN_GOLDEN_SELF_TEST) {
  execSync("node test/ci/check-orphan-goldens.self-test.mjs", {
    cwd: repoRoot,
    stdio: "inherit",
  });
}
checkOrphanGoldens();
