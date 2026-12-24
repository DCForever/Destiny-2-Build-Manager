#!/usr/bin/env node
/** Seeded-failure fixtures for scripts/ci/check-new-ui-guards*.mjs */
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { runNewUiGuards } from "../../scripts/ci/check-new-ui-guards.mjs";
import {
  CREDENTIAL_BAN_EXEMPTIONS_REL,
  NEW_UI_OUTSIDE_ALLOWLIST,
  diffHasCredentialPattern,
  findBoundaryViolations,
  findCredentialBanViolations,
  findGoldenLockViolations,
  hasLabel,
  isAllowedOutsideNewUi,
  isValidCredentialBanExemptions,
  loadCredentialBanExemptions,
  parseNameStatus,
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
    throw new Error(`${legacyCardPath} must remain outside the allowlist`);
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

function exemptOpts(files, extra = {}) {
  return {
    exemptions: {
      pr: 166,
      reason: "test exemption",
      files,
    },
    base: "origin/main",
    blobByPath: { [BUNGIE_SAFE]: CLEAN_BLOB, ...(extra.blobByPath || {}) },
    diffByPath: { [BUNGIE_SAFE]: "void safeFix() {}\n", ...(extra.diffByPath || {}) },
    ...extra,
  };
}

ok("credential ban: no exemption fails", () => {
  const v = findCredentialBanViolations([BUNGIE_SAFE], {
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

ok("credential ban: malformed or missing exemptions falls back to full ban", () => {
  if (isValidCredentialBanExemptions({ pr: 1, reason: "x" })) {
    throw new Error("missing files array must be invalid");
  }
  const missing = loadCredentialBanExemptions({
    readFile: () => {
      throw new Error("ENOENT");
    },
  });
  if (missing.ok) throw new Error("missing file must fail closed");
  const malformed = loadCredentialBanExemptions({
    readFile: () => "{ not json",
  });
  if (malformed.ok) throw new Error("malformed JSON must fail closed");
  const vMissing = findCredentialBanViolations([BUNGIE_SAFE], {
    exemptions: null,
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!vMissing.includes(BUNGIE_SAFE)) {
    throw new Error("missing exemptions must apply full ban");
  }
  const vBad = findCredentialBanViolations([BUNGIE_SAFE], {
    exemptions: { pr: 1, reason: "x", files: "nope" },
    entries: [{ status: "M", path: BUNGIE_SAFE }],
  });
  if (!vBad.includes(BUNGIE_SAFE)) {
    throw new Error("malformed exemptions must apply full ban");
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

ok("runNewUiGuards always runs golden+credential; boundary only when enforced", () => {
  const idle = runNewUiGuards({
    labels: [],
    enforceBoundary: false,
    paths: ["docs/README.md"],
    entries: [{ status: "M", path: "docs/README.md" }],
  });
  if (idle.skipped) throw new Error("guards must not fully skip");
  if (idle.report.enforceBoundary) throw new Error("boundary should be off");
  if (!idle.ok) throw new Error("idle PR should pass");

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
  });
  if (result.ok) throw new Error("seeded boundary must fail");
  if (!result.report.boundary.length) throw new Error("missing boundary");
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

console.log("All new-ui guard self-tests passed.");
