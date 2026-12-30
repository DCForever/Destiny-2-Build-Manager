#!/usr/bin/env node
/**
 * Fixtures for scripts/ci/check-surfacebook-runs-on-lib.mjs.
 * Scans all workflow files generically (including a future pr-metadata.yml).
 */
import { mkdtempSync, mkdirSync, writeFileSync, rmSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import {
  extractJobRunsOn,
  parseFlowSequence,
  sameLabelSet,
  loadAllowlist,
  evaluateWorkflowJobs,
  checkSurfacebookRunsOn,
} from "../../scripts/ci/check-surfacebook-runs-on-lib.mjs";
import { main as checkMain } from "../../scripts/ci/check-surfacebook-runs-on.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");
const REQUIRED = ["self-hosted", "windows", "surfacebook", "destiny"];

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("parseFlowSequence splits labels", () => {
  const labels = parseFlowSequence(
    "[self-hosted, windows, surfacebook, destiny]",
  );
  if (!sameLabelSet(labels, REQUIRED)) {
    throw new Error(JSON.stringify(labels));
  }
});

ok("sameLabelSet ignores order", () => {
  if (!sameLabelSet(["b", "a"], ["a", "b"])) {
    throw new Error("order should not matter");
  }
});

ok("extractJobRunsOn reads scalar / flow / block forms", () => {
  const src = `
name: sample
jobs:
  alpha:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
  beta:
    runs-on: [self-hosted, windows, surfacebook, destiny]
    steps:
      - run: echo hi
  gamma:
    runs-on:
      - self-hosted
      - windows
      - surfacebook
      - destiny
    steps:
      - run: echo hi
`;
  const jobs = extractJobRunsOn(src, "sample.yml");
  if (jobs.length !== 3) throw new Error(`expected 3 jobs, got ${jobs.length}`);
  const byId = Object.fromEntries(jobs.map((j) => [j.jobId, j.runsOn]));
  if (!sameLabelSet(byId.alpha, ["ubuntu-latest"])) {
    throw new Error(JSON.stringify(byId.alpha));
  }
  if (!sameLabelSet(byId.beta, REQUIRED)) {
    throw new Error(JSON.stringify(byId.beta));
  }
  if (!sameLabelSet(byId.gamma, REQUIRED)) {
    throw new Error(JSON.stringify(byId.gamma));
  }
});

ok("extractJobRunsOn ignores step runs: keys", () => {
  const src = `
jobs:
  only:
    runs-on: [self-hosted, windows, surfacebook, destiny]
    steps:
      - name: composite-ish
        runs: |
          echo not-a-runner
`;
  const jobs = extractJobRunsOn(src);
  if (jobs.length !== 1) throw new Error(String(jobs.length));
  if (!sameLabelSet(jobs[0].runsOn, REQUIRED)) {
    throw new Error(JSON.stringify(jobs[0].runsOn));
  }
});

ok("missing runs-on fail-closed", () => {
  const src = `
jobs:
  broken:
    steps:
      - run: echo
`;
  let threw = false;
  try {
    extractJobRunsOn(src, "broken.yml");
  } catch {
    threw = true;
  }
  if (!threw) throw new Error("expected throw");
});

ok("evaluateWorkflowJobs flags hosted runners", () => {
  const allowlist = loadAllowlist(
    JSON.stringify({ requiredRunsOnLabels: REQUIRED, jobExceptions: {} }),
  );
  const failures = evaluateWorkflowJobs({
    workflowFile: "ci.yml",
    jobs: [
      { jobId: "size-risk", runsOn: ["ubuntu-latest"], line: 1 },
      {
        jobId: "flutter-db-windows",
        runsOn: REQUIRED,
        line: 2,
      },
    ],
    allowlist,
  });
  if (failures.length !== 1 || failures[0].jobId !== "size-risk") {
    throw new Error(JSON.stringify(failures));
  }
});

ok("jobExceptions allow a named override", () => {
  const allowlist = loadAllowlist(
    JSON.stringify({
      requiredRunsOnLabels: REQUIRED,
      jobExceptions: {
        "future.yml::special": ["ubuntu-latest"],
      },
    }),
  );
  const failures = evaluateWorkflowJobs({
    workflowFile: "future.yml",
    jobs: [{ jobId: "special", runsOn: ["ubuntu-latest"], line: 3 }],
    allowlist,
  });
  if (failures.length !== 0) throw new Error(JSON.stringify(failures));
});

ok("checkSurfacebookRunsOn scans every workflow file in a dir", () => {
  const root = mkdtempSync(join(tmpdir(), "sb-runs-on-"));
  try {
    const wf = join(root, ".github/workflows");
    mkdirSync(wf, { recursive: true });
    mkdirSync(join(root, "scripts/ci"), { recursive: true });
    writeFileSync(
      join(root, "scripts/ci/surfacebook-runs-on-allowlist.json"),
      JSON.stringify({ requiredRunsOnLabels: REQUIRED, jobExceptions: {} }),
    );
    writeFileSync(
      join(wf, "ci.yml"),
      `
jobs:
  a:
    runs-on: [self-hosted, windows, surfacebook, destiny]
    steps: []
`,
    );
    // Future PR #238 file — must be scanned when present.
    writeFileSync(
      join(wf, "pr-metadata.yml"),
      `
jobs:
  meta:
    runs-on: ubuntu-latest
    steps: []
`,
    );
    const result = checkSurfacebookRunsOn(root);
    if (result.ok) throw new Error("expected fail on pr-metadata.yml");
    if (!result.workflowFiles.includes("pr-metadata.yml")) {
      throw new Error(JSON.stringify(result.workflowFiles));
    }
    if (!result.failures.some((f) => f.jobId === "meta")) {
      throw new Error(JSON.stringify(result.failures));
    }
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

ok("repo ci.yml currently satisfies the lock (or this PR will)", () => {
  // After the workflow rewrite this must pass against the real tree.
  const result = checkSurfacebookRunsOn(REPO_ROOT);
  if (!result.ok) {
    throw new Error(result.failures.map((f) => f.message).join("\n"));
  }
  if (result.checkedJobs < 1) throw new Error("no jobs checked");
});

ok("CLI main succeeds on repo root", () => {
  const result = checkMain({ repoRoot: REPO_ROOT, throwOnFail: true });
  if (!result.ok) throw new Error("main failed");
});

console.log("\nAll check-surfacebook-runs-on self-tests passed.");
