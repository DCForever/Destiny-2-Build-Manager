#!/usr/bin/env node
/**
 * CI entry: ensure ci.yml does not listen to labeled/unlabeled/edited and
 * does not interpolate PR labels/title/body; pr-metadata.yml owns those.
 * Self-tests: test/ci/check-pr-metadata-split.self-test.mjs
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { checkPrMetadataSplit } from "./check-pr-metadata-split-lib.mjs";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

export function main(opts = {}) {
  const root = opts.repoRoot || REPO_ROOT;
  const read = opts.readFile || readFileSync;
  const ciPath = join(root, ".github/workflows/ci.yml");
  const metaPath = join(root, ".github/workflows/pr-metadata.yml");
  let ciYaml;
  let metadataYaml;
  try {
    ciYaml = read(ciPath, "utf8");
  } catch (err) {
    console.error(`::error::cannot read ${ciPath}: ${err.message || err}`);
    process.exit(1);
  }
  try {
    metadataYaml = read(metaPath, "utf8");
  } catch (err) {
    console.error(`::error::cannot read ${metaPath}: ${err.message || err}`);
    process.exit(1);
  }

  const result = checkPrMetadataSplit({ ciYaml, metadataYaml });
  if (!result.ok) {
    for (const f of result.findings) {
      console.error(`::error::${f}`);
    }
    console.error("pr-metadata-split: FAIL");
    if (opts.throwOnFail) {
      const e = new Error(result.findings.join("\n"));
      e.result = result;
      throw e;
    }
    process.exit(1);
  }
  console.log(
    `pr-metadata-split: ok (ci types=[${result.ciTypes.join(", ")}]; metadata types=[${result.metaTypes.join(", ")}])`,
  );
  return result;
}

const isMain =
  process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isMain) {
  main();
}
