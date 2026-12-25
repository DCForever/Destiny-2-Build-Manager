#!/usr/bin/env node
/**
 * Harden Bungie write surface under flutter/ (packages+apps):
 * - Allowlist: only four /Destiny2/Actions/ paths (TransferItem, EquipItem,
 *   EquipItems, InsertSocketPlugFree). Any other Actions path fails CI.
 * - Path tokens include `.` `-` `%` `\`; exact allowlist (not prefix);
 *   any `.` segment after percent-decode is rejected.
 * - Also matches no-leading-slash / backslash / double-slash forms.
 * - Comments blanked; adjacent / `+` string literals joined before scan.
 * - Blunt rule: in files that reference /Destiny2/Actions/ (post-blank), flag
 *   string literals with `..` / %2e forms (`actions-file-dotdot-literal`).
 * - Unterminated `/*` fails closed.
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

/** Thrown when a `/*` block comment is never closed. */
export class UnterminatedBlockCommentError extends Error {
  constructor() {
    super(
      "Bungie write-surface scan: unterminated /* block comment",
    );
    this.name = "UnterminatedBlockCommentError";
  }
}

/**
 * Blank Dart/JS comments to spaces (preserve length + newlines) while keeping
 * string / template literal contents intact so Actions paths in comments are
 * ignored and paths in string literals are still scanned.
 * Throws [UnterminatedBlockCommentError] on an unclosed `/*`.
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
      if (!peek("*/")) {
        throw new UnterminatedBlockCommentError();
      }
      out += "  ";
      i += 2;
      continue;
    }

    copy(1);
  }
  return out;
}

/**
 * Join string literals that are adjacent or linked by `+`, skipping whitespace
 * (comments already blanked to spaces). Also unwraps balanced `(...)` around an
 * operand and accepts an optional `r`/`R` raw-string prefix. Turns
 * `'/TransferItem/' + ('/../Pull...')` / `r'...'` forms into one literal so the
 * Actions scanner sees the full path.
 *
 * @param {string} text
 * @param {{ skipParens?: boolean, allowRaw?: boolean }} [opts]
 *   Mutation hooks: skipParens/allowRaw default true; set false in self-tests.
 */
export function joinAdjacentStringLiterals(text, opts = {}) {
  const skipParens = opts.skipParens !== false;
  const allowRaw = opts.allowRaw !== false;
  const src = String(text || "");
  const n = src.length;
  let out = "";
  let i = 0;

  const skipWs = (from) => {
    let j = from;
    while (j < n && /\s/.test(src[j])) j += 1;
    return j;
  };

  const readStringAt = (from) => {
    if (from >= n) return null;
    const q = src[from];
    if (q !== "'" && q !== '"') return null;
    let j = from + 1;
    let content = "";
    while (j < n && src[j] !== q) {
      if (src[j] === "\n") return null;
      if (src[j] === "\\" && j + 1 < n) {
        content += src.slice(j, j + 2);
        j += 2;
        continue;
      }
      content += src[j];
      j += 1;
    }
    if (j >= n || src[j] !== q) return null;
    return { content, end: j + 1, quote: q };
  };

  /**
   * One join operand: optional balanced parens around an optional r/R-prefixed
   * ' or " literal. Returns null if [from] is not such an operand.
   */
  const readJoinOperand = (from) => {
    let k = from;
    let depth = 0;
    if (skipParens) {
      while (k < n && src[k] === "(") {
        depth += 1;
        k = skipWs(k + 1);
      }
    }
    if (allowRaw) {
      if (
        (src[k] === "r" || src[k] === "R") &&
        (src[k + 1] === "'" || src[k + 1] === '"') &&
        (k === 0 || !/[A-Za-z0-9_]/.test(src[k - 1]))
      ) {
        k += 1;
      }
    }
    const str = readStringAt(k);
    if (!str) return null;
    k = str.end;
    for (let d = 0; d < depth; d += 1) {
      k = skipWs(k);
      if (k >= n || src[k] !== ")") return null;
      k += 1;
    }
    return { content: str.content, end: k, quote: str.quote };
  };

  while (i < n) {
    const first = readJoinOperand(i);
    if (!first) {
      out += src[i];
      i += 1;
      continue;
    }
    let content = first.content;
    let end = first.end;
    for (;;) {
      let j = skipWs(end);
      if (j < n && src[j] === "+") {
        j = skipWs(j + 1);
        const next = readJoinOperand(j);
        if (!next) break;
        content += next.content;
        end = next.end;
        continue;
      }
      const next = readJoinOperand(j);
      if (!next) break;
      content += next.content;
      end = next.end;
    }
    out += first.quote + content + first.quote;
    i = end;
  }
  return out;
}

/**
 * Comment-blank + optional string-literal join before Actions-path matching.
 * @param {{ joinStrings?: boolean, skipParens?: boolean, allowRaw?: boolean }} [opts]
 */
export function prepareActionsScanText(text, opts = {}) {
  const blanked = blankOutComments(text);
  if (opts.joinStrings === false) return blanked;
  return joinAdjacentStringLiterals(blanked, opts);
}

/**
 * Pinned exemptions for `actions-file-dotdot-literal` (relative Dart imports that
 * contain `..` in Actions-referencing files). Exact path + literal match only.
 */
export const DOTDOT_LITERAL_EXEMPTIONS = [
  {
    path: "flutter/packages/bungie/lib/src/write/bungie_write_allowlist.dart",
    literal: "../bungie_errors.dart",
  },
  {
    path: "flutter/packages/bungie/lib/src/write/write_client.dart",
    literal: "../bungie_http_client.dart",
  },
  {
    path: "flutter/packages/bungie/lib/src/write/write_client.dart",
    literal: "../platform_error_codes.dart",
  },
];

/**
 * True when text references Destiny2/Actions (forward or backslash separators;
 * leading slash optional). Used as the Actions-file gate for the blunt
 * dotdot rule — callers should pass *joined* text after comment blanking.
 *
 * @param {string} text
 * @param {{
 *   actionsRefRequireLeadingSlash?: boolean,
 *   actionsRefAllowBackslash?: boolean,
 * }} [opts] Mutation hooks for self-tests.
 */
export function textReferencesDestiny2Actions(text, opts = {}) {
  const s = String(text || "");
  const requireSlash = opts.actionsRefRequireLeadingSlash === true;
  const allowBackslash = opts.actionsRefAllowBackslash !== false;

  if (requireSlash) {
    if (/\/Destiny2\/Actions\//i.test(s)) return true;
  } else if (/\/?Destiny2\/Actions\//i.test(s)) {
    return true;
  }

  // Source may use `Destiny2\Actions\` or escaped `Destiny2\\Actions\\`.
  if (allowBackslash && /\/?Destiny2\\+Actions\\+/i.test(s)) {
    return true;
  }
  return false;
}

/** @deprecated Use textReferencesDestiny2Actions on joined text. */
export function blankedReferencesDestiny2Actions(blanked, opts = {}) {
  return textReferencesDestiny2Actions(blanked, opts);
}

/**
 * True when a string literal body is a path-traversal / %2e form Skeptic named:
 * contains `..`, `%2e%2e` (any case), `.%2e` / `%2e.`, or starts with `/../`.
 */
export function isDotDotRiskyLiteral(content) {
  const c = String(content || "");
  if (c.startsWith("/../")) return true;
  if (c.includes("..")) return true;
  const lower = c.toLowerCase();
  if (lower.includes("%2e%2e")) return true;
  if (lower.includes(".%2e") || lower.includes("%2e.")) return true;
  return false;
}

/**
 * Extract ' / " / r' / r" string literal bodies from text (no triple-quotes).
 * @returns {{ content: string, start: number, end: number }[]}
 */
export function extractStringLiterals(text) {
  const src = String(text || "");
  const n = src.length;
  const out = [];
  let i = 0;
  while (i < n) {
    if (
      (src[i] === "r" || src[i] === "R") &&
      (src[i + 1] === "'" || src[i + 1] === '"') &&
      (i === 0 || !/[A-Za-z0-9_]/.test(src[i - 1]))
    ) {
      i += 1;
    }
    if (src[i] === "'" || src[i] === '"') {
      const q = src[i];
      const start = i;
      i += 1;
      let content = "";
      while (i < n && src[i] !== q) {
        if (src[i] === "\n") break;
        if (src[i] === "\\" && i + 1 < n) {
          content += src.slice(i, i + 2);
          i += 2;
          continue;
        }
        content += src[i];
        i += 1;
      }
      if (i < n && src[i] === q) {
        i += 1;
        out.push({ content, start, end: i });
      }
      continue;
    }
    i += 1;
  }
  return out;
}

function isDotDotExempt(filePath, literal) {
  const n = (filePath || "").replace(/\\/g, "/");
  return DOTDOT_LITERAL_EXEMPTIONS.some(
    (e) => e.path === n && e.literal === literal,
  );
}

/**
 * Blunt rule (Skeptic option b): in a file that references Destiny2/Actions
 * (after comment blanking + string-literal join), flag every non-exempt string
 * literal with `..` / %2e. Literals are still read from blanked (unjoined) text
 * so piece-wise `'/../…'` stays visible; only the Actions-file gate uses join.
 *
 * @param {{
 *   dotdotLiteral?: boolean,
 *   actionsFileJoin?: boolean,
 *   actionsRefRequireLeadingSlash?: boolean,
 *   actionsRefAllowBackslash?: boolean,
 *   skipParens?: boolean,
 *   allowRaw?: boolean,
 * }} [opts]
 */
export function findDotDotLiteralViolations(text, filePath = "", opts = {}) {
  if (opts.dotdotLiteral === false) return [];
  let blanked;
  try {
    blanked = blankOutComments(text);
  } catch (err) {
    throw err;
  }
  // Gate on joined text so '/Destiny2/' + 'Actions/…' still marks the file.
  const forGate =
    opts.actionsFileJoin === false
      ? blanked
      : joinAdjacentStringLiterals(blanked, opts);
  if (!textReferencesDestiny2Actions(forGate, opts)) return [];
  const out = [];
  for (const { content } of extractStringLiterals(blanked)) {
    if (!isDotDotRiskyLiteral(content)) continue;
    if (isDotDotExempt(filePath, content)) continue;
    out.push({
      path: filePath,
      rule: "actions-file-dotdot-literal",
      matched: content,
    });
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

/**
 * @param {string} text
 * @param {string} [filePath]
 * @param {{
 *   joinStrings?: boolean,
 *   skipParens?: boolean,
 *   allowRaw?: boolean,
 *   dotdotLiteral?: boolean,
 *   actionsFileJoin?: boolean,
 *   actionsRefRequireLeadingSlash?: boolean,
 *   actionsRefAllowBackslash?: boolean,
 * }} [opts]
 */
export function findViolationsInText(text, filePath = "", opts = {}) {
  const out = [];
  // Actions-path allowlist scan ignores comments; joins split string literals.
  const codeText = prepareActionsScanText(text, opts);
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
  out.push(...findDotDotLiteralViolations(text, filePath, opts));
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
  let findings;
  let scanned;
  try {
    ({ findings, scanned } = scanBungieWrites(repoRoot));
  } catch (err) {
    if (err instanceof UnterminatedBlockCommentError) {
      console.error(`::error::${err.message}`);
      process.exit(1);
    }
    throw err;
  }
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
