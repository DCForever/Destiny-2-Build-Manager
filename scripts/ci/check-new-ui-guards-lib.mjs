/**
 * Shared helpers for new-UI CI guards (boundary / golden lock / credential ban).
 * Invoked from measure-size-risk.mjs (no .github edit).
 *
 * Credential-ban exemptions (`scripts/ci/credential-ban-exemptions.json`):
 * Human-readable policy: `scripts/ci/README-ban-exemptions.md` (path chosen
 * so it does not match CREDENTIAL_BAN_RES `/credential/i` — do not rename
 * docs to include "credential").
 * - Shape: { pr, reason, files: [{ path, blob, pr }] }. reason must be
 *   non-empty after trim; duplicate paths fail closed.
 * - pull_request: exempt only when exact path + exact HEAD blob match, added
 *   and removed diff lines have no AUTH_SYMBOL hit, and every entry.pr (plus
 *   top-level pr when files non-empty) equals the current PR number from
 *   GITHUB_REF / event payload. Unreadable PR number ⇒ full ban.
 * - push / workflow_dispatch (post-merge on main): pr match is not required
 *   (there is no PR). Exact path + exact HEAD blob still required; stale
 *   blobs fail. Reason / duplicate / rename-from rules still apply.
 * - Unknown or unset GITHUB_EVENT_NAME ⇒ full ban (fail closed).
 * - Deleted and rename-from (old) banned paths are never exempt.
 * - The exemptions control file path itself is skipped from /credential/i
 *   (exact path only — not a prefix; docs must not rely on that skip).
 */
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  AUTH_SYMBOL,
  extractAddedLines,
  extractRemovedLines,
} from "./measure1.mjs";

/** Production files outside new_ui/ that new-ui PRs may change. */
export const NEW_UI_OUTSIDE_ALLOWLIST = [
  "flutter/apps/windows_host/lib/app.dart",
  "flutter/apps/windows_host/lib/settings/settings_page.dart",
  "flutter/apps/windows_host/lib/settings/new_ui_enabled_controller.dart",
  "flutter/apps/windows_host/lib/catalog/catalog_page.dart",
  "flutter/packages/storage/lib/src/storage_root.dart",
  "flutter/packages/storage/lib/destiny2_storage.dart",
  "flutter/packages/storage/lib/src/new_ui_enabled_setting.dart",
  "flutter/apps/windows_host/lib/builds_mock/builds_mock_build_id_links.dart",
  "flutter/apps/windows_host/lib/builds_mock/builds_mock_logic.dart",
  "flutter/apps/windows_host/lib/builds_mock/builds_mock_matrix.dart",
  "flutter/apps/windows_host/lib/builds_mock/builds_mock_models.dart",
  // Live optimize controller (still imported by New UI detail / armor pool).
  "flutter/apps/windows_host/lib/optimize/builds_optimize_controller.dart",
  "flutter/packages/domain/lib/src/warlock_matrix/parse_warlock_matrix.dart",
  "flutter/packages/domain/lib/src/warlock_matrix/warlock_matrix_build.dart",
  // DIM share URL unify (FEAT-20261224-014): domain allowlist/parser + callers
  // when new-UI detail switches to the shared module.
  "flutter/packages/domain/lib/destiny2_domain.dart",
  "flutter/packages/domain/lib/src/dim_loadouts/dim_share_url.dart",
  "flutter/packages/domain/lib/src/dim_loadouts/match_cached_dim_loadout.dart",
];

/** Prefix/glob allow for builds_mock entry files. */
export const NEW_UI_BUILDS_MOCK_ENTRY_RE =
  /^flutter\/apps\/windows_host\/lib\/builds_mock\/builds_mock_page[^/]*\.dart$/;

export const NEW_UI_LIB_PREFIX =
  "flutter/apps/windows_host/lib/new_ui/";

export const WINDOWS_HOST_LIB_PREFIX =
  "flutter/apps/windows_host/lib/";

/** Markers that must not reappear once New UI is the only product UI. */
export const NEW_UI_ONLY_BAN_MARKERS = [
  "settings_new_ui_toggle",
  "onNewUiEnabledChanged",
  "New UI (preview)",
  "newUiEnabled",
  "NewUiEnabledController",
  "NewUiEnabledSetting",
];

export const GOLDENS_PREFIX =
  "flutter/apps/windows_host/test/goldens/";

export const NEW_UI_GOLDENS_RE =
  /^flutter\/apps\/windows_host\/test\/goldens\/(?:new_ui\/|.*\/new_ui\/)/;

export const CREDENTIAL_BAN_RES = [
  /^flutter\/apps\/windows_host\/lib\/settings\/oauth_account_card\.dart$/,
  /^flutter\/apps\/windows_host\/lib\/auth\//,
  /^flutter\/packages\/bungie\//,
  /credential/i,
];

/** Blob-pinned exemptions for CREDENTIAL_BAN_RES (fail closed if missing). */
export const CREDENTIAL_BAN_EXEMPTIONS_REL =
  "scripts/ci/credential-ban-exemptions.json";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

export function defaultCredentialBanExemptionsPath() {
  return join(REPO_ROOT, CREDENTIAL_BAN_EXEMPTIONS_REL);
}

/**
 * Shell-single-quote a git path/arg so spaces are safe.
 * @param {string} value
 */
export function shellQuote(value) {
  return `'${String(value).replace(/'/g, `'\\''`)}'`;
}

/**
 * Classify CI event for credential-ban exemption policy.
 * @param {{ env?: NodeJS.ProcessEnv, eventKind?: string|null }} [opts]
 * @returns {"pull_request"|"push_like"|null} null = unknown → full ban
 */
export function resolveCredentialBanEventKind(opts = {}) {
  if (opts.eventKind !== undefined) {
    const k = opts.eventKind;
    if (k === "pull_request" || k === "push_like") return k;
    return null;
  }
  const env = opts.env || process.env;
  const name = String(env.GITHUB_EVENT_NAME || "").trim();
  if (!name) return null;
  if (name === "pull_request" || name === "pull_request_target") {
    return "pull_request";
  }
  if (name === "push" || name === "workflow_dispatch") return "push_like";
  return null;
}

/**
 * Read the current PR number from CI env only (no labels/status/comments).
 * Sources: GITHUB_REF refs/pull/N/…, then pull_request.number in GITHUB_EVENT_PATH.
 * @param {{ env?: NodeJS.ProcessEnv, readFile?: typeof readFileSync }} [opts]
 * @returns {number|null}
 */
export function resolveCurrentPrNumber(opts = {}) {
  const env = opts.env || process.env;
  const readFile = opts.readFile || readFileSync;
  const ref = String(env.GITHUB_REF || "");
  const fromRef = ref.match(/^refs\/pull\/(\d+)(?:\/|$)/);
  if (fromRef) {
    const n = Number(fromRef[1]);
    if (Number.isFinite(n) && n > 0) return n;
  }
  if (env.GITHUB_EVENT_PATH) {
    try {
      const event = JSON.parse(readFile(env.GITHUB_EVENT_PATH, "utf8"));
      const n = event?.pull_request?.number;
      if (typeof n === "number" && Number.isFinite(n) && n > 0) return n;
    } catch {
      // fall through
    }
  }
  return null;
}

/**
 * Exact path equality for exemption matching (case-sensitive; not prefix).
 * @param {string} entryPath
 * @param {string} changedPath
 */
export function exemptionPathsMatch(entryPath, changedPath) {
  return entryPath === changedPath;
}

/**
 * Exact blob equality (not prefix).
 * @param {string} entryBlob
 * @param {string} headBlob
 */
export function exemptionBlobsMatch(entryBlob, headBlob) {
  return String(entryBlob) === String(headBlob);
}

/**
 * Only the exact exemptions control path is skipped from the ban.
 * @param {string} path
 */
export function isCredentialBanExemptionsControlPath(path) {
  return normalizePath(path) === CREDENTIAL_BAN_EXEMPTIONS_REL;
}

/**
 * Validate exemption file shape:
 * { pr: number, reason: non-empty string, files: [{path, blob, pr}] }.
 * Duplicate paths are invalid. reason must be non-empty after trim.
 * @param {unknown} data
 * @returns {boolean}
 */
export function isValidCredentialBanExemptions(data) {
  if (!data || typeof data !== "object") return false;
  if (typeof data.pr !== "number" || !Number.isFinite(data.pr)) return false;
  if (typeof data.reason !== "string" || data.reason.trim() === "") return false;
  if (!Array.isArray(data.files)) return false;
  const seen = new Set();
  for (const f of data.files) {
    if (!f || typeof f !== "object") return false;
    if (typeof f.path !== "string" || !f.path) return false;
    if (typeof f.blob !== "string" || !f.blob) return false;
    if (typeof f.pr !== "number" || !Number.isFinite(f.pr)) return false;
    if (seen.has(f.path)) return false;
    seen.add(f.path);
  }
  return true;
}

/**
 * Load exemptions; missing/unreadable/malformed/wrong-pr/unknown-event →
 * { ok: false } (full ban).
 *
 * pull_request: when files non-empty, every entry.pr and top-level pr must
 * equal currentPr; unread PR number ⇒ full ban.
 * push / workflow_dispatch: pr match not required (blob pin is enough).
 * Unknown event kind ⇒ full ban.
 *
 * @param {{
 *   readFile?: typeof readFileSync,
 *   exemptionPath?: string,
 *   exemptions?: object | null,
 *   env?: NodeJS.ProcessEnv,
 *   currentPrNumber?: number | null,
 *   eventKind?: string | null,
 * }} [opts]
 */
export function loadCredentialBanExemptions(opts = {}) {
  const eventKind = resolveCredentialBanEventKind(opts);
  if (eventKind == null) {
    return { ok: false, files: [], eventKind: null };
  }

  const currentPr =
    opts.currentPrNumber !== undefined
      ? opts.currentPrNumber
      : resolveCurrentPrNumber(opts);

  const finalize = (data) => {
    if (!isValidCredentialBanExemptions(data)) {
      return { ok: false, files: [], eventKind };
    }
    if (eventKind === "pull_request") {
      if (currentPr == null || !Number.isFinite(currentPr) || currentPr <= 0) {
        return { ok: false, files: [], eventKind };
      }
      if (data.files.length > 0) {
        if (data.pr !== currentPr) return { ok: false, files: [], eventKind };
        for (const f of data.files) {
          if (f.pr !== currentPr) return { ok: false, files: [], eventKind };
        }
      }
    }
    // push_like: skip pr equality; path+blob checked later.
    return {
      ok: true,
      pr: data.pr,
      reason: data.reason,
      files: data.files,
      currentPr: currentPr ?? null,
      eventKind,
    };
  };

  if (opts.exemptions !== undefined) {
    const data = opts.exemptions;
    if (data === null) return { ok: false, files: [], eventKind };
    if (data && data.ok === false) return { ok: false, files: [], eventKind };
    return finalize(data);
  }
  const readFile = opts.readFile || readFileSync;
  const path = opts.exemptionPath || defaultCredentialBanExemptionsPath();
  try {
    const raw = readFile(path, "utf8");
    return finalize(JSON.parse(raw));
  } catch {
    return { ok: false, files: [], eventKind };
  }
}

/**
 * Added + removed unified-diff line bodies (no +++ / --- headers).
 * @param {string} patch
 */
export function extractCredentialBanDiffText(patch) {
  const added = extractAddedLines(patch);
  const removed = extractRemovedLines(patch);
  return [added, removed].filter(Boolean).join("\n");
}

/**
 * True when added/removed diff text matches Measure 1 AUTH_SYMBOL.
 * @param {string} diffText
 */
export function diffHasCredentialPattern(diffText) {
  return AUTH_SYMBOL.test(String(diffText || ""));
}

export function normalizePath(p) {
  return (p || "").replace(/\\/g, "/");
}

export function isAllowedOutsideNewUi(path) {
  const n = normalizePath(path);
  if (NEW_UI_OUTSIDE_ALLOWLIST.includes(n)) return true;
  if (NEW_UI_BUILDS_MOCK_ENTRY_RE.test(n)) return true;
  return false;
}

export function isFlutterProductionPath(path) {
  const n = normalizePath(path);
  if (!n.startsWith("flutter/")) return false;
  if (n.includes("/test/") || n.endsWith("_test.dart")) return false;
  if (!n.endsWith(".dart")) return false;
  if (!n.includes("/lib/")) return false;
  return true;
}

/**
 * Resolve PR labels from env, GitHub event payload, optional gh, or
 * commit-subject marker `[new-ui]` (boundary bootstrap only).
 * `golden-change` is trusted only from real PR labels / PR_LABELS / event /
 * gh — never from a commit subject.
 * @param {{ env?: NodeJS.ProcessEnv, readFile?: typeof readFileSync, sh?: (cmd: string) => string }} [opts]
 */
export function resolvePrLabels(opts = {}) {
  const env = opts.env || process.env;
  const readFile = opts.readFile || readFileSync;
  const labels = new Set();
  if (env.PR_LABELS) {
    for (const s of env.PR_LABELS.split(",")) {
      const t = s.trim();
      if (t) labels.add(t);
    }
  }
  if (env.GITHUB_EVENT_PATH) {
    try {
      const event = JSON.parse(readFile(env.GITHUB_EVENT_PATH, "utf8"));
      const fromEvent =
        event.pull_request?.labels || event.issue?.labels || [];
      for (const l of fromEvent) {
        if (l?.name) labels.add(l.name);
      }
    } catch {
      // fall through
    }
  }
  try {
    const raw = opts.sh
      ? opts.sh(`gh pr view --json labels -q '.labels[].name'`)
      : execFileSync(
          "gh",
          ["pr", "view", "--json", "labels", "-q", ".labels[].name"],
          {
            encoding: "utf8",
            maxBuffer: 64 * 1024 * 1024,
            stdio: ["ignore", "pipe", "ignore"],
          },
        ).trim();
    for (const line of raw.split("\n")) {
      const t = line.trim();
      if (t) labels.add(t);
    }
  } catch {
    // gh unavailable
  }
  // `[new-ui]` subject marker bootstraps boundary only — never golden-change.
  try {
    const log = opts.sh
      ? opts.sh("git log --format=%s origin/main..HEAD")
      : execFileSync("git", ["log", "--format=%s", "origin/main..HEAD"], {
          encoding: "utf8",
          maxBuffer: 64 * 1024 * 1024,
          stdio: ["ignore", "pipe", "ignore"],
        }).trim();
    if (/\[new-ui\]/i.test(log)) labels.add("new-ui");
  } catch {
    // offline / shallow
  }
  return [...labels];
}

export function hasLabel(labels, name) {
  return (labels || []).some((l) => l.toLowerCase() === name.toLowerCase());
}

/**
 * @param {string} nameStatus git diff --name-status output
 * @returns {{ status: string, path: string, renameSide?: "from"|"to" }[]}
 */
export function parseNameStatus(nameStatus) {
  const out = [];
  for (const line of (nameStatus || "").split("\n")) {
    if (!line.trim()) continue;
    const parts = line.split("\t");
    const status = parts[0] || "";
    // Renames: R100\told\tnew — check both paths; old is never exempt.
    if (status.startsWith("R") && parts.length >= 3) {
      out.push({
        status,
        path: normalizePath(parts[1]),
        renameSide: "from",
      });
      out.push({
        status,
        path: normalizePath(parts[2]),
        renameSide: "to",
      });
      continue;
    }
    const path = parts[parts.length - 1];
    if (path) out.push({ status, path: normalizePath(path) });
  }
  return out;
}

export function resolveChangedPaths({
  preferredBase = process.env.BASE_REF || "origin/main",
  sh,
  git,
} = {}) {
  const runGit = (args) => {
    if (git) return git(args);
    if (sh) return sh(`git ${args.join(" ")}`);
    return execFileSync("git", args, {
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  };
  let base;
  try {
    base = runGit(["merge-base", "HEAD", preferredBase]);
  } catch {
    base = preferredBase;
  }
  const nameStatus = runGit(["diff", "--name-status", `${base}...HEAD`]);
  const entries = parseNameStatus(nameStatus);
  return {
    base,
    entries,
    paths: [...new Set(entries.map((e) => e.path))],
  };
}

/** Boundary allowlist is new-ui-scoped; golden lock + credential ban always run. */
export function shouldEnforceBoundary(labels, paths) {
  if (hasLabel(labels, "new-ui")) return true;
  return (paths || []).some((p) => normalizePath(p).startsWith(NEW_UI_LIB_PREFIX));
}

/** @deprecated use shouldEnforceBoundary — golden/credential always run. */
export function shouldEnforceNewUiGuards(labels, paths) {
  return shouldEnforceBoundary(labels, paths);
}

export function findBoundaryViolations(paths) {
  const violations = [];
  for (const path of paths) {
    const n = normalizePath(path);
    if (!isFlutterProductionPath(n)) continue;
    if (n.startsWith(NEW_UI_LIB_PREFIX)) continue;
    if (isAllowedOutsideNewUi(n)) continue;
    violations.push(n);
  }
  return violations;
}

/**
 * Fail when production windows_host lib still ships the New UI preview toggle
 * (or related Settings wiring). Scans the live tree so regressions fail even
 * when those files are not in the PR diff.
 *
 * @param {{
 *   rootDir?: string,
 *   readFile?: typeof readFileSync,
 *   listFiles?: () => string[],
 * }} [opts]
 * @returns {{ path: string, marker: string }[]}
 */
export function findNewUiOnlyViolations(opts = {}) {
  const rootDir = opts.rootDir || REPO_ROOT;
  const readFile = opts.readFile || readFileSync;
  const listFiles =
    opts.listFiles ||
    (() => {
      const out = execFileSync(
        "git",
        ["-C", rootDir, "ls-files", WINDOWS_HOST_LIB_PREFIX],
        { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
      );
      return out
        .split("\n")
        .map((p) => normalizePath(p.trim()))
        .filter((p) => p.endsWith(".dart") && p.startsWith(WINDOWS_HOST_LIB_PREFIX));
    });

  const violations = [];
  for (const rel of listFiles()) {
    const n = normalizePath(rel);
    if (!n.endsWith(".dart")) continue;
    if (!n.startsWith(WINDOWS_HOST_LIB_PREFIX)) continue;
    // New UI is the only product UI: ban the Settings toggle and the old
    // newUiEnabled gate wherever production windows_host lib still ships them.
    let text;
    try {
      text = readFile(join(rootDir, n), "utf8");
    } catch {
      violations.push({ path: n, marker: "unreadable" });
      continue;
    }
    for (const marker of NEW_UI_ONLY_BAN_MARKERS) {
      if (text.includes(marker)) {
        violations.push({ path: n, marker });
      }
    }
  }
  return violations;
}

export function findGoldenLockViolations(entries, labels) {
  if (hasLabel(labels, "golden-change")) return [];
  const violations = [];
  for (const { status, path } of entries) {
    const n = normalizePath(path);
    if (!n.startsWith(GOLDENS_PREFIX) || !n.endsWith(".png")) continue;
    if (NEW_UI_GOLDENS_RE.test(n) && status.startsWith("A")) continue;
    // Modified or deleted existing goldens need golden-change.
    if (status.startsWith("M") || status.startsWith("D") || status.startsWith("R")) {
      violations.push(`${status}\t${n}`);
    }
  }
  return violations;
}

/**
 * Credential path ban with optional blob-pinned exemptions.
 * A banned path passes only when (1) exemptions file is valid, (2) an entry
 * has the exact path whose blob equals `git rev-parse HEAD:<path>`, and
 * (3) added+removed diff lines contain no AUTH_SYMBOL credential pattern.
 * Deleted banned paths and rename-from (old) paths are never exempt.
 * Missing/malformed/wrong-pr exemptions ⇒ full ban.
 *
 * @param {string[]} paths
 * @param {{
 *   entries?: { status: string, path: string, renameSide?: "from"|"to" }[],
 *   base?: string,
 *   sh?: (cmd: string) => string,
 *   readFile?: typeof readFileSync,
 *   exemptionPath?: string,
 *   exemptions?: object | null,
 *   env?: NodeJS.ProcessEnv,
 *   currentPrNumber?: number | null,
 *   diffByPath?: Record<string, string>,
 *   blobByPath?: Record<string, string>,
 * }} [opts]
 */
export function findCredentialBanViolations(paths, opts = {}) {
  const runGit = (args) => {
    if (opts.git) return opts.git(args);
    if (opts.sh) return opts.sh(`git ${args.join(" ")}`);
    return execFileSync("git", args, {
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    }).trim();
  };
  const entries = opts.entries || [];
  /** @type {Map<string, { status: string, renameSide?: string }>} */
  const metaByPath = new Map();
  for (const e of entries) {
    const n = normalizePath(e.path);
    const status = String(e.status || "");
    const prev = metaByPath.get(n);
    // Prefer delete / rename-from over a later modify for the same path.
    if (
      !prev ||
      status.startsWith("D") ||
      e.renameSide === "from"
    ) {
      metaByPath.set(n, { status, renameSide: e.renameSide });
    }
  }

  const exemptions = loadCredentialBanExemptions(opts);
  const violations = [];

  for (const path of paths || []) {
    const n = normalizePath(path);
    // The exemptions control file itself matches /credential/i by name;
    // it is the gate, not a credential surface — never ban that exact path.
    if (isCredentialBanExemptionsControlPath(n)) continue;
    if (!CREDENTIAL_BAN_RES.some((re) => re.test(n))) continue;

    const meta = metaByPath.get(n) || { status: "" };
    // Deleted banned paths and rename-from (old) paths are never exempt.
    if (meta.status.startsWith("D") || meta.renameSide === "from") {
      violations.push(n);
      continue;
    }

    // Fail closed: missing / unreadable / malformed / wrong pr ⇒ full ban.
    if (!exemptions.ok) {
      violations.push(n);
      continue;
    }

    const entry = (exemptions.files || []).find((f) =>
      exemptionPathsMatch(f.path, n),
    );
    if (!entry) {
      violations.push(n);
      continue;
    }

    let headBlob = opts.blobByPath?.[n];
    if (headBlob === undefined) {
      try {
        headBlob = runGit(["rev-parse", `HEAD:${n}`]);
      } catch {
        violations.push(n);
        continue;
      }
    }
    if (!exemptionBlobsMatch(entry.blob, String(headBlob || "").trim())) {
      violations.push(n);
      continue;
    }

    let diffText = opts.diffByPath?.[n];
    if (diffText === undefined) {
      const base = opts.base;
      // Missing base must fail closed (never skip the AUTH_SYMBOL diff scan).
      if (!base) {
        violations.push(n);
        continue;
      }
      try {
        const patch = runGit(["diff", `${base}...HEAD`, "--", n]);
        diffText = extractCredentialBanDiffText(patch);
      } catch {
        violations.push(n);
        continue;
      }
    }

    if (diffHasCredentialPattern(diffText)) {
      violations.push(n);
      continue;
    }
  }

  return violations;
}
