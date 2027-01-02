#!/usr/bin/env node
/** Seeded-failure fixtures for scripts/ci/check-orphan-goldens*.mjs */
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  collectGoldenRefsFromSource,
  findOrphanGoldenPngs,
  findOrphanGoldens,
  listGoldenPngsFromGit,
} from "../../scripts/ci/check-orphan-goldens-lib.mjs";
import { runOrphanGoldens } from "../../scripts/ci/check-orphan-goldens.mjs";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("matchesGoldenFile literal is a reference", () => {
  const refs = collectGoldenRefsFromSource(
    "await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/new_ui/settings_dark.png'));\n",
  );
  if (!refs.includes("goldens/new_ui/settings_dark.png")) {
    throw new Error(`expected settings_dark ref, got ${JSON.stringify(refs)}`);
  }
});

ok("expectGolden name maps to goldens/ui_polish", () => {
  const refs = collectGoldenRefsFromSource(`
    await expectGolden(
      tester,
      find.byType(MaterialApp),
      'shell_catalog_desktop',
    );
  `);
  if (!refs.includes("goldens/ui_polish/shell_catalog_desktop.png")) {
    throw new Error(`expected ui_polish ref, got ${JSON.stringify(refs)}`);
  }
});

ok("template matchesGoldenFile is not treated as a concrete PNG", () => {
  const refs = collectGoldenRefsFromSource(
    "matchesGoldenFile('$kUiPolishGoldenDir/$name.png');\n",
  );
  if (refs.length) {
    throw new Error(`template must not count as a ref, got ${JSON.stringify(refs)}`);
  }
});

ok("unreferenced PNG is an orphan", () => {
  const orphans = findOrphanGoldenPngs({
    pngPaths: [
      "flutter/apps/windows_host/test/goldens/ui_polish/shell_settings_desktop.png",
      "flutter/apps/windows_host/test/goldens/new_ui/settings_dark.png",
    ],
    referencedTestRelative: ["goldens/new_ui/settings_dark.png"],
  });
  if (
    orphans.length !== 1 ||
    orphans[0] !==
      "flutter/apps/windows_host/test/goldens/ui_polish/shell_settings_desktop.png"
  ) {
    throw new Error(`expected shell_settings orphan, got ${JSON.stringify(orphans)}`);
  }
});

ok("referenced PNG is not an orphan", () => {
  const orphans = findOrphanGoldenPngs({
    pngPaths: [
      "flutter/apps/windows_host/test/goldens/new_ui/settings_dark.png",
    ],
    referencedTestRelative: ["goldens/new_ui/settings_dark.png"],
  });
  if (orphans.length) {
    throw new Error(`referenced PNG must pass, got ${JSON.stringify(orphans)}`);
  }
});

ok("fixture tree fails when a committed PNG has no matcher", () => {
  const dir = mkdtempSync(join(tmpdir(), "orphan-goldens-"));
  try {
    const goldens = join(
      dir,
      "flutter/apps/windows_host/test/goldens/ui_polish",
    );
    const testDir = join(dir, "flutter/apps/windows_host/test");
    mkdirSync(goldens, { recursive: true });
    writeFileSync(join(goldens, "shell_settings_narrow.png"), "png");
    writeFileSync(
      join(testDir, "settings_golden_test.dart"),
      "matchesGoldenFile('goldens/new_ui/settings_dark.png');\n",
    );
    const result = runOrphanGoldens({
      rootDir: dir,
      listPngs: () => [
        "flutter/apps/windows_host/test/goldens/ui_polish/shell_settings_narrow.png",
      ],
      listDartFiles: () => [join(testDir, "settings_golden_test.dart")],
    });
    if (result.ok) throw new Error("orphan fixture must fail");
    if (
      !result.orphans.includes(
        "flutter/apps/windows_host/test/goldens/ui_polish/shell_settings_narrow.png",
      )
    ) {
      throw new Error(`missing orphan path, got ${JSON.stringify(result.orphans)}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

ok("unreadable test file fails closed", () => {
  let threw = false;
  try {
    findOrphanGoldens({
      listPngs: () => [
        "flutter/apps/windows_host/test/goldens/new_ui/settings_dark.png",
      ],
      listDartFiles: () => ["missing_golden_test.dart"],
      readFile: () => {
        throw new Error("EACCES: unreadable");
      },
    });
  } catch (err) {
    threw = true;
    const msg = err instanceof Error ? err.message : String(err);
    if (!/unreadable test file/.test(msg)) {
      throw new Error(`expected unreadable failure, got ${msg}`);
    }
  }
  if (!threw) throw new Error("unreadable test file must fail closed");
});

ok("AUDIT-20261231-BUG-03: listGoldenPngsFromGit handles shell metacharacters in rootDir without shell", () => {
  const base = mkdtempSync(join(tmpdir(), "orphan-meta-"));
  const dir = join(base, "repo & $(echo pwned)");
  const runGit = (args) =>
    execFileSync("git", args, { cwd: dir, encoding: "utf8" }).trim();
  try {
    mkdirSync(
      join(dir, "flutter/apps/windows_host/test/goldens/new_ui"),
      { recursive: true },
    );
    writeFileSync(
      join(dir, "flutter/apps/windows_host/test/goldens/new_ui/sample.png"),
      "png",
    );
    runGit(["init"]);
    runGit(["config", "user.email", "ci@test.local"]);
    runGit(["config", "user.name", "ci-test"]);
    runGit(["add", "-A"]);
    runGit(["commit", "-m", "add golden"]);
    const pngs = listGoldenPngsFromGit(dir);
    if (
      !pngs.includes(
        "flutter/apps/windows_host/test/goldens/new_ui/sample.png",
      )
    ) {
      throw new Error(`expected tracked golden PNG, got ${JSON.stringify(pngs)}`);
    }
  } finally {
    rmSync(base, { recursive: true, force: true });
  }
});
