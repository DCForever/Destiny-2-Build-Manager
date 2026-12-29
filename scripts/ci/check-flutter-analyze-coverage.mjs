#!/usr/bin/env node
/**
 * Fail when a tracked flutter/.../pubspec.yaml directory is neither in
 * FLUTTER_ANALYZE_TARGETS nor FLUTTER_ANALYZE_EXEMPTIONS (with reason).
 *
 * Self-tests: test/ci/check-flutter-analyze-coverage.self-test.mjs
 */
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  FLUTTER_ANALYZE_EXEMPTIONS,
  FLUTTER_ANALYZE_TARGETS,
  normalizeFlutterAnalyzePath,
  pubspecPathToAnalyzePath,
  pubspecPathToPackageDir,
} from "./flutter-analyze-targets.mjs";

/**
 * @param {{
 *   pubspecPaths: string[],
 *   targets?: { path: string, mode: string }[],
 *   exemptions?: { dir: string, reason: string }[],
 * }} input
 * @returns {{
 *   ok: boolean,
 *   missing: string[],
 *   findings: string[],
 *   covered: string[],
 *   exempted: string[],
 * }}
 */
export function checkFlutterAnalyzeCoverage(input) {
  const targets = input.targets ?? FLUTTER_ANALYZE_TARGETS;
  const exemptions = input.exemptions ?? FLUTTER_ANALYZE_EXEMPTIONS;
  const findings = [];
  const missing = [];
  const covered = [];
  const exempted = [];

  const targetSet = new Set(
    targets.map((t) => normalizeFlutterAnalyzePath(t.path)),
  );

  /** @type {Map<string, string>} */
  const exemptByDir = new Map();
  for (const entry of exemptions) {
    const dir = String(entry?.dir || "")
      .replace(/\\/g, "/")
      .replace(/\/+$/, "");
    const reason = String(entry?.reason || "").trim();
    if (!dir) {
      findings.push("exemption entry missing dir");
      continue;
    }
    if (!reason) {
      findings.push(
        `exemption for \`${dir}\` missing one-line reason`,
      );
      continue;
    }
    if (exemptByDir.has(dir)) {
      findings.push(`duplicate exemption for \`${dir}\``);
      continue;
    }
    exemptByDir.set(dir, reason);
  }

  for (const pubspecPath of input.pubspecPaths) {
    const analyzePath = pubspecPathToAnalyzePath(pubspecPath);
    const packageDir = pubspecPathToPackageDir(pubspecPath);
    if (analyzePath == null || packageDir == null) continue;

    if (targetSet.has(analyzePath)) {
      covered.push(packageDir);
      continue;
    }
    if (exemptByDir.has(packageDir)) {
      exempted.push(packageDir);
      continue;
    }
    missing.push(packageDir);
    findings.push(
      `uncovered pubspec directory \`${packageDir}\` — add it to ` +
        `FLUTTER_ANALYZE_TARGETS in scripts/ci/flutter-analyze-targets.mjs ` +
        `or list it in FLUTTER_ANALYZE_EXEMPTIONS with a one-line reason`,
    );
  }

  return {
    ok: findings.length === 0,
    missing,
    findings,
    covered,
    exempted,
  };
}

/**
 * @param {string} repoRoot
 * @returns {string[]}
 */
export function listTrackedPubspecPaths(repoRoot) {
  const out = execFileSync(
    "git",
    ["-C", repoRoot, "ls-files", "*pubspec.yaml"],
    { encoding: "utf8" },
  );
  return out
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean)
    .map((p) => p.replace(/\\/g, "/"));
}

const isMain =
  process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];

if (isMain) {
  const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
  const pubspecPaths = listTrackedPubspecPaths(repoRoot);
  const result = checkFlutterAnalyzeCoverage({ pubspecPaths });
  const text = [
    "## Flutter analyze coverage",
    "",
    `Tracked flutter pubspecs checked: **${pubspecPaths.filter((p) => pubspecPathToAnalyzePath(p) != null).length}**`,
    `Covered: **${result.covered.length}**`,
    `Exempted: **${result.exempted.length}**`,
    `Missing: **${result.missing.length}**`,
    "",
    result.findings.length
      ? result.findings.map((f) => `- ${f}`).join("\n")
      : "OK: every tracked flutter pubspec is in the analyze list or exempt.",
    "",
  ].join("\n");
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, text, { flag: "a" });
  }
  console.log(text);
  if (!result.ok) {
    for (const dir of result.missing) {
      console.error(`::error::uncovered analyze package directory: ${dir}`);
    }
    process.exit(1);
  }
  console.log("flutter-analyze-coverage: ok");
}
