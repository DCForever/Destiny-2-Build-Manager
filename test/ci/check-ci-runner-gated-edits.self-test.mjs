#!/usr/bin/env node
/**
 * Fixtures for scripts/ci/check-ci-runner-gated-edits-lib.mjs.
 * Gate: FLAGS include ci-runner ⇒ require risk/ci-runner.
 * Allowlist detail: blob compare survives default 3-line context.
 * Labels: event / PR_LABELS only (no curl/gh drop).
 * Merge-base == HEAD with non-empty diff refuses (same as measure-size-risk).
 */
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  analyzeCiRunnerGatedEdits,
  buildLongAllowlistAppendDiffOutsideContext,
  buildLongAllowlistBaseAndHeadSources,
  extractAllowlistEntries,
  findAllowlistAdditions,
  findAllowlistAdditionsBetween,
  findWorkflowEditPaths,
  hasLabel,
  resolvePrLabels,
} from "../../scripts/ci/check-ci-runner-gated-edits-lib.mjs";
import { main as ciRunnerMain } from "../../scripts/ci/check-ci-runner-gated-edits.mjs";
import { refuseIfMergeBaseEqualsHeadUnlessEmpty } from "../../scripts/ci/measure-size-risk-lib.mjs";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

/** Unified diff shaped like 737b24b7 allowlist widening. */
const ALLOWLIST_WIDEN_DIFF = [
  "diff --git a/scripts/ci/check-new-ui-guards-lib.mjs b/scripts/ci/check-new-ui-guards-lib.mjs",
  "--- a/scripts/ci/check-new-ui-guards-lib.mjs",
  "+++ b/scripts/ci/check-new-ui-guards-lib.mjs",
  "@@ -8,12 +8,27 @@ import { readFileSync } from \"node:fs\";",
  " /** Production files outside new_ui/ that new-ui PRs may change. */",
  " export const NEW_UI_OUTSIDE_ALLOWLIST = [",
  '   "flutter/apps/windows_host/lib/app.dart",',
  '+  "flutter/apps/windows_host/lib/host_bootstrap.dart",',
  '   "flutter/apps/windows_host/lib/settings/settings_page.dart",',
  '   "flutter/apps/windows_host/lib/catalog/catalog_page.dart",',
  '   "flutter/packages/storage/lib/src/storage_root.dart",',
  '   "flutter/packages/storage/lib/destiny2_storage.dart",',
  "+  // Auto-backup builds in app.db (schema + open guard + repos).",
  '+  "flutter/packages/db/lib/destiny2_db.dart",',
  '+  "flutter/packages/db/lib/src/app_database.dart",',
  "+];",
].join("\n");

ok("737b24b7-shaped allowlist widening is detected in hunk", () => {
  const adds = findAllowlistAdditions(ALLOWLIST_WIDEN_DIFF);
  if (adds.length < 2) {
    throw new Error(`expected ≥2 allowlist adds, got ${JSON.stringify(adds)}`);
  }
});

ok("default-U3 long allowlist append: hunk detector returns []", () => {
  const diff = buildLongAllowlistAppendDiffOutsideContext();
  const adds = findAllowlistAdditions(diff);
  if (adds.length !== 0) {
    throw new Error(
      `expected [] when decl is outside -U3 context, got ${JSON.stringify(adds)}`,
    );
  }
});

ok("same long allowlist append: blob compare finds the new entry", () => {
  const { base, head } = buildLongAllowlistBaseAndHeadSources();
  if (extractAllowlistEntries(base).length !== 40) {
    throw new Error(`base entries ${extractAllowlistEntries(base).length}`);
  }
  const adds = findAllowlistAdditionsBetween(
    base,
    head,
    "scripts/ci/check-new-ui-guards-lib.mjs",
  );
  if (adds.length !== 1) {
    throw new Error(`expected 1 add, got ${JSON.stringify(adds)}`);
  }
  if (!adds[0].line.includes("destiny2_db.dart")) {
    throw new Error(JSON.stringify(adds));
  }
});

ok("be1d4178-shaped workflow edit is detected", () => {
  const paths = findWorkflowEditPaths("M\t.github/workflows/ci.yml");
  if (!paths.includes(".github/workflows/ci.yml")) {
    throw new Error(JSON.stringify(paths));
  }
});

ok("ci-runner FLAG without label fails", () => {
  const r = analyzeCiRunnerGatedEdits({
    flags: ["ci-runner"],
    labels: [],
  });
  if (r.ok) throw new Error("expected fail without label");
  if (!r.gated) throw new Error("expected gated");
});

ok("ci-runner FLAG with risk/ci-runner passes", () => {
  const r = analyzeCiRunnerGatedEdits({
    flags: ["ci-runner"],
    labels: ["risk/ci-runner", "size/large"],
  });
  if (!r.ok) throw new Error("expected ok with label");
});

ok("scripts/ci edit (any) fails without risk/ci-runner via allPaths", () => {
  const r = analyzeCiRunnerGatedEdits({
    allPaths: ["scripts/ci/check-bungie-writes.mjs"],
    nameStatus: "M\tscripts/ci/check-bungie-writes.mjs",
    patch: [
      "diff --git a/scripts/ci/check-bungie-writes.mjs b/scripts/ci/check-bungie-writes.mjs",
      "--- a/scripts/ci/check-bungie-writes.mjs",
      "+++ b/scripts/ci/check-bungie-writes.mjs",
      "@@ -1 +1,2 @@",
      " // header",
      "+const x = 1;",
    ].join("\n"),
    labels: [],
  });
  if (r.ok) throw new Error(`expected fail for scripts/ci gate path: ${JSON.stringify(r)}`);
  if (!r.gated) throw new Error("expected gated from allPaths/isCiGatePath");
});

ok("test/ci edit also gates without label", () => {
  const r = analyzeCiRunnerGatedEdits({
    allPaths: ["test/ci/measure-size-risk.self-test.mjs"],
    labels: [],
  });
  if (r.ok) throw new Error("expected fail for test/ci");
});

ok("non-gate path without ci-runner flag is ok", () => {
  const r = analyzeCiRunnerGatedEdits({
    flags: [],
    allPaths: ["flutter/packages/domain/lib/x.dart"],
    labels: [],
  });
  if (!r.ok) throw new Error(JSON.stringify(r));
  if (r.gated) throw new Error("should not be gated");
});

ok("hasLabel is case-insensitive", () => {
  if (!hasLabel(["Risk/CI-Runner"], "risk/ci-runner")) {
    throw new Error("case");
  }
});

ok("comment-only allowlist line is not an entry addition", () => {
  const patch = [
    "diff --git a/scripts/ci/check-new-ui-guards-lib.mjs b/scripts/ci/check-new-ui-guards-lib.mjs",
    "--- a/scripts/ci/check-new-ui-guards-lib.mjs",
    "+++ b/scripts/ci/check-new-ui-guards-lib.mjs",
    "@@ -8,3 +8,4 @@",
    " export const NEW_UI_OUTSIDE_ALLOWLIST = [",
    '   "flutter/apps/windows_host/lib/app.dart",',
    "+  // just a comment",
    " ];",
  ].join("\n");
  const adds = findAllowlistAdditions(patch);
  if (adds.length) throw new Error(JSON.stringify(adds));
});

ok("resolvePrLabels reads event payload (no curl/gh)", () => {
  const dir = mkdtempSync(join(tmpdir(), "ci-runner-labels-"));
  const eventPath = join(dir, "event.json");
  writeFileSync(
    eventPath,
    JSON.stringify({
      pull_request: {
        number: 119,
        labels: [{ name: "risk/ci-runner" }, { name: "size/small" }],
      },
    }),
  );
  try {
    const labels = resolvePrLabels({
      env: { GITHUB_EVENT_PATH: eventPath },
      // If curl/gh were still consulted, a throwing sh would drop labels.
      sh: () => {
        throw new Error("network lookup must not be required");
      },
    });
    if (!labels.includes("risk/ci-runner") || !labels.includes("size/small")) {
      throw new Error(`expected event labels, got ${JSON.stringify(labels)}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("resolvePrLabels keeps PR_LABELS when event absent (no gh fill)", () => {
  const labels = resolvePrLabels({
    env: { PR_LABELS: "risk/ci-runner,size/large" },
    sh: () => {
      throw new Error("gh must not be called");
    },
  });
  if (!hasLabel(labels, "risk/ci-runner")) {
    throw new Error(JSON.stringify(labels));
  }
});

ok("resolvePrLabels fails closed on unreadable event path", () => {
  let threw = false;
  try {
    resolvePrLabels({
      env: { GITHUB_EVENT_PATH: "/tmp/does-not-exist-ci-runner-event.json" },
    });
  } catch (err) {
    threw = true;
    if (!String(err.message || err).includes("GITHUB_EVENT_PATH")) {
      throw new Error(`unexpected message: ${err}`);
    }
  }
  if (!threw) throw new Error("expected throw on bad event path");
});

ok("refuse when merge-base equals HEAD and PR diff is non-empty", () => {
  const sha = "abc111same";
  let threw = false;
  let message = "";
  try {
    refuseIfMergeBaseEqualsHeadUnlessEmpty({
      mergeBase: sha,
      headSha: sha,
      nameStatus: "M\tscripts/ci/check-ci-runner-gated-edits.mjs",
    });
  } catch (err) {
    threw = true;
    message = err instanceof Error ? err.message : String(err);
  }
  if (!threw) throw new Error("expected refuse for non-empty PR");
  if (!message.includes("merge-base equals HEAD")) {
    throw new Error(`message missing refuse reason: ${message}`);
  }
});

ok("ci-runner main refuses merge-base == HEAD with non-empty diff", () => {
  const sha = "deadbeefmergebaseeqhead";
  const preferredSha = "preferredsha0000000000000000000000000001";
  let threw = false;
  let message = "";
  const sh = (c) => {
    // resolveSizeRiskBase uses argv-style: git rev-parse --verify REF
    if (c.startsWith("git rev-parse --verify origin/main")) return preferredSha;
    if (c.startsWith("git rev-parse --verify HEAD")) return sha;
    if (c.startsWith("git merge-base")) return sha;
    if (c === "git rev-parse HEAD") return sha;
    if (c.startsWith("git diff --name-status")) {
      return "M\tscripts/ci/check-ci-runner-gated-edits.mjs";
    }
    if (c.startsWith("git diff")) return "";
    if (c.startsWith("git show")) return "";
    throw new Error(`unexpected sh: ${c}`);
  };
  try {
    ciRunnerMain({
      preferredBase: "origin/main",
      sh,
      labels: ["risk/ci-runner"],
      allowlistAdds: [],
      throwOnFail: true,
    });
  } catch (err) {
    threw = true;
    message = err instanceof Error ? err.message : String(err);
  }
  if (!threw) throw new Error("expected main() to refuse");
  if (
    !message.includes("fail closed") &&
    !message.includes("base unresolved") &&
    !message.includes("merge-base")
  ) {
    throw new Error(`expected merge-base refuse, got: ${message}`);
  }
});

ok("AUDIT-20261231-BUG-03: hardened CI scripts do not invoke execSync or 2>/dev/null", () => {
  const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "../..");
  const files = [
    "scripts/ci/check-ci-runner-gated-edits.mjs",
    "scripts/ci/measure-size-risk.mjs",
    "scripts/ci/check-new-ui-guards-lib.mjs",
    "scripts/ci/check-dim-link-raw-keys.mjs",
    "scripts/ci/check-orphan-goldens-lib.mjs",
  ];
  for (const rel of files) {
    const src = readFileSync(join(repoRoot, rel), "utf8");
    if (/\bexecSync\b/.test(src)) {
      throw new Error(`${rel} still references execSync (shell injection risk)`);
    }
    if (src.includes("2>/dev/null")) {
      throw new Error(`${rel} still contains POSIX-only 2>/dev/null`);
    }
  }
});

console.log("check-ci-runner-gated-edits self-test: ok");
