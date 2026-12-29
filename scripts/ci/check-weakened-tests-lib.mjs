/**
 * Weakened-test analysis (production gate logic under scripts/ci/).
 * Self-tests: test/ci/check-weakened-tests.self-test.mjs
 */
import { execSync } from "node:child_process";
import { readdirSync, readFileSync, statSync } from "node:fs";

/**
 * If `src[i]` opens a `'…'` / `"…"` literal, append it to `out` (optional)
 * and return the index after the closing quote; otherwise return -1.
 */
function consumeStringLiteral(src, i, out) {
  const q = src[i];
  if (q !== "'" && q !== '"') return -1;
  if (out) out.push(q);
  let j = i + 1;
  while (j < src.length && src[j] !== q) {
    if (src[j] === "\\") {
      if (out) out.push(src[j]);
      j += 1;
      if (j < src.length) {
        if (out) out.push(src[j]);
        j += 1;
      }
      continue;
    }
    if (out) out.push(src[j]);
    j += 1;
  }
  if (j < src.length) {
    if (out) out.push(src[j]);
    j += 1;
  }
  return j;
}

export function stripComments(src) {
  const out = [];
  let i = 0;
  while (i < src.length) {
    const afterStr = consumeStringLiteral(src, i, out);
    if (afterStr >= 0) {
      i = afterStr;
      continue;
    }
    if (src[i] === "/" && src[i + 1] === "/") {
      i += 2;
      while (i < src.length && src[i] !== "\n") i += 1;
      continue;
    }
    if (src[i] === "/" && src[i + 1] === "*") {
      i += 2;
      while (i < src.length && !(src[i] === "*" && src[i + 1] === "/")) i += 1;
      i += 2;
      continue;
    }
    out.push(src[i++]);
  }
  return out.join("");
}

const ASSERT_RE = /\b(expectLater|expect|verify|assert\w*)\s*\(/;
/**
 * skip: true | skip: 'reason' | skip: <expr> | @Skip |
 * it/test/describe .skip/.only | xit / xtest / xdescribe
 * (`skip: false` is not a skip — keep the test live).
 */
const SKIP_WEAK_RE =
  /\bskip\s*:\s*(?:true\b|'[^']*'|"[^"]*"|(?!false\b)\S)|@Skip\b|\b(?:it|test|describe)\.(?:skip|only)\s*\(|\bx(?:it|test|describe)\s*\(/;
const NEGATIVE_ASSERT_RE =
  /\b(expectLater|expect|verify|assert\w*)\s*\([\s\S]{0,200}?\b(isFalse|isEmpty|throwsA|throws|refuse|ReadFailed|instanceNotOwned|doesNotFit|EnergyCostUnknown|notUnlocked|failClosed|isNull)\b/i;
const ROOT_EXISTS_PAD_RE =
  /\bexpect\s*\(\s*[A-Za-z_][\w.]*\.existsSync\s*\(\s*\)\s*,\s*(?:isTrue|true|equals\s*\(\s*true\s*\))\b/;
const PAD_REASON_RE = /\breason\s*:\s*['"]pad[^'"]*['"]/i;
/** Trivial never-fail pads: expect(1, 1) / expect(x, isNotNull). */
const TRIVIAL_PAD_RE =
  /\bexpect\s*\(\s*1\s*,\s*1\s*\)|\bexpect\s*\(\s*[A-Za-z_][\w.]*\s*,\s*isNotNull\b/;
/**
 * Nullable receiver + isNot(equals(...)) never fails when the left side is null
 * (null is not equal to the forbidden value). Replaces isNotNull poorly.
 */
const NULLABLE_ISNOT_EQUALS_PAD_RE =
  /\bexpect\s*\(\s*[A-Za-z_][\w.]*\?\.\w[\w.]*\s*,\s*isNot\s*\(\s*equals\s*\(/;
/** Tautological matchers that never meaningfully constrain the value. */
export const TAUTOLOGY_ISA_RE = /\bisA\s*<\s*(?:Object|dynamic)\s*>\s*\(/;
export const TAUTOLOGY_ANYTHING_RE =
  /\bexpect\s*\(\s*[^,]+,\s*anything\s*\)/;
/**
 * Existence / isNotEmpty checks OR'd inside an expect — either side alone
 * can pass without proving the intended state (Skeptic #117/#118).
 */
export const TAUTOLOGY_OR_EXISTS_RE =
  /\bexpect\s*\(\s*[^;]*?(?:\.existsSync\s*\(|\.evaluate\s*\(\s*\)\s*\.\s*isNotEmpty)[^;]*?\|\|[^;]*?(?:\.existsSync\s*\(|\.evaluate\s*\(\s*\)\s*\.\s*isNotEmpty)[^;]*?,\s*(?:isTrue|true|equals\s*\(\s*true\s*\))/;
/**
 * Same-operand tautology (always true), both orders + optional parens:
 * `x || !x`, `!x || x`, `(a) || !(a)`, `!(a) || (a)`, dotted receivers.
 */
export const TAUTOLOGY_SAME_OPERAND_OR_NOT_RE =
  /(?:!\s*)?(\w[\w.!?]*)\s*\|\|\s*!\s*\1\b|!\s*(\w[\w.!?]*)\s*\|\|\s*\2\b|\(\s*(\w[\w.!?]*)\s*\)\s*\|\|\s*!\s*\(\s*\3\s*\)|!\s*\(\s*(\w[\w.!?]*)\s*\)\s*\|\|\s*\(\s*\4\s*\)/;
const REAL_IMPORT_RE =
  /(?:^|[;\n])\s*(?:import|export)\s+['"]([^'"]+)['"]/gm;

/**
 * Gate / CI paths — pattern sources here must set ci-runner, not fail tests.
 * Includes test/ci/ so gutting detector self-tests still flags review.
 */
export function isCiGatePath(path) {
  if (!path) return false;
  return (
    path.startsWith("scripts/ci/") ||
    path.startsWith(".github/") ||
    path.startsWith("test/ci/")
  );
}

/** @deprecated use isCiGatePath — test/ci/ is now a gate path. */
export function isDetectorSelfTestPath(path) {
  return isCiGatePath(path) && path.startsWith("test/ci/");
}

export function isTestPath(path) {
  if (!path) return false;
  if (isCiGatePath(path)) return false;
  // Golden PNGs live under test/goldens/ but are not test sources.
  if (/\/test\/goldens\/.+\.png$/i.test(path.replace(/\\/g, "/"))) return false;
  if (/(^|\/)__tests__\//.test(path)) return true;
  if (/(^|\/)test(s)?\//.test(path)) return true;
  if (/_test\.(dart|ts|tsx|js|mjs|py|go)$/i.test(path)) return true;
  if (/\.test\.(ts|tsx|js|mjs)$/i.test(path)) return true;
  return false;
}

export function resolveBase(preferred) {
  const sh = (c) => execSync(c, { encoding: "utf8" }).trim();
  try {
    sh(`git rev-parse --verify ${preferred}`);
    return preferred;
  } catch {
    throw new Error(
      `Base ref missing or unresolvable: ${preferred} (fail closed; no HEAD~1 fallback)`,
    );
  }
}

const PACKAGE_LIB_ROOTS = {
  destiny2_windows_host: "flutter/apps/windows_host/lib",
  destiny2_web_host: "flutter/apps/web_host/lib",
  destiny2_mobile_host: "flutter/apps/mobile_host/lib",
  destiny2_app: "flutter/packages/app/lib",
  destiny2_domain: "flutter/packages/domain/lib",
  destiny2_bungie: "flutter/packages/bungie/lib",
  destiny2_db: "flutter/packages/db/lib",
  destiny2_storage: "flutter/packages/storage/lib",
  destiny2_manifest: "flutter/packages/manifest/lib",
  destiny2_ui_flutter: "flutter/packages/ui_flutter/lib",
  destiny2_ui_tokens: "flutter/packages/ui_tokens/lib",
  destiny2_sandbox_data: "flutter/packages/sandbox_data/lib",
};

export function resolveDartImportToRepoPath(importUri, fromPath = "") {
  if (!importUri) return null;
  const pkg = importUri.match(/^package:([^/]+)\/(.+)$/);
  if (pkg) {
    const root = PACKAGE_LIB_ROOTS[pkg[1]];
    return root ? `${root}/${pkg[2]}`.replace(/\\/g, "/") : null;
  }
  if (
    !(importUri.startsWith("./") || importUri.startsWith("../")) ||
    !fromPath
  ) {
    return null;
  }
  const parts = fromPath.replace(/\\/g, "/").split("/");
  parts.pop();
  for (const seg of importUri.split("/")) {
    if (seg === "." || seg === "") continue;
    if (seg === "..") parts.pop();
    else parts.push(seg);
  }
  return parts.join("/");
}

export function normalizeAssertForPadCompare(line) {
  return stripComments(line)
    .replace(/\breason\s*:\s*['"][^'"]*['"]/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

/**
 * Classify tautological Dart assert snippets (single line or short multi-line).
 * @returns {string|null} detail kind or null
 */
export function classifyTautologicalAssert(text) {
  const clean = stripComments(text || "").replace(/\s+/g, " ").trim();
  if (!clean) return null;
  if (TAUTOLOGY_ISA_RE.test(clean)) {
    if (/\bisA\s*<\s*Object\s*>/.test(clean)) return "isA<Object>()";
    if (/\bisA\s*<\s*dynamic\s*>/.test(clean)) return "isA<dynamic>()";
    return "isA<Object|dynamic>()";
  }
  if (TAUTOLOGY_ANYTHING_RE.test(clean)) return "expect(..., anything)";
  if (TAUTOLOGY_OR_EXISTS_RE.test(clean)) {
    return "or-ed existence / isNotEmpty checks";
  }
  if (TAUTOLOGY_SAME_OPERAND_OR_NOT_RE.test(clean)) {
    return "same-operand || !operand";
  }
  return null;
}

/**
 * Scan a full Dart test source for tautological asserts.
 * Joins expect( ... ) spanning a few lines so OR'd finders are caught.
 * @returns {{ line: number, detail: string, snippet: string }[]}
 */
export function findTautologicalAssertsInSource(src) {
  const clean = stripComments(src || "");
  const findings = [];
  const lines = clean.split("\n");
  for (let i = 0; i < lines.length; i++) {
    const start = lines[i];
    if (!/\bexpect\s*\(/.test(start) && !/\bisA\s*</.test(start)) continue;
    let chunk = start;
    let end = i;
    // Pull a few following lines until we likely closed the expect.
    while (end + 1 < lines.length && end - i < 8) {
      const opens = (chunk.match(/\(/g) || []).length;
      const closes = (chunk.match(/\)/g) || []).length;
      if (opens > 0 && closes >= opens) break;
      end += 1;
      chunk += ` ${lines[end]}`;
    }
    const detail = classifyTautologicalAssert(chunk);
    if (detail) {
      findings.push({
        line: i + 1,
        detail,
        snippet: chunk.trim().slice(0, 160),
      });
    }
  }
  return findings;
}

function countAsserts(line) {
  const clean = stripComments(line);
  const re = new RegExp(ASSERT_RE.source, "g");
  let n = 0;
  while (re.exec(clean)) n += 1;
  return n;
}

/**
 * skip: true | skip: '…' | skip: "…" | skip: <expression>
 * (any non-empty skip value — Skeptic #121 follow-up).
 * `skip: false` is NOT skipped (explicit opt-in to run).
 */
const SKIP_ARG_RE = /\bskip\s*:\s*(?!false\b)(?!\s*[,)])\S/;
/** Dart `@Skip(...)` annotation immediately before a test/group opener. */
const AT_SKIP_RE = /@Skip\s*\(/g;

/**
 * Find the `{` that opens the callback body of a group/test/testWidgets
 * call starting at `callStart`, or -1 if none.
 * @param {string} clean
 * @param {number} callStart
 * @returns {number}
 */
function findTestCallbackBodyOpen(clean, callStart) {
  const openParen = clean.indexOf("(", callStart);
  if (openParen < 0) return -1;
  let i = openParen + 1;
  let depth = 1;
  while (i < clean.length && depth > 0) {
    const afterStr = consumeStringLiteral(clean, i, null);
    if (afterStr >= 0) {
      i = afterStr;
      continue;
    }
    const ch = clean[i];
    if (ch === "(") depth += 1;
    else if (ch === ")") {
      depth -= 1;
      if (depth === 0) return -1;
    } else if (ch === "{" && depth === 1) {
      return i;
    }
    i += 1;
  }
  return -1;
}

/**
 * Brace-match a `{` at bodyOpen; return end index of matching `}` or -1.
 * String literals are skipped so `{` / `}` inside quotes do not affect depth
 * (needed for expects like `contains('class AttachmentView {')`).
 * @param {string} clean
 * @param {number} bodyOpen
 */
function findMatchingBraceEnd(clean, bodyOpen) {
  let brace = 0;
  let j = bodyOpen;
  while (j < clean.length) {
    const afterStr = consumeStringLiteral(clean, j, null);
    if (afterStr >= 0) {
      j = afterStr;
      continue;
    }
    if (clean[j] === "{") brace += 1;
    else if (clean[j] === "}") {
      brace -= 1;
      if (brace === 0) return j;
    }
    j += 1;
  }
  return -1;
}

function lineNumberAtIndex(clean, index) {
  return clean.slice(0, index).split("\n").length;
}

/**
 * True if `@Skip(...)` sits in the annotation zone immediately before
 * `callStart` (only whitespace / other `@…` annotations in between).
 */
export function hasAtSkipAnnotationBefore(clean, callStart) {
  const before = clean.slice(0, callStart);
  // Walk back over whitespace; allow other @Annotations.
  let i = before.length - 1;
  while (i >= 0 && /\s/.test(before[i])) i -= 1;
  if (i < 0) return false;
  // Must end a prior annotation or be end of @Skip(...).
  // Find the nearest `@Skip(` whose closing `)` is at/before callStart
  // with only whitespace between `)` and the opener.
  AT_SKIP_RE.lastIndex = 0;
  let m;
  let lastSkipClose = -1;
  while ((m = AT_SKIP_RE.exec(before))) {
    let depth = 0;
    let k = m.index + m[0].length - 1; // '('
    for (; k < before.length; k++) {
      if (before[k] === "(") depth += 1;
      else if (before[k] === ")") {
        depth -= 1;
        if (depth === 0) {
          lastSkipClose = k;
          break;
        }
      }
    }
  }
  if (lastSkipClose < 0) return false;
  const between = before.slice(lastSkipClose + 1);
  // Only whitespace (and other @Foo(...) annotations) allowed.
  return /^(\s|@\w+\s*\([^)]*\))*\s*$/.test(between);
}

/**
 * Line ranges (1-based, inclusive) of Dart `group` / `test` / `testWidgets`
 * bodies marked skipped via `skip: …` or `@Skip(...)` (Skeptic #121+).
 * Each range includes `headerStart` (annotation / call start line) so a newly
 * added skip: line in the header can be associated with the body.
 * @param {string} src
 * @returns {{ start: number, end: number, headerStart: number }[]}
 */
export function findSkippedBodyLineRanges(src) {
  const clean = stripComments(src || "");
  const ranges = [];
  const openerRe = /\b(group|testWidgets|test)\s*\(/g;
  let m;
  while ((m = openerRe.exec(clean))) {
    const callStart = m.index;
    const bodyOpen = findTestCallbackBodyOpen(clean, callStart);
    if (bodyOpen < 0) continue;
    const args = clean.slice(callStart, bodyOpen);
    const atSkipped = hasAtSkipAnnotationBefore(clean, callStart);
    const skipped = SKIP_ARG_RE.test(args) || atSkipped;
    if (!skipped) continue;
    const bodyEnd = findMatchingBraceEnd(clean, bodyOpen);
    if (bodyEnd < 0) continue;
    let headerIdx = callStart;
    if (atSkipped) {
      // Walk back to the @Skip that annotates this call.
      const before = clean.slice(0, callStart);
      AT_SKIP_RE.lastIndex = 0;
      let am;
      let last = callStart;
      while ((am = AT_SKIP_RE.exec(before))) last = am.index;
      headerIdx = last;
    }
    ranges.push({
      start: lineNumberAtIndex(clean, bodyOpen),
      end: lineNumberAtIndex(clean, bodyEnd),
      headerStart: lineNumberAtIndex(clean, headerIdx),
    });
  }
  return ranges;
}

/**
 * Line ranges where asserts are unreachable: after `markTestSkipped(` or
 * an unconditional top-level `return;` inside a test/group body.
 * @param {string} src
 * @returns {{ start: number, end: number, reason: string }[]}
 */
export function findUnreachableAssertLineRanges(src) {
  const clean = stripComments(src || "");
  const ranges = [];
  const openerRe = /\b(group|testWidgets|test)\s*\(/g;
  let m;
  while ((m = openerRe.exec(clean))) {
    const callStart = m.index;
    const bodyOpen = findTestCallbackBodyOpen(clean, callStart);
    if (bodyOpen < 0) continue;
    const bodyEnd = findMatchingBraceEnd(clean, bodyOpen);
    if (bodyEnd < 0) continue;
    const body = clean.slice(bodyOpen, bodyEnd + 1);

    // markTestSkipped(...) — everything after the call is unreachable intent.
    const markIdx = body.search(/\bmarkTestSkipped\s*\(/);
    if (markIdx >= 0) {
      const abs = bodyOpen + markIdx;
      ranges.push({
        start: lineNumberAtIndex(clean, abs),
        end: lineNumberAtIndex(clean, bodyEnd),
        reason: "markTestSkipped",
      });
    }

    // Unconditional top-level `return …;` at brace-depth 1 of the body
    // (bare `return;`, `return true;`, `return null;`, any value).
    // Ordinary `if (x) return;` does NOT count. Constant-true or skip-like
    // guards (`if (true)`, `if (kSkip)`, …) DO still count as early-exit.
    let depth = 0;
    for (let i = 0; i < body.length; i++) {
      if (body[i] === "{") depth += 1;
      else if (body[i] === "}") depth -= 1;
      else if (depth === 1) {
        const slice = body.slice(i);
        const ret = slice.match(/^return\b/);
        if (!ret) continue;
        // Same-statement conditional: `if (…) return …;`
        const lineStart = body.lastIndexOf("\n", i - 1) + 1;
        const beforeOnLine = body.slice(lineStart, i);
        if (/\bif\s*\(/.test(beforeOnLine)) {
          if (!isConstantTrueOrSkipLikeIfGuard(beforeOnLine)) continue;
        }
        const abs = bodyOpen + i;
        ranges.push({
          start: lineNumberAtIndex(clean, abs),
          end: lineNumberAtIndex(clean, bodyEnd),
          reason: "early-return",
        });
        break;
      }
    }
  }
  return ranges;
}

/**
 * True when an `if (…)` guard on the same line as `return` is constant-true
 * or a skip-like flag (skip / kSkip / shouldSkip / skipTests, case-insensitive).
 * Ordinary runtime conditions stay exempt from early-return detection.
 * @param {string} beforeOnLine text before `return` on the same line
 */
export function isConstantTrueOrSkipLikeIfGuard(beforeOnLine) {
  const m = String(beforeOnLine || "").match(/\bif\s*\(\s*([^)]*?)\s*\)\s*$/);
  if (!m) return false;
  const cond = m[1].replace(/\s+/g, " ").trim();
  if (!cond) return false;
  if (/^true$/i.test(cond)) return true;
  if (/^1$/.test(cond)) return true;
  // Bare identifier skip-like flags only (not property access / calls).
  if (/^(?:k?skip|shouldSkip|skipTests)$/i.test(cond)) return true;
  return false;
}

export function lineInSkippedRange(line, ranges) {
  return (ranges || []).some((r) => line >= r.start && line <= r.end);
}

/**
 * Map unified-diff added lines that look like skip: to new-file line numbers.
 * @returns {{ path: string, line: number, text: string }[]}
 */
export function findAddedSkipLinesWithNumbers(diff) {
  const out = [];
  let cur = null;
  let newLine = 0;
  for (const line of (diff || "").split("\n")) {
    const file = line.match(/^diff --git a\/(.+) b\/(.+)$/);
    if (file) {
      cur = file[2];
      newLine = 0;
      continue;
    }
    const hunk = line.match(/^@@\s+-(\d+)(?:,\d+)?\s+\+(\d+)(?:,\d+)?\s+@@/);
    if (hunk) {
      newLine = Number(hunk[2]);
      continue;
    }
    if (!cur || isCiGatePath(cur) || !isTestPath(cur)) continue;
    if (line.startsWith("+") && !line.startsWith("+++")) {
      const body = line.slice(1);
      const clean = stripComments(body);
      if (SKIP_ARG_RE.test(clean) || /@Skip\b/.test(clean)) {
        out.push({ path: cur, line: newLine, text: body });
      }
      newLine += 1;
    } else if (line.startsWith("-") && !line.startsWith("---")) {
      // removed — do not advance newLine
    } else if (line.startsWith(" ") || line === "") {
      newLine += 1;
    }
  }
  return out;
}

/**
 * Whether a skipped body range (from head) contains any assert.
 * @param {string} src
 * @param {{ start: number, end: number }} range
 */
export function skippedRangeHasAsserts(src, range) {
  const lines = (src || "").split("\n");
  for (let i = range.start - 1; i < range.end && i < lines.length; i++) {
    if (ASSERT_RE.test(stripComments(lines[i] || ""))) return true;
  }
  return false;
}

/**
 * Map unified-diff added lines that look like asserts to new-file line numbers.
 * @returns {{ path: string, line: number, text: string }[]}
 */
/**
 * Count `(` / `)` outside string literals and comments (parens / quotes
 * inside // or block comments ignored — Skeptic #229).
 * @param {string} text
 * @returns {{ opens: number, closes: number }}
 */
export function countParensOutsideStrings(text) {
  let opens = 0;
  let closes = 0;
  let i = 0;
  const s = String(text || "");
  while (i < s.length) {
    const after = consumeStringLiteral(s, i, null);
    if (after >= 0) {
      i = after;
      continue;
    }
    if (s[i] === "/" && s[i + 1] === "/") {
      i += 2;
      while (i < s.length && s[i] !== "\n") i += 1;
      continue;
    }
    if (s[i] === "/" && s[i + 1] === "*") {
      i += 2;
      while (i < s.length && !(s[i] === "*" && s[i + 1] === "/")) i += 1;
      i += 2;
      continue;
    }
    if (s[i] === "(") opens += 1;
    else if (s[i] === ")") closes += 1;
    i += 1;
  }
  return { opens, closes };
}

function isParenBalancedOutsideStrings(text) {
  const { opens, closes } = countParensOutsideStrings(text);
  return opens > 0 && closes >= opens;
}

/**
 * Join a multi-line expect(...) starting at `start` in `lines` (full source
 * lines, not diff prefixes). Stops when parentheses balance (ignoring parens
 * inside quotes and comments) or after maxLines.
 * @param {string[]} lines
 * @param {number} start
 * @param {number} [maxLines]
 * @returns {string}
 */
export function joinExpectCallLines(lines, start, maxLines = 12) {
  if (!Array.isArray(lines) || start < 0 || start >= lines.length) return "";
  let chunk = String(lines[start] || "");
  let end = start;
  const limit = Math.max(1, maxLines);
  while (end + 1 < lines.length && end - start < limit - 1) {
    if (isParenBalancedOutsideStrings(chunk)) break;
    end += 1;
    chunk += `\n${lines[end]}`;
  }
  return chunk;
}

/**
 * 0-based start index of the expect/assert that contains `lineIdx`, or -1.
 * Walks backward looking for an ASSERT_RE opener whose joined span covers
 * `lineIdx` (Skeptic #229 mid-line edits).
 * @param {string[]} lines
 * @param {number} lineIdx
 * @param {number} [maxLookback]
 * @returns {number}
 */
export function findEnclosingExpectLineIndex(lines, lineIdx, maxLookback = 12) {
  if (!Array.isArray(lines) || lineIdx < 0 || lineIdx >= lines.length) {
    return -1;
  }
  const lookback = Math.max(1, maxLookback);
  for (
    let start = lineIdx;
    start >= Math.max(0, lineIdx - (lookback - 1));
    start -= 1
  ) {
    if (!ASSERT_RE.test(stripComments(lines[start] || ""))) continue;
    const joined = joinExpectCallLines(lines, start, lookback);
    const spanLen = joined ? joined.split("\n").length : 0;
    if (spanLen > 0 && start + spanLen - 1 >= lineIdx) return start;
  }
  return -1;
}

/**
 * Rebuild a multi-line expect(...) from HEAD source at a 1-based line number.
 * Needed because `git diff --unified=0` omits unchanged context lines that sit
 * between added `expect(` / `findsNothing` wrappers.
 * When `lineNo` is a middle line of a multi-line expect, walks back to the
 * opener (Skeptic #229).
 * @param {string|null|undefined} headSrc
 * @param {number|null|undefined} lineNo
 * @param {string} fallbackText
 * @returns {string}
 */
export function expandExpectFromHead(headSrc, lineNo, fallbackText) {
  if (!headSrc || lineNo == null || !(lineNo >= 1)) {
    return fallbackText;
  }
  const lines = String(headSrc).split("\n");
  const idx = lineNo - 1;
  if (idx < 0 || idx >= lines.length) return fallbackText;
  let start = idx;
  if (!ASSERT_RE.test(stripComments(lines[idx] || ""))) {
    start = findEnclosingExpectLineIndex(lines, idx);
    if (start < 0) return fallbackText;
  }
  const rebuilt = joinExpectCallLines(lines, start);
  return rebuilt || fallbackText;
}

export function findAddedAssertLinesWithNumbers(diff) {
  const out = [];
  let cur = null;
  let newLine = 0;
  const raw = (diff || "").split("\n");
  for (let i = 0; i < raw.length; i++) {
    const line = raw[i];
    const file = line.match(/^diff --git a\/(.+) b\/(.+)$/);
    if (file) {
      cur = file[2];
      newLine = 0;
      continue;
    }
    const hunk = line.match(/^@@\s+-(\d+)(?:,\d+)?\s+\+(\d+)(?:,\d+)?\s+@@/);
    if (hunk) {
      newLine = Number(hunk[2]);
      continue;
    }
    if (!cur || isCiGatePath(cur) || !isTestPath(cur)) continue;
    if (line.startsWith("+") && !line.startsWith("+++")) {
      const body = line.slice(1);
      if (ASSERT_RE.test(stripComments(body))) {
        // Capture the whole expect(...) even when find.text / findsNothing
        // land on following added *or context* lines (mixed hunks).
        const spanBodies = [body];
        let j = i + 1;
        let chunk = body;
        while (
          j < raw.length &&
          spanBodies.length < 12 &&
          !isParenBalancedOutsideStrings(chunk)
        ) {
          const peek = raw[j];
          if (peek.startsWith("diff --git ") || peek.startsWith("@@ ")) break;
          if (peek.startsWith("-") && !peek.startsWith("---")) {
            j += 1;
            continue;
          }
          if (peek.startsWith("+") && !peek.startsWith("+++")) {
            spanBodies.push(peek.slice(1));
            chunk = joinExpectCallLines(spanBodies, 0, spanBodies.length);
            j += 1;
            continue;
          }
          if (peek.startsWith(" ")) {
            // Context line inside a multi-line expect — keep joining.
            spanBodies.push(peek.slice(1));
            chunk = joinExpectCallLines(spanBodies, 0, spanBodies.length);
            j += 1;
            continue;
          }
          break;
        }
        out.push({
          path: cur,
          line: newLine,
          text: chunk,
        });
      }
      newLine += 1;
    } else if (line.startsWith("-") && !line.startsWith("---")) {
      // removed — do not advance newLine
    } else if (line.startsWith(" ") || line === "") {
      newLine += 1;
    }
  }
  return out;
}

function detectLoosening(removed, added) {
  const tips = [];
  const rm = stripComments(removed);
  const ad = stripComments(added);
  if (
    /(?:==|equals\s*\(|toEqual\s*\()/.test(rm) &&
    !/(?:>=|greaterThanOrEqualTo|toBeGreaterThanOrEqual)/.test(rm) &&
    /(?:>=|greaterThanOrEqualTo|toBeGreaterThanOrEqual)/.test(ad)
  ) {
    tips.push("eq-to-gte");
  }
  if (/\bfindsOneWidget\b/.test(rm) && /\bfindsWidgets\b/.test(ad)) {
    tips.push("one-to-widgets");
  }
  if (/\bfindsNothing\b/.test(rm) && /\bfindsWidgets\b/.test(ad)) {
    tips.push("nothing-to-widgets");
  }
  // expect(x?.id, y.id) / expect(x.id, y.id) loosened to expect(x?.field, …)
  // (exact id assert on Apply path rewritten as a looser field equality).
  const idRm = rm.match(
    /\bexpect\s*\(\s*([A-Za-z_][\w.?]*)(?:\?\.|\.)id\b/,
  );
  const fieldAd = ad.match(
    /\bexpect\s*\(\s*([A-Za-z_][\w.?]*)(?:\?\.|\.)(?!id\b)([A-Za-z_][\w]*)\b/,
  );
  if (idRm && fieldAd) {
    const recvRm = idRm[1].replace(/\?$/g, "");
    const recvAd = fieldAd[1].replace(/\?$/g, "");
    if (recvRm === recvAd) {
      tips.push("id-to-field");
    }
  }
  // expect(x, isNotNull) → expect(x?.field, isNot(equals(...))) (null-safe pad).
  if (
    /\bisNotNull\b/.test(rm) &&
    NULLABLE_ISNOT_EQUALS_PAD_RE.test(ad)
  ) {
    tips.push("isnull-to-nullable-isnot-equals");
  }
  return tips;
}

function flushHunkLoosening(removed, added, st) {
  for (const rm of removed) {
    for (const ad of added) {
      for (const tip of detectLoosening(rm, ad)) {
        st.loose.push(tip);
      }
    }
  }
}

/**
 * Match `final x = foo(` / `const x = foo(` / `var x = foo(` / `x = foo(`.
 * Captures variable name, callee, and the call expression through balanced `)`.
 * @param {string} line
 * @returns {{ varName: string, callName: string, callExpr: string } | null}
 */
export function parseCallAssignment(line) {
  const clean = stripComments(line || "").trim();
  const m = clean.match(
    /^(?:(?:final|const|var)\s+)?([A-Za-z_][\w]*)\s*=\s*([A-Za-z_][\w]*)\s*\(/,
  );
  if (!m) return null;
  const eqIdx = clean.indexOf("=");
  const callStart = clean.indexOf(m[2], eqIdx);
  if (callStart < 0) return null;
  const openParen = clean.indexOf("(", callStart);
  if (openParen < 0) return null;
  let depth = 0;
  let end = -1;
  for (let i = openParen; i < clean.length; i++) {
    if (clean[i] === "(") depth += 1;
    else if (clean[i] === ")") {
      depth -= 1;
      if (depth === 0) {
        end = i;
        break;
      }
    }
  }
  if (end < 0) return null;
  return {
    varName: m[1],
    callName: m[2],
    callExpr: clean.slice(callStart, end + 1),
  };
}

/**
 * True when `text` is a constructor-free literal RHS: string, number, or
 * list/map/set collection with no `Ident(` call/constructor.
 * @param {string} text
 */
export function isConstructorFreeLiteral(text) {
  let s = stripComments(text || "").trim().replace(/;\s*$/, "");
  if (!s) return false;
  s = s.replace(/^const\s+/, "");
  s = s.replace(/^<[A-Za-z_][\w<>,\s?]*>\s*/, "");
  if (/^r?['"]/.test(s)) {
    const q = s[0] === "r" || s[0] === "R" ? s[1] : s[0];
    const start = s[0] === "r" || s[0] === "R" ? 2 : 1;
    let i = start;
    while (i < s.length) {
      if (s[i] === "\\") {
        i += 2;
        continue;
      }
      if (s[i] === q) return i === s.length - 1;
      i += 1;
    }
    return false;
  }
  if (/^-?\d+(?:\.\d+)?$/.test(s)) return true;
  const open = s[0];
  const close = open === "[" ? "]" : open === "{" ? "}" : null;
  if (!close || s[s.length - 1] !== close) return false;
  let depth = 0;
  let inStr = null;
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (inStr) {
      if (ch === "\\") {
        i += 1;
        continue;
      }
      if (ch === inStr) inStr = null;
      continue;
    }
    if (ch === "'" || ch === '"') {
      inStr = ch;
      continue;
    }
    if (ch === open) depth += 1;
    else if (ch === close) {
      depth -= 1;
      if (depth < 0) return false;
    }
  }
  if (depth !== 0) return false;
  // Any Ident( inside is a call/constructor — not constructor-free.
  if (/\b[A-Za-z_][\w]*\s*\(/.test(s)) return false;
  return true;
}

/**
 * Match `final x = […]` / `const x = '…'` / `x = 1` literal assignment.
 * @param {string} line
 * @returns {{ varName: string, literal: string } | null}
 */
export function parseLiteralAssignment(line) {
  const clean = stripComments(line || "").trim();
  const m = clean.match(
    /^(?:(?:final|const|var)\s+)?([A-Za-z_][\w]*)\s*=\s*(.+)$/,
  );
  if (!m) return null;
  const literal = m[2].trim().replace(/;\s*$/, "");
  if (!isConstructorFreeLiteral(literal)) return null;
  // Reject if RHS is itself a call assignment shape (defense in depth).
  if (/^[A-Za-z_][\w]*\s*\(/.test(literal)) return null;
  return { varName: m[1], literal };
}

/**
 * Normalize a literal snippet for substring search inside expect(...).
 * @param {string} lit
 */
function normalizeLiteralForExpectSearch(lit) {
  return stripComments(lit || "")
    .replace(/\s+/g, " ")
    .trim()
    .replace(/;\s*$/, "");
}

/**
 * True when `literal` appears inside an `expect(...)` in `fileSource`.
 * @param {string} fileSource
 * @param {string} literal
 */
export function literalAppearsInExpect(fileSource, literal) {
  const needle = normalizeLiteralForExpectSearch(literal);
  if (!needle || needle.length < 2) return false;
  const clean = stripComments(fileSource || "");
  const expectRe = /\bexpect(?:Later)?\s*\(/g;
  let m;
  while ((m = expectRe.exec(clean))) {
    let depth = 0;
    let end = -1;
    for (let i = m.index + m[0].length - 1; i < clean.length; i++) {
      if (clean[i] === "(") depth += 1;
      else if (clean[i] === ")") {
        depth -= 1;
        if (depth === 0) {
          end = i;
          break;
        }
      }
    }
    if (end < 0) continue;
    const body = clean.slice(m.index, end + 1).replace(/\s+/g, " ");
    if (body.includes(needle)) return true;
  }
  return false;
}

/**
 * Detect call→literal replacements in a test-file hunk (Skeptic #216 gap).
 *
 * Flags when a removed line assigns `x = someFn(...)` and an added line
 * assigns the same `x` a constructor-free literal, with no call to `someFn`
 * anywhere in the added lines of the hunk. Marks `strong` when that literal
 * text also appears inside an `expect(...)` in `fileSource`.
 *
 * @param {string[]} removedLines
 * @param {string[]} addedLines
 * @param {{
 *   addedLineNumbers?: number[],
 *   fileSource?: string,
 * }} [opts]
 * @returns {{
 *   varName: string,
 *   callName: string,
 *   callExpr: string,
 *   literal: string,
 *   line: number|null,
 *   strong: boolean,
 *   detail: string,
 * }[]}
 */
export function detectCallReplacedByLiteral(
  removedLines,
  addedLines,
  opts = {},
) {
  const removed = removedLines || [];
  const added = addedLines || [];
  const lineNos = opts.addedLineNumbers || [];
  const fileSource = opts.fileSource || added.join("\n");

  const callRemovals = [];
  for (const rm of removed) {
    const parsed = parseCallAssignment(rm);
    if (parsed) callRemovals.push(parsed);
  }
  if (!callRemovals.length) return [];

  const findings = [];
  const seen = new Set();
  for (let i = 0; i < added.length; i++) {
    const lit = parseLiteralAssignment(added[i]);
    if (!lit) continue;
    for (const call of callRemovals) {
      if (call.varName !== lit.varName) continue;
      const callStillPresent = added.some((ad) => {
        const clean = stripComments(ad);
        const re = new RegExp(
          `\\b${call.callName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\s*\\(`,
        );
        return re.test(clean);
      });
      if (callStillPresent) continue;
      const key = `${call.varName}|${call.callName}|${lit.literal}`;
      if (seen.has(key)) continue;
      seen.add(key);
      const line = Number.isFinite(lineNos[i]) ? lineNos[i] : null;
      const strong = literalAppearsInExpect(fileSource, lit.literal);
      const loc = line != null ? `@${line}` : "@?";
      let detail =
        `${loc}: variable ${call.varName}: replaced call ${call.callExpr} ` +
        `with literal ${lit.literal}`;
      if (strong) detail += "; literal also appears in expect(...)";
      findings.push({
        varName: call.varName,
        callName: call.callName,
        callExpr: call.callExpr,
        literal: lit.literal,
        line,
        strong,
        detail,
      });
    }
  }
  return findings;
}

export function deletedProductionPaths(nameStatusLines = []) {
  const out = [];
  for (const line of nameStatusLines) {
    if (!line.trim()) continue;
    const [status, ...rest] = line.split("\t");
    if (!status.startsWith("D")) continue;
    const path = rest[rest.length - 1];
    if (!path || isTestPath(path) || isCiGatePath(path)) continue;
    out.push(path.replace(/\\/g, "/"));
  }
  return out;
}

export function extractDartPublicTopLevelNames(src) {
  const clean = stripComments(src || "");
  const names = new Set();
  const pats = [
    /^(?:(?:abstract|sealed|base|final|interface)\s+)*(?:class|enum|mixin|typedef|extension)\s+([A-Za-z_][\w]*)/gm,
    /^(?:(?:String|bool|int|double|num|void|dynamic|Object|Future|List|Map|Set|Iterable|Stream)\b[\w<>,\s?]*)\s+([a-zA-Z_][\w]*)\s*\(/gm,
    /^const\s+(?:[A-Za-z_][\w.<>?\s]*\s+)?([a-zA-Z_][\w]*)\s*=/gm,
  ];
  for (const re of pats) {
    let m;
    while ((m = re.exec(clean))) names.add(m[1]);
  }
  return names;
}

/**
 * Exact deleted-production path forms: repo-relative and flutter/-relative.
 * No prefix / substring / glob — callers must exact-match a quoted literal.
 */
export function deletedProductionPathExactForms(deletedProd) {
  const forms = new Set();
  for (const raw of deletedProd) {
    const n = String(raw || "").replace(/\\/g, "/");
    if (!n) continue;
    forms.add(n);
    if (n.startsWith("flutter/")) forms.add(n.slice("flutter/".length));
  }
  return forms;
}

/** Quoted string literal values from comment-stripped source (exact contents). */
export function extractQuotedStringLiterals(cleanSrc) {
  const out = [];
  const re = /(['"])((?:\\.|(?!\1).)*)\1/g;
  let m;
  while ((m = re.exec(cleanSrc || ""))) {
    out.push(m[2].replace(/\\(.)/g, "$1").replace(/\\/g, "/"));
  }
  return out;
}

/**
 * True when comment-stripped text quotes a deleted production path exactly
 * (repo-relative or relative to flutter/).
 */
export function textQuotesDeletedProductionPath(cleanSrc, deletedProd) {
  const forms = deletedProductionPathExactForms(deletedProd);
  if (!forms.size) return false;
  for (const lit of extractQuotedStringLiterals(cleanSrc)) {
    if (forms.has(lit)) return true;
  }
  return false;
}

/** @deprecated use textQuotesDeletedProductionPath */
export function testQuotesDeletedProductionPath(cleanSrc, deletedProd) {
  return textQuotesDeletedProductionPath(cleanSrc, deletedProd);
}

/**
 * Consume one Dart string literal at `i` (optional r/R, ' "/ ''' / """, escapes).
 * @returns {number} index after the literal, or -1
 */
export function consumeDartStringLiteral(src, i) {
  if (i < 0 || i >= src.length) return -1;
  let j = i;
  let raw = false;
  if ((src[j] === "r" || src[j] === "R") && (src[j + 1] === "'" || src[j + 1] === '"')) {
    raw = true;
    j += 1;
  }
  const q = src[j];
  if (q !== "'" && q !== '"') return -1;
  const triple = src[j + 1] === q && src[j + 2] === q;
  if (triple) {
    j += 3;
    while (j < src.length) {
      if (src[j] === q && src[j + 1] === q && src[j + 2] === q) return j + 3;
      j += 1;
    }
    return -1;
  }
  j += 1;
  while (j < src.length) {
    if (!raw && src[j] === "\\") {
      j += 2;
      continue;
    }
    if (src[j] === q) return j + 1;
    j += 1;
  }
  return -1;
}

/**
 * Consume a Dart string expression: one or more adjacent string literals
 * (whitespace-separated), e.g. `'x' 'path'` or `r'''a''' """b"""`.
 * @returns {number} index after the expression, or -1
 */
export function consumeDartStringExpression(src, i) {
  let end = consumeDartStringLiteral(src, i);
  if (end < 0) return -1;
  for (;;) {
    let k = end;
    while (k < src.length && /\s/.test(src[k])) k += 1;
    const next = consumeDartStringLiteral(src, k);
    if (next < 0) return end;
    end = next;
  }
}

/**
 * Consume a named-arg value expression starting at `i` (just after `:`).
 * Advances until the next `,` or `)` at paren/bracket/brace depth 0,
 * skipping Dart string literals (so commas/parens inside quotes do not
 * terminate). Handles nested (), [], {}, `+`, raw/triple/adjacent strings.
 * @returns {number} index of the terminating `,`/`)`, or src.length
 */
export function consumeNamedArgValueExpression(src, i) {
  let paren = 0;
  let bracket = 0;
  let brace = 0;
  let j = i;
  while (j < src.length) {
    const afterStr = consumeDartStringLiteral(src, j);
    if (afterStr >= 0) {
      j = afterStr;
      continue;
    }
    const ch = src[j];
    if (ch === "(") {
      paren += 1;
      j += 1;
      continue;
    }
    if (ch === "[") {
      bracket += 1;
      j += 1;
      continue;
    }
    if (ch === "{") {
      brace += 1;
      j += 1;
      continue;
    }
    if (ch === ")") {
      if (paren === 0 && bracket === 0 && brace === 0) return j;
      paren = Math.max(0, paren - 1);
      j += 1;
      continue;
    }
    if (ch === "]") {
      if (paren === 0 && bracket === 0 && brace === 0) return j;
      bracket = Math.max(0, bracket - 1);
      j += 1;
      continue;
    }
    if (ch === "}") {
      if (paren === 0 && bracket === 0 && brace === 0) return j;
      brace = Math.max(0, brace - 1);
      j += 1;
      continue;
    }
    if (
      ch === "," &&
      paren === 0 &&
      bracket === 0 &&
      brace === 0
    ) {
      return j;
    }
    j += 1;
  }
  return j;
}

/**
 * Strip named args that are not the assert actual/matcher — at least
 * `reason:` and `skip:`. Strips each as a whole expression (from `:` to the
 * next depth-0 `,` or `)`), so parenthesized values, `+` concat, raw/triple/
 * adjacent strings, and nested brackets cannot smuggle a deleted path.
 */
export function stripNonValueMatcherNamedArgs(src) {
  const s = String(src || "");
  const re = /\b(reason|skip)\s*:/gi;
  let out = "";
  let last = 0;
  let m;
  while ((m = re.exec(s))) {
    out += s.slice(last, m.index);
    let i = m.index + m[0].length;
    while (i < s.length && /\s/.test(s[i])) i += 1;
    const end = consumeNamedArgValueExpression(s, i);
    last = end;
    re.lastIndex = end;
  }
  out += s.slice(last);
  return out;
}

/** @deprecated use stripNonValueMatcherNamedArgs */
export function stripReasonNamedArgs(src) {
  return stripNonValueMatcherNamedArgs(src);
}

/**
 * Assert-line source for string-path credit: value / matcher expressions only.
 * Drops non-value/matcher named args (`reason:`, `skip:`, …) and lines that
 * are only a quoted string (optional comma).
 */
export function assertLineSourceForStringPathCredit(src) {
  let s = stripNonValueMatcherNamedArgs(stripComments(src || ""));
  // Lone string lines inside a multi-line expect are not value/matcher exprs.
  s = s.replace(/^[ \t]*(?:r|R)?(['"])((?:\\.|(?!\1).)*)\1[ \t]*,?[ \t]*$/gm, "");
  return s;
}

function normalizeDartLineForMatch(line) {
  return stripComments(line || "")
    .replace(/\s+/g, " ")
    .trim();
}

/**
 * Line ranges (1-based, inclusive) of `test(` / `testWidgets(` callback bodies.
 * Does not include `group(` — identical-assert padding and string-path credit
 * must not widen past one test.
 * @returns {{ start: number, end: number }[]}
 */
export function findDartTestCallbackBodyLineRanges(src) {
  const clean = stripComments(src || "");
  const ranges = [];
  const openerRe = /\b(testWidgets|test)\s*\(/g;
  let m;
  while ((m = openerRe.exec(clean))) {
    const bodyOpen = findTestCallbackBodyOpen(clean, m.index);
    if (bodyOpen < 0) continue;
    const bodyEnd = findMatchingBraceEnd(clean, bodyOpen);
    if (bodyEnd < 0) continue;
    ranges.push({
      start: lineNumberAtIndex(clean, bodyOpen),
      end: lineNumberAtIndex(clean, bodyEnd),
    });
    openerRe.lastIndex = bodyEnd + 1;
  }
  return ranges;
}

/**
 * Bodies of `test(` / `testWidgets(` callbacks in comment-stripped source.
 * Does not include `group(` (string-path credit must not widen past one test).
 * @returns {string[]}
 */
export function findDartTestCallbackBodies(src) {
  const clean = stripComments(src || "");
  const bodies = [];
  const openerRe = /\b(testWidgets|test)\s*\(/g;
  let m;
  while ((m = openerRe.exec(clean))) {
    const bodyOpen = findTestCallbackBodyOpen(clean, m.index);
    if (bodyOpen < 0) continue;
    const bodyEnd = findMatchingBraceEnd(clean, bodyOpen);
    if (bodyEnd < 0) continue;
    bodies.push(clean.slice(bodyOpen, bodyEnd + 1));
    openerRe.lastIndex = bodyEnd + 1;
  }
  return bodies;
}

/**
 * Scope key for identical-assert padding: innermost test/testWidgets body
 * containing `line`, or "__file__" when outside any body / unknown line.
 * @param {number|null|undefined} line
 * @param {{ start: number, end: number }[]} bodyRanges
 */
export function identicalAssertScopeKey(line, bodyRanges) {
  if (line == null || !bodyRanges?.length) return "__file__";
  let best = null;
  for (const b of bodyRanges) {
    if (line >= b.start && line <= b.end) {
      if (!best || b.end - b.start < best.end - best.start) best = b;
    }
  }
  return best ? `body:${best.start}-${best.end}` : "__file__";
}

/**
 * Enclosing test/testWidgets body that contains `lineText`, or null.
 * Innermost body wins when nested.
 */
export function findEnclosingTestBodyForLine(baseSrc, lineText) {
  const needle = normalizeDartLineForMatch(lineText);
  if (!needle) return null;
  let best = null;
  for (const body of findDartTestCallbackBodies(baseSrc)) {
    const lines = body.split("\n").map(normalizeDartLineForMatch);
    if (!lines.some((l) => l === needle || (needle.length >= 12 && l.includes(needle)))) {
      continue;
    }
    if (!best || body.length <= best.length) best = body;
  }
  return best;
}

/**
 * String-path retirement credit for one removed assert line:
 * (1) the assert's value/matcher expressions exact-quote a deleted path, or
 * (2) the enclosing `test`/`testWidgets` body in BASE exact-quotes one
 *     (including `_read('…')` / setup) after stripping non-value named args
 *     (`reason:`, `skip:` as whole expressions to depth-0 `,`/`)`).
 * Top-level constants and sibling tests do not count.
 *
 * KNOWN LIMIT: a deleted path named once in a setup line inside the
 * enclosing test body still credits every removed assert from that same
 * body (sibling expects with no path of their own). Not tightened here.
 */
export function removedAssertCoveredByStringPath(
  removedLine,
  baseSrc,
  deletedProd,
) {
  if (!removedLine || !baseSrc) return false;
  const deleted =
    deletedProd instanceof Set ? deletedProd : new Set(deletedProd || []);
  if (!deleted.size) return false;
  // Assert-line route: value/matcher only — reason:/skip:/lone strings earn nothing.
  if (
    textQuotesDeletedProductionPath(
      assertLineSourceForStringPathCredit(removedLine),
      deleted,
    )
  ) {
    return true;
  }
  // Body route (known limit: setup path credits sibling asserts in that body).
  const body = findEnclosingTestBodyForLine(baseSrc, removedLine);
  if (!body) return false;
  return textQuotesDeletedProductionPath(
    stripNonValueMatcherNamedArgs(body),
    deleted,
  );
}

/**
 * Count removed asserts not covered by the string-path route.
 * @returns {{ coveredRm: number, uncoveredRm: number }}
 */
export function countStringPathAssertCoverage(
  removedAssertLines,
  baseSrc,
  deletedProd,
) {
  let coveredRm = 0;
  let uncoveredRm = 0;
  for (const entry of removedAssertLines || []) {
    const count = entry?.count || 0;
    if (count <= 0) continue;
    if (removedAssertCoveredByStringPath(entry.text, baseSrc, deletedProd)) {
      coveredRm += count;
    } else {
      uncoveredRm += count;
    }
  }
  return { coveredRm, uncoveredRm };
}

/**
 * Dart-import / barrel route only. String-path retirement is per-assert in
 * analyzeWeakenedDiff (removedAssertCoveredByStringPath).
 */
export function testImportsDeletedProduction(
  testPath,
  baseTestSource,
  deletedProd,
  readBaseFile,
) {
  const deleted = deletedProd instanceof Set ? deletedProd : new Set(deletedProd);
  if (!deleted.size || !baseTestSource) return false;
  const cleanSrc = stripComments(baseTestSource);
  const seen = new Set();
  const queue = [];
  const barrelDeleted = new Set();
  REAL_IMPORT_RE.lastIndex = 0;
  let m;
  while ((m = REAL_IMPORT_RE.exec(cleanSrc))) queue.push(m[1]);
  while (queue.length) {
    const uri = queue.shift();
    if (!uri || seen.has(uri)) continue;
    seen.add(uri);
    const resolved = resolveDartImportToRepoPath(uri, testPath);
    if (!resolved) continue;
    if (deleted.has(resolved)) return true;
    if (!readBaseFile || !/\.dart$/i.test(resolved)) continue;
    let barrel;
    try {
      barrel = readBaseFile(resolved);
    } catch {
      barrel = null;
    }
    if (!barrel) continue;
    const barrelClean = stripComments(barrel);
    REAL_IMPORT_RE.lastIndex = 0;
    let em;
    while ((em = REAL_IMPORT_RE.exec(barrelClean))) {
      if (!/\bexport\s+['"]/.test(em[0])) continue;
      const expUri = em[1];
      if (expUri.startsWith("package:")) {
        queue.push(expUri);
        continue;
      }
      const rel = resolveDartImportToRepoPath(
        expUri.startsWith(".") ? expUri : `./${expUri}`,
        resolved,
      );
      if (rel && deleted.has(rel)) barrelDeleted.add(rel);
      if (rel) seen.add(`path:${rel}`);
    }
  }
  if (!barrelDeleted.size || !readBaseFile) return false;
  for (const delPath of barrelDeleted) {
    let delSrc;
    try {
      delSrc = readBaseFile(delPath);
    } catch {
      delSrc = null;
    }
    if (!delSrc) continue;
    for (const name of extractDartPublicTopLevelNames(delSrc)) {
      if (name.length < 2) continue;
      const esc = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
      if (new RegExp(`\\b${esc}\\b`).test(cleanSrc)) return true;
    }
  }
  return false;
}

// Named args after the string (e.g. findRichText: true) before the closing ).
const FIND_TEXT_NAMED_ARGS =
  "(?:\\s*,\\s*[A-Za-z_][\\w.]*\\s*:\\s*[^,)]+)*\\s*,?\\s*";

// Allow newlines/indent between expect( / find.text( / findsNothing so a
// multi-line expect(...) call matches the same way as a single-line assert.
const GHOST_FINDS_NOTHING_RE = new RegExp(
  String.raw`expect\s*\(\s*find\.text(?:Containing)?\s*\(\s*(['"])([^'"]+)\1` +
    FIND_TEXT_NAMED_ARGS +
    String.raw`\)\s*,\s*findsNothing`,
);

// Optional named args + trailing comma after the string (Dart style).
const FIND_TEXT_CALL_RE = new RegExp(
  String.raw`find\.text(?:Containing)?\s*\(\s*(['"])([^'"]*)\1` +
    FIND_TEXT_NAMED_ARGS +
    String.raw`\)`,
  "g",
);

/**
 * Remove find.text / find.textContaining string arguments that are followed
 * (after optional whitespace/commas) by findsNothing. Keeps test sources in
 * the literal corpus without letting a ghost assert poison itself.
 * @param {string} src
 * @returns {string}
 */
export function stripFindsNothingTextLiterals(src) {
  const s = String(src || "");
  let out = "";
  let last = 0;
  FIND_TEXT_CALL_RE.lastIndex = 0;
  let m;
  while ((m = FIND_TEXT_CALL_RE.exec(s))) {
    const afterCall = m.index + m[0].length;
    const look = s.slice(afterCall, afterCall + 200);
    if (!/^[\s,]*findsNothing\b/.test(look)) continue;
    out += s.slice(last, m.index);
    // Keep call shape; wipe only the literal so it cannot seed the corpus.
    out += m[0].replace(m[2], "");
    last = afterCall;
  }
  out += s.slice(last);
  return out;
}

/**
 * Concatenate lib + test sources + fixture sources so ghost findsNothing
 * literals can be checked against strings that exist in product code, tests,
 * or fixtures (e.g. smoke-test owned names like 'Smoke Owned Helm').
 *
 * Decision: keep HEAD test sources in the corpus, but strip find.text /
 * find.textContaining arguments that are followed by findsNothing so a newly
 * added ghost assert cannot poison collectLiteralCorpus with its own literal.
 * @param {string} flutterRoot
 * @param {{ readFile?: (p: string, enc?: string) => string, extraRoots?: string[] }} [opts]
 */
export function collectLiteralCorpus(flutterRoot, opts = {}) {
  const readFile = opts.readFile || ((p) => readFileSync(p, "utf8"));
  const chunks = [];
  const walk = (dir) => {
    let entries;
    try {
      entries = readdirSync(dir);
    } catch {
      return;
    }
    for (const name of entries) {
      const p = `${dir}/${name}`.replace(/\\/g, "/");
      let st;
      try {
        st = statSync(p);
      } catch {
        continue;
      }
      if (st.isDirectory()) {
        if (name === ".dart_tool" || name === "build" || name === "node_modules") {
          continue;
        }
        walk(p);
        continue;
      }
      // Include *_test.dart (test sources) and *fixture* files; skip goldens.
      if (/\.png$/i.test(name)) continue;
      if (!/\.(dart|json|txt|md)$/i.test(name)) continue;
      try {
        let text = readFile(p, "utf8");
        // Strip ghost-assert literals from Dart test sources only.
        if (/\.dart$/i.test(name) && (/_test\.dart$/i.test(name) || /\/test\//.test(p))) {
          text = stripFindsNothingTextLiterals(text);
        }
        chunks.push(text);
      } catch {
        // Unreadable corpus file: skip; ghost rule stays conservative.
      }
    }
  };
  walk(String(flutterRoot || "flutter").replace(/\\/g, "/"));
  for (const root of opts.extraRoots || []) {
    walk(String(root || "").replace(/\\/g, "/"));
  }
  return chunks.join("\n");
}

/**
 * Added expect(find.text('literal'), findsNothing) whose literal is absent
 * from lib/test/fixtures is padding, not a real negative assert.
 * Matches single-line and multi-line expect(...) forms.
 * @param {string} line
 * @param {string} corpus
 * @returns {string|null} literal when ghost
 */
export function ghostFindsNothingLiteral(line, corpus) {
  const clean = stripComments(String(line || ""));
  const m = clean.match(GHOST_FINDS_NOTHING_RE);
  if (!m) return null;
  const literal = m[2];
  if (!literal) return null;
  if (String(corpus || "").includes(literal)) return null;
  return literal;
}

/**
 * @param {string} diff
 * @param {string[]} [nameStatusLines]
 * @param {{
 *   deletedProductionPaths?: string[],
 *   readBaseFile?: Function,
 *   readHeadFile?: Function,
 *   literalCorpus?: string,
 * }} [options]
 */
export function analyzeWeakenedDiff(diff, nameStatusLines = [], options = {}) {
  const safety =
    /(skeptic_|fail_closed|ownership|guard|undo|apply_socket|cache_write|path_guard|no_dismantle)/i;
  const deletedProd = new Set(
    (options.deletedProductionPaths || deletedProductionPaths(nameStatusLines)).map(
      (p) => p.replace(/\\/g, "/"),
    ),
  );
  const readBaseFile = options.readBaseFile;
  const readHeadFile = options.readHeadFile;
  const files = new Map();
  const state = (p) => {
    if (!files.has(p)) {
      files.set(p, {
        rm: 0,
        add: 0,
        loose: [],
        neg: false,
        skipWeak: false,
        hit: false,
        deletedFile: false,
        addedAssertLines: [],
        removedAssertLines: [],
      });
    }
    return files.get(p);
  };

  for (const line of nameStatusLines) {
    if (!line.trim()) continue;
    const [status, ...rest] = line.split("\t");
    if (status.startsWith("R") && rest.length >= 2) {
      const [from, to] = rest;
      if (isTestPath(from) && !isTestPath(to)) {
        const st = state(from);
        st.hit = true;
        st.rm += 1;
        st.loose.push("test-path-renamed-away");
      }
    }
    if (status.startsWith("D")) {
      const path = rest[rest.length - 1];
      if (isTestPath(path)) {
        const st = state(path);
        st.hit = true;
        st.rm += 1;
        st.deletedFile = true;
        st.loose.push("test-file-deleted");
      }
    }
  }

  let cur = null;
  let hunkRemoved = [];
  let hunkAdded = [];
  let hunkAddedLineNos = [];
  let newLine = 0;
  /** @type {{ path: string, removed: string[], added: string[], addedLineNumbers: number[] }[]} */
  const pendingCallLiteralHunks = [];
  const endHunk = () => {
    if (cur && isTestPath(cur) && (hunkRemoved.length || hunkAdded.length)) {
      flushHunkLoosening(hunkRemoved, hunkAdded, state(cur));
      pendingCallLiteralHunks.push({
        path: cur,
        removed: hunkRemoved,
        added: hunkAdded,
        addedLineNumbers: hunkAddedLineNos,
      });
    }
    hunkRemoved = [];
    hunkAdded = [];
    hunkAddedLineNos = [];
  };

  for (const line of diff.split("\n")) {
    const m = line.match(/^diff --git a\/(.+) b\/(.+)$/);
    if (m) {
      endHunk();
      cur = m[2];
      newLine = 0;
      continue;
    }
    const hunk = line.match(/^@@\s+-(\d+)(?:,\d+)?\s+\+(\d+)(?:,\d+)?\s+@@/);
    if (hunk) {
      endHunk();
      newLine = Number(hunk[2]);
      continue;
    }
    if (line.startsWith("@@")) {
      endHunk();
      continue;
    }
    if (!cur || isCiGatePath(cur) || !isTestPath(cur)) {
      // Still advance newLine on context/add for non-test paths so a later
      // test hunk's @@ reset stays authoritative; no state writes.
      if (line.startsWith("+") && !line.startsWith("+++")) newLine += 1;
      else if (line.startsWith("-") && !line.startsWith("---")) {
        // removed — do not advance
      } else if (line.startsWith(" ") || line === "") {
        newLine += 1;
      }
      continue;
    }
    const st = state(cur);
    st.hit = true;
    if (line.startsWith("-") && !line.startsWith("---")) {
      const body = line.slice(1);
      const n = countAsserts(body);
      st.rm += n;
      if (n > 0) st.removedAssertLines.push({ text: body, count: n });
      hunkRemoved.push(body);
    } else if (line.startsWith("+") && !line.startsWith("+++")) {
      const body = line.slice(1);
      const n = countAsserts(body);
      st.add += n;
      hunkAdded.push(body);
      hunkAddedLineNos.push(newLine);
      if (n > 0) st.addedAssertLines.push(body);
      if (SKIP_WEAK_RE.test(stripComments(body))) st.skipWeak = true;
      if (NEGATIVE_ASSERT_RE.test(stripComments(body))) st.neg = true;
      newLine += 1;
    } else if (line.startsWith(" ") || line === "") {
      newLine += 1;
    }
  }
  endHunk();

  // Line-numbered added asserts for identical-assert body scoping (and
  // assert-in-skipped below). Falls back to file-scope when unavailable.
  const addedAssertHits = findAddedAssertLinesWithNumbers(diff);
  const addedAssertHitsByPath = new Map();
  for (const hit of addedAssertHits) {
    if (!addedAssertHitsByPath.has(hit.path)) {
      addedAssertHitsByPath.set(hit.path, []);
    }
    addedAssertHitsByPath.get(hit.path).push(hit);
  }
  const headSrcCache = new Map();
  const loadHeadSrc = (path) => {
    if (!readHeadFile) return null;
    if (headSrcCache.has(path)) return headSrcCache.get(path);
    let headSrc = null;
    try {
      headSrc = readHeadFile(path);
    } catch {
      headSrc = null;
    }
    headSrcCache.set(path, headSrc);
    return headSrc;
  };

  // Mid-line edits of multi-line expects: map changed interior lines back to
  // the whole assert via HEAD (Skeptic #229).
  if (readHeadFile) {
    const covered = new Set(
      addedAssertHits.map((h) => `${h.path}@${h.line}`),
    );
    for (const hunk of pendingCallLiteralHunks) {
      if (isCiGatePath(hunk.path) || !isTestPath(hunk.path)) continue;
      const headSrc = loadHeadSrc(hunk.path);
      if (!headSrc) continue;
      const lines = String(headSrc).split("\n");
      for (let i = 0; i < hunk.added.length; i++) {
        const lineNo = hunk.addedLineNumbers[i];
        if (lineNo == null) continue;
        if (ASSERT_RE.test(stripComments(hunk.added[i] || ""))) continue;
        const startIdx = findEnclosingExpectLineIndex(lines, lineNo - 1);
        if (startIdx < 0) continue;
        const startLine = startIdx + 1;
        const key = `${hunk.path}@${startLine}`;
        if (covered.has(key)) continue;
        covered.add(key);
        const text = joinExpectCallLines(lines, startIdx);
        const hit = { path: hunk.path, line: startLine, text };
        addedAssertHits.push(hit);
        if (!addedAssertHitsByPath.has(hunk.path)) {
          addedAssertHitsByPath.set(hunk.path, []);
        }
        addedAssertHitsByPath.get(hunk.path).push(hit);
      }
    }
  }

  const findings = [];

  // Call→literal: SUT call replaced by a constant the test later asserts
  // (Skeptic #216: sortCatalogArmor(...) → [_helm, _chest, _legs]).
  for (const hunk of pendingCallLiteralHunks) {
    if (isCiGatePath(hunk.path) || !isTestPath(hunk.path)) continue;
    const hits = detectCallReplacedByLiteral(hunk.removed, hunk.added, {
      addedLineNumbers: hunk.addedLineNumbers,
      fileSource: loadHeadSrc(hunk.path) || hunk.added.join("\n"),
    });
    for (const hit of hits) {
      findings.push({
        path: hunk.path,
        kind: "call-replaced-by-literal",
        detail: hit.detail,
      });
      state(hunk.path).hit = true;
    }
  }

  for (const [path, st] of files) {
    if (!st.hit || isCiGatePath(path)) continue;

    // identical-assert-xN: count duplicates per test/testWidgets body when
    // HEAD source is available; otherwise (and for asserts outside any body)
    // keep whole-file scope as before.
    const headSrcForPad = loadHeadSrc(path);
    const bodyRanges = headSrcForPad
      ? findDartTestCallbackBodyLineRanges(headSrcForPad)
      : [];
    const numberedHits = addedAssertHitsByPath.get(path) || [];
    // Prefer HEAD-file rebuild so unified=0 diffs still see context lines
    // inside multi-line expect(...) spans (Skeptic #227 follow-up).
    const padCandidates =
      numberedHits.length > 0
        ? numberedHits.map((h) => ({
            text: expandExpectFromHead(headSrcForPad, h.line, h.text),
            line: h.line,
          }))
        : st.addedAssertLines.map((text) => ({ text, line: null }));

    /** @type {Map<string, Map<string, number>>} */
    const padNormsByScope = new Map();
    for (const al of padCandidates) {
      const clean = stripComments(al.text);
      if (!ASSERT_RE.test(clean) && !TAUTOLOGY_ISA_RE.test(clean)) continue;
      const tautology = classifyTautologicalAssert(clean);
      if (tautology) {
        findings.push({
          path,
          kind: "tautological-assert",
          detail: tautology,
        });
        continue;
      }
      if (!ASSERT_RE.test(clean)) continue;
      if (
        PAD_REASON_RE.test(clean) ||
        ROOT_EXISTS_PAD_RE.test(clean) ||
        TRIVIAL_PAD_RE.test(clean) ||
        NULLABLE_ISNOT_EQUALS_PAD_RE.test(clean)
      ) {
        findings.push({
          path,
          kind: "padding-assert",
          detail: clean.trim().slice(0, 120),
        });
        continue;
      }
      if (typeof options.literalCorpus === "string") {
        const ghost = ghostFindsNothingLiteral(clean, options.literalCorpus);
        if (ghost) {
          findings.push({
            path,
            kind: "padding-assert",
            detail: `ghost-findsNothing: ${ghost}`,
          });
          continue;
        }
      }
      const norm = normalizeAssertForPadCompare(al.text);
      if (!norm || !ASSERT_RE.test(norm)) continue;
      if (/^(expectLater|expect|verify|assert\w*)\s*\(\s*$/i.test(norm)) continue;
      if (norm.length < 24) continue;
      const scope = identicalAssertScopeKey(al.line, bodyRanges);
      if (!padNormsByScope.has(scope)) padNormsByScope.set(scope, new Map());
      const padNorms = padNormsByScope.get(scope);
      padNorms.set(norm, (padNorms.get(norm) || 0) + 1);
    }
    for (const padNorms of padNormsByScope.values()) {
      for (const [norm, count] of padNorms) {
        if (count >= 2) {
          findings.push({
            path,
            kind: "padding-assert",
            detail: `identical-assert-x${count}: ${norm.slice(0, 100)}`,
          });
        }
      }
    }

    const dropped = st.rm > 0 && st.add - st.rm < 0;
    const fileDeleted = st.deletedFile || st.loose.includes("test-file-deleted");
    let retired = false;
    /** When set, dropped-asserts uses uncovered string-path rm only. */
    let droppedRm = st.rm;
    if ((dropped || fileDeleted) && deletedProd.size && readBaseFile) {
      let baseSrc = null;
      try {
        baseSrc = readBaseFile(path);
      } catch {
        baseSrc = null;
      }
      if (
        baseSrc &&
        testImportsDeletedProduction(path, baseSrc, deletedProd, readBaseFile)
      ) {
        // Dart-import / barrel route: whole-file retirement (unchanged).
        retired = true;
        findings.push({
          path,
          kind: "retired-test",
          detail: fileDeleted
            ? "test-file-deleted; imported production file deleted in this PR"
            : `assert-drop rm ${st.rm} add ${st.add}; imported production file deleted in this PR`,
        });
      } else if (dropped && baseSrc) {
        // String-path route: credit per removed assert (enclosing test only).
        const { coveredRm, uncoveredRm } = countStringPathAssertCoverage(
          st.removedAssertLines,
          baseSrc,
          deletedProd,
        );
        if (coveredRm > 0 && uncoveredRm === 0) {
          retired = true;
          findings.push({
            path,
            kind: "retired-test",
            detail: `assert-drop rm ${st.rm} add ${st.add}; quoted deleted production path in removed assert or enclosing test`,
          });
        } else if (uncoveredRm > 0) {
          droppedRm = uncoveredRm;
        }
      }
    }

    if (!retired && dropped && st.add - droppedRm < 0) {
      findings.push({
        path,
        kind: "dropped-asserts",
        detail: `rm ${droppedRm} add ${st.add}`,
      });
    }
    for (const tip of st.loose) {
      if (retired && tip === "test-file-deleted") continue;
      findings.push({ path, kind: "loosened-matcher", detail: tip });
    }
    if (st.skipWeak) {
      findings.push({
        path,
        kind: "test-weakening",
        detail: "added skip / @Skip / *.skip",
      });
    }
    if (safety.test(path) && st.hit && st.rm > 0 && !st.neg) {
      findings.push({
        path,
        kind: "safety-test-no-negative",
        detail: "changed safety test without a negative-case assert",
      });
    }
  }

  // Assert edits that never execute (Skeptic #121+):
  // skip: true/'…'/<expr>, @Skip(...), markTestSkipped, early return;.
  // Also: NEW skip: / @Skip on a group/test that already has asserts.
  if (readHeadFile) {
    const rangesByPath = new Map();
    const unreachableByPath = new Map();
    for (const hit of addedAssertHits) {
      if (!rangesByPath.has(hit.path)) {
        const headSrc = loadHeadSrc(hit.path);
        rangesByPath.set(
          hit.path,
          headSrc ? findSkippedBodyLineRanges(headSrc) : [],
        );
        unreachableByPath.set(
          hit.path,
          headSrc ? findUnreachableAssertLineRanges(headSrc) : [],
        );
      }
      const ranges = rangesByPath.get(hit.path) || [];
      if (lineInSkippedRange(hit.line, ranges)) {
        findings.push({
          path: hit.path,
          kind: "assert-in-skipped-test",
          detail: `assert edited inside skip:true/@Skip body @${hit.line}: ${hit.text.trim().slice(0, 100)}`,
        });
        continue;
      }
      const dead = unreachableByPath.get(hit.path) || [];
      const deadHit = dead.find(
        (r) => hit.line >= r.start && hit.line <= r.end,
      );
      if (deadHit) {
        findings.push({
          path: hit.path,
          kind: "assert-in-skipped-test",
          detail: `assert edited after ${deadHit.reason} @${hit.line}: ${hit.text.trim().slice(0, 100)}`,
        });
      }
    }

    // NEW skip: / @Skip added onto a group/test that already has asserts.
    for (const skipHit of findAddedSkipLinesWithNumbers(diff)) {
      const headSrc = loadHeadSrc(skipHit.path);
      if (!headSrc) continue;
      const ranges = findSkippedBodyLineRanges(headSrc);
      for (const range of ranges) {
        const headerStart = range.headerStart || range.start;
        // skip / @Skip lives in the header through the body open line.
        if (skipHit.line < headerStart || skipHit.line > range.start) {
          continue;
        }
        if (!skippedRangeHasAsserts(headSrc, range)) continue;
        findings.push({
          path: skipHit.path,
          kind: "assert-in-skipped-test",
          detail: `new skip on group/test that already has asserts @${skipHit.line}: ${skipHit.text.trim().slice(0, 100)}`,
        });
        break;
      }
    }
  }

  return findings;
}

/** retired-test is review-noted but non-blocking. */
export function failingWeakenedFindings(findings) {
  return findings.filter((f) => f.kind !== "retired-test");
}

/**
 * Full-tree scan of Dart tests for tautological asserts (CI + self-test proof).
 * @param {{ root?: string, readFile?: (path: string, enc?: string) => string }} [opts]
 */
export function scanDartTestsForTautologies(opts = {}) {
  const root = (opts.root || "flutter").replace(/\\/g, "/");
  const readFile = opts.readFile || ((p) => readFileSync(p, "utf8"));
  const files = [];
  const walk = (dir) => {
    let entries;
    try {
      entries = readdirSync(dir);
    } catch {
      return;
    }
    for (const name of entries) {
      const p = `${dir}/${name}`.replace(/\\/g, "/");
      let st;
      try {
        st = statSync(p);
      } catch {
        continue;
      }
      if (st.isDirectory()) {
        if (
          name === ".dart_tool" ||
          name === "build" ||
          name === "node_modules"
        ) {
          continue;
        }
        walk(p);
        continue;
      }
      if (/_test\.dart$/i.test(name)) files.push(p);
    }
  };
  walk(root);
  const findings = [];
  for (const path of files) {
    let src;
    try {
      src = readFile(path, "utf8");
    } catch {
      continue;
    }
    if (!src) continue;
    for (const hit of findTautologicalAssertsInSource(src)) {
      findings.push({
        path,
        kind: "tautological-assert",
        detail: `${hit.detail} @${hit.line}: ${hit.snippet}`,
      });
    }
  }
  return findings;
}
