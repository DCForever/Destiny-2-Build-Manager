#!/usr/bin/env node
/** CI entry: weakened-test heuristic + tautological Dart assert scan. */
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  analyzeWeakenedDiff,
  deletedProductionPaths,
  failingWeakenedFindings,
  resolveBase,
  scanDartTestsForTautologies,
} from "./check-weakened-tests-lib.mjs";

const preferred = process.argv[2] || process.env.BASE_REF || "origin/main";
const base = resolveBase(preferred);
// Full-branch diffs that include bundled synergy assets exceed 1 MiB.
const sh = (c) =>
  execSync(c, { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }).trim();
const diff = sh(`git diff --unified=0 ${base}...HEAD`);
const nameStatus = sh(`git diff --name-status ${base}...HEAD`).split("\n");
const findings = analyzeWeakenedDiff(diff, nameStatus, {
  deletedProductionPaths: deletedProductionPaths(nameStatus),
  readBaseFile: (path) => {
    try {
      return sh(`git show ${base}:${path}`);
    } catch {
      return null;
    }
  },
  readHeadFile: (path) => {
    try {
      return sh(`git show HEAD:${path}`);
    } catch {
      return null;
    }
  },
});
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const tautologyTree = scanDartTestsForTautologies({
  root: join(repoRoot, "flutter"),
});
for (const t of tautologyTree) {
  findings.push(t);
}
const blocking = failingWeakenedFindings(findings);
const lines = [
  "## Weakened-test heuristic",
  "",
  `Base: \`${base}\``,
  "",
  findings.length
    ? findings.map((f) => `- **${f.kind}** \`${f.path}\`: ${f.detail}`).join("\n")
    : "No weakened-test signals.",
  "",
];
if (findings.some((f) => f.kind === "retired-test")) {
  lines.push(
    "_retired-test findings are non-blocking (require review via size/risk deletes / test-weakening)._",
    "",
  );
}
const summaryText = lines.join("\n");
if (process.env.GITHUB_STEP_SUMMARY) {
  writeFileSync(process.env.GITHUB_STEP_SUMMARY, summaryText, { flag: "a" });
}
console.log(summaryText);
if (blocking.length) {
  console.error("::error::Weakened-test heuristic failed");
  process.exit(1);
}
console.log("weakened-test: ok");
