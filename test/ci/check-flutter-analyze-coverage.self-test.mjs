#!/usr/bin/env node
/**
 * Fail-closed fixtures for scripts/ci/check-flutter-analyze-coverage.mjs
 *
 * Fixture: unlisted flutter/packages/new/pubspec.yaml must fail and name
 * the directory; a fully listed set must pass.
 */
import {
  checkFlutterAnalyzeCoverage,
  listTrackedPubspecPaths,
} from "../../scripts/ci/check-flutter-analyze-coverage.mjs";
import {
  FLUTTER_ANALYZE_EXEMPTIONS,
  FLUTTER_ANALYZE_TARGETS,
  pubspecPathToAnalyzePath,
} from "../../scripts/ci/flutter-analyze-targets.mjs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

const BASE_PUBSPECS = [
  "flutter/pubspec.yaml",
  "flutter/packages/domain/pubspec.yaml",
  "flutter/apps/web_host/pubspec.yaml",
];

const BASE_TARGETS = [
  { path: ".", mode: "workspace" },
  { path: "packages/domain", mode: "workspace" },
  { path: "apps/web_host", mode: "standalone" },
];

ok("unlisted flutter/packages/new fails naming directory", () => {
  const result = checkFlutterAnalyzeCoverage({
    pubspecPaths: [...BASE_PUBSPECS, "flutter/packages/new/pubspec.yaml"],
    targets: BASE_TARGETS,
    exemptions: [],
  });
  if (result.ok) throw new Error("expected coverage check to fail");
  if (!result.missing.includes("flutter/packages/new")) {
    throw new Error(
      `expected missing flutter/packages/new, got ${JSON.stringify(result)}`,
    );
  }
  if (
    !result.findings.some((f) => f.includes("`flutter/packages/new`"))
  ) {
    throw new Error(`finding must name directory: ${JSON.stringify(result.findings)}`);
  }
});

ok("fully listed pubspecs pass", () => {
  const result = checkFlutterAnalyzeCoverage({
    pubspecPaths: BASE_PUBSPECS,
    targets: BASE_TARGETS,
    exemptions: [],
  });
  if (!result.ok) {
    throw new Error(`expected pass: ${JSON.stringify(result)}`);
  }
  if (result.missing.length) {
    throw new Error(`unexpected missing: ${JSON.stringify(result.missing)}`);
  }
});

ok("exemption with reason covers unlisted dir", () => {
  const result = checkFlutterAnalyzeCoverage({
    pubspecPaths: [...BASE_PUBSPECS, "flutter/packages/new/pubspec.yaml"],
    targets: BASE_TARGETS,
    exemptions: [
      {
        dir: "flutter/packages/new",
        reason: "fixture-only package excluded from analyze",
      },
    ],
  });
  if (!result.ok) {
    throw new Error(`expected exempt pass: ${JSON.stringify(result)}`);
  }
  if (!result.exempted.includes("flutter/packages/new")) {
    throw new Error(`expected exempted: ${JSON.stringify(result)}`);
  }
});

ok("exemption without reason fails", () => {
  const result = checkFlutterAnalyzeCoverage({
    pubspecPaths: BASE_PUBSPECS,
    targets: BASE_TARGETS,
    exemptions: [{ dir: "flutter/packages/legacy", reason: "   " }],
  });
  if (result.ok) throw new Error("expected fail for empty reason");
  if (!result.findings.some((f) => f.includes("missing one-line reason"))) {
    throw new Error(JSON.stringify(result.findings));
  }
});

ok("pubspecPathToAnalyzePath maps flutter root to .", () => {
  if (pubspecPathToAnalyzePath("flutter/pubspec.yaml") !== ".") {
    throw new Error("root pubspec must map to .");
  }
  if (
    pubspecPathToAnalyzePath("flutter/packages/domain/pubspec.yaml") !==
    "packages/domain"
  ) {
    throw new Error("package pubspec mapping broken");
  }
});

ok("exported targets have unique normalized paths", () => {
  const seen = new Set();
  for (const t of FLUTTER_ANALYZE_TARGETS) {
    const p = t.path === "." || !t.path ? "." : t.path.replace(/\/+$/, "");
    if (seen.has(p)) throw new Error(`duplicate target path: ${p}`);
    seen.add(p);
    if (t.mode !== "workspace" && t.mode !== "standalone") {
      throw new Error(`bad mode for ${p}: ${t.mode}`);
    }
  }
  for (const e of FLUTTER_ANALYZE_EXEMPTIONS) {
    if (!String(e.reason || "").trim()) {
      throw new Error(`exemption ${e.dir} missing reason`);
    }
  }
});

// Live-repo smoke: listTrackedPubspecPaths returns flutter/pubspec.yaml.
ok("listTrackedPubspecPaths includes flutter/pubspec.yaml", () => {
  const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "../..");
  const paths = listTrackedPubspecPaths(repoRoot);
  if (!paths.includes("flutter/pubspec.yaml")) {
    throw new Error(`missing flutter/pubspec.yaml in ${JSON.stringify(paths)}`);
  }
});

console.log("check-flutter-analyze-coverage self-tests: ok");
