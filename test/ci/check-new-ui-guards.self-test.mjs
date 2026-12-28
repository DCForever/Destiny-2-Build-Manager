#!/usr/bin/env node
/** Seeded-failure fixtures for scripts/ci/check-new-ui-guards*.mjs */
import { execSync, spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { runNewUiGuards } from "../../scripts/ci/check-new-ui-guards.mjs";
import {
  CREDENTIAL_BAN_EXEMPTIONS_REL,
  NEW_UI_OUTSIDE_ALLOWLIST,
  diffHasCredentialPattern,
  exemptionBlobsMatch,
  exemptionPathsMatch,
  extractCredentialBanDiffText,
  findBoundaryViolations,
  findCredentialBanViolations,
  findGoldenLockViolations,
  findNewUiOnlyViolations,
  hasLabel,
  isAllowedOutsideNewUi,
  isCredentialBanExemptionsControlPath,
  isValidCredentialBanExemptions,
  loadCredentialBanExemptions,
  parseNameStatus,
  resolveCredentialBanEventKind,
  resolveCurrentPrNumber,
  resolvePrLabels,
  shouldEnforceBoundary,
} from "../../scripts/ci/check-new-ui-guards-lib.mjs";
import { AUTH_SYMBOL } from "../../scripts/ci/measure1.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "../..");

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("allowlist accepts app.dart + builds_mock_page*.dart", () => {
  if (!isAllowedOutsideNewUi("flutter/apps/windows_host/lib/app.dart")) {
    throw new Error("app.dart must be allowlisted");
  }
  if (
    !isAllowedOutsideNewUi(
      "flutter/apps/windows_host/lib/builds_mock/builds_mock_page_rail.dart",
    )
  ) {
    throw new Error("builds_mock_page*.dart must match");
  }
  for (const path of [
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_build_id_links.dart",
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_logic.dart",
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_matrix.dart",
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_models.dart",
    "flutter/packages/domain/lib/src/warlock_matrix/parse_warlock_matrix.dart",
    "flutter/packages/domain/lib/src/warlock_matrix/warlock_matrix_build.dart",
    "flutter/packages/domain/lib/destiny2_domain.dart",
    "flutter/packages/domain/lib/src/dim_loadouts/dim_share_url.dart",
    "flutter/packages/domain/lib/src/dim_loadouts/match_cached_dim_loadout.dart",
  ]) {
    if (!isAllowedOutsideNewUi(path)) {
      throw new Error(`matrix UI plumbing must be allowlisted: ${path}`);
    }
  }
});

ok("allowlist rejects legacy builds_mock *_card.dart widgets", () => {
  const legacyCardPath =
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_loadout_card.dart";
  if (isAllowedOutsideNewUi(legacyCardPath)) {
    throw new Error("deleted loadout_card.dart must stay outside the allowlist");
  }
  const allowlistedLegacyCards = NEW_UI_OUTSIDE_ALLOWLIST.filter((path) =>
    /^flutter\/apps\/windows_host\/lib\/builds_mock\/.*_card\.dart$/.test(path),
  );
  if (allowlistedLegacyCards.length > 0) {
    throw new Error(
      `legacy *_card.dart widgets must not be allowlisted: ${allowlistedLegacyCards.join(", ")}`,
    );
  }
  if (
    isAllowedOutsideNewUi(
      "flutter/apps/windows_host/lib/builds_mock/example_legacy_card.dart",
    )
  ) {
    throw new Error("legacy *_card.dart pattern must not match the allowlist");
  }
});

ok("allowlist accepts live builds_optimize_controller.dart", () => {
  const path =
    "flutter/apps/windows_host/lib/optimize/builds_optimize_controller.dart";
  if (!isAllowedOutsideNewUi(path)) {
    throw new Error(
      "builds_optimize_controller.dart is still live (New UI detail/pool) and must stay allowlisted",
    );
  }
  if (!NEW_UI_OUTSIDE_ALLOWLIST.includes(path)) {
    throw new Error("controller must be an explicit NEW_UI_OUTSIDE_ALLOWLIST entry");
  }
  const v = findBoundaryViolations([path]);
  if (v.includes(path)) {
    throw new Error(
      `editing builds_optimize_controller.dart must be allowed; got ${JSON.stringify(v)}`,
    );
  }
});

ok("boundary flags re-added deleted legacy production paths", () => {
  const readded = [
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_loadout_card.dart",
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_derived_title.dart",
    "flutter/apps/windows_host/lib/builds_mock/builds_gap_report_section.dart",
    "flutter/apps/windows_host/lib/optimize/builds_armor_pool_panel.dart",
    "flutter/apps/windows_host/lib/optimize/builds_optimize_results_panel.dart",
    "flutter/apps/windows_host/lib/optimize/builds_weapon_optimize_results_panel.dart",
  ];
  const v = findBoundaryViolations(readded);
  for (const path of readded) {
    if (!v.includes(path)) {
      throw new Error(
        `re-added deleted path must be a boundary violation: ${path}; got ${JSON.stringify(v)}`,
      );
    }
  }
});

ok("boundary fails for file outside allowlist", () => {
  const v = findBoundaryViolations([
    "flutter/apps/windows_host/lib/new_ui/shell/new_ui_shell.dart",
    "flutter/apps/windows_host/lib/sets/sets_library_page.dart",
  ]);
  if (!v.includes("flutter/apps/windows_host/lib/sets/sets_library_page.dart")) {
    throw new Error(`expected sets violation, got ${JSON.stringify(v)}`);
  }
  if (v.some((p) => p.includes("/new_ui/"))) {
    throw new Error("new_ui paths must not be boundary violations");
  }
});

ok("golden lock fails when existing PNG modified without label", () => {
  const entries = parseNameStatus(
    "M\tflutter/apps/windows_host/test/goldens/ui_polish/shell_builds_desktop.png\n",
  );
  const v = findGoldenLockViolations(entries, []);
  if (!v.length) throw new Error("expected golden lock violation");
});

ok("golden lock allows modification with golden-change label", () => {
  const entries = parseNameStatus(
    "M\tflutter/apps/windows_host/test/goldens/ui_polish/shell_settings_desktop.png\n",
  );
  const v = findGoldenLockViolations(entries, ["golden-change"]);
  if (v.length) throw new Error(`unexpected ${JSON.stringify(v)}`);
});

ok("golden lock allows new new-UI goldens without golden-change", () => {
  const entries = parseNameStatus(
    "A\tflutter/apps/windows_host/test/goldens/new_ui/shell_rail_desktop.png\n",
  );
  const v = findGoldenLockViolations(entries, []);
  if (v.length) {
    throw new Error(`new new-ui golden blocked: ${JSON.stringify(v)}`);
  }
});

ok("credential ban fails for oauth_account_card.dart", () => {
  const v = findCredentialBanViolations([
    "flutter/apps/windows_host/lib/settings/oauth_account_card.dart",
  ]);
  if (!v.length) throw new Error("expected oauth ban");
});

ok("credential ban fails for packages/bungie path", () => {
  const v = findCredentialBanViolations([
    "flutter/packages/bungie/lib/src/oauth/token_store.dart",
  ]);
  if (!v.length) throw new Error("expected bungie ban");
});

const BUNGIE_SAFE =
  "flutter/packages/bungie/lib/src/oauth/safety_fix.dart";
const BUNGIE_OTHER =
  "flutter/packages/bungie/lib/src/oauth/other.dart";
const CRED_OUTSIDE =
  "flutter/packages/domain/lib/src/credential_helper.dart";
const CLEAN_BLOB = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const STALE_BLOB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const TEST_PR = 166;

function fileEntry(path, blob, pr = TEST_PR) {
  return { path, blob, pr };
}

function exemptOpts(files, extra = {}) {
  const withPr = files.map((f) =>
    fileEntry(f.path, f.blob, f.pr !== undefined ? f.pr : TEST_PR),
  );
  return {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: TEST_PR,
      reason: "test exemption",
      files: withPr,
    },
    base: "origin/main",
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB, ...(extra.blobByPath || {}) },
    diffByPath: {
      [BUNGIE_SAFE]: "void safeFix() {}\n",
      ...(extra.diffByPath || {}),
    },
    ...extra,
  };
}

ok("credential ban: no exemption fails", () => {
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: { pr: 0, reason: "none", files: [] },
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error(`expected ban without exemption, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: wrong or stale blob fails", () => {
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: STALE_BLOB }], {
      blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    }),
  );
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error(`stale blob must fail, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: partial file list fails on omitted paths", () => {
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE, BUNGIE_OTHER],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
      diffByPath: {
        [BUNGIE_SAFE]: "void safeFix() {}\n",
        [BUNGIE_OTHER]: "void other() {}\n",
      },
      entries: [
        { status: "M", path: BUNGIE_SAFE },
        { status: "M", path: BUNGIE_OTHER },
      ],
    }),
  );
  if (v.includes(BUNGIE_SAFE)) {
    throw new Error("listed+matching path should be exempt");
  }
  if (!v.includes(BUNGIE_OTHER)) {
    throw new Error(`omitted path must fail, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: credential pattern in exempted diff fails", () => {
  if (!diffHasCredentialPattern("const x = refresh_token;")) {
    throw new Error("AUTH_SYMBOL must match refresh_token in diff text");
  }
  if (!AUTH_SYMBOL.test("Authorization: Bearer x")) {
    throw new Error("AUTH_SYMBOL must include Bearer/Authorization");
  }
  if (!AUTH_SYMBOL.test("-----BEGIN RSA PRIVATE KEY-----")) {
    throw new Error("AUTH_SYMBOL must include private-key header");
  }
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      diffByPath: { [BUNGIE_SAFE]: "+final refresh_token = raw;\n" },
    }),
  );
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error(`credential pattern in diff must fail, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: deleted banned path fails even when listed", () => {
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      entries: [{ status: "D", path: BUNGIE_SAFE }],
    }),
  );
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error(`deleted path must never be exempt, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: rename-from (old) banned path fails even when listed", () => {
  const oldPath = BUNGIE_SAFE;
  const newPath = "flutter/packages/bungie/lib/src/oauth/safety_fix_v2.dart";
  const entries = parseNameStatus(`R100\t${oldPath}\t${newPath}\n`);
  const v = findCredentialBanViolations(
    [oldPath, newPath],
    exemptOpts(
      [
        { path: oldPath, blob: CLEAN_BLOB },
        { path: newPath, blob: CLEAN_BLOB },
      ],
      {
        entries,
        blobByPath: { [oldPath]: CLEAN_BLOB, [newPath]: CLEAN_BLOB },
        diffByPath: {
          [oldPath]: "void old() {}\n",
          [newPath]: "void neu() {}\n",
        },
      },
    ),
  );
  if (!v.includes(oldPath)) {
    throw new Error(`rename-from must never be exempt, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: malformed or missing exemptions falls back to full ban", () => {
  if (isValidCredentialBanExemptions({ pr: 1, reason: "x" })) {
    throw new Error("missing files array must be invalid");
  }
  const missing = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    readFile: () => {
      throw new Error("ENOENT");
    },
  });
  if (missing.ok) throw new Error("missing file must fail closed");
  const malformed = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    readFile: () => "{ not json",
  });
  if (malformed.ok) throw new Error("malformed JSON must fail closed");
  const vMissing = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: null,
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!vMissing.includes(BUNGIE_SAFE)) {
    throw new Error("missing exemptions must apply full ban");
  }
  const vBad = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: { pr: 1, reason: "x", files: "nope" },
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!vBad.includes(BUNGIE_SAFE)) {
    throw new Error("malformed exemptions must apply full ban");
  }
});

ok("credential ban: empty or whitespace reason fails closed", () => {
  if (isValidCredentialBanExemptions({ pr: 0, reason: "", files: [] })) {
    throw new Error("empty reason must be invalid");
  }
  if (isValidCredentialBanExemptions({ pr: 0, reason: "   \t\n", files: [] })) {
    throw new Error("whitespace-only reason must be invalid");
  }
  const loaded = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: { pr: 0, reason: "  ", files: [] },
  });
  if (loaded.ok) throw new Error("whitespace reason must fail closed on load");
});

ok("credential ban: duplicate path entries fail closed", () => {
  const dup = {
    pr: TEST_PR,
    reason: "dup",
    files: [
      fileEntry(BUNGIE_SAFE, CLEAN_BLOB),
      fileEntry(BUNGIE_SAFE, STALE_BLOB),
    ],
  };
  if (isValidCredentialBanExemptions(dup)) {
    throw new Error("duplicate paths must be invalid");
  }
  const loaded = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: dup,
  });
  if (loaded.ok) throw new Error("duplicate paths must fail closed on load");
});

ok("credential ban: wrong entry pr fails closed", () => {
  const loaded = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: TEST_PR,
      reason: "wrong entry pr",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, 999)],
    },
  });
  if (loaded.ok) throw new Error("wrong entry.pr must fail closed");
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB, pr: 999 }], {
      entries: [{ status: "M", path: BUNGIE_SAFE }],
    }),
  );
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("wrong entry.pr must keep the ban");
  }
});

ok("credential ban: missing current PR number fails closed", () => {
  if (resolveCurrentPrNumber({ env: {} }) !== null) {
    throw new Error("empty env must yield null PR number");
  }
  if (
    resolveCurrentPrNumber({ env: { GITHUB_REF: "refs/pull/169/merge" } }) !==
    169
  ) {
    throw new Error("GITHUB_REF refs/pull/N/merge must yield N");
  }
  const loaded = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: null,
    exemptions: {
      pr: TEST_PR,
      reason: "ok",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
  });
  if (loaded.ok) throw new Error("missing PR number must fail closed");
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: null,
    exemptions: {
      pr: TEST_PR,
      reason: "ok",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safe() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("missing PR number must apply full ban");
  }
});

ok("credential ban: credential path outside bungie with no entry still fails", () => {
  const v = findCredentialBanViolations(
    [CRED_OUTSIDE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      entries: [{ status: "M", path: CRED_OUTSIDE }],
      blobByPath: { [CRED_OUTSIDE]: CLEAN_BLOB },
      diffByPath: { [CRED_OUTSIDE]: "void helper() {}\n" },
    }),
  );
  if (!v.includes(CRED_OUTSIDE)) {
    throw new Error(`outside credential path must fail, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: matching blob + clean diff passes (positive)", () => {
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      entries: [{ status: "M", path: BUNGIE_SAFE }],
    }),
  );
  if (v.length) {
    throw new Error(`clean exempted path must pass, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: exemptions control file path is not self-banned", () => {
  const v = findCredentialBanViolations(
    [CREDENTIAL_BAN_EXEMPTIONS_REL, BUNGIE_SAFE],
    {
      eventKind: "pull_request",
      currentPrNumber: TEST_PR,
      exemptions: { pr: 0, reason: "none", files: [] },
      entries: [
        { status: "A", path: CREDENTIAL_BAN_EXEMPTIONS_REL },
        { status: "M", path: BUNGIE_SAFE },
      ],
    },
  );
  if (v.includes(CREDENTIAL_BAN_EXEMPTIONS_REL)) {
    throw new Error(
      `exemptions JSON must not self-match /credential/i: ${JSON.stringify(v)}`,
    );
  }
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("bungie path must still be banned without an entry");
  }
});

ok("credential ban: path match is exact (not prefix)", () => {
  if (exemptionPathsMatch(BUNGIE_SAFE, `${BUNGIE_SAFE}/extra`)) {
    throw new Error("prefix must not match");
  }
  const nested = `${BUNGIE_SAFE}/extra.dart`;
  const v = findCredentialBanViolations(
    [nested],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      entries: [{ status: "M", path: nested }],
      blobByPath: { [nested]: CLEAN_BLOB },
      diffByPath: { [nested]: "void nested() {}\n" },
    }),
  );
  if (!v.includes(nested)) {
    throw new Error("prefix-loosened match would wrongly exempt nested path");
  }
});

ok("credential ban: path match is case-sensitive", () => {
  const lower = CRED_OUTSIDE;
  const mixed = "flutter/packages/domain/lib/src/Credential_helper.dart";
  if (exemptionPathsMatch(lower, mixed)) {
    throw new Error("case-insensitive path match must not be used");
  }
  // Both match /credential/i; only exact entry path may be exempt.
  const v = findCredentialBanViolations(
    [mixed],
    exemptOpts([{ path: lower, blob: CLEAN_BLOB }], {
      entries: [{ status: "M", path: mixed }],
      blobByPath: { [mixed]: CLEAN_BLOB },
      diffByPath: { [mixed]: "void x() {}\n" },
    }),
  );
  if (!v.includes(mixed)) {
    throw new Error("case-insensitive entry match would wrongly exempt");
  }
});

ok("credential ban: blob compare is exact (not prefix)", () => {
  if (exemptionBlobsMatch(CLEAN_BLOB.slice(0, 8), CLEAN_BLOB)) {
    throw new Error("blob prefix must not match");
  }
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB.slice(0, 8) }], {
      blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
      entries: [{ status: "M", path: BUNGIE_SAFE }],
    }),
  );
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("blob prefix match would wrongly exempt");
  }
});

ok("credential ban: removed diff lines are scanned for AUTH_SYMBOL", () => {
  const patch = [
    "diff --git a/x b/x",
    "--- a/x",
    "+++ b/x",
    "@@ -1,1 +1,1 @@",
    "-final refresh_token = old;",
    "+final safe = 1;",
  ].join("\n");
  const text = extractCredentialBanDiffText(patch);
  if (!diffHasCredentialPattern(text)) {
    throw new Error("removed refresh_token must be detected in diff text");
  }
  const v = findCredentialBanViolations(
    [BUNGIE_SAFE],
    exemptOpts([{ path: BUNGIE_SAFE, blob: CLEAN_BLOB }], {
      diffByPath: { [BUNGIE_SAFE]: text },
      entries: [{ status: "M", path: BUNGIE_SAFE }],
    }),
  );
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("skipping removed-line scan would wrongly pass");
  }
});

ok("credential ban: missing base fails closed (stubbed git succeeds)", () => {
  // Blob lookup succeeds via stub; git diff returns a clean patch so an
  // unexpected sh throw cannot mask removal of the missing-base check.
  // (Real git would fail rev-parse for this fake path and mask the mutation.)
  const cleanPatch = [
    "diff --git a/x b/x",
    "--- a/x",
    "+++ b/x",
    "@@ -1 +1,2 @@",
    " void base() {}",
    "+void safeFix() {}",
  ].join("\n");
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: TEST_PR,
      reason: "test",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
    entries: [{ status: "M", path: BUNGIE_SAFE }],
    // no base, no diffByPath, no blobByPath
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return CLEAN_BLOB;
      if (String(cmd).includes("git diff")) return cleanPatch;
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("missing base must fail closed, not skip diff scan");
  }
});

ok("credential ban: blob lookup failure counts as violation (diff would succeed)", () => {
  // rev-parse throws; git diff would return a clean patch. Ignoring the
  // rev-parse failure must not fall through to a clean exemption.
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: TEST_PR,
      reason: "test",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) {
        throw new Error("rev-parse failed");
      }
      if (String(cmd).includes("git diff")) {
        return [
          "diff --git a/x b/x",
          "--- a/x",
          "+++ b/x",
          "@@ -1 +1,2 @@",
          " void base() {}",
          "+void safeFix() {}",
        ].join("\n");
      }
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("blob lookup failure must be a violation");
  }
});

ok("credential ban: wrong top-level pr fails closed", () => {
  const loaded = loadCredentialBanExemptions({
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: 999,
      reason: "wrong top-level pr",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, TEST_PR)],
    },
  });
  if (loaded.ok) throw new Error("wrong top-level pr must fail closed");
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "pull_request",
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: 999,
      reason: "wrong top-level pr",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, TEST_PR)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safe() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("wrong top-level pr must keep the ban");
  }
});

ok("credential ban: push event matching blob passes (no pr match required)", () => {
  if (resolveCredentialBanEventKind({ env: { GITHUB_EVENT_NAME: "push" } }) !== "push_like") {
    throw new Error("push must be push_like");
  }
  if (
    resolveCredentialBanEventKind({
      env: { GITHUB_EVENT_NAME: "workflow_dispatch" },
    }) !== "push_like"
  ) {
    throw new Error("workflow_dispatch must be push_like");
  }
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "push_like",
    // no currentPrNumber — push has no PR
    exemptions: {
      pr: 166,
      reason: "merged exemption",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, 166)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safeFix() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (v.length) {
    throw new Error(`push+matching blob must pass, got ${JSON.stringify(v)}`);
  }
});

ok("credential ban: push event stale blob fails", () => {
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "push_like",
    exemptions: {
      pr: 166,
      reason: "merged exemption",
      files: [fileEntry(BUNGIE_SAFE, STALE_BLOB, 166)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safeFix() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("push+stale blob must fail");
  }
});

ok("credential ban: push event with no entry fails", () => {
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: "push_like",
    exemptions: { pr: 0, reason: "none", files: [] },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safeFix() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("push with no entry must fail");
  }
});

ok("credential ban: unknown event type gives full ban", () => {
  if (resolveCredentialBanEventKind({ env: {} }) !== null) {
    throw new Error("unset event name must be unknown");
  }
  if (
    resolveCredentialBanEventKind({ env: { GITHUB_EVENT_NAME: "schedule" } }) !==
    null
  ) {
    throw new Error("unknown event must be null");
  }
  const loaded = loadCredentialBanExemptions({
    eventKind: null,
    exemptions: {
      pr: TEST_PR,
      reason: "ok",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
  });
  if (loaded.ok) throw new Error("unknown event must fail closed on load");
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
    eventKind: null,
    exemptions: {
      pr: TEST_PR,
      reason: "ok",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safe() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!v.includes(BUNGIE_SAFE)) {
    throw new Error("unknown event must apply full ban");
  }
});

ok("credential ban: event kind from GITHUB_EVENT_NAME (CI env path)", () => {
  // Do not pass eventKind — resolve via env the same way CI does.
  if (
    resolveCredentialBanEventKind({
      env: { GITHUB_EVENT_NAME: "pull_request" },
    }) !== "pull_request"
  ) {
    throw new Error("GITHUB_EVENT_NAME=pull_request must be pr-bound");
  }
  if (
    resolveCredentialBanEventKind({
      env: { GITHUB_EVENT_NAME: "pull_request_target" },
    }) !== "pull_request"
  ) {
    throw new Error("GITHUB_EVENT_NAME=pull_request_target must be pr-bound");
  }
  if (
    resolveCredentialBanEventKind({ env: { GITHUB_EVENT_NAME: "push" } }) !==
    "push_like"
  ) {
    throw new Error("GITHUB_EVENT_NAME=push must be blob-only");
  }
  if (
    resolveCredentialBanEventKind({
      env: { GITHUB_EVENT_NAME: "workflow_dispatch" },
    }) !== "push_like"
  ) {
    throw new Error("GITHUB_EVENT_NAME=workflow_dispatch must be blob-only");
  }
  if (resolveCredentialBanEventKind({ env: {} }) !== null) {
    throw new Error("unset GITHUB_EVENT_NAME must be full ban");
  }
  if (
    resolveCredentialBanEventKind({
      env: { GITHUB_EVENT_NAME: "schedule" },
    }) !== null
  ) {
    throw new Error("unknown GITHUB_EVENT_NAME must be full ban");
  }

  // pr-bound via env: wrong top-level pr fails closed (load path CI uses).
  const loadedPr = loadCredentialBanExemptions({
    env: { GITHUB_EVENT_NAME: "pull_request" },
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: 999,
      reason: "wrong top-level pr",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, TEST_PR)],
    },
  });
  if (loadedPr.ok) {
    throw new Error(
      "env pull_request must enforce top-level pr (pr-bound, not push-like)",
    );
  }
  const loadedTarget = loadCredentialBanExemptions({
    env: { GITHUB_EVENT_NAME: "pull_request_target" },
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: 999,
      reason: "wrong top-level pr",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, TEST_PR)],
    },
  });
  if (loadedTarget.ok) {
    throw new Error(
      "env pull_request_target must enforce top-level pr (pr-bound)",
    );
  }

  // blob-only via env: no currentPrNumber; wrong/old pr still passes on blob.
  const vPush = findCredentialBanViolations([BUNGIE_SAFE], {
    env: { GITHUB_EVENT_NAME: "push" },
    exemptions: {
      pr: 166,
      reason: "merged exemption",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, 166)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safeFix() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (vPush.length) {
    throw new Error(
      `env push must pass on matching blob, got ${JSON.stringify(vPush)}`,
    );
  }
  const vDispatch = findCredentialBanViolations([BUNGIE_SAFE], {
    env: { GITHUB_EVENT_NAME: "workflow_dispatch" },
    exemptions: {
      pr: 166,
      reason: "merged exemption",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB, 166)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safeFix() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (vDispatch.length) {
    throw new Error(
      `env workflow_dispatch must pass on matching blob, got ${JSON.stringify(vDispatch)}`,
    );
  }

  // unknown / unset via env → full ban even with matching blob.
  const vUnset = findCredentialBanViolations([BUNGIE_SAFE], {
    env: {},
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: TEST_PR,
      reason: "ok",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safe() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!vUnset.includes(BUNGIE_SAFE)) {
    throw new Error("unset GITHUB_EVENT_NAME must apply full ban");
  }
  const vSchedule = findCredentialBanViolations([BUNGIE_SAFE], {
    env: { GITHUB_EVENT_NAME: "schedule" },
    currentPrNumber: TEST_PR,
    exemptions: {
      pr: TEST_PR,
      reason: "ok",
      files: [fileEntry(BUNGIE_SAFE, CLEAN_BLOB)],
    },
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB },
    diffByPath: { [BUNGIE_SAFE]: "void safe() {}\n" },
    base: "origin/main",
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!vSchedule.includes(BUNGIE_SAFE)) {
    throw new Error("unknown GITHUB_EVENT_NAME must apply full ban");
  }
});

ok("credential ban: self-ban skip is exact path only", () => {
  if (isCredentialBanExemptionsControlPath(`${CREDENTIAL_BAN_EXEMPTIONS_REL}.bak`)) {
    throw new Error("suffix must not be treated as control file");
  }
  if (
    isCredentialBanExemptionsControlPath(
      `other/${CREDENTIAL_BAN_EXEMPTIONS_REL}`,
    )
  ) {
    throw new Error("prefixed path must not be treated as control file");
  }
  const widened = "scripts/ci/credential-ban-exemptions.json.bak";
  const v = findCredentialBanViolations(
    [widened],
    {
      eventKind: "pull_request",
      currentPrNumber: TEST_PR,
      exemptions: { pr: 0, reason: "none", files: [] },
      entries: [{ status: "A", path: widened }],
    },
  );
  if (!v.includes(widened)) {
    throw new Error("widened self-ban skip would miss /credential/i path");
  }
});

ok("boundary enforce when new-ui label present", () => {
  if (!shouldEnforceBoundary(["new-ui"], [])) {
    throw new Error("label must enforce boundary");
  }
  if (!hasLabel(["new-ui"], "new-ui")) throw new Error("hasLabel");
});

ok("boundary enforce when lib/new_ui path touched without label", () => {
  if (
    !shouldEnforceBoundary(
      [],
      ["flutter/apps/windows_host/lib/new_ui/theme/new_ui_tokens.dart"],
    )
  ) {
    throw new Error("new_ui path must enforce boundary");
  }
});

ok("boundary not enforced without label or new_ui path", () => {
  if (shouldEnforceBoundary([], ["flutter/apps/windows_host/lib/app.dart"])) {
    throw new Error("boundary must stay off without new-ui signal");
  }
});

ok("parseNameStatus emits both rename paths", () => {
  const entries = parseNameStatus(
    "R100\tflutter/apps/windows_host/test/goldens/ui_polish/old.png\tflutter/apps/windows_host/test/goldens/ui_polish/new.png\n",
  );
  const paths = entries.map((e) => e.path);
  if (!paths.includes("flutter/apps/windows_host/test/goldens/ui_polish/old.png")) {
    throw new Error(`missing old path: ${JSON.stringify(paths)}`);
  }
  if (!paths.includes("flutter/apps/windows_host/test/goldens/ui_polish/new.png")) {
    throw new Error(`missing new path: ${JSON.stringify(paths)}`);
  }
});

ok("commit subject [golden-change] does not invent golden-change label", () => {
  const labels = resolvePrLabels({
    env: {},
    readFile: () => {
      throw new Error("no event");
    },
    sh: (cmd) => {
      if (cmd.includes("git log")) {
        return "fix: pixels [golden-change]\nfeat: something [new-ui]";
      }
      if (cmd.includes("gh pr view")) return "";
      return "";
    },
  });
  if (hasLabel(labels, "golden-change")) {
    throw new Error("commit subject must not grant golden-change");
  }
  if (!hasLabel(labels, "new-ui")) {
    throw new Error("[new-ui] subject marker should still bootstrap new-ui");
  }
});

ok("newUiOnly fails when settings_new_ui_toggle is present", () => {
  const v = findNewUiOnlyViolations({
    listFiles: () => [
      "flutter/apps/windows_host/lib/settings/settings_page.dart",
    ],
    readFile: () =>
      "SwitchListTile(key: const Key('settings_new_ui_toggle'), title: const Text('New UI (preview)'));\n",
  });
  if (!v.some((x) => x.marker === "settings_new_ui_toggle")) {
    throw new Error(`expected toggle ban, got ${JSON.stringify(v)}`);
  }
  if (!v.some((x) => x.marker === "New UI (preview)")) {
    throw new Error(`expected preview title ban, got ${JSON.stringify(v)}`);
  }
});

ok("newUiOnly passes when production lib has no toggle markers", () => {
  const v = findNewUiOnlyViolations({
    listFiles: () => [
      "flutter/apps/windows_host/lib/settings/settings_page.dart",
      "flutter/apps/windows_host/lib/app.dart",
    ],
    readFile: () => "return NewUiShell(child: page);\n",
  });
  if (v.length) {
    throw new Error(`clean lib must pass, got ${JSON.stringify(v)}`);
  }
});

ok("newUiOnly fails closed when readFile throws", () => {
  const v = findNewUiOnlyViolations({
    listFiles: () => [
      "flutter/apps/windows_host/lib/settings/settings_page.dart",
    ],
    readFile: () => {
      throw new Error("EACCES: unreadable");
    },
  });
  if (!v.some((x) => x.marker === "unreadable")) {
    throw new Error(
      `unreadable file must be a violation, got ${JSON.stringify(v)}`,
    );
  }
});

ok("runNewUiGuards always runs golden+credential; boundary only when enforced", () => {
  const idle = runNewUiGuards({
    labels: [],
    enforceBoundary: false,
    paths: ["docs/README.md"],
    entries: [{ status: "M", path: "docs/README.md" }],
    newUiOnlyOpts: {
      listFiles: () => [],
      readFile: () => "",
    },
  });
  if (idle.skipped) throw new Error("guards must not fully skip");
  if (idle.report.enforceBoundary) throw new Error("boundary should be off");
  if (!idle.ok) throw new Error("idle PR should pass");

  const cleanOnly = {
    listFiles: () => [],
    readFile: () => "",
  };

  const goldenHit = runNewUiGuards({
    labels: [],
    enforceBoundary: false,
    paths: [
      "flutter/apps/windows_host/test/goldens/ui_polish/shell_catalog_desktop.png",
    ],
    entries: [
      {
        status: "M",
        path: "flutter/apps/windows_host/test/goldens/ui_polish/shell_catalog_desktop.png",
      },
    ],
    newUiOnlyOpts: cleanOnly,
  });
  if (goldenHit.ok) throw new Error("golden lock must fail on every PR");
  if (!goldenHit.report.goldenLock.length) throw new Error("missing golden");

  const oauthHit = runNewUiGuards({
    labels: [],
    enforceBoundary: false,
    paths: [
      "flutter/apps/windows_host/lib/settings/oauth_account_card.dart",
    ],
    entries: [
      {
        status: "M",
        path: "flutter/apps/windows_host/lib/settings/oauth_account_card.dart",
      },
    ],
    newUiOnlyOpts: cleanOnly,
  });
  if (oauthHit.ok) throw new Error("credential ban must fail on every PR");
  if (!oauthHit.report.credentialBan.length) {
    throw new Error("missing credential ban");
  }
});

ok("runNewUiGuards fails closed on seeded outside-allowlist when boundary on", () => {
  const result = runNewUiGuards({
    labels: ["new-ui"],
    enforceBoundary: true,
    paths: [
      "flutter/apps/windows_host/lib/new_ui/shell/new_ui_shell.dart",
      "flutter/apps/windows_host/lib/widgets/some_helper.dart",
    ],
    entries: [
      {
        status: "A",
        path: "flutter/apps/windows_host/lib/new_ui/shell/new_ui_shell.dart",
      },
      {
        status: "M",
        path: "flutter/apps/windows_host/lib/widgets/some_helper.dart",
      },
    ],
    newUiOnlyOpts: {
      listFiles: () => [],
      readFile: () => "",
    },
  });
  if (result.ok) throw new Error("seeded boundary must fail");
  if (!result.report.boundary.length) throw new Error("missing boundary");
});

ok("runNewUiGuards fails when New UI toggle marker remains", () => {
  const result = runNewUiGuards({
    labels: [],
    enforceBoundary: false,
    paths: ["docs/README.md"],
    entries: [{ status: "M", path: "docs/README.md" }],
    newUiOnlyOpts: {
      listFiles: () => [
        "flutter/apps/windows_host/lib/settings/settings_page.dart",
      ],
      readFile: () => "Key('settings_new_ui_toggle')",
    },
  });
  if (result.ok) throw new Error("newUiOnly marker must fail the guard run");
  if (!result.report.newUiOnly.length) {
    throw new Error("missing newUiOnly violations");
  }
});

ok("measure-size-risk e2e exits non-zero when a guard fails", () => {
  const r = spawnSync(
    process.execPath,
    ["scripts/ci/measure-size-risk.mjs"],
    {
      cwd: REPO_ROOT,
      env: {
        ...process.env,
        BASE_REF: process.env.BASE_REF || "origin/main",
        // Avoid nested self-test recursion; force a credential violation.
        SKIP_NEW_UI_GUARD_SELF_TEST: "1",
        NEW_UI_GUARDS_SEED_FAIL: "credential",
      },
      encoding: "utf8",
    },
  );
  if (r.status === 0) {
    throw new Error(
      `measure-size-risk exited 0 with SEED_FAIL; stdout=\n${r.stdout}\nstderr=\n${r.stderr}`,
    );
  }
  const combined = `${r.stdout || ""}\n${r.stderr || ""}`;
  if (!/NEW_UI_GUARDS=fail/.test(combined)) {
    throw new Error(
      `expected NEW_UI_GUARDS=fail in output; status=${r.status}\n${combined}`,
    );
  }
});

ok("credential ban: real-git integration (rev-parse + diff, no stubs)", () => {
  const dir = mkdtempSync(join(tmpdir(), "cred-ban-git-"));
  const shIn = (cmd) =>
    execSync(cmd, {
      cwd: dir,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  try {
    shIn("git init");
    shIn("git config user.email cred-ban@test.local");
    shIn("git config user.name cred-ban-test");
    const rel = "flutter/packages/bungie/lib/src/oauth/safety_fix.dart";
    mkdirSync(join(dir, dirname(rel)), { recursive: true });
    writeFileSync(join(dir, rel), "void base() {}\n", "utf8");
    shIn("git add -A");
    shIn('git commit -m base');
    const baseSha = shIn("git rev-parse HEAD");
    writeFileSync(join(dir, rel), "void base() {}\nvoid safeFix() {}\n", "utf8");
    shIn("git add -A");
    shIn('git commit -m fix');
    const blob = shIn(`git rev-parse HEAD:${rel}`);
    const vPass = findCredentialBanViolations([rel], {
      eventKind: "pull_request",
      currentPrNumber: TEST_PR,
      exemptions: {
        pr: TEST_PR,
        reason: "real git exemption",
        files: [fileEntry(rel, blob)],
      },
      base: baseSha,
      entries: [{ status: "M", path: rel }],
      sh: shIn,
    });
    if (vPass.length) {
      throw new Error(
        `real-git clean exempt must pass, got ${JSON.stringify(vPass)} blob=${blob}`,
      );
    }
    writeFileSync(
      join(dir, rel),
      "void base() {}\nvoid safeFix() {}\nfinal refresh_token = x;\n",
      "utf8",
    );
    shIn("git add -A");
    shIn('git commit -m secret');
    const blob2 = shIn(`git rev-parse HEAD:${rel}`);
    const vFail = findCredentialBanViolations([rel], {
      eventKind: "pull_request",
      currentPrNumber: TEST_PR,
      exemptions: {
        pr: TEST_PR,
        reason: "real git exemption",
        files: [fileEntry(rel, blob2)],
      },
      base: baseSha,
      entries: [{ status: "M", path: rel }],
      sh: shIn,
    });
    if (!vFail.includes(rel)) {
      throw new Error("real-git AUTH_SYMBOL in diff must fail");
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

console.log("All new-ui guard self-tests passed.");
