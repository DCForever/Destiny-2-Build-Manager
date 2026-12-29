#!/usr/bin/env node
/**
 * Run `dart analyze --no-fatal-warnings` for every entry in
 * FLUTTER_ANALYZE_TARGETS (shared with the coverage check).
 */
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  FLUTTER_ANALYZE_TARGETS,
  normalizeFlutterAnalyzePath,
} from "./flutter-analyze-targets.mjs";

/**
 * @param {{
 *   flutterRoot: string,
 *   targets?: { path: string, mode: string }[],
 *   spawn?: typeof spawnSync,
 * }} opts
 * @returns {{ ok: boolean, exitCode: number, steps: { label: string, exitCode: number }[] }}
 */
export function runFlutterAnalyze(opts) {
  const spawn = opts.spawn ?? spawnSync;
  const targets = opts.targets ?? FLUTTER_ANALYZE_TARGETS;
  const flutterRoot = opts.flutterRoot;
  const steps = [];

  const workspacePaths = targets
    .filter((t) => t.mode === "workspace")
    .map((t) => normalizeFlutterAnalyzePath(t.path));
  const standalone = targets.filter((t) => t.mode === "standalone");

  if (workspacePaths.length) {
    const result = spawn(
      "dart",
      ["analyze", "--no-fatal-warnings", ...workspacePaths],
      {
        cwd: flutterRoot,
        encoding: "utf8",
        stdio: "inherit",
      },
    );
    const exitCode = result.status ?? 1;
    steps.push({ label: "workspace", exitCode });
    if (exitCode !== 0) {
      return { ok: false, exitCode, steps };
    }
  }

  for (const t of standalone) {
    const path = normalizeFlutterAnalyzePath(t.path);
    const cwd = join(flutterRoot, path);
    const result = spawn(
      "dart",
      ["analyze", "--no-fatal-warnings"],
      {
        cwd,
        encoding: "utf8",
        stdio: "inherit",
      },
    );
    const exitCode = result.status ?? 1;
    steps.push({ label: path, exitCode });
    if (exitCode !== 0) {
      return { ok: false, exitCode, steps };
    }
  }

  return { ok: true, exitCode: 0, steps };
}

const isMain =
  process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];

if (isMain) {
  const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
  const flutterRoot = join(repoRoot, "flutter");
  const result = runFlutterAnalyze({ flutterRoot });
  if (!result.ok) {
    console.error(
      `::error::flutter analyze failed (exit ${result.exitCode})`,
    );
    process.exit(result.exitCode || 1);
  }
  console.log("flutter-analyze: ok");
}
