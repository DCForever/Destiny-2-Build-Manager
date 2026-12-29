/**
 * Measure 1 — impact / reversibility signals for size-risk.
 *
 * Portable core (desk-dashboard origin; Destiny adaptations for Flutter/Dart,
 * drift DB, Bungie writes, test/ci gate paths). See docs/ci/measure-1.md.
 * Scans ADDED runtime-code lines for most signals; also scans REMOVED lines
 * for guard-removed and dest-write (a deleted write/delete guard still flags).
 * Line counts never drive size or tier; LOC is reported as a number only.
 *
 * Flag ids (internal → label):
 *   deletes, migrations, dest-write, auth → risk/auth-secrets,
 *   ci-runner, network-bind, guard-removed, test-weakening,
 *   test-exemption (Skeptic GREEN stand-in for test-proof exemptions)
 * Extra labels: static-only, new-surface (informational; not a live-OK gate)
 *
 * TODO(Daniel): size Large stays reserved — Measure 1 never assigns it from
 * LOC or flag count. Whether risk flags alone need Daniel's live merge OK is
 * an open question; Medium still labels; merge policy stays outside Measure 1.
 */

/** @typedef {"A"|"M"|"D"|"R"|"C"|"T"|"U"|string} NameStatusCode */

/**
 * @typedef {object} Measure1File
 * @property {string} path
 * @property {NameStatusCode} [status]
 * @property {string} [oldPath]
 * @property {string} [patch]
 */

/**
 * @typedef {object} Measure1Input
 * @property {Measure1File[]} files
 * @property {boolean} [weakenedTests]
 * @property {boolean} [testExemption]
 * @property {number} [addedLoc]
 * @property {number} [deletedLoc]
 */

/**
 * @typedef {object} Measure1Result
 * @property {"Small"|"Medium"|"Large"} size
 * @property {string[]} flags
 * @property {string[]} labels
 * @property {boolean} staticOnly
 * @property {{ method: string, path: string }[]} newSurfaces
 * @property {number} addedLoc
 * @property {number} deletedLoc
 * @property {string[]} deletedFiles
 * @property {string} measure
 */

export const MEASURE_ID = "measure-1";

/** Internal flag id → GitHub label suffix under risk: (auth maps to auth-secrets). */
export const FLAG_LABEL = {
  deletes: "deletes",
  migrations: "migrations",
  "dest-write": "dest-write",
  auth: "auth-secrets",
  "ci-runner": "ci-runner",
  "network-bind": "network-bind",
  "guard-removed": "guard-removed",
  "test-weakening": "test-weakening",
  "test-exemption": "test-exemption",
};

/** Paths that edit test-proof exemption rules / hang list. */
export function isTestExemptionPath(file) {
  const norm = normalizeRepoPath(file);
  if (!norm) return false;
  return (
    norm === "scripts/ci/test-proof-hang-exempt.json" ||
    norm === "scripts/ci/test-proof-exemptions.mjs"
  );
}

const LOCKFILE_NAMES = new Set([
  "package-lock.json",
  "npm-shrinkwrap.json",
  "yarn.lock",
  "pnpm-lock.yaml",
  "Cargo.lock",
  "composer.lock",
  "poetry.lock",
  "Gemfile.lock",
  "pubspec.lock",
]);

const GENERATED_PATH =
  /(^|\/)(dist|build|coverage|elyx_deps|\.next|node_modules|\.dart_tool)\//i;

/** Only these extensions count as static (not whole design/**). */
const STATIC_EXT = /\.(elyx|svg|css)$/i;
const MARKDOWN_EXT = /\.(md|mdx|txt)$/i;
const RUNTIME_EXT =
  /\.(ts|tsx|mts|cts|js|jsx|mjs|cjs|dart|ps1|psm1|psd1|py|go|rs|java|kt|cs|sh|bash|zsh|sql)$/i;

const WRITE_CALLEE =
  /\b(?:writeSecure|appendSecure|Write-AtomicText|Move-CorruptFile|writeFile(?:Sync)?|appendFile(?:Sync)?|copyFile(?:Sync)?|createWriteStream|rename(?:Sync)?|Copy-Item|Move-Item|Set-Content|Add-Content|Out-File|fsp\.writeFile|fs\.writeFile|fs\.appendFile|fs\.copyFile|fs\.rename|writeAsString(?:Sync)?|writeAsBytes(?:Sync)?|openWrite|copySync|robocopy|xcopy|rsync|cp|shutil\.copy(?:2|file|tree)?)\b|\.copy\s*\(/;

/** Bungie inventory write APIs (Destiny dest-write). */
const BUNGIE_WRITE_API =
  /\b(?:EquipItems?|TransferItem|InsertSocketPlugFree)\b/;

/**
 * Protected destination path roots (main's dest-write rule restored):
 * any hit in runtime added/removed code flags dest-write — no write-callee
 * required. Drives D/E/Z, UNC, /Volumes/, vault/ProjectTracker, NAS volumes.
 * Bare word "Bungie" is NOT included here (BUNGIE_WRITE_API covers APIs).
 */
export const DEST_PROTECTED_PATH =
  /(?<![A-Za-z])[DdEeZz]:[\\/]|\\\\[DEZ]\b|\/Volumes\/|ProjectTracker|SyncThing\/Obsidian|Obsidian\/ProjectTracker|\/volume[13](?:\/|$)|\/volume[13]\/homes\//i;

/** Node / fs delete APIs (flag as deletes). */
const DELETE_NODE =
  /\b(?:fs\.)?(?:rmSync|rmdirSync|unlinkSync|rm|rmdir|unlink)\s*\(/;

/** Dart File/Directory delete + rename APIs. */
const DELETE_DART =
  /\.(?:delete|deleteSync|rename|renameSync)\s*\(|\b(?:dismantle|DeleteItem)\b/;

/** npm rimraf / rimrafSync / rimraf.sync call. */
const DELETE_RIMRAF = /\brimraf(?:Sync|\.sync)?\s*\(/;

/** PowerShell Remove-Item (incl. -Recurse on drive paths). */
const DELETE_PS = /\bRemove-Item\b/i;

/**
 * Shell rm with -r / -f / --recursive / --force on any target.
 * Flags may appear in any order (e.g. `rm -v -rf`, `rm -rf`, `rm --force -r`).
 * Matched on string-stripped text so prose in quotes cannot false-flag.
 */
const DELETE_SHELL_RM =
  /\brm\s+(?:(?:-\w+|--[\w-]+)\s+)*(?:-[a-zA-Z]*[rRfF][a-zA-Z]*|--recursive|--force)\b/;

/** find … -delete (any target). */
const DELETE_FIND = /\bfind\b[\s\S]{0,200}?\s-delete\b/;

/** find … -exec rm (any target). */
const DELETE_FIND_EXEC_RM = /\bfind\b[\s\S]{0,200}?\s-exec\s+rm\b/;

/** path.join / path.resolve / os.path.join as a constructed path root. */
const PATH_JOIN_EXPR =
  /\b(?:path\s*\.\s*(?:join|resolve)|os\s*\.\s*path\s*\.\s*join|join)\s*\(/;

/** Python open(..., "w"|"a"|"x"|…) write modes. */
const PYTHON_OPEN_WRITE =
  /\bopen\s*\(\s*(?:[^,\n]{1,160}),\s*["']([wax]|[wax]b|\+|r\+)["']/i;

/** pathlib Path.write_text / .write_bytes / p.open("w"). */
const PATHLIB_WRITE =
  /\.(?:write_text|write_bytes)\s*\(|\.\s*open\s*\(\s*["']([wax]|[wax]b|\+|r\+)["']/i;

/** Protected destination roots (D/E/Z drives, vault, Volumes, Bungie). */
const PROTECTED_ROOT =
  /(?:[DEZ]:(?:\\|\/)|\\\\[DEZ]\b)|ProjectTracker|SyncThing\/Obsidian|Obsidian\/ProjectTracker|\/volume[13](?:\/|$)|\/volume[13]\/homes\/|\/Volumes\/|\bBungie\b/i;

const DDL =
  /\b(?:CREATE|ALTER|DROP)\s+(?:TABLE|INDEX|VIEW|SCHEMA|DATABASE)\b|\bMIGRATE\b|\bschemaVersion\b/i;

const MIGRATION_PATH =
  /(^|\/)(migrations?|migrate)(\/|$)|schema\.sql$|\.sql$|(^|\/)destiny2_db\.dart$/i;

const AUTH_PATH =
  /(^|\/)auth\.[^/]+$|(^|\/)auth\/|(^|\/)oauth[^/]*$|(^|\/)oauth\/|(^|\/)middleware\.[^/]+$|(^|\/)middleware\//i;

/**
 * Auth/secret key names (Destiny + portable desk). Scanned on:
 * - symbol text (strings stripped) for identifiers, and
 * - raw path-scan text (strings kept) so quoted keys like json['refresh_token']
 *   and String.fromEnvironment('CLIENT_SECRET') still flag.
 * Markdown/prose paths are never runtime → stay exempt.
 * Also used by credential-ban exemption diff scans (Bearer / Authorization /
 * private-key header required by Skeptic Dec 21, 2026 rule).
 */
export const AUTH_SYMBOL =
  /(?:\b(?:CLIENT_SECRET|BUNGIE_CLIENT_SECRET|SESSION_SECRET|client[_-]?secret|refresh[_-]?token|access[_-]?token|(?<![A-Za-z])token[_-]?store\b|api[_-]?key|DESK_READ_TOKEN|DESK_TOKEN|authorizeRead|authorizeWrite|requireRead|requireWrite|deskReadToken|deskToken|timingSafeEqual|safeEqualString|READ_COOKIE_NAME|Bearer|Authorization)\b|-----BEGIN[^-]*PRIVATE KEY-----)/i;

/**
 * listen(...) / .bind(...) call expressions only — not the word "host"
 * (fixes Destiny #146 btnGhost = frame false positive from HOST\s*=).
 * Also flag explicit any-interface binds.
 */
const NETWORK_BIND_CALL =
  /(?:(?:^|[^\w$.])listen|\.listen|\.bind)\s*\(|\b0\.0\.0\.0\b|\bInternetAddress\.any(?:IPv4|IPv6)?\b/;

const GUARD_REMOVED =
  /\b(?:authorizeRead|authorizeWrite|requireRead|requireWrite|safeEqualString|timingSafeEqual|DESK_READ_TOKEN|DESK_TOKEN|CLIENT_SECRET|BUNGIE_CLIENT_SECRET)\b|\bif\s*\([^)]{0,120}\)\s*(?:throw|return)\b|\bthrow\s+new\b|\bthrow\s+/;

const EXPORT_REMOVED =
  /^\s*export\s+(?:default\s+)?(?:async\s+)?(?:function|class|const|let|var)\s+\w|\bexport\s*\{/;

const ROUTE_SURFACE =
  /method\s*===\s*["'](GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)["']\s*&&\s*pathname\s*===\s*["'](\/[^"']*)["']|pathname\s*===\s*["'](\/[^"']*)["']\s*&&\s*method\s*===\s*["'](GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)["']/g;

/**
 * @param {string} file
 * @returns {string}
 */
export function normalizeRepoPath(file) {
  return String(file || "")
    .replace(/\\/g, "/")
    .replace(/^\.\//, "");
}

/**
 * @param {string} file
 * @returns {boolean}
 */
export function isCiRunnerPath(file) {
  const norm = normalizeRepoPath(file);
  if (!norm) return false;
  if (norm === ".github" || norm.startsWith(".github/")) return true;
  if (norm.startsWith("scripts/ci/")) return true;
  if (norm.startsWith("scripts/checks/")) return true;
  // Destiny: detector self-tests under test/ci/ are gate paths (ci-runner).
  if (norm === "test/ci" || norm.startsWith("test/ci/")) return true;
  return false;
}

/**
 * Static assets for auto-merge eligibility: .elyx / .svg / .css only.
 * Other files under design/ (e.g. design/tool.js) are not static.
 * @param {string} file
 * @returns {boolean}
 */
export function isStaticAssetPath(file) {
  const norm = normalizeRepoPath(file);
  if (!norm || norm.endsWith("/")) return false;
  return STATIC_EXT.test(norm);
}

/**
 * @param {string} file
 * @returns {boolean}
 */
function isExcludedNonRuntime(file) {
  const norm = normalizeRepoPath(file);
  if (!norm || norm.endsWith("/")) return true;
  if (norm === "test" || norm.startsWith("test/")) return true;
  if (norm === "fixtures" || norm.startsWith("fixtures/")) return true;
  if (norm.startsWith("docs/")) return true;
  if (MARKDOWN_EXT.test(norm)) return true;
  if (LOCKFILE_NAMES.has(norm.split("/").pop() || "")) return true;
  if (GENERATED_PATH.test(norm + "/")) return true;
  if (isStaticAssetPath(norm)) return true;
  if (norm === "elyx.json" || norm.endsWith("/elyx.json")) return true;
  return false;
}

/**
 * Runtime code paths Measure 1 may scan for added-line signals.
 * @param {string} file
 * @returns {boolean}
 */
export function isRuntimeCodePath(file) {
  const norm = normalizeRepoPath(file);
  if (isExcludedNonRuntime(norm)) return false;
  if (isCiRunnerPath(norm)) return false;
  // JSON: package manifests + config/auth JSON (not lockfiles / elyx.json).
  // description/readme prose fields are stripped before path/symbol scans.
  if (/\.json$/i.test(norm)) {
    const base = norm.split("/").pop() || "";
    if (LOCKFILE_NAMES.has(base)) return false;
    if (base === "elyx.json") return false;
    return true;
  }
  if (RUNTIME_EXT.test(norm)) return true;
  // Fail closed for unknown extensions at top-level product paths.
  if (
    norm.startsWith("flutter/") ||
    norm.startsWith("src/") ||
    norm.startsWith("public/") ||
    norm.startsWith("packages/") ||
    norm.startsWith("collector/") ||
    norm.startsWith("scripts/")
  ) {
    return true;
  }
  return false;
}

/**
 * @param {string} file
 * @returns {boolean}
 */
export function isMigrationPath(file) {
  return MIGRATION_PATH.test(normalizeRepoPath(file));
}

/**
 * @param {string} text
 * @returns {string}
 */
export function stripComments(text) {
  let s = String(text || "");
  s = s.replace(/\/\*[\s\S]*?\*\//g, "");
  s = s.replace(/(^|[^:])\/\/[^\n]*/g, "$1");
  s = s.replace(/(^|[\s;{])#[^\n]*/g, "$1");
  return s;
}

/**
 * Replace string / template literal contents so prose cannot match symbols.
 * @param {string} text
 * @returns {string}
 */
export function stripStringLiterals(text) {
  let s = String(text || "");
  s = s.replace(/`(?:\\.|[^`\\])*`/g, '""');
  s = s.replace(/"(?:\\.|[^"\\])*"/g, '""');
  s = s.replace(/'(?:\\.|[^'\\])*'/g, '""');
  return s;
}

/**
 * Drop JSON description / readme field values (package.json prose).
 * @param {string} text
 * @returns {string}
 */
export function stripJsonProseFields(text) {
  return String(text || "").replace(
    /("(?:description|readme)"\s*:\s*)"(?:\\.|[^"\\])*"/gi,
    '$1""',
  );
}

/**
 * @param {string} patch
 * @param {"+"|"-"} marker
 * @returns {string}
 */
function diffLines(patch, marker) {
  const out = [];
  for (const line of String(patch || "").split("\n")) {
    if (line.startsWith("+++") || line.startsWith("---")) continue;
    if (!line.startsWith(marker)) continue;
    out.push(line.slice(1));
  }
  return out.join("\n");
}

/** @param {string} patch @returns {string} */
export function extractAddedLines(patch) {
  return diffLines(patch, "+");
}

/** @param {string} patch @returns {string} */
export function extractRemovedLines(patch) {
  return diffLines(patch, "-");
}

/**
 * Prepare added runtime text for symbol scans (comments + strings cleared).
 * JSON description fields cleared first.
 * @param {string} file
 * @param {string} addedRaw
 * @returns {string}
 */
export function prepareSymbolScanText(file, addedRaw) {
  let raw = String(addedRaw || "");
  if (/\.json$/i.test(normalizeRepoPath(file))) {
    raw = stripJsonProseFields(raw);
  }
  return stripStringLiterals(stripComments(raw));
}

/**
 * Added text with comments stripped but string literals kept (for path args).
 * @param {string} file
 * @param {string} addedRaw
 * @returns {string}
 */
export function preparePathScanText(file, addedRaw) {
  let raw = String(addedRaw || "");
  if (/\.json$/i.test(normalizeRepoPath(file))) {
    raw = stripJsonProseFields(raw);
  }
  return stripComments(raw);
}

/** PowerShell switches that name a destination/path argument. */
const PS_PATH_SWITCH =
  /-(?:LiteralPath|FilePath|Path|Destination|LogPath|OutFile|OutputPath)\b/i;

/**
 * True when a write's path argument is caller-supplied (parameter / variable /
 * -LogPath style), not a string literal. Used as the lowest-tier dest-write
 * signal so appendFile / Add-Content to an injected path are not silent.
 *
 * @param {string} argText  arg window after the write callee
 * @returns {boolean}
 */
export function isCallerSuppliedPathArg(argText) {
  const s = String(argText || "").trim();
  if (!s) return false;

  // PowerShell named path switches.
  if (PS_PATH_SWITCH.test(s.slice(0, 160))) {
    // Explicit caller-path params always count.
    if (/-(?:LogPath|OutFile|OutputPath)\b/i.test(s.slice(0, 160))) return true;
    const named = s.slice(0, 160).match(
      /-(?:LiteralPath|FilePath|Path|Destination)\s+(\S+)/i,
    );
    if (named) {
      const val = named[1];
      if (val.startsWith("$")) return true;
      if (/^['"]/.test(val)) return false; // literal — protected-root check handles D:/Z:
      if (/^[A-Za-z_][\w.]*$/.test(val)) return true;
    }
  }

  // PowerShell positional: Add-Content $LogPath ...
  if (/^\$\w/.test(s)) return true;

  // JS/TS: first expression inside (...).
  if (s.startsWith("(")) {
    let i = 1;
    while (i < s.length && /\s/.test(s[i])) i += 1;
    const rest = s.slice(i);
    if (/^['"]/.test(rest)) return false;
    if (/^`/.test(rest)) {
      const end = rest.indexOf("`", 1);
      const tpl = end >= 0 ? rest.slice(0, end + 1) : rest.slice(0, 80);
      return /\$\{/.test(tpl);
    }
    // Identifier or member (logPath / opts.path / this.filePath).
    // path.join(...) / path.resolve(...) count as variable-root construction.
    const id = rest.match(
      /^((?:new\s+)?[A-Za-z_$][\w$]*(?:\s*\.\s*[A-Za-z_$][\w$]*)*)/,
    );
    if (!id) return false;
    const after = rest.slice(id[0].length).trimStart();
    if (after.startsWith("(")) {
      const callee = id[0].replace(/\s+/g, "");
      return /^(?:path\.(?:join|resolve)|os\.path\.join|join)$/i.test(callee);
    }
    return true;
  }

  return false;
}

/**
 * Python open(path, "w"|"a"|"x"|…) with a protected root or caller path.
 * @param {string} text
 * @returns {boolean}
 */
function detectPythonOpenWrite(text) {
  if (PATHLIB_WRITE.test(text)) return true;
  const re = new RegExp(PYTHON_OPEN_WRITE.source, "gi");
  let m;
  while ((m = re.exec(text)) !== null) {
    const args = text.slice(m.index, m.index + 220);
    if (PROTECTED_ROOT.test(args)) return true;
    // open(log_path, "w") / open(root + "/x", "a")
    const first = args.slice(args.indexOf("(") + 1).split(",")[0] || "";
    if (/^[\s]*['"]/.test(first)) continue; // literal without protected root
    if (/[A-Za-z_$]/.test(first)) return true;
  }
  return false;
}

/**
 * True when runtime code hits a protected destination root (main rule —
 * no write-callee required), a Bungie write API, a write/copy call with a
 * protected/caller/path.join arg, or Python open(..., "w").
 * @param {string} addedCode comments stripped, strings kept
 * @returns {boolean}
 */
export function detectDestWrite(addedCode) {
  const text = String(addedCode || "");
  // Destiny: Bungie inventory mutation APIs are dest-write regardless of path.
  if (BUNGIE_WRITE_API.test(text)) return true;
  // Main rule restored: any protected-root path in runtime code flags
  // dest-write (covers File(r'D:\x').openWrite(), Directory("D:/…"), raw
  // strings, robocopy/cp/rsync targets, etc.).
  if (DEST_PROTECTED_PATH.test(text)) return true;
  if (detectPythonOpenWrite(text)) return true;
  if (!WRITE_CALLEE.test(text)) return false;
  const re = new RegExp(WRITE_CALLEE.source, "g");
  let m;
  while ((m = re.exec(text)) !== null) {
    const from = m.index + m[0].length;
    const window = text.slice(from, from + 240);
    const open = window.indexOf("(");
    if (open < 0 || open > 40) {
      const psArgs = window.slice(0, 160);
      if (PROTECTED_ROOT.test(psArgs)) return true;
      if (isCallerSuppliedPathArg(psArgs)) return true;
      continue;
    }
    const args = window.slice(open, open + 200);
    if (PROTECTED_ROOT.test(args)) return true;
    if (PATH_JOIN_EXPR.test(args)) return true;
    if (isCallerSuppliedPathArg(args)) return true;
  }
  return false;
}

/**
 * Delete/remove APIs in runtime code → deletes (fs.rm, unlink, Remove-Item,
 * rimraf, shell rm -r/-f/--recursive on any target, find -delete).
 * @param {string} code comments stripped, strings kept
 * @returns {boolean}
 */
export function detectDeletes(code) {
  const text = String(code || "");
  if (DELETE_NODE.test(text)) return true;
  if (DELETE_DART.test(text)) return true;
  if (DELETE_RIMRAF.test(text)) return true;
  if (DELETE_PS.test(text)) return true;
  // Strip string literals so `console.log("rm -rf …")` cannot false-flag,
  // while `rm -rf "$target"` still matches (flags sit outside the quotes).
  const noStrings = stripStringLiterals(text);
  if (DELETE_SHELL_RM.test(noStrings)) return true;
  if (DELETE_FIND.test(noStrings)) return true;
  if (DELETE_FIND_EXEC_RM.test(noStrings)) return true;
  return false;
}

/**
 * Shipped static asset (.elyx / .svg / .css) — deleting or renaming one is
 * still a deletes signal (not static-only auto-merge).
 * @param {string} file
 * @returns {boolean}
 */
export function isShippedStaticPath(file) {
  return isStaticAssetPath(file);
}

/**
 * listen(...) / .bind(...) call expressions only — not the word "host".
 * @param {string} addedCode
 * @returns {boolean}
 */
export function detectNetworkBind(addedCode) {
  return NETWORK_BIND_CALL.test(String(addedCode || ""));
}

/**
 * @param {string} file
 * @param {string} symbolText comments+strings stripped
 * @param {string} [rawText] comments stripped, strings kept (quoted secret keys)
 * @returns {boolean}
 */
export function detectAuth(file, symbolText, rawText = "") {
  const norm = normalizeRepoPath(file);
  if (AUTH_PATH.test(norm)) return true;
  if (AUTH_SYMBOL.test(String(symbolText || ""))) return true;
  // Quoted / bracketed secret key names (json['refresh_token'], env['CLIENT_SECRET']).
  return AUTH_SYMBOL.test(String(rawText || ""));
}

/**
 * @param {string} file
 * @param {string} addedCode
 * @returns {boolean}
 */
export function detectMigrations(file, addedCode) {
  if (isMigrationPath(file)) return true;
  return DDL.test(String(addedCode || ""));
}

/**
 * @param {string} removedCode
 * @returns {boolean}
 */
export function detectGuardRemoved(removedCode) {
  return GUARD_REMOVED.test(String(removedCode || ""));
}

/**
 * @param {string} removedCode
 * @returns {boolean}
 */
export function detectDeletedExports(removedCode) {
  for (const line of String(removedCode || "").split("\n")) {
    if (EXPORT_REMOVED.test(line)) return true;
  }
  return false;
}

/**
 * @param {string} addedCode
 * @returns {{ method: string, path: string }[]}
 */
export function detectNewSurfaces(addedCode) {
  const text = String(addedCode || "");
  const out = [];
  const seen = new Set();
  ROUTE_SURFACE.lastIndex = 0;
  let m;
  while ((m = ROUTE_SURFACE.exec(text)) !== null) {
    const method = (m[1] || m[4] || "").toUpperCase();
    const routePath = m[2] || m[3] || "";
    if (!method || !routePath) continue;
    const key = `${method} ${routePath}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({ method, path: routePath });
  }
  return out;
}

/**
 * Every changed path is .elyx / .svg / .css. A deleted (or renamed-away) file
 * is never static — auto-merge must not wipe risk flags on deletions.
 * @param {string[]|Measure1File[]} pathsOrFiles
 * @returns {boolean}
 */
export function isStaticOnlyChange(pathsOrFiles) {
  const list = Array.isArray(pathsOrFiles) ? pathsOrFiles : [];
  if (list.length === 0) return false;
  for (const entry of list) {
    if (typeof entry === "string") {
      if (!isStaticAssetPath(entry)) return false;
      continue;
    }
    const status = String(entry?.status || "M");
    if (status.startsWith("D") || status.startsWith("R")) return false;
    if (!isStaticAssetPath(entry?.path || "")) return false;
  }
  return true;
}

/**
 * Size from flags only — never from LOC.
 * Small = no risk flags; Medium = any risk flag.
 * Large is reserved (never returned) until Daniel decides whether flags alone
 * need his live merge OK — see TODO at top of this module.
 * @param {Iterable<string>|string[]} flags
 * @returns {"Small"|"Medium"|"Large"}
 */
export function classifySizeFromFlags(flags) {
  const n =
    flags instanceof Set
      ? flags.size
      : Array.isArray(flags)
        ? flags.length
        : [...(flags || [])].length;
  if (n > 0) return "Medium";
  return "Small";
}

/**
 * @param {Measure1Input} input
 * @returns {Measure1Result}
 */
export function analyzeMeasure1(input) {
  const files = Array.isArray(input?.files) ? input.files : [];
  const flags = new Set();
  const deletedFiles = [];
  const newSurfaces = [];
  const seenSurface = new Set();

  for (const f of files) {
    const path = normalizeRepoPath(f.path);
    const oldPath = normalizeRepoPath(f.oldPath || "");
    const status = String(f.status || "M");

    if (isCiRunnerPath(path) || (oldPath && isCiRunnerPath(oldPath))) {
      flags.add("ci-runner");
    }
    if (isTestExemptionPath(path) || (oldPath && isTestExemptionPath(oldPath))) {
      flags.add("test-exemption");
    }

    if (status.startsWith("D") || status.startsWith("R")) {
      const removedPath = status.startsWith("R") ? oldPath || path : path;
      if (removedPath) deletedFiles.push(removedPath);
      // Runtime deletes, and shipped static (.elyx/.svg/.css) deletes/renames.
      if (
        removedPath &&
        (isRuntimeCodePath(removedPath) || isShippedStaticPath(removedPath))
      ) {
        flags.add("deletes");
      }
      if (
        status.startsWith("R") &&
        path &&
        (isRuntimeCodePath(path) || isShippedStaticPath(path))
      ) {
        flags.add("deletes");
      }
    }

    const patch = f.patch || "";
    const addedRaw = extractAddedLines(patch);
    const removedRaw = extractRemovedLines(patch);
    const runtimePath =
      (path && isRuntimeCodePath(path) && path) ||
      (oldPath && isRuntimeCodePath(oldPath) && oldPath) ||
      "";

    if (runtimePath) {
      const pathText = preparePathScanText(runtimePath, addedRaw);
      const removedPathText = preparePathScanText(runtimePath, removedRaw);
      const symbolText = prepareSymbolScanText(runtimePath, addedRaw);
      const removedForGuards = stripComments(removedRaw);
      // Full-file deletes already raise `deletes` via name-status. Do not also
      // scan removed bodies for dest-write/auth (Destiny #153: removing the
      // Node/web tree must not light auth-secrets/dest-write/network-bind from
      // deleted prose or historical write APIs). Modified files still scan
      // removed lines so deleting a write/guard in place still flags.
      const isFullDelete = status.startsWith("D");

      // Migrations: path or DDL tokens on added lines; also removed-line DDL on
      // modifications (removing schemaVersion/ALTER still flags — never weaken).
      if (
        detectMigrations(runtimePath, pathText) ||
        (!isFullDelete && detectMigrations(runtimePath, removedPathText))
      ) {
        flags.add("migrations");
      }
      if (
        detectDestWrite(pathText) ||
        (!isFullDelete && detectDestWrite(removedPathText))
      ) {
        flags.add("dest-write");
      }
      if (
        detectDeletes(pathText) ||
        (!isFullDelete && detectDeletes(removedPathText))
      ) {
        flags.add("deletes");
      }
      if (detectNetworkBind(pathText)) flags.add("network-bind");
      // pathText keeps string literals so quoted secret keys still flag;
      // symbolText catches bare identifiers. Markdown is never runtimePath.
      if (detectAuth(runtimePath, symbolText, pathText)) flags.add("auth");
      if (!isFullDelete && detectGuardRemoved(removedForGuards)) {
        flags.add("guard-removed");
      }
      if (!isFullDelete && detectDeletedExports(removedForGuards)) {
        flags.add("deletes");
      }

      for (const surface of detectNewSurfaces(pathText)) {
        const key = `${surface.method} ${surface.path}`;
        if (seenSurface.has(key)) continue;
        seenSurface.add(key);
        newSurfaces.push(surface);
      }
    } else if (
      (path && isMigrationPath(path) && !isExcludedNonRuntime(path)) ||
      (oldPath && isMigrationPath(oldPath) && !isExcludedNonRuntime(oldPath))
    ) {
      flags.add("migrations");
    }
  }

  if (input?.weakenedTests) flags.add("test-weakening");
  // Test-proof exemption in use (refactor-only / golden-change / hang-list),
  // or hang-list/exemption-rule paths edited — Skeptic GREEN stand-in.
  if (input?.testExemption) flags.add("test-exemption");

  // .elyx / .svg / .css only; deleted files never static (flag wipe blocked).
  const staticOnly = isStaticOnlyChange(files);
  if (staticOnly) flags.clear();

  const flagList = [...flags].sort();
  const size = classifySizeFromFlags(flagList);
  // Destiny label convention uses slash (risk/ci-runner), not colon.
  const labels = [`size/${size.toLowerCase()}`];
  /** @type {string[]} label-suffix form expected by Destiny FLAGS= output */
  const flagSuffixes = [];
  for (const f of flagList) {
    const suffix = FLAG_LABEL[f] || f;
    flagSuffixes.push(suffix);
    labels.push(`risk/${suffix}`);
  }
  if (staticOnly) labels.push("static-only");
  if (newSurfaces.length > 0) labels.push("new-surface");

  return {
    size,
    // Emit label suffixes (auth → auth-secrets) for Destiny FLAGS= compatibility.
    flags: flagSuffixes,
    /** @deprecated internal ids; prefer flags (suffix form) */
    flagIds: flagList,
    labels,
    staticOnly,
    newSurfaces,
    addedLoc: Number(input?.addedLoc) || 0,
    deletedLoc: Number(input?.deletedLoc) || 0,
    deletedFiles,
    measure: MEASURE_ID,
  };
}
