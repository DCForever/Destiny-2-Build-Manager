#!/usr/bin/env node
/**
 * Harden Bungie write surface under flutter/ (packages+apps):
 * - Allowlist: only four /Destiny2/Actions/ paths (TransferItem, EquipItem,
 *   EquipItems, InsertSocketPlugFree). Any other Actions path fails CI.
 * - Path tokens include `.` `-` `%` `\`; exact allowlist (not prefix);
 *   any `.` segment after iterative percent-decode is rejected.
 * - Also matches no-leading-slash / backslash / double-slash forms.
 * - Comments blanked; adjacent / `+` string literals joined before scan
 *   (incl. Dart triple-quoted ''' / """).
 * - Blunt rule: in files that reference Destiny2/Actions or Actions/Items
 *   (post-blank+join), flag string literals with `..` / %2e / %252e /
 *   \x2e|\u002e|\u{2e} forms (`actions-file-dotdot-literal`). Joined pass
 *   catches '.'+'.' ; ellipsis '...' is not traversal. Dotdot exemptions are
 *   import/export directive lines only.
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
 * Iterates until stable so double-encoding (%252e → %2e → .) is fully decoded.
 */
export function percentDecodePath(path) {
  let p = String(path || "");
  for (let n = 0; n < 8; n += 1) {
    const next = p.replace(/%([0-9A-Fa-f]{2})/g, (_, hex) =>
      String.fromCharCode(parseInt(hex, 16)),
    );
    if (next === p) return p;
    p = next;
  }
  return p;
}

/**
 * Decode common Dart/JS string escapes that hide `.` (`\x2e`, `\u002e`, `\u{2e}`).
 * Other `\` escapes keep the escaped character (`\.` → `.`, `\\` → `\`).
 */
export function decodeStringEscapes(text) {
  return String(text || "").replace(
    /\\x([0-9A-Fa-f]{2})|\\u\{([0-9A-Fa-f]+)\}|\\u([0-9A-Fa-f]{4})|\\(.)/g,
    (_, hex2, hexBrace, hex4, other) => {
      if (hex2) return String.fromCharCode(parseInt(hex2, 16));
      if (hexBrace) return String.fromCharCode(parseInt(hexBrace, 16));
      if (hex4) return String.fromCharCode(parseInt(hex4, 16));
      return other;
    },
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
    if (src.startsWith("'''", from) || src.startsWith('"""', from)) {
      const q = src.slice(from, from + 3);
      let j = from + 3;
      let content = "";
      while (j < n && !src.startsWith(q, j)) {
        if (src[j] === "\\" && j + 1 < n) {
          content += src.slice(j, j + 2);
          j += 2;
          continue;
        }
        content += src[j];
        j += 1;
      }
      if (!src.startsWith(q, j)) return null;
      return { content, end: j + 3, quote: q[0] };
    }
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
   * ' / " / ''' / """ literal. Returns null if [from] is not such an operand.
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
 * True when text references Destiny2/Actions or Actions/Items (forward or
 * backslash separators; leading slash optional). Used as the Actions-file gate
 * for the blunt dotdot rule — callers should pass *joined* text after comment
 * blanking. Actions/Items alone counts so `'Actions/' + 'Items/…'` files are
 * still gated without a literal Destiny2 prefix.
 *
 * @param {string} text
 * @param {{
 *   actionsRefRequireLeadingSlash?: boolean,
 *   actionsRefAllowBackslash?: boolean,
 *   actionsRefAllowActionsItems?: boolean,
 * }} [opts] Mutation hooks for self-tests.
 */
export function textReferencesDestiny2Actions(text, opts = {}) {
  const s = String(text || "");
  const requireSlash = opts.actionsRefRequireLeadingSlash === true;
  const allowBackslash = opts.actionsRefAllowBackslash !== false;
  const allowActionsItems = opts.actionsRefAllowActionsItems !== false;

  if (requireSlash) {
    if (/\/Destiny2\/Actions\//i.test(s)) return true;
  } else if (/\/?Destiny2\/Actions\//i.test(s)) {
    return true;
  }

  // Source may use `Destiny2\Actions\` or escaped `Destiny2\\Actions\\`.
  if (allowBackslash && /\/?Destiny2\\+Actions\\+/i.test(s)) {
    return true;
  }

  // Relative Actions/Items/… (no Destiny2 prefix) still marks the file.
  // Boundary `(^|[^A-Za-z0-9_])` avoids matching the `/Actions/` inside
  // `Destiny2/Actions/…` (digit `2` precedes that slash).
  if (allowActionsItems) {
    if (requireSlash) {
      if (/(?:^|[^A-Za-z0-9_])\/Actions\/Items\//i.test(s)) return true;
    } else if (/(?:^|[^A-Za-z0-9_])\/?Actions\/Items\//i.test(s)) {
      return true;
    }
    if (
      allowBackslash &&
      /(?:^|[^A-Za-z0-9_])\\*Actions\\+Items\\+/i.test(s)
    ) {
      return true;
    }
  }
  return false;
}

/** @deprecated Use textReferencesDestiny2Actions on joined text. */
export function blankedReferencesDestiny2Actions(blanked, opts = {}) {
  return textReferencesDestiny2Actions(blanked, opts);
}

/**
 * True when a string literal body is a path-traversal / encoded-dot form:
 * `..`, `%2e` (any case, incl. double-encoded `%252e` after decode), mixed
 * `.%2e` / `%2e.`, or escape-encoded dots (`\x2e`, `\u002e`, `\u{2e}`).
 * Pure ellipsis strings (`...`, `....`) are not traversal.
 */
export function isDotDotRiskyLiteral(content) {
  const raw = String(content || "");
  // Decode escapes then percent forms so \x2e / %252e become `.`.
  const decoded = percentDecodePath(decodeStringEscapes(raw));
  if (decoded.startsWith("/../")) return true;
  // Strip ellipsis (3+ dots) so '...' / 'Loading...' do not false-positive.
  const withoutEllipsis = decoded.replace(/\.{3,}/g, "");
  if (withoutEllipsis.includes("..")) return true;
  const lowerRaw = raw.toLowerCase();
  const lowerDecoded = decoded.toLowerCase();
  // Encoded single/double dots in source or after one decode step.
  if (/(?:%2e)+/i.test(lowerRaw) || /(?:%2e)+/i.test(lowerDecoded)) return true;
  if (lowerDecoded.includes(".%2e") || lowerDecoded.includes("%2e.")) return true;
  // Escape forms still visible if decode failed mid-token.
  if (/\\x2e|\\u002e|\\u\{0*2e\}/i.test(raw)) return true;
  return false;
}

/**
 * Extract ' / " / ''' / """ / r-prefixed string literal bodies from text.
 * Triple-quoted literals may span lines; single-quoted stop at newline.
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
    if (src.startsWith("'''", i) || src.startsWith('"""', i)) {
      const q = src.slice(i, i + 3);
      const start = i;
      i += 3;
      let content = "";
      while (i < n && !src.startsWith(q, i)) {
        if (src[i] === "\\" && i + 1 < n) {
          content += src.slice(i, i + 2);
          i += 2;
          continue;
        }
        content += src[i];
        i += 1;
      }
      if (src.startsWith(q, i)) {
        i += 3;
        out.push({ content, start, end: i });
      }
      continue;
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

/** True when [line] is a Dart import/export directive (not prose containing the word). */
export function isImportExportDirectiveLine(line) {
  return /^\s*(?:import|export)\b/.test(String(line || ""));
}

/**
 * Line text containing absolute index [index] in [text] (0-based).
 */
function lineAtIndex(text, index) {
  const src = String(text || "");
  const i = Math.max(0, Math.min(index, src.length));
  const start = src.lastIndexOf("\n", i - 1) + 1;
  let end = src.indexOf("\n", i);
  if (end < 0) end = src.length;
  return src.slice(start, end);
}

function isDotDotExempt(filePath, literal, lineText) {
  const n = (filePath || "").replace(/\\/g, "/");
  if (!DOTDOT_LITERAL_EXEMPTIONS.some((e) => e.path === n && e.literal === literal)) {
    return false;
  }
  // Exemptions apply only on real import/export directive lines.
  return isImportExportDirectiveLine(lineText);
}

/**
 * Blunt rule (Skeptic option b): in a file that references Destiny2/Actions or
 * Actions/Items (after comment blanking + string-literal join), flag every
 * non-exempt string literal with `..` / %2e / escape-dot forms. Literals are
 * read from blanked (unjoined) text so piece-wise `'/../…'` stays visible, and
 * also from joined text so `'.' + '.'` is caught. Exemptions apply only on
 * import/export directive lines.
 *
 * @param {{
 *   dotdotLiteral?: boolean,
 *   actionsFileJoin?: boolean,
 *   actionsRefRequireLeadingSlash?: boolean,
 *   actionsRefAllowBackslash?: boolean,
 *   actionsRefAllowActionsItems?: boolean,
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
  const seen = new Set();
  const pushIfRisky = (content, lineText) => {
    if (!isDotDotRiskyLiteral(content)) return;
    if (isDotDotExempt(filePath, content, lineText)) return;
    const key = content;
    if (seen.has(key)) return;
    seen.add(key);
    out.push({
      path: filePath,
      rule: "actions-file-dotdot-literal",
      matched: content,
    });
  };
  for (const { content, start } of extractStringLiterals(blanked)) {
    pushIfRisky(content, lineAtIndex(blanked, start));
  }
  // Joined pass catches '.' + '.' → '..' (and similar) without losing unjoined hits.
  if (opts.actionsFileJoin !== false) {
    for (const { content, start } of extractStringLiterals(forGate)) {
      pushIfRisky(content, lineAtIndex(forGate, start));
    }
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
