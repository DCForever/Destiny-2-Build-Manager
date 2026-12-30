/**
 * Fail-closed lock: every workflow job under .github/workflows must use the
 * Surface Book self-hosted label set (or an explicit allowlist exception).
 *
 * No YAML dependency — extracts job-level runs-on with a line scanner that
 * ignores step `runs:` and supports scalar / flow / block list forms.
 */
import { readFileSync, readdirSync, existsSync } from "node:fs";
import { join } from "node:path";

export const DEFAULT_ALLOWLIST_PATH = "scripts/ci/surfacebook-runs-on-allowlist.json";

/**
 * @param {string} raw
 * @returns {{ requiredRunsOnLabels: string[], jobExceptions: Record<string, string[]> }}
 */
export function loadAllowlist(raw) {
  const parsed = JSON.parse(raw);
  const required = parsed.requiredRunsOnLabels;
  if (!Array.isArray(required) || required.length === 0) {
    throw new Error("allowlist.requiredRunsOnLabels must be a non-empty array");
  }
  const jobExceptions =
    parsed.jobExceptions && typeof parsed.jobExceptions === "object"
      ? parsed.jobExceptions
      : {};
  return {
    requiredRunsOnLabels: required.map(String),
    jobExceptions: Object.fromEntries(
      Object.entries(jobExceptions).map(([k, v]) => [
        k,
        Array.isArray(v) ? v.map(String) : [],
      ]),
    ),
  };
}

/**
 * @param {string[]} a
 * @param {string[]} b
 */
export function sameLabelSet(a, b) {
  if (a.length !== b.length) return false;
  const sa = [...a].map((s) => s.trim()).sort();
  const sb = [...b].map((s) => s.trim()).sort();
  return sa.every((v, i) => v === sb[i]);
}

/**
 * Strip a trailing YAML comment that is not inside quotes.
 * @param {string} line
 */
function stripInlineComment(line) {
  let inSingle = false;
  let inDouble = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === "'" && !inDouble) inSingle = !inSingle;
    else if (ch === '"' && !inSingle) inDouble = !inDouble;
    else if (ch === "#" && !inSingle && !inDouble) {
      return line.slice(0, i).trimEnd();
    }
  }
  return line;
}

/**
 * @param {string} value
 */
function unquote(value) {
  const v = value.trim();
  if (
    (v.startsWith('"') && v.endsWith('"')) ||
    (v.startsWith("'") && v.endsWith("'"))
  ) {
    return v.slice(1, -1);
  }
  return v;
}

/**
 * @param {string} flow
 * @returns {string[]}
 */
export function parseFlowSequence(flow) {
  const inner = flow.trim();
  if (!inner.startsWith("[") || !inner.endsWith("]")) {
    throw new Error(`not a flow sequence: ${flow}`);
  }
  const body = inner.slice(1, -1).trim();
  if (!body) return [];
  return body
    .split(",")
    .map((part) => unquote(part.trim()))
    .filter(Boolean);
}

/**
 * @param {string} line
 * @returns {{ indent: number, content: string }|null}
 */
function parseLogicalLine(line) {
  const trimmed = stripInlineComment(line).trimEnd();
  if (!trimmed.trim()) return null;
  if (/^\s*#/.test(trimmed)) return null;
  const indent = trimmed.match(/^ */)[0].length;
  return { indent, content: trimmed.trim() };
}

/**
 * Extract job id → runs-on label list from a GitHub Actions workflow document.
 * @param {string} source
 * @param {string} [fileLabel]
 * @returns {{ jobId: string, runsOn: string[], line: number }[]}
 */
export function extractJobRunsOn(source, fileLabel = "<workflow>") {
  const lines = source.split(/\r?\n/);
  let jobsIndent = null;
  let inJobs = false;
  let jobIndent = null;
  /** @type {string|null} */
  let currentJob = null;
  /** @type {{ jobId: string, runsOn: string[], line: number }[]} */
  const results = [];
  /** @type {Map<string, number>} */
  const jobStartLines = new Map();

  /** @type {string[]|null} */
  let blockLabels = null;
  let blockJob = null;
  let blockLine = null;
  let blockItemIndent = null;

  const finishBlock = () => {
    if (blockJob && blockLabels) {
      results.push({ jobId: blockJob, runsOn: blockLabels, line: blockLine });
    }
    blockLabels = null;
    blockJob = null;
    blockLine = null;
    blockItemIndent = null;
  };

  for (let i = 0; i < lines.length; i++) {
    const lineNo = i + 1;
    const parsed = parseLogicalLine(lines[i]);
    if (!parsed) continue;
    const { indent, content } = parsed;

    if (!inJobs) {
      if (content === "jobs:" || content.startsWith("jobs:")) {
        inJobs = true;
        jobsIndent = indent;
      }
      continue;
    }

    // Left the jobs mapping for another top-level key.
    if (indent <= jobsIndent && !content.startsWith("-")) {
      finishBlock();
      break;
    }

    // Job id: exactly one indent step under `jobs:`.
    if (indent === jobsIndent + 2 && /^[A-Za-z0-9_-]+\s*:/.test(content)) {
      finishBlock();
      currentJob = content.match(/^([A-Za-z0-9_-]+)\s*:/)[1];
      jobIndent = indent;
      jobStartLines.set(currentJob, lineNo);
      continue;
    }

    if (!currentJob) continue;

    // Sibling job or shallower — close current (sibling handled above).
    if (indent <= jobIndent) {
      finishBlock();
      currentJob = null;
      jobIndent = null;
      i -= 1;
      continue;
    }

    if (blockLabels && blockItemIndent !== null) {
      if (indent >= blockItemIndent && content.startsWith("- ")) {
        blockLabels.push(unquote(content.slice(2).trim()));
        continue;
      }
      finishBlock();
      // Re-parse this line as a normal key.
      i -= 1;
      continue;
    }

    if (content.startsWith("runs-on:") || content.startsWith("runs-on :")) {
      const after = content.replace(/^runs-on\s*:\s*/, "");
      if (!after) {
        blockLabels = [];
        blockJob = currentJob;
        blockLine = lineNo;
        blockItemIndent = indent + 2;
        continue;
      }
      if (after.startsWith("[")) {
        results.push({
          jobId: currentJob,
          runsOn: parseFlowSequence(after),
          line: lineNo,
        });
        continue;
      }
      results.push({
        jobId: currentJob,
        runsOn: [unquote(after)],
        line: lineNo,
      });
    }
  }

  finishBlock();

  for (const [jobId, startLine] of jobStartLines) {
    if (!results.some((r) => r.jobId === jobId)) {
      throw new Error(
        `${fileLabel}:${startLine}: job '${jobId}' has no parseable runs-on (fail closed)`,
      );
    }
  }

  return results;
}

/**
 * @param {{
 *   workflowFile: string,
 *   jobs: { jobId: string, runsOn: string[], line: number }[],
 *   allowlist: { requiredRunsOnLabels: string[], jobExceptions: Record<string, string[]> },
 * }} input
 */
export function evaluateWorkflowJobs(input) {
  /** @type {{ workflowFile: string, jobId: string, runsOn: string[], line: number, message: string }[]} */
  const failures = [];
  const required = input.allowlist.requiredRunsOnLabels;

  for (const job of input.jobs) {
    const key = `${input.workflowFile}::${job.jobId}`;
    const allowed = input.allowlist.jobExceptions[key] || required;
    if (!sameLabelSet(job.runsOn, allowed)) {
      failures.push({
        workflowFile: input.workflowFile,
        jobId: job.jobId,
        runsOn: job.runsOn,
        line: job.line,
        message:
          `${input.workflowFile}:${job.line}: job '${job.jobId}' runs-on ` +
          `[${job.runsOn.join(", ")}] !== required [${allowed.join(", ")}]`,
      });
    }
  }
  return failures;
}

/**
 * @param {string} repoRoot
 * @param {{
 *   workflowsDir?: string,
 *   allowlistPath?: string,
 *   readFile?: typeof readFileSync,
 *   readdir?: typeof readdirSync,
 *   exists?: typeof existsSync,
 * }} [opts]
 */
export function checkSurfacebookRunsOn(repoRoot, opts = {}) {
  const workflowsDir = opts.workflowsDir || join(repoRoot, ".github/workflows");
  const allowlistPath =
    opts.allowlistPath || join(repoRoot, DEFAULT_ALLOWLIST_PATH);
  const readFile = opts.readFile || readFileSync;
  const readdir = opts.readdir || readdirSync;
  const exists = opts.exists || existsSync;

  const allowlist = loadAllowlist(readFile(allowlistPath, "utf8"));

  if (!exists(workflowsDir)) {
    return {
      ok: false,
      failures: [
        {
          workflowFile: ".github/workflows",
          jobId: "*",
          runsOn: [],
          line: 0,
          message: `missing workflows directory: ${workflowsDir}`,
        },
      ],
      checkedJobs: 0,
      workflowFiles: [],
    };
  }

  const names = readdir(workflowsDir)
    .filter((n) => /\.(yml|yaml)$/i.test(n))
    .sort();

  /** @type {ReturnType<typeof evaluateWorkflowJobs>} */
  const failures = [];
  let checkedJobs = 0;

  for (const name of names) {
    const abs = join(workflowsDir, name);
    const source = readFile(abs, "utf8");
    const jobs = extractJobRunsOn(source, name);
    checkedJobs += jobs.length;
    failures.push(
      ...evaluateWorkflowJobs({
        workflowFile: name,
        jobs,
        allowlist,
      }),
    );
  }

  return {
    ok: failures.length === 0,
    failures,
    checkedJobs,
    workflowFiles: names,
  };
}
