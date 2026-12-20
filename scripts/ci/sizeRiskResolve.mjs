/**
 * Base-ref resolution for size/risk CI.
 *
 * Always measure against merge-base(preferred, HEAD) — never github.event.before
 * (prior branch tip) or an event-only PR base SHA without merge-base.
 * Fail closed: unresolvable base, or merge-base == HEAD while HEAD differs from
 * preferred, yields not-Small (Large, reason "base unresolved").
 */

export const BASE_UNRESOLVED_REASON = "base unresolved";

/**
 * @param {(args: string[]) => string} git  runs git in the target repo; throws on failure
 * @param {string} preferred  e.g. origin/main
 * @param {string} [head="HEAD"]
 * @returns {{
 *   ok: true,
 *   base: string,
 *   preferred: string,
 *   preferredSha: string,
 *   headSha: string,
 * } | {
 *   ok: false,
 *   reason: typeof BASE_UNRESOLVED_REASON,
 *   size: "Large",
 *   preferred: string,
 *   preferredSha: string | null,
 *   headSha: string | null,
 *   base: null,
 * }}
 */
export function resolveSizeRiskBase(git, preferred, head = "HEAD") {
  const pref = String(preferred || "").trim() || "origin/main";
  const headRef = String(head || "HEAD").trim() || "HEAD";

  let preferredSha = null;
  let headSha = null;
  try {
    preferredSha = git(["rev-parse", "--verify", pref]).trim();
    headSha = git(["rev-parse", "--verify", headRef]).trim();
  } catch {
    return unresolved(pref, preferredSha, headSha);
  }

  let mergeBase = null;
  try {
    mergeBase = git(["merge-base", pref, headRef]).trim();
  } catch {
    return unresolved(pref, preferredSha, headSha);
  }

  if (!mergeBase) {
    return unresolved(pref, preferredSha, headSha);
  }

  // merge-base == HEAD while HEAD is not preferred → empty forward diff if we
  // measured anyway; refuse silent Small (matches Destiny refuse-if-equals-HEAD).
  if (mergeBase === headSha && headSha !== preferredSha) {
    return unresolved(pref, preferredSha, headSha);
  }

  return {
    ok: true,
    base: mergeBase,
    preferred: pref,
    preferredSha,
    headSha,
  };
}

/**
 * Legacy event-based base (pre-fix). Used only in regression tests to show
 * push vs pull_request disagreed on stacked commits.
 *
 * @param {{
 *   eventName: string,
 *   prBaseSha?: string | null,
 *   beforeSha?: string | null,
 *   originMain?: string | null,
 * }} input
 * @returns {string | null}
 */
export function legacyEventBaseRef(input) {
  const eventName = String(input.eventName || "");
  const prBaseSha = String(input.prBaseSha || "").trim();
  const beforeSha = String(input.beforeSha || "").trim();
  const originMain = String(input.originMain || "").trim();
  const zero = "0000000000000000000000000000000000000000";

  if (eventName === "pull_request") {
    return prBaseSha || null;
  }
  if (beforeSha && beforeSha !== zero) {
    return beforeSha;
  }
  if (originMain) return originMain;
  return null;
}

/**
 * Fixed event base: always preferred tip (origin/main); caller still runs
 * resolveSizeRiskBase / merge-base. Same for push and pull_request.
 *
 * @param {{ preferred?: string }} [input]
 * @returns {string}
 */
export function eventPreferredBaseRef(input = {}) {
  return String(input.preferred || "").trim() || "origin/main";
}

function unresolved(preferred, preferredSha, headSha) {
  return {
    ok: false,
    reason: BASE_UNRESOLVED_REASON,
    size: "Large",
    preferred,
    preferredSha,
    headSha,
    base: null,
  };
}
