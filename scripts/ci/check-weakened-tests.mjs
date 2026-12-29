#!/usr/bin/env node
/**
 * CI entry: weakened-test heuristic + tautological Dart assert scan.
 * Base: always merge-base(preferred, HEAD) via sizeRiskResolve (fail closed).
 */
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  analyzeWeakenedDiff,
  collectLiteralCorpus,
  deletedProductionPaths,
  failingWeakenedFindings,
  scanDartTestsForTautologies,
} from "./check-weakened-tests-lib.mjs";
import {
  BASE_UNRESOLVED_REASON,
  resolveSizeRiskBase,
} from "./sizeRiskResolve.mjs";

const preferred = process.argv[2] || process.env.BASE_REF || "origin/main";
const git = (args) =>
  execSync(`git ${args.map((a) => JSON.stringify(a)).join(" ")}`, {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
const sh = (c) =>
  execSync(c, { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }).trim();
/** Exact blob text — do not trim (leading blank lines shift line numbers). */
const gitShowFile = (ref, path) =>
  execSync(`git show ${JSON.stringify(`${ref}:${path}`)}`, {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });

const resolved = resolveSizeRiskBase(git, preferred, "HEAD");
if (!resolved.ok) {
  const msg = `weakened-test: FAIL (reason=${BASE_UNRESOLVED_REASON}; fail closed)`;
  console.error(msg);
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(
      process.env.GITHUB_STEP_SUMMARY,
      [
        "## Weakened-test heuristic",
        "",
        `- **Reason:** ${BASE_UNRESOLVED_REASON} (fail closed)`,
        `- **Preferred:** \`${preferred}\``,
        "",
      ].join("\n"),
      { flag: "a" },
    );
  }
  process.exit(1);
}

const base = resolved.base;
const diff = sh(`git diff --unified=0 ${base}...HEAD`);
const nameStatus = sh(`git diff --name-status ${base}...HEAD`).split("\n");
const repoRootForCorpus = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const findings = analyzeWeakenedDiff(diff, nameStatus, {
  deletedProductionPaths: deletedProductionPaths(nameStatus),
  // Include flutter/ (lib + tests + in-tree fixtures) and repo fixtures/.
  literalCorpus: collectLiteralCorpus(join(repoRootForCorpus, "flutter"), {
    extraRoots: [join(repoRootForCorpus, "fixtures")],
  }),
  readBaseFile: (path) => {
    try {
      return gitShowFile(base, path);
    } catch {
      return null;
    }
  },
  readHeadFile: (path) => {
    try {
      return gitShowFile("HEAD", path);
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
  `Base: \`${base}\` (merge-base of HEAD and \`${preferred}\`)`,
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
