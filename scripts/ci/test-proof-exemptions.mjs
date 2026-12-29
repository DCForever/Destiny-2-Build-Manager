/**
 * Test-proof exemption rules (refactor-only, hang-list, golden-change).
 * Edits here or to test-proof-hang-exempt.json require risk/test-exemption.
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export const REFACTOR_ONLY_LABEL = "refactor-only";
export const GOLDEN_CHANGE_LABEL = "golden-change";
export const TEST_EXEMPTION_LABEL = "risk/test-exemption";

export const HANG_EXEMPT_FILE = "scripts/ci/test-proof-hang-exempt.json";
export const EXEMPTION_RULE_PATHS = [
  HANG_EXEMPT_FILE,
  "scripts/ci/test-proof-exemptions.mjs",
];

/** Golden expectations / golden image paths — not bare `.png` mentions. */
const GOLDEN_LINE_RE =
  /\b(matchesGoldenFile|expectGolden|goldenFileComparator|updateGoldens|GoldenFileComparator|goldenFail)\b|\/goldens\/|goldens\/[^\s'")]+/;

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
 * @param {string} [jsonText]
 * @returns {Set<string>}
 */
export function loadHangExemptPaths(jsonText) {
  const text =
    jsonText ??
    readFileSync(
      join(dirname(fileURLToPath(import.meta.url)), "test-proof-hang-exempt.json"),
      "utf8",
    );
  const arr = JSON.parse(text);
  if (!Array.isArray(arr)) {
    throw new Error("test-proof-hang-exempt.json must be a JSON array of paths");
  }
  return new Set(
    arr.map((p) => String(p).replace(/\\/g, "/").replace(/^\.\//, "")),
  );
}

/**
 * True when every changed body line is a golden expectation / goldens path.
 * Bare `.png` alone does not qualify.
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
  let sawGolden = false;
  for (const body of bodies) {
    const t = body.trim();
    if (!t) continue;
    if (t.startsWith("//") || t.startsWith("/*") || t.startsWith("*")) continue;
    if (!GOLDEN_LINE_RE.test(t)) return false;
    sawGolden = true;
  }
  return sawGolden;
}

/**
 * @param {{
 *   entries: { status: string, path: string, oldPath?: string }[],
 *   labels?: string[],
 *   readFileDiff?: (path: string) => string,
 *   hangExemptPaths?: Set<string>,
 * }} input
 */
export function selectProofTargets(input) {
  const labels = input.labels || [];
  const hangExempt = input.hangExemptPaths || loadHangExemptPaths();

  if (hasLabel(labels, REFACTOR_ONLY_LABEL)) {
    return {
      skip: true,
      reason: `PR labeled \`${REFACTOR_ONLY_LABEL}\` — test-proof skipped`,
      testFiles: [],
      supportFiles: [],
      exemptFiles: [
        {
          path: "(all)",
          reason: `label:${REFACTOR_ONLY_LABEL}`,
          kind: "refactor-only",
        },
      ],
      exemptionsUsed: [`label:${REFACTOR_ONLY_LABEL}`],
    };
  }

  const testFiles = [];
  const supportFiles = [];
  const exemptFiles = [];
  const exemptionsUsed = [];
  const readDiff = input.readFileDiff || (() => "");

  for (const e of input.entries || []) {
    if (e.status === "D") continue;
    const path = e.path?.replace(/\\/g, "/");
    if (!path) continue;

    if (isDartTestFile(path)) {
      if (hangExempt.has(path)) {
        exemptFiles.push({
          path,
          reason: `hang-exempt list (${HANG_EXEMPT_FILE})`,
          kind: "hang-list",
        });
        exemptionsUsed.push(`hang-list:${path}`);
        continue;
      }
      if (
        hasLabel(labels, GOLDEN_CHANGE_LABEL) &&
        isGoldenOnlyTestDiff(readDiff(path))
      ) {
        exemptFiles.push({
          path,
          reason: `golden-only diff with \`${GOLDEN_CHANGE_LABEL}\` label`,
          kind: "golden-change",
        });
        exemptionsUsed.push(`golden-change:${path}`);
        continue;
      }
      testFiles.push(path);
      continue;
    }

    if (
      isTestSupportPath(path) &&
      (e.status === "A" ||
        e.status === "M" ||
        e.status === "R" ||
        e.status === "C")
    ) {
      supportFiles.push(path);
    }
  }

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
      exemptionsUsed: [...new Set(exemptionsUsed)],
    };
  }

  return {
    skip: false,
    reason: null,
    testFiles: tests,
    supportFiles: support,
    exemptFiles,
    exemptionsUsed: [...new Set(exemptionsUsed)],
  };
}

/**
 * Detect whether a PR *uses* a test-proof exemption from labels + diff
 * (not merely from the author applying risk/test-exemption alone).
 *
 * @param {{
 *   labels?: string[],
 *   nameStatus?: string,
 *   testPatch?: string,
 *   hangExemptPaths?: Set<string>,
 *   testDiffByPath?: Map<string, string>,
 * }} input
 * @returns {{ used: boolean, reasons: string[] }}
 */
export function detectTestExemptionUse(input = {}) {
  const labels = input.labels || [];
  const reasons = [];
  if (hasLabel(labels, REFACTOR_ONLY_LABEL)) {
    reasons.push(`label:${REFACTOR_ONLY_LABEL}`);
  }

  const hang = input.hangExemptPaths || loadHangExemptPaths();
  for (const line of String(input.nameStatus || "").split("\n")) {
    if (!line.trim()) continue;
    const parts = line.split("\t");
    const status = (parts[0] || "").trim();
    if (!status || status.startsWith("D")) continue;
    const path = (
      status.startsWith("R") || status.startsWith("C")
        ? parts[2] || parts[1]
        : parts[1]
    )?.replace(/\\/g, "/");
    if (path && hang.has(path)) {
      reasons.push(`hang-list:${path}`);
    }
  }

  if (hasLabel(labels, GOLDEN_CHANGE_LABEL)) {
    const byPath = input.testDiffByPath || new Map();
    const fallbackPatch = String(input.testPatch || "");
    const seen = new Set();
    for (const line of String(input.nameStatus || "").split("\n")) {
      if (!line.trim()) continue;
      const parts = line.split("\t");
      const status = (parts[0] || "").trim();
      if (!status || status.startsWith("D")) continue;
      const path = (
        status.startsWith("R") || status.startsWith("C")
          ? parts[2] || parts[1]
          : parts[1]
      )?.replace(/\\/g, "/");
      if (!path || !isDartTestFile(path) || seen.has(path)) continue;
      seen.add(path);
      const diff = byPath.get(path) || fallbackPatch;
      if (diff && isGoldenOnlyTestDiff(diff)) {
        reasons.push(`golden-change:${path}`);
      }
    }
  }

  return { used: reasons.length > 0, reasons: [...new Set(reasons)] };
}

/**
 * Paths whose edit means exemption rules / hang list changed.
 * @param {{ status: string, path: string, oldPath?: string }[]} entries
 */
export function exemptionRulePathsChanged(entries) {
  const hit = [];
  for (const e of entries || []) {
    for (const p of [e.path, e.oldPath]) {
      if (!p) continue;
      const norm = p.replace(/\\/g, "/");
      if (EXEMPTION_RULE_PATHS.includes(norm)) hit.push(norm);
    }
  }
  return [...new Set(hit)];
}

/**
 * When exemptions are used or exemption rules/hang list change, require
 * risk/test-exemption (machine stand-in for Skeptic GREEN). Emit warnings.
 *
 * @param {{
 *   exemptionsUsed: string[],
 *   rulePathsChanged: string[],
 *   labels: string[],
 *   emitWarning?: (msg: string) => void,
 *   summaryLines?: string[],
 * }} input
 * @returns {{ ok: boolean, required: boolean, message: string, warnings: string[] }}
 */
export function enforceTestExemptionLabel(input) {
  const warnings = [];
  const reasons = [];
  for (const u of input.exemptionsUsed || []) {
    reasons.push(`exemption used: ${u}`);
  }
  for (const p of input.rulePathsChanged || []) {
    reasons.push(`exemption rules/hang list changed: ${p}`);
  }
  if (reasons.length === 0) {
    return {
      ok: true,
      required: false,
      message: "no test-proof exemptions",
      warnings,
    };
  }

  for (const r of reasons) {
    const w = `test-proof exemption: ${r}`;
    warnings.push(w);
    if (input.emitWarning) input.emitWarning(w);
    if (input.summaryLines) {
      input.summaryLines.push(`- ⚠️ \`${TEST_EXEMPTION_LABEL}\` — ${r}`);
    }
  }

  if (!hasLabel(input.labels, TEST_EXEMPTION_LABEL)) {
    const message =
      `test-proof: FAIL — exemptions require label \`${TEST_EXEMPTION_LABEL}\` ` +
      `(Skeptic GREEN stand-in). Reasons:\n` +
      reasons.map((r) => `  - ${r}`).join("\n");
    return { ok: false, required: true, message, warnings };
  }
  return {
    ok: true,
    required: true,
    message: `test-proof: \`${TEST_EXEMPTION_LABEL}\` present for exemptions`,
    warnings,
  };
}
