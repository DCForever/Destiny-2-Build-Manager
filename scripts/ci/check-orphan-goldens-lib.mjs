/**
 * Fail when a committed windows_host golden PNG is not referenced by any
 * matchesGoldenFile / expectGolden call in tests.
 */
import { execSync } from "node:child_process";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

export const WINDOWS_HOST_TEST_PREFIX =
  "flutter/apps/windows_host/test/";

export const GOLDENS_PREFIX =
  "flutter/apps/windows_host/test/goldens/";

export const UI_POLISH_GOLDEN_DIR = "goldens/ui_polish";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

export function normalizePath(p) {
  return (p || "").replace(/\\/g, "/");
}

export function isGoldenPngPath(path) {
  const n = normalizePath(path);
  return n.startsWith(GOLDENS_PREFIX) && n.endsWith(".png");
}

/** Path relative to windows_host/test/ (matchesGoldenFile form). */
export function toTestRelativeGolden(path) {
  const n = normalizePath(path);
  if (n.startsWith(WINDOWS_HOST_TEST_PREFIX)) {
    return n.slice(WINDOWS_HOST_TEST_PREFIX.length);
  }
  return n;
}

function skipDirName(name) {
  return name === "failures" || name === ".dart_tool";
}

/**
 * @param {string} dir
 * @param {(p: string) => void} onFile
 */
function walkFiles(dir, onFile) {
  let entries;
  try {
    entries = readdirSync(dir, { withFileTypes: true });
  } catch (err) {
    const wrapped = new Error(
      `unreadable directory ${dir}: ${err instanceof Error ? err.message : String(err)}`,
    );
    wrapped.cause = err;
    throw wrapped;
  }
  for (const ent of entries) {
    const full = join(dir, ent.name);
    if (ent.isDirectory()) {
      if (skipDirName(ent.name)) continue;
      walkFiles(full, onFile);
      continue;
    }
    if (ent.isFile()) onFile(full);
  }
}

export function listGoldenPngsFromDisk(rootDir = REPO_ROOT) {
  const goldensDir = join(rootDir, GOLDENS_PREFIX);
  const out = [];
  try {
    statSync(goldensDir);
  } catch (err) {
    const wrapped = new Error(
      `goldens tree missing or unreadable: ${GOLDENS_PREFIX}`,
    );
    wrapped.cause = err;
    throw wrapped;
  }
  walkFiles(goldensDir, (full) => {
    if (!full.endsWith(".png")) return;
    const rel = normalizePath(relative(rootDir, full));
    if (isGoldenPngPath(rel)) out.push(rel);
  });
  return out.sort();
}

export function listGoldenPngsFromGit(rootDir = REPO_ROOT) {
  const raw = execSync(
    `git -C ${JSON.stringify(rootDir)} ls-files ${JSON.stringify(GOLDENS_PREFIX)}`,
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  return raw
    .split("\n")
    .map((p) => normalizePath(p.trim()))
    .filter((p) => isGoldenPngPath(p))
    .sort();
}

export function listTestDartFiles(rootDir = REPO_ROOT) {
  const testDir = join(rootDir, WINDOWS_HOST_TEST_PREFIX);
  const out = [];
  walkFiles(testDir, (full) => {
    if (full.endsWith(".dart")) out.push(full);
  });
  return out.sort();
}

function extractBalanced(text, openIndex) {
  let depth = 0;
  for (let i = openIndex; i < text.length; i++) {
    const ch = text[i];
    if (ch === "(") depth += 1;
    else if (ch === ")") {
      depth -= 1;
      if (depth === 0) return text.slice(openIndex + 1, i);
    }
  }
  return text.slice(openIndex + 1);
}

function lastStringLiteral(slice) {
  const matches = [...slice.matchAll(/['"]([^'"]+)['"]/g)];
  if (!matches.length) return null;
  return matches[matches.length - 1][1];
}

/**
 * Collect golden paths (test-relative, e.g. goldens/new_ui/foo.png)
 * referenced by matchesGoldenFile / expectGolden.
 * @param {string} text
 * @returns {string[]}
 */
export function collectGoldenRefsFromSource(text) {
  const refs = new Set();
  const src = String(text || "");

  const goldenFileRe =
    /matchesGoldenFile\s*\(\s*(['"])([^'"]+)\1/g;
  let m;
  while ((m = goldenFileRe.exec(src))) {
    const lit = m[2];
    if (lit.includes("$")) continue;
    refs.add(normalizePath(lit));
  }

  const expectRe = /expectGolden\s*\(/g;
  while ((m = expectRe.exec(src))) {
    const open = m.index + m[0].length - 1;
    const args = extractBalanced(src, open);
    const name = lastStringLiteral(args);
    if (!name || name.includes("$") || name.includes("/")) continue;
    refs.add(`${UI_POLISH_GOLDEN_DIR}/${name}.png`);
  }
  return [...refs];
}

/**
 * @param {{
 *   pngPaths: string[],
 *   referencedTestRelative: Iterable<string>,
 * }} args
 * @returns {string[]} orphan repo-relative PNG paths
 */
export function findOrphanGoldenPngs({ pngPaths, referencedTestRelative }) {
  const referenced = new Set(
    [...referencedTestRelative].map((p) => normalizePath(p)),
  );
  const orphans = [];
  for (const png of pngPaths || []) {
    const rel = toTestRelativeGolden(png);
    if (!referenced.has(rel)) orphans.push(normalizePath(png));
  }
  return orphans;
}

/**
 * @param {{
 *   rootDir?: string,
 *   listPngs?: () => string[],
 *   listDartFiles?: () => string[],
 *   readFile?: typeof readFileSync,
 * }} [opts]
 */
export function findOrphanGoldens(opts = {}) {
  const rootDir = opts.rootDir || REPO_ROOT;
  const readFile = opts.readFile || readFileSync;
  const pngPaths = (opts.listPngs || (() => listGoldenPngsFromGit(rootDir)))();
  const dartFiles =
    opts.listDartFiles || (() => listTestDartFiles(rootDir));
  const referenced = new Set();
  for (const file of dartFiles()) {
    let text;
    try {
      text = readFile(file, "utf8");
    } catch (err) {
      const path = normalizePath(
        file.startsWith(rootDir) ? relative(rootDir, file) : file,
      );
      const wrapped = new Error(
        `unreadable test file ${path}: ${err instanceof Error ? err.message : String(err)}`,
      );
      wrapped.cause = err;
      throw wrapped;
    }
    for (const ref of collectGoldenRefsFromSource(text)) {
      referenced.add(ref);
    }
  }
  return findOrphanGoldenPngs({
    pngPaths,
    referencedTestRelative: referenced,
  });
}
