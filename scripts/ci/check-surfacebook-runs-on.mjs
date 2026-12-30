#!/usr/bin/env node
/**
 * CI entry: every .github/workflows job must runs-on the Surface Book label set.
 * Self-tests: test/ci/check-surfacebook-runs-on.self-test.mjs
 */
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { checkSurfacebookRunsOn } from "./check-surfacebook-runs-on-lib.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");

export function main(opts = {}) {
  const root = opts.repoRoot || REPO_ROOT;
  const result = checkSurfacebookRunsOn(root, opts);

  const lines = [
    "## Surface Book runs-on lock",
    "",
    `Workflow files: **${result.workflowFiles.join(", ") || "(none)"}**`,
    `Jobs checked: **${result.checkedJobs}**`,
    "",
  ];

  if (result.ok) {
    lines.push("OK: every job uses the Surface Book self-hosted label set.", "");
  } else {
    lines.push("FAIL: one or more jobs are not locked to Surface Book.", "");
    for (const f of result.failures) {
      lines.push(`- ${f.message}`);
    }
    lines.push("");
  }

  const summary = lines.join("\n");
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, summary, { flag: "a" });
  }
  console.log(summary);

  if (!result.ok) {
    for (const f of result.failures) {
      console.error(`::error::${f.message}`);
    }
    if (opts.throwOnFail) {
      const err = new Error(result.failures.map((f) => f.message).join("\n"));
      err.result = result;
      throw err;
    }
    process.exit(1);
  }

  console.log("surfacebook-runs-on: ok");
  return result;
}

const isMain =
  process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  main();
}
