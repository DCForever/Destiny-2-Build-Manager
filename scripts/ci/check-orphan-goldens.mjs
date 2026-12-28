#!/usr/bin/env node
/**
 * CI entry: committed windows_host golden PNGs must be referenced by
 * matchesGoldenFile / expectGolden in tests.
 * Self-tests: test/ci/check-orphan-goldens.self-test.mjs
 * Piggybacked from measure-size-risk.mjs (no .github edit).
 */
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { findOrphanGoldens } from "./check-orphan-goldens-lib.mjs";

export function formatOrphanGoldensSummary(orphans) {
  const lines = [
    "## Orphan golden PNGs",
    "",
    "Every committed PNG under `flutter/apps/windows_host/test/goldens/`",
    "must be referenced by `matchesGoldenFile` or `expectGolden`.",
    "",
  ];
  if (!orphans.length) {
    lines.push("Orphan goldens: ok", "");
    return lines.join("\n");
  }
  lines.push(
    "Unreferenced golden PNGs:",
    ...orphans.map((p) => `- \`${p}\``),
    "",
  );
  return lines.join("\n");
}

export function runOrphanGoldens(opts = {}) {
  const orphans = findOrphanGoldens(opts);
  return { ok: orphans.length === 0, orphans };
}

/** @returns {void} */
export function main() {
  let result;
  try {
    result = runOrphanGoldens();
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error(`ORPHAN_GOLDENS=fail (${message})`);
    process.exit(1);
  }
  const summary = formatOrphanGoldensSummary(result.orphans);
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, summary, { flag: "a" });
  }
  console.log(summary);
  if (!result.ok) {
    console.error("ORPHAN_GOLDENS=fail");
    process.exit(1);
  }
  console.log("ORPHAN_GOLDENS=ok");
}

const isMain =
  process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  main();
}
