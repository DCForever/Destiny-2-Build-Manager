#!/usr/bin/env node
/**
 * Measure 1 golden cases (DBD-79 / Destiny port).
 * Invoked from measure-size-risk.self-test.mjs (no .github edit).
 *
 * RED on pre-Measure-1 main: LOC→Large, HOST\s*= false-positive on btnGhost,
 * and removed/prose lines false-flagging auth/dest-write/network-bind.
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  measureSizeRisk,
  resolveSizeRiskBase,
  BASE_UNRESOLVED_REASON,
} from "../../scripts/ci/measure-size-risk-lib.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "../..");
const fix = (...parts) => join(root, "fixtures", "measure1", ...parts);

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("golden PR#146: btnGhost = frame must NOT set network-bind", () => {
  const patch = readFileSync(fix("pr146-btnGhost.patch"), "utf8");
  const r = measureSizeRisk({
    numstat: "20\t0\tdesign/components/buttons.elyx",
    nameStatus: "A\tdesign/components/buttons.elyx",
    prodPatch: patch,
    testPatch: "",
    allPaths: ["design/components/buttons.elyx"],
  });
  if (r.flags.includes("network-bind")) {
    throw new Error(
      `PR#146 btnGhost must not set network-bind: ${JSON.stringify(r.flags)}`,
    );
  }
});

ok("golden PR#153: removed/prose must NOT set auth-secrets/dest-write/network-bind; deletes+ci-runner must", () => {
  const patch = readFileSync(fix("pr153-false-positives.patch"), "utf8");
  const r = measureSizeRisk({
    numstat:
      "0\t6\tdocs/oauth-note.md\n0\t4\tweb/NextJS/src/lib/server.ts\n1\t0\t.github/workflows/ci.yml",
    nameStatus:
      "D\tdocs/oauth-note.md\nD\tweb/NextJS/src/lib/server.ts\nM\t.github/workflows/ci.yml",
    prodPatch: patch,
    testPatch: "",
    allPaths: [
      "docs/oauth-note.md",
      "web/NextJS/src/lib/server.ts",
      ".github/workflows/ci.yml",
    ],
  });
  for (const bad of ["auth-secrets", "dest-write", "network-bind"]) {
    if (r.flags.includes(bad)) {
      throw new Error(
        `PR#153 must not set ${bad} from removed/prose: ${JSON.stringify(r.flags)}`,
      );
    }
  }
  if (!r.flags.includes("deletes")) {
    throw new Error(`PR#153 must set deletes: ${JSON.stringify(r.flags)}`);
  }
  if (!r.flags.includes("ci-runner")) {
    throw new Error(`PR#153 must set ci-runner: ${JSON.stringify(r.flags)}`);
  }
});

ok("merge-base fail-closed: unresolvable preferred → not ok", () => {
  const resolved = resolveSizeRiskBase(
    (args) => {
      if (args[0] === "rev-parse") throw new Error("missing ref");
      throw new Error(`unexpected git ${args.join(" ")}`);
    },
    "origin/does-not-exist-measure1",
    "HEAD",
  );
  if (resolved.ok) throw new Error("expected fail-closed for missing preferred");
  if (resolved.reason !== BASE_UNRESOLVED_REASON) {
    throw new Error(`expected reason ${BASE_UNRESOLVED_REASON}, got ${resolved.reason}`);
  }
});

ok("merge-base fail-closed: merge-base == HEAD while HEAD ≠ preferred → not ok", () => {
  const headSha = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
  const preferredSha = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
  const resolved = resolveSizeRiskBase(
    (args) => {
      if (args[0] === "rev-parse" && args[2] === "origin/main") return preferredSha;
      if (args[0] === "rev-parse") return headSha;
      if (args[0] === "merge-base") return headSha;
      throw new Error(`unexpected git ${args.join(" ")}`);
    },
    "origin/main",
    "HEAD",
  );
  if (resolved.ok) {
    throw new Error("expected fail-closed when merge-base equals HEAD ≠ preferred");
  }
  if (resolved.reason !== BASE_UNRESOLVED_REASON) {
    throw new Error(`expected reason ${BASE_UNRESOLVED_REASON}, got ${resolved.reason}`);
  }
});

ok("Large is never assigned automatically (Measure 1 reserved)", () => {
  // High LOC alone must not yield Large — size from flags only.
  const r = measureSizeRisk({
    numstat: "4000\t0\tflutter/packages/app/lib/big.dart",
    nameStatus: "A\tflutter/packages/app/lib/big.dart",
    prodPatch: "void f() {}\n",
    testPatch: "",
    allPaths: ["flutter/packages/app/lib/big.dart"],
  });
  if (r.size === "Large") {
    throw new Error(
      `Large must stay reserved (not LOC-driven): ${JSON.stringify(r)}`,
    );
  }
  // No risk flags → Small.
  if (r.flags.length === 0 && r.size !== "Small") {
    throw new Error(`expected Small with no flags: ${JSON.stringify(r)}`);
  }
  // Any risk flag → Medium (not Large).
  const withFlag = measureSizeRisk({
    numstat: "1\t0\t.github/workflows/ci.yml",
    nameStatus: "M\t.github/workflows/ci.yml",
    prodPatch: "name: CI\n",
    testPatch: "",
    allPaths: [".github/workflows/ci.yml"],
  });
  if (withFlag.size === "Large") {
    throw new Error(`flags must not auto-assign Large: ${JSON.stringify(withFlag)}`);
  }
  if (!withFlag.flags.includes("ci-runner") || withFlag.size !== "Medium") {
    throw new Error(`expected Medium + ci-runner: ${JSON.stringify(withFlag)}`);
  }
});

console.log("measure1 golden self-test: ok");
