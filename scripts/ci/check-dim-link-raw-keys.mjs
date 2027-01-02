#!/usr/bin/env node
/**
 * Ban raw DIM loadout Map/JSON key reads outside the decode module.
 *
 * Keys: items, itemType, bucket, bucketHash, equipped, mods,
 * socketOverrides, subclass, parameters.
 *
 * Self-tests: test/ci/check-dim-link-raw-keys.self-test.mjs
 * Allowlist: scripts/ci/dim-link-raw-keys-allowlist.json (shrink-only vs BASE_REF)
 * Non-DIM sources: scripts/ci/dim-link-non-dim-raw-sources.json (shrink-only;
 *   must never reference CachedDimLoadout / dimLoadout)
 */
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

export const DIM_RAW_KEYS = [
  "items",
  "itemType",
  "bucket",
  "bucketHash",
  "equipped",
  "mods",
  "socketOverrides",
  "subclass",
  "parameters",
];

/** Official DIM-link decode/resolve modules may read raw keys. */
export const DIM_RAW_KEY_ALLOWED_PATHS = [
  "flutter/packages/domain/lib/src/dim_loadouts/parse_cached_dim_loadouts.dart",
];

export const ALLOWLIST_REL = "scripts/ci/dim-link-raw-keys-allowlist.json";
export const NON_DIM_REL = "scripts/ci/dim-link-non-dim-raw-sources.json";

const KEY_ALT = DIM_RAW_KEYS.map((k) =>
  k.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"),
).join("|");

/**
 * Bracket/index read of a banned key.
 * Negative lookahead rejects true assignment `] =` but keeps `]==` / `]!=`.
 */
export const RAW_KEY_SUBSCRIPT_RE = new RegExp(
  String.raw`\[\s*['"](?:${KEY_ALT})['"]\s*\](?!\s*=(?!=))`,
  "gs",
);

/** Map methods that also count as reading a banned key. */
export const RAW_KEY_METHOD_RE = new RegExp(
  String.raw`\.(?:remove|containsKey|putIfAbsent)\s*\(\s*['"](?:${KEY_ALT})['"]`,
  "g",
);

export const DIM_TYPE_REF_RE = /\bCachedDimLoadout\b|\bdimLoadout\b/;

export function normalizePath(p) {
  return (p || "").replace(/\\/g, "/");
}

export function isScannedDartPath(path) {
  const n = normalizePath(path);
  if (!n.endsWith(".dart") || !n.startsWith("flutter/")) return false;
  if (!n.includes("/lib/")) return false;
  if (n.includes("/test/") || n.endsWith("_test.dart")) return false;
  if (n.endsWith(".g.dart")) return false;
  return true;
}

export function isAllowedDecoderPath(path) {
  return DIM_RAW_KEY_ALLOWED_PATHS.includes(normalizePath(path));
}

/**
 * Strip line + block comments so prose / dartdoc do not trip the scan.
 * @param {string} text
 */
export function stripDartComments(text) {
  let out = "";
  let i = 0;
  const s = text || "";
  while (i < s.length) {
    if (s[i] === "/" && s[i + 1] === "/") {
      i += 2;
      while (i < s.length && s[i] !== "\n") i += 1;
      continue;
    }
    if (s[i] === "/" && s[i + 1] === "*") {
      i += 2;
      while (i + 1 < s.length && !(s[i] === "*" && s[i + 1] === "/")) i += 1;
      i = Math.min(i + 2, s.length);
      continue;
    }
    out += s[i];
    i += 1;
  }
  return out;
}

function lineOfIndex(text, index) {
  let line = 1;
  for (let i = 0; i < index && i < text.length; i++) {
    if (text[i] === "\n") line += 1;
  }
  return line;
}

function excerptAt(text, index) {
  const start = text.lastIndexOf("\n", index - 1) + 1;
  let end = text.indexOf("\n", index);
  if (end < 0) end = text.length;
  return text.slice(start, end).trim().slice(0, 160);
}

/**
 * @param {string} text
 * @param {string} [filePath]
 * @returns {{ path: string, key: string, line: number, index: number, excerpt: string, kind: string }[]}
 */
export function findRawKeyReadsInText(text, filePath = "") {
  const cleaned = stripDartComments(text);
  const out = [];
  const path = normalizePath(filePath);

  RAW_KEY_SUBSCRIPT_RE.lastIndex = 0;
  let m;
  while ((m = RAW_KEY_SUBSCRIPT_RE.exec(cleaned)) !== null) {
    const keyMatch = m[0].match(/['"]([^'"]+)['"]/);
    out.push({
      path,
      key: keyMatch ? keyMatch[1] : "?",
      line: lineOfIndex(cleaned, m.index),
      index: m.index,
      excerpt: excerptAt(cleaned, m.index),
      kind: "subscript",
    });
  }

  RAW_KEY_METHOD_RE.lastIndex = 0;
  while ((m = RAW_KEY_METHOD_RE.exec(cleaned)) !== null) {
    const keyMatch = m[0].match(/['"]([^'"]+)['"]/);
    out.push({
      path,
      key: keyMatch ? keyMatch[1] : "?",
      line: lineOfIndex(cleaned, m.index),
      index: m.index,
      excerpt: excerptAt(cleaned, m.index),
      kind: "method",
    });
  }
  return out;
}

/**
 * Locate the `{...}` body of a top-level / factory callable named [symbol]
 * (e.g. `decodeMockBuildSnapshot` or `WornLoadout.fromJson`).
 * @returns {{ start: number, end: number } | null} inclusive start of `{`, exclusive end after matching `}`
 */
export function findNamedCallableBodyRange(cleanedText, symbol) {
  const text = cleanedText || "";
  const name = String(symbol || "").trim();
  if (!name) return null;
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const re = name.includes(".")
    ? new RegExp(String.raw`(?:\bfactory\s+)?${escaped}\s*\(`, "g")
    : new RegExp(
        String.raw`(?:^|[^\w.])(?:(?:[\w.<>\[\],?]|\s)+?\s+)?${escaped}\s*\(`,
        "gm",
      );

  let match;
  while ((match = re.exec(text)) !== null) {
    const nameAt = match[0].lastIndexOf(name);
    const absName = match.index + nameAt;
    // Skip member calls like foo.decodeMockBuildSnapshot(
    if (absName > 0 && text[absName - 1] === ".") continue;
    let i = match.index + match[0].length - 1; // at '('
    let depth = 0;
    for (; i < text.length; i++) {
      const ch = text[i];
      if (ch === "(") depth += 1;
      else if (ch === ")") {
        depth -= 1;
        if (depth === 0) {
          i += 1;
          break;
        }
      }
    }
    while (i < text.length && /\s/.test(text[i])) i += 1;
    // Optional async/=> bodies are not braced — only `{` bodies are scoped.
    if (text[i] !== "{") continue;
    const bodyStart = i;
    depth = 0;
    for (; i < text.length; i++) {
      const ch = text[i];
      if (ch === "{") depth += 1;
      else if (ch === "}") {
        depth -= 1;
        if (depth === 0) {
          return { start: bodyStart, end: i + 1 };
        }
      }
    }
  }
  return null;
}

function walkLibDart(dir, out = []) {
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    const st = statSync(full);
    if (st.isDirectory()) {
      if (name === "test" || name === ".dart_tool") continue;
      walkLibDart(full, out);
    } else if (name.endsWith(".dart") && !name.endsWith(".g.dart")) {
      out.push(full);
    }
  }
  return out;
}

/**
 * @param {string} repoRoot
 * @returns {{ findings: ReturnType<typeof findRawKeyReadsInText>, scanned: number, fileTexts: Map<string, string> }}
 */
export function scanDimLinkRawKeys(repoRoot) {
  const root = join(repoRoot, "flutter");
  const findings = [];
  const fileTexts = new Map();
  let scanned = 0;
  if (!existsSync(root)) return { findings, scanned, fileTexts };
  for (const abs of walkLibDart(root)) {
    const rel = normalizePath(relative(repoRoot, abs));
    if (!isScannedDartPath(rel)) continue;
    scanned += 1;
    const text = readFileSync(abs, "utf8");
    fileTexts.set(rel, text);
    if (isAllowedDecoderPath(rel)) continue;
    findings.push(...findRawKeyReadsInText(text, rel));
  }
  return { findings, scanned, fileTexts };
}

/**
 * @param {unknown} raw
 * @returns {{ consumer: string, path: string, keys: string[], symbol: string, fixPr: string }[]}
 */
export function parseAllowlist(raw) {
  if (!Array.isArray(raw)) {
    throw new Error("dim-link raw-keys allowlist must be a JSON array");
  }
  return raw.map((row, i) => {
    if (!row || typeof row !== "object") {
      throw new Error(`allowlist[${i}] must be an object`);
    }
    const consumer = String(row.consumer || "").trim();
    const path = normalizePath(String(row.path || "").trim());
    const fixPr = String(row.fixPr || row.fix_pr || "").trim();
    const symbol = String(row.symbol || "").trim();
    const keys = Array.isArray(row.keys)
      ? [...row.keys.map((k) => String(k))].sort()
      : [];
    if (!consumer || !path || !fixPr || !symbol || !keys.length) {
      throw new Error(
        `allowlist[${i}] needs consumer, path, keys, symbol, fixPr (got ${JSON.stringify(row)})`,
      );
    }
    return { consumer, path, keys, symbol, fixPr };
  });
}

/**
 * @param {unknown} raw
 * @returns {{ path: string, reason: string }[]}
 */
export function parseNonDimSources(raw) {
  if (!Array.isArray(raw)) {
    throw new Error("nonDimRawSources must be a JSON array");
  }
  return raw.map((row, i) => {
    if (!row || typeof row !== "object") {
      throw new Error(`nonDimRawSources[${i}] must be an object`);
    }
    const path = normalizePath(String(row.path || "").trim());
    const reason = String(row.reason || "").trim();
    if (!path || !reason) {
      throw new Error(
        `nonDimRawSources[${i}] needs path + reason (got ${JSON.stringify(row)})`,
      );
    }
    return { path, reason };
  });
}

export function loadAllowlistFile(absPath) {
  if (!existsSync(absPath)) return [];
  return parseAllowlist(JSON.parse(readFileSync(absPath, "utf8")));
}

export function loadNonDimSourcesFile(absPath) {
  if (!existsSync(absPath)) return [];
  return parseNonDimSources(JSON.parse(readFileSync(absPath, "utf8")));
}

/**
 * @param {ReturnType<typeof parseAllowlist>} allowlist
 * @param {Map<string, string>} fileTexts
 * @returns {{ path: string, symbol: string, excerpt: string }[]}
 */
export function allowlistMissingSymbols(allowlist, fileTexts) {
  const out = [];
  for (const a of allowlist) {
    const text = fileTexts.get(a.path);
    if (text == null) {
      out.push({
        path: a.path,
        symbol: a.symbol,
        excerpt: "file missing from scan tree",
      });
      continue;
    }
    const cleaned = stripDartComments(text);
    if (!findNamedCallableBodyRange(cleaned, a.symbol)) {
      out.push({
        path: a.path,
        symbol: a.symbol,
        excerpt: `pinned symbol '${a.symbol}' body not found`,
      });
    }
  }
  return out;
}

/**
 * Allowlisted reads must sit inside the pinned symbol's body (brace-depth).
 * Reads of allowlisted keys outside that body are unexpected.
 *
 * @param {ReturnType<typeof findRawKeyReadsInText>} findings
 * @param {ReturnType<typeof parseAllowlist>} allowlist
 * @param {ReturnType<typeof parseNonDimSources>} nonDim
 * @param {Map<string, string>} [fileTexts]
 */
export function findingsOutsideAllowlist(
  findings,
  allowlist,
  nonDim = [],
  fileTexts = new Map(),
) {
  const nonDimPaths = new Set(nonDim.map((n) => n.path));
  const rangesByPath = new Map();
  for (const a of allowlist) {
    const text = fileTexts.get(a.path);
    const cleaned = text != null ? stripDartComments(text) : "";
    const range =
      text != null ? findNamedCallableBodyRange(cleaned, a.symbol) : null;
    if (!rangesByPath.has(a.path)) rangesByPath.set(a.path, []);
    rangesByPath.get(a.path).push({ keys: new Set(a.keys), range, symbol: a.symbol });
  }

  return findings.filter((f) => {
    if (nonDimPaths.has(f.path)) return false;
    const entries = rangesByPath.get(f.path);
    if (!entries || !entries.length) return true;
    const covering = entries.filter((e) => e.keys.has(f.key));
    if (!covering.length) return true;
    const idx = typeof f.index === "number" ? f.index : -1;
    return !covering.some(
      (e) => e.range && idx >= e.range.start && idx < e.range.end,
    );
  });
}

/**
 * Non-DIM sources must never reference CachedDimLoadout / dimLoadout.
 * @returns {{ path: string, excerpt: string }[]}
 */
export function nonDimDimTypeViolations(nonDim, fileTexts) {
  const out = [];
  for (const n of nonDim) {
    const text = fileTexts.get(n.path);
    if (text == null) {
      out.push({
        path: n.path,
        excerpt: "file missing from scan tree",
      });
      continue;
    }
    const cleaned = stripDartComments(text);
    if (DIM_TYPE_REF_RE.test(cleaned)) {
      out.push({
        path: n.path,
        excerpt: excerptAt(cleaned, cleaned.search(DIM_TYPE_REF_RE)),
      });
    }
  }
  return out;
}

function entryIdentity(e) {
  return `${e.path}::${e.consumer}`;
}

function keysIdentity(keys) {
  return [...keys].sort().join(",");
}

/**
 * Allowlist may only shrink vs BASE_REF — entries and per-entry keys.
 * Fail closed when preferredBase does not resolve.
 * "No allowlist at base" only when the ref exists.
 */
export function checkAllowlistOnlyShrinks(opts = {}) {
  const repoRoot = opts.repoRoot;
  const preferredBase =
    opts.preferredBase || process.env.BASE_REF || "origin/main";
  const runGit = (args, { quietStderr = false } = {}) => {
    if (opts.git) return opts.git(args);
    if (opts.sh) return opts.sh(`git ${args.join(" ")}`);
    return execFileSync("git", args, {
      cwd: repoRoot,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
      stdio: quietStderr ? ["ignore", "pipe", "ignore"] : ["ignore", "pipe", "pipe"],
    }).trim();
  };
  const headPath = join(repoRoot, ALLOWLIST_REL);
  const head = loadAllowlistFile(headPath);

  try {
    runGit(["rev-parse", "--verify", preferredBase], { quietStderr: true });
  } catch {
    return {
      ok: false,
      baseCount: 0,
      headCount: head.length,
      reason: `BASE_REF does not resolve: ${preferredBase}`,
    };
  }

  let baseText = "";
  try {
    baseText = runGit(["show", `${preferredBase}:${ALLOWLIST_REL}`], {
      quietStderr: true,
    });
  } catch {
    return {
      ok: true,
      baseCount: 0,
      headCount: head.length,
      reason: "base has no allowlist yet (baseline introduction)",
    };
  }
  if (!baseText.trim()) {
    return { ok: true, baseCount: 0, headCount: head.length };
  }
  const base = parseAllowlist(JSON.parse(baseText));
  const baseById = new Map(base.map((e) => [entryIdentity(e), e]));
  const headById = new Map(head.map((e) => [entryIdentity(e), e]));

  const added = [...headById.keys()].filter((k) => !baseById.has(k));
  if (added.length) {
    return {
      ok: false,
      baseCount: base.length,
      headCount: head.length,
      reason: `allowlist grew vs ${preferredBase}: ${added.join(", ")}`,
    };
  }

  const widened = [];
  const metaDrift = [];
  for (const [id, headEntry] of headById) {
    const baseEntry = baseById.get(id);
    if (!baseEntry) continue;
    const baseKeys = new Set(baseEntry.keys);
    const newKeys = headEntry.keys.filter((k) => !baseKeys.has(k));
    if (newKeys.length) {
      widened.push(`${id} +[${newKeys.join(",")}]`);
    }
    if (headEntry.symbol !== baseEntry.symbol) {
      metaDrift.push(
        `${id} symbol '${baseEntry.symbol}'→'${headEntry.symbol}'`,
      );
    }
    if (headEntry.fixPr !== baseEntry.fixPr) {
      metaDrift.push(`${id} fixPr changed`);
    }
  }
  if (widened.length) {
    return {
      ok: false,
      baseCount: base.length,
      headCount: head.length,
      reason: `allowlist keys widened vs ${preferredBase}: ${widened.join("; ")}`,
    };
  }
  if (metaDrift.length) {
    return {
      ok: false,
      baseCount: base.length,
      headCount: head.length,
      reason: `allowlist symbol/fixPr changed vs ${preferredBase}: ${metaDrift.join("; ")}`,
    };
  }

  return {
    ok: true,
    baseCount: base.length,
    headCount: head.length,
    reason: `subset of base (keys+symbol+fixPr checked; ${keysIdentity(head.flatMap((e) => e.keys))})`,
  };
}

/** Non-DIM list may only shrink vs BASE_REF (by path). */
export function checkNonDimOnlyShrinks(opts = {}) {
  const repoRoot = opts.repoRoot;
  const preferredBase =
    opts.preferredBase || process.env.BASE_REF || "origin/main";
  const runGit = (args, { quietStderr = false } = {}) => {
    if (opts.git) return opts.git(args);
    if (opts.sh) return opts.sh(`git ${args.join(" ")}`);
    return execFileSync("git", args, {
      cwd: repoRoot,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
      stdio: quietStderr ? ["ignore", "pipe", "ignore"] : ["ignore", "pipe", "pipe"],
    }).trim();
  };
  const head = loadNonDimSourcesFile(join(repoRoot, NON_DIM_REL));

  try {
    runGit(["rev-parse", "--verify", preferredBase], { quietStderr: true });
  } catch {
    return {
      ok: false,
      baseCount: 0,
      headCount: head.length,
      reason: `BASE_REF does not resolve: ${preferredBase}`,
    };
  }

  let baseText = "";
  try {
    baseText = runGit(["show", `${preferredBase}:${NON_DIM_REL}`], {
      quietStderr: true,
    });
  } catch {
    return {
      ok: true,
      baseCount: 0,
      headCount: head.length,
      reason: "base has no nonDimRawSources yet (baseline introduction)",
    };
  }
  const base = parseNonDimSources(JSON.parse(baseText));
  const basePaths = new Set(base.map((e) => e.path));
  const added = head.map((e) => e.path).filter((p) => !basePaths.has(p));
  if (added.length) {
    return {
      ok: false,
      baseCount: base.length,
      headCount: head.length,
      reason: `nonDimRawSources grew vs ${preferredBase}: ${added.join(", ")}`,
    };
  }
  return { ok: true, baseCount: base.length, headCount: head.length };
}

const isMain =
  process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
  const { findings, scanned, fileTexts } = scanDimLinkRawKeys(repoRoot);
  const allowlist = loadAllowlistFile(join(repoRoot, ALLOWLIST_REL));
  const nonDim = loadNonDimSourcesFile(join(repoRoot, NON_DIM_REL));
  const unexpected = findingsOutsideAllowlist(
    findings,
    allowlist,
    nonDim,
    fileTexts,
  );
  const missingSymbols = allowlistMissingSymbols(allowlist, fileTexts);
  const dimTypeHits = nonDimDimTypeViolations(nonDim, fileTexts);
  const shrink = checkAllowlistOnlyShrinks({ repoRoot });
  const nonDimShrink = checkNonDimOnlyShrinks({ repoRoot });

  const text = [
    "## DIM-link raw key boundary",
    "",
    `Scanned **${scanned}** lib Dart files under \`flutter/\`.`,
    `Allowlist entries: **${allowlist.length}** (base ${shrink.baseCount} → head ${shrink.headCount}).`,
    `nonDimRawSources: **${nonDim.length}** (base ${nonDimShrink.baseCount} → head ${nonDimShrink.headCount}).`,
    "",
    unexpected.length
      ? [
          "Unexpected raw key reads (not allowlisted / outside pinned symbol / non-DIM):",
          ...unexpected.map(
            (f) =>
              `- \`${f.path}:${f.line}\` key=\`${f.key}\` (${f.kind}) — ${f.excerpt}`,
          ),
        ].join("\n")
      : "No unexpected raw DIM loadout key reads outside the decoder.",
    "",
    missingSymbols.length
      ? [
          "Allowlist pinned symbols missing:",
          ...missingSymbols.map(
            (f) => `- \`${f.path}\` symbol=\`${f.symbol}\` — ${f.excerpt}`,
          ),
        ].join("\n")
      : "Allowlist pinned symbols resolved.",
    "",
    dimTypeHits.length
      ? [
          "nonDimRawSources reference CachedDimLoadout/dimLoadout:",
          ...dimTypeHits.map((f) => `- \`${f.path}\` — ${f.excerpt}`),
        ].join("\n")
      : "nonDimRawSources have no CachedDimLoadout/dimLoadout refs.",
    "",
    shrink.ok
      ? `Allowlist shrink check: ok (${shrink.reason || "subset of base"})`
      : `Allowlist shrink check: FAIL — ${shrink.reason}`,
    nonDimShrink.ok
      ? `nonDim shrink check: ok (${nonDimShrink.reason || "subset of base"})`
      : `nonDim shrink check: FAIL — ${nonDimShrink.reason}`,
    "",
  ].join("\n");

  if (process.env.GITHUB_STEP_SUMMARY) {
    writeFileSync(process.env.GITHUB_STEP_SUMMARY, text, { flag: "a" });
  }
  console.log(text);

  if (scanned === 0) {
    console.error("::error::DIM-link raw key scan found 0 files");
    process.exit(1);
  }
  if (!shrink.ok) {
    console.error("::error::DIM-link raw-keys allowlist must only shrink");
    process.exit(1);
  }
  if (!nonDimShrink.ok) {
    console.error("::error::DIM-link nonDimRawSources must only shrink");
    process.exit(1);
  }
  if (missingSymbols.length) {
    console.error("::error::DIM-link allowlist pinned symbols missing");
    process.exit(1);
  }
  if (dimTypeHits.length) {
    console.error("::error::nonDimRawSources must not reference DIM types");
    process.exit(1);
  }
  if (unexpected.length) {
    console.error("::error::DIM-link raw key boundary failed");
    process.exit(1);
  }
  console.log("dim-link-raw-keys: ok");
}
