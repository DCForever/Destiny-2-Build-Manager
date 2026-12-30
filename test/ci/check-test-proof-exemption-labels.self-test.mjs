#!/usr/bin/env node
/**
 * Fixtures for scripts/ci/check-test-proof-exemption-labels.mjs
 * (label gate only — no Flutter).
 */
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  REFACTOR_ONLY_LABEL,
  TEST_EXEMPTION_LABEL,
} from "../../scripts/ci/test-proof-exemptions.mjs";
import { main as exemptionMain } from "../../scripts/ci/check-test-proof-exemption-labels.mjs";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

function git(args, cwd) {
  return execFileSync("git", args, {
    cwd,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
}

function makeRepo() {
  const dir = mkdtempSync(join(tmpdir(), "tp-exemp-"));
  git(["init"], dir);
  git(["config", "user.email", "test@test.local"], dir);
  git(["config", "user.name", "test"], dir);
  writeFileSync(join(dir, "README.md"), "base\n");
  mkdirSync(join(dir, "flutter/packages/domain/lib"), { recursive: true });
  writeFileSync(join(dir, "flutter/packages/domain/lib/x.dart"), "int x = 1;\n");
  git(["add", "-A"], dir);
  git(["commit", "-m", "base"], dir);
  git(["branch", "-M", "main"], dir);
  return dir;
}

ok("non-PR event skips", () => {
  const r = exemptionMain({
    eventName: "push",
    throwOnFail: true,
    labels: [],
    git: () => {
      throw new Error("git must not run on skip");
    },
  });
  if (!r.skipped) throw new Error("expected skip");
});

ok("no exemptions passes without risk/test-exemption", () => {
  const dir = makeRepo();
  try {
    writeFileSync(join(dir, "README.md"), "changed\n");
    git(["add", "-A"], dir);
    git(["commit", "-m", "docs"], dir);
    const r = exemptionMain({
      eventName: "pull_request",
      repoRoot: dir,
      preferredBase: "main",
      labels: [],
      throwOnFail: true,
      git: (args, cwd = dir) => git(args, cwd),
    });
    if (!r.ok || r.exemptionGate.required) {
      throw new Error(JSON.stringify(r));
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("refactor-only without risk/test-exemption fails", () => {
  const dir = makeRepo();
  try {
    writeFileSync(join(dir, "README.md"), "changed\n");
    git(["add", "-A"], dir);
    git(["commit", "-m", "docs"], dir);
    let threw = false;
    try {
      exemptionMain({
        eventName: "pull_request",
        repoRoot: dir,
        preferredBase: "main",
        labels: [REFACTOR_ONLY_LABEL],
        throwOnFail: true,
        git: (args, cwd = dir) => git(args, cwd),
      });
    } catch (err) {
      threw = true;
      if (!String(err.message || err).includes(TEST_EXEMPTION_LABEL)) {
        throw err;
      }
    }
    if (!threw) throw new Error("expected fail");
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("refactor-only with risk/test-exemption passes", () => {
  const dir = makeRepo();
  try {
    writeFileSync(join(dir, "README.md"), "changed\n");
    git(["add", "-A"], dir);
    git(["commit", "-m", "docs"], dir);
    const r = exemptionMain({
      eventName: "pull_request",
      repoRoot: dir,
      preferredBase: "main",
      labels: [REFACTOR_ONLY_LABEL, TEST_EXEMPTION_LABEL],
      throwOnFail: true,
      git: (args, cwd = dir) => git(args, cwd),
    });
    if (!r.ok || !r.exemptionGate.required) {
      throw new Error(JSON.stringify(r));
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

console.log("check-test-proof-exemption-labels self-test: ok");
