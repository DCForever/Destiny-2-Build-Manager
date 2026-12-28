#!/usr/bin/env node
/**
 * New-UI PR guards: boundary allowlist (new-ui scoped), golden lock +
 * credential path ban (every PR).
 * Self-tests: test/ci/check-new-ui-guards.self-test.mjs
 * Piggybacked from measure-size-risk.mjs (no .github edit).
 *
 * NEW_UI_GUARDS_SEED_FAIL=credential|golden|boundary — inject a seeded
 * violation so measure-size-risk e2e self-tests can assert non-zero exit.
 */
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import {
  findBoundaryViolations,
  findCredentialBanViolations,
  findGoldenLockViolations,
  findNewUiOnlyViolations,
  resolveChangedPaths,
  resolvePrLabels,
  shouldEnforceBoundary,
} from "./check-new-ui-guards-lib.mjs";

export function runNewUiGuards({
  labels,
  entries,
  paths,
  base,
  enforceBoundary,
  seedFail,
  credentialBanOpts,
  newUiOnlyOpts,
} = {}) {
  const resolvedLabels = labels ?? resolvePrLabels();
  const changed =
    entries && paths
      ? { entries, paths, base }
      : resolveChangedPaths();
  const runBoundary =
    enforceBoundary ??
    shouldEnforceBoundary(resolvedLabels, changed.paths);

  const report = {
    enforceBoundary: runBoundary,
    labels: resolvedLabels,
    boundary: [],
    goldenLock: findGoldenLockViolations(changed.entries, resolvedLabels),
    credentialBan: findCredentialBanViolations(changed.paths, {
      entries: changed.entries,
      base: changed.base,
      ...(credentialBanOpts || {}),
    }),
    newUiOnly: findNewUiOnlyViolations(newUiOnlyOpts),
  };

  if (runBoundary) {
    report.boundary = findBoundaryViolations(changed.paths);
  }

  const seed =
    seedFail ||
    (typeof process !== "undefined" && process.env.NEW_UI_GUARDS_SEED_FAIL) ||
    "";
  if (seed === "credential") {
    report.credentialBan = [
      ...report.credentialBan,
      "flutter/apps/windows_host/lib/settings/oauth_account_card.dart",
    ];
  } else if (seed === "golden") {
    report.goldenLock = [
      ...report.goldenLock,
      "M\tflutter/apps/windows_host/test/goldens/ui_polish/shell_catalog_desktop.png",
    ];
  } else if (seed === "boundary") {
    report.boundary = [
      ...report.boundary,
      "flutter/apps/windows_host/lib/widgets/seed_fail_helper.dart",
    ];
  } else if (seed === "newUiOnly") {
    report.newUiOnly = [
      ...report.newUiOnly,
      {
        path: "flutter/apps/windows_host/lib/settings/settings_page.dart",
        marker: "settings_new_ui_toggle",
      },
    ];
  }

  const ok =
    report.boundary.length === 0 &&
    report.goldenLock.length === 0 &&
    report.credentialBan.length === 0 &&
    report.newUiOnly.length === 0;
  return { ok, report, skipped: false };
}

export function formatNewUiGuardsSummary(result) {
  const { report } = result;
  const lines = [
    "## New UI guards",
    "",
    `Labels: ${(report.labels || []).join(", ") || "(none)"}`,
    report.enforceBoundary
      ? "Boundary: enforced (new-ui label or lib/new_ui/ paths)"
      : "Boundary: skipped (no new-ui label / lib/new_ui/ paths)",
    "Golden lock: enforced on every PR",
    "Credential ban: enforced on every PR",
    "New UI only: enforced on every PR (no Settings preview toggle)",
    "",
  ];
  lines.push(
    report.boundary.length
      ? `Boundary violations:\n${report.boundary.map((p) => `- \`${p}\``).join("\n")}`
      : report.enforceBoundary
        ? "Boundary: ok"
        : "Boundary: n/a",
    "",
    report.goldenLock.length
      ? `Golden lock violations (need \`golden-change\` label):\n${report.goldenLock.map((p) => `- \`${p}\``).join("\n")}`
      : "Golden lock: ok",
    "",
    report.credentialBan.length
      ? `Credential ban violations:\n${report.credentialBan.map((p) => `- \`${p}\``).join("\n")}`
      : "Credential ban: ok",
    "",
    report.newUiOnly.length
      ? `New UI only violations (toggle must stay gone):\n${report.newUiOnly.map((v) => v.marker === "unreadable" ? `- \`${v.path}\` is unreadable` : `- \`${v.path}\` contains \`${v.marker}\``).join("\n")}`
      : "New UI only: ok",
    "",
  );
  return lines.join("\n");
}

/** @returns {void} */
export function main() {
  const result = runNewUiGuards();
  const summary = formatNewUiGuardsSummary(result);
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, summary, { flag: "a" });
  }
  console.log(summary);
  if (!result.ok) {
    console.error("NEW_UI_GUARDS=fail");
    process.exit(1);
  }
  console.log("NEW_UI_GUARDS=ok");
}

const isMain =
  process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  main();
}
