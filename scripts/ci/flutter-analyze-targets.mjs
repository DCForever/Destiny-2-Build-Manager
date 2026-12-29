/**
 * Single source of truth for `flutter · dart analyze` coverage.
 *
 * Paths are relative to `flutter/`. Both the analyzer runner and the
 * pubspec coverage check import this module so the lists cannot drift.
 *
 * mode:
 * - workspace — analyzed from flutter/ via `dart analyze <paths…>`
 * - standalone — own pub get + `dart analyze` inside that directory
 *   (apps/web_host is not a pub workspace member)
 */
export const FLUTTER_ANALYZE_TARGETS = [
  // Root Melos/pub workspace package — covers flutter/tool (CI gates).
  { path: ".", mode: "workspace" },
  { path: "packages/domain", mode: "workspace" },
  { path: "packages/sandbox_data", mode: "workspace" },
  { path: "packages/storage", mode: "workspace" },
  { path: "packages/db", mode: "workspace" },
  { path: "packages/manifest", mode: "workspace" },
  { path: "packages/bungie", mode: "workspace" },
  { path: "packages/app", mode: "workspace" },
  { path: "packages/ui_tokens", mode: "workspace" },
  { path: "packages/ui_flutter", mode: "workspace" },
  { path: "apps/windows_host", mode: "workspace" },
  { path: "apps/mobile_host", mode: "workspace" },
  { path: "apps/widgetbook", mode: "workspace" },
  { path: "apps/web_host", mode: "standalone" },
];

/**
 * Repo-relative package directories (dirname of a tracked pubspec.yaml)
 * that are allowed to be absent from FLUTTER_ANALYZE_TARGETS.
 * Each entry must include a non-empty one-line reason.
 *
 * @type {{ dir: string, reason: string }[]}
 */
export const FLUTTER_ANALYZE_EXEMPTIONS = [];

/**
 * Normalize a path relative to flutter/ (`.` for the root package).
 * @param {string} path
 * @returns {string}
 */
export function normalizeFlutterAnalyzePath(path) {
  const p = String(path || "")
    .replace(/\\/g, "/")
    .replace(/\/+$/, "");
  if (!p || p === ".") return ".";
  return p;
}

/**
 * Map a tracked pubspec path to the flutter-relative analyze path.
 * Returns null when the pubspec is outside flutter/ (layout gate owns those).
 * @param {string} pubspecPath e.g. flutter/packages/domain/pubspec.yaml
 * @returns {string | null}
 */
export function pubspecPathToAnalyzePath(pubspecPath) {
  const norm = String(pubspecPath || "").replace(/\\/g, "/");
  if (norm === "flutter/pubspec.yaml") return ".";
  if (!norm.startsWith("flutter/") || !norm.endsWith("/pubspec.yaml")) {
    return null;
  }
  return normalizeFlutterAnalyzePath(
    norm.slice("flutter/".length, -"/pubspec.yaml".length),
  );
}

/**
 * Repo-relative directory for a tracked flutter pubspec.
 * @param {string} pubspecPath
 * @returns {string | null}
 */
export function pubspecPathToPackageDir(pubspecPath) {
  const norm = String(pubspecPath || "").replace(/\\/g, "/");
  if (!norm.startsWith("flutter/") || !norm.endsWith("/pubspec.yaml")) {
    return null;
  }
  if (norm === "flutter/pubspec.yaml") return "flutter";
  return norm.slice(0, -"/pubspec.yaml".length);
}
