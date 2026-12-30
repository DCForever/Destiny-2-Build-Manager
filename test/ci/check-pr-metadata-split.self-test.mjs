#!/usr/bin/env node
/**
 * Fixtures for scripts/ci/check-pr-metadata-split*.mjs
 */
import {
  checkPrMetadataSplit,
  extractPullRequestTypes,
  findForbiddenCiPrExpressions,
  stripYamlComments,
} from "../../scripts/ci/check-pr-metadata-split-lib.mjs";
import { main as splitMain } from "../../scripts/ci/check-pr-metadata-split.mjs";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

const GOOD_META = `
name: PR metadata
on:
  pull_request:
    branches: [main, master]
    types: [opened, synchronize, reopened, ready_for_review, edited, labeled, unlabeled]
jobs:
  pr-metadata:
    runs-on: ubuntu-latest
    steps:
      - run: node scripts/ci/check-projecttracker-ticket.mjs
`;

const GOOD_CI = `
name: CI
on:
  push:
    branches: [main, master]
  pull_request:
    branches: [main, master]
    types: [opened, synchronize, reopened, ready_for_review]
jobs:
  size-risk:
    runs-on: ubuntu-latest
    steps:
      - run: node scripts/ci/check-monorepo-layout.mjs
        env:
          BASE_REF: origin/\${{ github.base_ref || 'main' }}
`;

ok("stripYamlComments keeps quoted hashes", () => {
  const s = stripYamlComments('x: "a # b"\n# gone\ny: 1 # trail\n');
  if (!s.includes('"a # b"')) throw new Error(s);
  if (s.includes("gone")) throw new Error(s);
  if (!/y:\s*1\s*$/m.test(s.split("\n")[2])) throw new Error(s);
});

ok("extractPullRequestTypes reads bracket list", () => {
  const types = extractPullRequestTypes(GOOD_CI);
  if (types.join(",") !== "opened,synchronize,reopened,ready_for_review") {
    throw new Error(JSON.stringify(types));
  }
});

ok("extractPullRequestTypes ignores comment mentioning labeled", () => {
  const yaml = `
on:
  pull_request:
    # labeled: risk/ci-runner must not live here
    types: [opened, synchronize]
jobs:
  x:
    runs-on: ubuntu-latest
`;
  const types = extractPullRequestTypes(yaml);
  if (types.includes("labeled")) throw new Error(JSON.stringify(types));
  if (types.join(",") !== "opened,synchronize") {
    throw new Error(JSON.stringify(types));
  }
});

ok("findForbiddenCiPrExpressions catches labels/title/body", () => {
  const yaml = `
jobs:
  x:
    steps:
      - run: echo hi
        env:
          PR_LABELS: \${{ join(github.event.pull_request.labels.*.name, ',') }}
          TITLE: \${{ github.event.pull_request.title }}
`;
  const hits = findForbiddenCiPrExpressions(yaml);
  if (!hits.includes("github.event.pull_request.labels")) {
    throw new Error(JSON.stringify(hits));
  }
  if (!hits.includes("github.event.pull_request.title")) {
    throw new Error(JSON.stringify(hits));
  }
});

ok("findForbiddenCiPrExpressions ignores comments", () => {
  const yaml = `
jobs:
  x:
    steps:
      # never interpolate github.event.pull_request.title/body into run:
      - run: node scripts/ci/check-projecttracker-ticket.mjs
`;
  const hits = findForbiddenCiPrExpressions(yaml);
  if (hits.length) throw new Error(JSON.stringify(hits));
});

ok("good split passes", () => {
  const r = checkPrMetadataSplit({ ciYaml: GOOD_CI, metadataYaml: GOOD_META });
  if (!r.ok) throw new Error(JSON.stringify(r.findings));
});

ok("ci with labeled fails", () => {
  const bad = GOOD_CI.replace(
    "types: [opened, synchronize, reopened, ready_for_review]",
    "types: [opened, synchronize, reopened, labeled, unlabeled, edited]",
  );
  const r = checkPrMetadataSplit({ ciYaml: bad, metadataYaml: GOOD_META });
  if (r.ok) throw new Error("expected fail");
  if (!r.findings.some((f) => f.includes("`labeled`"))) {
    throw new Error(JSON.stringify(r.findings));
  }
});

ok("ci with PR_LABELS expression fails", () => {
  const bad =
    GOOD_CI +
    `
      - run: node scripts/ci/measure-size-risk.mjs
        env:
          PR_LABELS: \${{ join(github.event.pull_request.labels.*.name, ',') }}
`;
  const r = checkPrMetadataSplit({ ciYaml: bad, metadataYaml: GOOD_META });
  if (r.ok) throw new Error("expected fail");
  if (!r.findings.some((f) => f.includes("labels"))) {
    throw new Error(JSON.stringify(r.findings));
  }
});

ok("metadata missing edited fails", () => {
  const bad = GOOD_META.replace(", edited, labeled, unlabeled", ", labeled, unlabeled");
  const r = checkPrMetadataSplit({ ciYaml: GOOD_CI, metadataYaml: bad });
  if (r.ok) throw new Error("expected fail");
  if (!r.findings.some((f) => f.includes("`edited`"))) {
    throw new Error(JSON.stringify(r.findings));
  }
});

ok("CLI main against repo workflows passes", () => {
  const r = splitMain({ throwOnFail: true });
  if (!r.ok) throw new Error(JSON.stringify(r.findings));
});

console.log("check-pr-metadata-split self-test: ok");
