#!/usr/bin/env node
/**
 * Harden Bungie write surface under flutter/ (packages+apps):
 * - Allowlist: only four /Destiny2/Actions/ paths (TransferItem, EquipItem,
 *   EquipItems, InsertSocketPlugFree). Any other Actions path fails CI.
 * - Path tokens include `.` `-` `%` `\`; exact allowlist (not prefix);
 *   any `.` segment after percent-decode is rejected.
 * - Also matches no-leading-slash / backslash / double-slash forms.
 * - Identifier bans: paid InsertSocketPlug (not Free), dismantleItem, deleteItem.
 * Self-tests: test/ci/check-bungie-writes.self-test.mjs
 */
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

/** Path body chars: letters/digits/_ plus `.` `-` `%` `\` `/`. */
const PATH_BODY = String.raw`[A-Za-z0-9_./\\%-]+`;

/**
 * Capture Destiny2/Actions/... or Actions/Items/... path tokens.
 * Lookbehind: start or non-identifier so we do not clip mid-word.
 * Leading slashes optional (covers //Destiny2/... and Destiny2/... ).
 */
export const ACTIONS_PATH_FIND_RE = new RegExp(
  String.raw`(^|[^A-Za-z0-9_])(` +
    String.raw`/*Destiny2[\\/]+Actions[\\/]+${PATH_BODY}` +
    String.raw`|` +
    String.raw`/*Actions[\\/]+Items[\\/]+${PATH_BODY}` +
    String.raw`)`,
  "gi",
);

/** Exact allowlisted Apply write paths (trailing slash normalized). */
export const ALLOWED_DESTINY2_ACTIONS_PATHS = new Set([
  "/Destiny2/Actions/Items/TransferItem/",
  "/Destiny2/Actions/Items/EquipItem/",
  "/Destiny2/Actions/Items/EquipItems/",
  "/Destiny2/Actions/Items/InsertSocketPlugFree/",
]);

/** Case-insensitive; Free suffix stays allowed. */
export const BANNED_INSERT = /insertsocketplug(?!free)/i;
/** Paid endpoint path (InsertSocketPlug/ without Free), incl. relative form. */
export const BANNED_PAID_ENDPOINT =
  /Actions\/Items\/InsertSocketPlug(?!Free)\//i;
export const BANNED_DISMANTLE_DELETE = [
  /dismantleitem\b/i,
  /deleteitem\b/i,
];

/**
 * Valid terminator after a path token (Skeptic boundary).
 * Closing quotes include `'` `"` and backtick (Dart doc comments).
 */
const PATH_TERMINATOR = /['"`\s?#]/;

/**
 * Decode %XX sequences (so %2e%2e becomes ..) without throwing on junk.
 */
export function percentDecodePath(path) {
  return String(path || "").replace(/%([0-9A-Fa-f]{2})/g, (_, hex) =>
    String.fromCharCode(parseInt(hex, 16)),
  );
}

/**
 * Normalize an Actions path for exact allowlist comparison.
 * - `\` → `/`, collapse duplicate `/`
 * - percent-decode
 * - `Actions/Items/...` → `/Destiny2/Actions/Items/...`
 * - `Destiny2/...` → `/Destiny2/...`
 * - strip leading `/Platform`
 * - ensure leading + trailing `/`
 */
export function normalizeActionsPath(path) {
  let p = percentDecodePath(path).replace(/\\/g, "/");
  p = p.replace(/\/{2,}/g, "/");
  if (p.startsWith("/Platform/")) {
    p = p.slice("/Platform".length);
  }
  if (p.startsWith("Actions/") || p.startsWith("/Actions/")) {
    p = p.startsWith("/") ? `/Destiny2${p}` : `/Destiny2/${p}`;
  } else if (p.startsWith("Destiny2/")) {
    p = `/${p}`;
  } else if (!p.startsWith("/")) {
    p = `/${p}`;
  }
  if (!p.endsWith("/")) p += "/";
  return p;
}

/** True when any path segment contains `.` (after normalize/decode). */
export function hasDotSegment(path) {
  const n = normalizeActionsPath(path);
  return n.split("/").some((seg) => seg.includes("."));
}

export function isAllowedDestiny2ActionsPath(path) {
  if (hasDotSegment(path)) return false;
  return ALLOWED_DESTINY2_ACTIONS_PATHS.has(normalizeActionsPath(path));
}

/**
 * Blank Dart/JS comments to spaces (preserve length + newlines) while keeping
 * string / template literal contents intact so Actions paths in comments are
 * ignored and paths in string literals are still scanned.
 */
export function blankOutComments(text) {
  const src = String(text || "");
  const n = src.length;
  let out = "";
  let i = 0;

  const peek = (s) => src.startsWith(s, i);
  const copy = (len) => {
    out += src.slice(i, i + len);
    i += len;
  };

  while (i < n) {
    // Dart raw string prefix (r'...' / r"...") — only when not mid-identifier.
    if (
      (src[i] === "r" || src[i] === "R") &&
      (src[i + 1] === "'" || src[i + 1] === '"') &&
      (i === 0 || !/[A-Za-z0-9_]/.test(src[i - 1]))
    ) {
      copy(1);
      // fall through to quote handling below at same i
    }

    if (peek("'''") || peek('"""')) {
      const q = src.slice(i, i + 3);
      copy(3);
      while (i < n && !peek(q)) {
        if (src[i] === "\\" && i + 1 < n) {
          copy(2);
          continue;
        }
        copy(1);
      }
      if (peek(q)) copy(3);
      continue;
    }

    if (src[i] === "'" || src[i] === '"') {
      const q = src[i];
      copy(1);
      while (i < n && src[i] !== q) {
        if (src[i] === "\n") break;
        if (src[i] === "\\" && i + 1 < n) {
          copy(2);
          continue;
        }
        copy(1);
      }
      if (i < n && src[i] === q) copy(1);
      continue;
    }

    // JS template literals (backticks) — keep contents.
    if (src[i] === "`") {
      copy(1);
      while (i < n && src[i] !== "`") {
        if (src[i] === "\\" && i + 1 < n) {
          copy(2);
          continue;
        }
        copy(1);
      }
      if (i < n) copy(1);
      continue;
    }

    // Line comments: // and /// 
    if (peek("//")) {
      out += "  ";
      i += 2;
      while (i < n && src[i] !== "\n") {
        out += " ";
        i += 1;
      }
      continue;
    }

    // Block comments: /* ... */
    if (peek("/*")) {
      out += "  ";
      i += 2;
      while (i < n && !peek("*/")) {
        out += src[i] === "\n" ? "\n" : " ";
        i += 1;
      }
      if (peek("*/")) {
        out += "  ";
        i += 2;
      }
      continue;
    }

    copy(1);
  }
  return out;
}

/**
 * Extract raw Actions path tokens from text (group 2 of ACTIONS_PATH_FIND_RE).
 * Also records the index after each match for terminator checks.
 */
export function extractActionsPathMatches(text) {
  const out = [];
  const re = new RegExp(ACTIONS_PATH_FIND_RE.source, ACTIONS_PATH_FIND_RE.flags);
  let m;
  while ((m = re.exec(text)) !== null) {
    const raw = m[2];
    const end = m.index + m[0].length;
    out.push({ raw, end, full: m[0] });
    // Avoid zero-length loops if any
    if (m[0].length === 0) re.lastIndex += 1;
  }
  return out;
}

export function isScannedDartPath(path) {
  const n = (path || "").replace(/\\/g, "/");
  if (!n.endsWith(".dart") || !n.startsWith("flutter/")) return false;
  return !(n.includes("/test/") || n.endsWith("_test.dart"));
}

export function findViolationsInText(text, filePath = "") {
  const out = [];
  // Actions-path allowlist scan ignores comments; string literals stay visible.
  const codeText = blankOutComments(text);
  for (const { raw, end } of extractActionsPathMatches(codeText)) {
    const next = end < codeText.length ? codeText[end] : "";
    const badTerminator = next !== "" && !PATH_TERMINATOR.test(next);
    const notAllowed = !isAllowedDestiny2ActionsPath(raw);
    if (notAllowed || badTerminator) {
      out.push({
        path: filePath,
        rule: "actions-path-not-allowlisted",
        matched: raw,
      });
    }
  }
  if (BANNED_INSERT.test(text)) {
    out.push({ path: filePath, rule: "InsertSocketPlug-not-Free" });
  }
  if (BANNED_PAID_ENDPOINT.test(text)) {
    out.push({ path: filePath, rule: "paid-InsertSocketPlug-endpoint" });
  }
  if (BANNED_DISMANTLE_DELETE.some((re) => re.test(text))) {
    out.push({ path: filePath, rule: "dismantle-or-DeleteItem" });
  }
  return out;
}

function walk(dir, out = []) {
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    const st = statSync(full);
    if (st.isDirectory()) {
      if (name !== "test" && name !== ".dart_tool") walk(full, out);
    } else if (name.endsWith(".dart")) out.push(full);
  }
  return out;
}

export function scanBungieWrites(repoRoot) {
  const root = join(repoRoot, "flutter");
  const findings = [];
  let scanned = 0;
  for (const abs of walk(root)) {
    const rel = relative(repoRoot, abs).replace(/\\/g, "/");
    if (!isScannedDartPath(rel)) continue;
    scanned += 1;
    findings.push(...findViolationsInText(readFileSync(abs, "utf8"), rel));
  }
  return { findings, scanned };
}

const isMain = process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
  const { findings, scanned } = scanBungieWrites(repoRoot);
  const text = [
    "## Bungie write-surface scan",
    "",
    `Scanned **${scanned}** non-test Dart files under \`flutter/\`.`,
    "",
    findings.length
      ? findings
        .map((f) =>
          f.matched
            ? `- **${f.rule}** \`${f.path}\` matched \`${f.matched}\``
            : `- **${f.rule}** \`${f.path}\``
        )
        .join("\n")
      : "No disallowed /Destiny2/Actions/ paths or banned write identifiers.",
    "",
  ].join("\n");
  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, text, { flag: "a" });
  }
  console.log(text);
  if (scanned === 0) {
    console.error("::error::Bungie write-surface scan found 0 files");
    process.exit(1);
  }
  if (findings.length) {
    console.error("::error::Bungie write-surface scan failed");
    process.exit(1);
  }
  console.log("bungie-writes: ok");
}
