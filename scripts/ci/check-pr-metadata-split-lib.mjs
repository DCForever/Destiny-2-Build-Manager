/**
 * Guard: full CI must not re-run on PR label/description-only edits.
 * Self-tests: test/ci/check-pr-metadata-split.self-test.mjs
 */

/** pull_request types that must not appear on ci.yml (metadata-only). */
export const FORBIDDEN_CI_PR_TYPES = ["labeled", "unlabeled", "edited"];

/** pull_request types pr-metadata.yml must include. */
export const REQUIRED_METADATA_PR_TYPES = [
  "opened",
  "synchronize",
  "reopened",
  "ready_for_review",
  "edited",
  "labeled",
  "unlabeled",
];

/** Expressions that must not appear in ci.yml (read event path in Node instead). */
export const FORBIDDEN_CI_PR_EXPR =
  /github\.event\.pull_request\.(labels|title|body)\b/;

/**
 * Strip YAML comments (# …) outside quotes so prose in comments does not
 * trip expression / type checks.
 * @param {string} text
 */
export function stripYamlComments(text) {
  const out = [];
  for (const line of String(text || "").split("\n")) {
    let inSingle = false;
    let inDouble = false;
    let cut = line.length;
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (ch === "'" && !inDouble) inSingle = !inSingle;
      else if (ch === '"' && !inSingle) inDouble = !inDouble;
      else if (ch === "#" && !inSingle && !inDouble) {
        cut = i;
        break;
      }
    }
    out.push(line.slice(0, cut));
  }
  return out.join("\n");
}

/**
 * Extract `types: [a, b, …]` under the top-level `pull_request:` trigger.
 * Returns [] when types are omitted (GitHub default = all types — treat as fail).
 * @param {string} workflowYaml
 * @returns {string[]}
 */
export function extractPullRequestTypes(workflowYaml) {
  const text = stripYamlComments(workflowYaml);
  const onMatch = text.match(/(^|\n)on:\s*\n([\s\S]*?)(?=\npermissions:|\nconcurrency:|\njobs:|\n[a-zA-Z_][\w-]*:\s*(?:#.*)?\n|$)/);
  const onBlock = onMatch ? onMatch[2] : text;

  // Prefer an explicit pull_request: mapping with a nested types list.
  const prBlockMatch = onBlock.match(
    /(^|\n)([ \t]*)pull_request:\s*\n([\s\S]*?)(?=\n\2[^\s#]|\n[^\s]|$)/,
  );
  if (!prBlockMatch) return [];

  const prBlock = prBlockMatch[3];
  const typesLine = prBlock.match(
    /(^|\n)[ \t]*types:\s*\[([^\]]*)\]/,
  );
  if (!typesLine) return [];

  return typesLine[2]
    .split(",")
    .map((s) => s.trim().replace(/^['"]|['"]$/g, ""))
    .filter(Boolean);
}

/**
 * @param {string} workflowYaml
 * @returns {string[]} matching expression snippets
 */
export function findForbiddenCiPrExpressions(workflowYaml) {
  const text = stripYamlComments(workflowYaml);
  const hits = [];
  for (const line of text.split("\n")) {
    const m = line.match(FORBIDDEN_CI_PR_EXPR);
    if (m) hits.push(m[0]);
  }
  return [...new Set(hits)];
}

/**
 * @param {{
 *   ciYaml: string,
 *   metadataYaml: string,
 * }} input
 * @returns {{ ok: boolean, findings: string[] }}
 */
export function checkPrMetadataSplit(input) {
  const findings = [];
  const ciTypes = extractPullRequestTypes(input.ciYaml);
  if (ciTypes.length === 0) {
    findings.push(
      "ci.yml: pull_request types missing or unparseable (fail closed — omit defaults to all types)",
    );
  } else {
    for (const t of FORBIDDEN_CI_PR_TYPES) {
      if (ciTypes.includes(t)) {
        findings.push(
          `ci.yml: pull_request types must not include \`${t}\` (belongs in pr-metadata.yml)`,
        );
      }
    }
  }

  const exprHits = findForbiddenCiPrExpressions(input.ciYaml);
  for (const hit of exprHits) {
    findings.push(
      `ci.yml: must not reference \`${hit}\` (read $GITHUB_EVENT_PATH in Node, or run the check in pr-metadata.yml)`,
    );
  }

  const metaTypes = extractPullRequestTypes(input.metadataYaml);
  if (metaTypes.length === 0) {
    findings.push(
      "pr-metadata.yml: pull_request types missing or unparseable",
    );
  } else {
    for (const t of REQUIRED_METADATA_PR_TYPES) {
      if (!metaTypes.includes(t)) {
        findings.push(
          `pr-metadata.yml: pull_request types must include \`${t}\``,
        );
      }
    }
  }

  return { ok: findings.length === 0, findings, ciTypes, metaTypes };
}
