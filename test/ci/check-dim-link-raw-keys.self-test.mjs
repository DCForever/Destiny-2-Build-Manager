#!/usr/bin/env node
/** Fail-closed fixtures for scripts/ci/check-dim-link-raw-keys.mjs */
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  checkAllowlistOnlyShrinks,
  checkNonDimOnlyShrinks,
  findingsOutsideAllowlist,
  findNamedCallableBodyRange,
  findRawKeyReadsInText,
  isAllowedDecoderPath,
  isScannedDartPath,
  nonDimDimTypeViolations,
  parseAllowlist,
  parseNonDimSources,
  scanDimLinkRawKeys,
} from "../../scripts/ci/check-dim-link-raw-keys.mjs";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

ok("fires on planted raw items key read", () => {
  const f = findRawKeyReadsInText("final items = map['items'];", "x.dart");
  if (!f.some((x) => x.key === "items")) throw new Error(JSON.stringify(f));
});

ok("fires on itemType / bucketHash / socketOverrides / parameters", () => {
  const src = `
    final t = row["itemType"];
    final b = row['bucketHash'];
    final s = row['socketOverrides'];
    final p = row['parameters'];
    final e = row['equipped'];
  `;
  const f = findRawKeyReadsInText(src);
  const keys = new Set(f.map((x) => x.key));
  for (const k of [
    "itemType",
    "bucketHash",
    "socketOverrides",
    "parameters",
    "equipped",
  ]) {
    if (!keys.has(k)) throw new Error(`missing ${k}: ${JSON.stringify(f)}`);
  }
});

ok("assignments are not reads", () => {
  const f = findRawKeyReadsInText("map['items'] = []; map['mods'] = mods;");
  if (f.length) throw new Error(`assignment flagged: ${JSON.stringify(f)}`);
});

ok("comparisons m['items']==null are reads (not assignment)", () => {
  const f = findRawKeyReadsInText(
    "if (m['items']==null) return; if (m['mods'] != null) {}",
  );
  const keys = new Set(f.map((x) => x.key));
  if (!keys.has("items") || !keys.has("mods")) {
    throw new Error(`==null must count as read: ${JSON.stringify(f)}`);
  }
});

ok("multi-line subscript is detected", () => {
  const f = findRawKeyReadsInText("final x = m[\n'items'\n];");
  if (!f.some((x) => x.key === "items")) {
    throw new Error(`multi-line miss: ${JSON.stringify(f)}`);
  }
});

ok("remove / containsKey / putIfAbsent with banned keys fire", () => {
  const f = findRawKeyReadsInText(`
    m.remove('items');
    m.containsKey("bucketHash");
    m.putIfAbsent('equipped', () => []);
  `);
  const keys = new Set(f.map((x) => x.key));
  for (const k of ["items", "bucketHash", "equipped"]) {
    if (!keys.has(k)) throw new Error(`method miss ${k}: ${JSON.stringify(f)}`);
  }
  if (!f.every((x) => x.kind === "method")) {
    throw new Error(`expected method kind: ${JSON.stringify(f)}`);
  }
});

ok("comments do not trip the scan", () => {
  const f = findRawKeyReadsInText(
    "// map['items'] is parsed in the decoder\n/* row['subclass'] */\n",
  );
  if (f.length) throw new Error(JSON.stringify(f));
});

ok("decoder path is allowed; random lib path is scanned", () => {
  if (
    !isAllowedDecoderPath(
      "flutter/packages/domain/lib/src/dim_loadouts/parse_cached_dim_loadouts.dart",
    )
  ) {
    throw new Error("decoder must be allowed");
  }
  if (
    !isScannedDartPath(
      "flutter/apps/windows_host/lib/fill_in/fill_in_dialog.dart",
    )
  ) {
    throw new Error("host lib must be scanned");
  }
  if (isScannedDartPath("flutter/packages/domain/test/foo_test.dart")) {
    throw new Error("tests skipped");
  }
});

ok("planted violation in temp tree fails outside allowlist", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-raw-"));
  const lib = join(root, "flutter/apps/windows_host/lib/evil");
  mkdirSync(lib, { recursive: true });
  writeFileSync(
    join(lib, "evil_dim.dart"),
    "dynamic read(Map m) => m['items'];\n",
  );
  const dec = join(
    root,
    "flutter/packages/domain/lib/src/dim_loadouts",
  );
  mkdirSync(dec, { recursive: true });
  writeFileSync(
    join(dec, "parse_cached_dim_loadouts.dart"),
    "final x = map['items'];\n",
  );
  const { findings, scanned } = scanDimLinkRawKeys(root);
  if (scanned < 2) throw new Error(`expected ≥2 scanned, got ${scanned}`);
  const unexpected = findingsOutsideAllowlist(findings, [], []);
  if (!unexpected.some((f) => f.path.includes("evil_dim.dart"))) {
    throw new Error(`planted miss: ${JSON.stringify(findings)}`);
  }
  if (findings.some((f) => f.path.includes("parse_cached_dim_loadouts"))) {
    throw new Error("decoder module must stay quiet");
  }
});

ok("allowlist covers planted path; nonDim excludes findings", () => {
  const src = "dynamic read(Map m) {\n  return m['items'];\n}\n";
  const findings = findRawKeyReadsInText(
    src,
    "flutter/apps/windows_host/lib/evil/evil_dim.dart",
  );
  findings.push({
    path: "flutter/packages/bungie/lib/src/profile/inventory_parse.dart",
    key: "items",
    line: 2,
    index: 0,
    excerpt: "d['items']",
    kind: "subscript",
  });
  const allow = parseAllowlist([
    {
      consumer: "evil planted",
      path: "flutter/apps/windows_host/lib/evil/evil_dim.dart",
      keys: ["items"],
      symbol: "read",
      fixPr: "issue-pending",
    },
  ]);
  const nonDim = parseNonDimSources([
    {
      path: "flutter/packages/bungie/lib/src/profile/inventory_parse.dart",
      reason: "bungie profile",
    },
  ]);
  const fileTexts = new Map([
    ["flutter/apps/windows_host/lib/evil/evil_dim.dart", src],
  ]);
  if (findingsOutsideAllowlist(findings, allow, nonDim, fileTexts).length) {
    throw new Error("allowlist+nonDim should cover");
  }
});

ok("symbol pin: banned-key read outside pinned function fails", () => {
  const src = `
void other(Map m) {
  final sneak = m['subclass'];
}
MockBuild decodeMockBuildSnapshot(Map map) {
  return MockBuild(subclass: map['subclass'] as String? ?? '');
}
`;
  const findings = findRawKeyReadsInText(
    src,
    "flutter/apps/windows_host/lib/fill_in/bulk_fill_in_engine.dart",
  );
  const allow = parseAllowlist([
    {
      consumer: "bulk",
      path: "flutter/apps/windows_host/lib/fill_in/bulk_fill_in_engine.dart",
      keys: ["subclass"],
      symbol: "decodeMockBuildSnapshot",
      fixPr: "https://example.test/1",
    },
  ]);
  const fileTexts = new Map([
    [
      "flutter/apps/windows_host/lib/fill_in/bulk_fill_in_engine.dart",
      src,
    ],
  ]);
  const unexpected = findingsOutsideAllowlist(findings, allow, [], fileTexts);
  if (!unexpected.some((f) => f.excerpt.includes("sneak"))) {
    throw new Error(
      `expected outside-symbol fail: ${JSON.stringify(unexpected)}`,
    );
  }
  if (unexpected.some((f) => f.excerpt.includes("MockBuild"))) {
    throw new Error("pinned body read should stay allowlisted");
  }
  const range = findNamedCallableBodyRange(src, "decodeMockBuildSnapshot");
  if (!range) throw new Error("expected body range");
});

ok("allowlist shrink: symbol change fails", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-allow-sym-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
    JSON.stringify([
      {
        consumer: "a",
        path: "flutter/a.dart",
        keys: ["subclass"],
        symbol: "newFn",
        fixPr: "https://example.test/1",
      },
    ]),
  );
  const r = checkAllowlistOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return "abc";
      if (String(cmd).includes("git show")) {
        return JSON.stringify([
          {
            consumer: "a",
            path: "flutter/a.dart",
            keys: ["subclass"],
            symbol: "oldFn",
            fixPr: "https://example.test/1",
          },
        ]);
      }
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (r.ok) throw new Error("expected fail on symbol change");
  if (!String(r.reason).includes("symbol")) {
    throw new Error(`expected symbol reason: ${r.reason}`);
  }
});

ok("allowlist shrink: fixPr change fails", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-allow-fixpr-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
    JSON.stringify([
      {
        consumer: "a",
        path: "flutter/a.dart",
        keys: ["mods"],
        symbol: "WornLoadout.fromJson",
        fixPr: "https://example.test/new",
      },
    ]),
  );
  const r = checkAllowlistOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return "abc";
      if (String(cmd).includes("git show")) {
        return JSON.stringify([
          {
            consumer: "a",
            path: "flutter/a.dart",
            keys: ["mods"],
            symbol: "WornLoadout.fromJson",
            fixPr: "https://example.test/old",
          },
        ]);
      }
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (r.ok) throw new Error("expected fail on fixPr change");
  if (!String(r.reason).includes("fixPr")) {
    throw new Error(`expected fixPr reason: ${r.reason}`);
  }
});

ok("nonDimDimTypeViolations fires on CachedDimLoadout ref", () => {
  const hits = nonDimDimTypeViolations(
    [{ path: "flutter/x.dart", reason: "x" }],
    new Map([["flutter/x.dart", "CachedDimLoadout? loadout;\n"]]),
  );
  if (!hits.length) throw new Error("expected dim type violation");
});

ok("allowlist shrink: added entry fails", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-allow-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
    JSON.stringify([
      {
        consumer: "a",
        path: "flutter/a.dart",
        keys: ["items"],
        symbol: "aFn",
        fixPr: "issue-pending",
      },
      {
        consumer: "b",
        path: "flutter/b.dart",
        keys: ["mods"],
        symbol: "bFn",
        fixPr: "issue-pending",
      },
    ]),
  );
  const r = checkAllowlistOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return "abc";
      if (String(cmd).includes("git show")) {
        return JSON.stringify([
          {
            consumer: "a",
            path: "flutter/a.dart",
            keys: ["items"],
            symbol: "aFn",
            fixPr: "issue-pending",
          },
        ]);
      }
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (r.ok) throw new Error("expected fail on allowlist growth");
});

ok("allowlist shrink: key widening on same path::consumer fails", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-allow-wide-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
    JSON.stringify([
      {
        consumer: "bulk_fill_in_engine MockBuild JSON round-trip (not DIM link decode)",
        path: "flutter/apps/windows_host/lib/fill_in/bulk_fill_in_engine.dart",
        keys: ["subclass", "items", "equipped", "bucketHash"],
        symbol: "decodeMockBuildSnapshot",
        fixPr: "issue-pending",
      },
    ]),
  );
  const r = checkAllowlistOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return "abc";
      if (String(cmd).includes("git show")) {
        return JSON.stringify([
          {
            consumer:
              "bulk_fill_in_engine MockBuild JSON round-trip (not DIM link decode)",
            path: "flutter/apps/windows_host/lib/fill_in/bulk_fill_in_engine.dart",
            keys: ["subclass"],
            symbol: "decodeMockBuildSnapshot",
            fixPr: "issue-pending",
          },
        ]);
      }
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (r.ok) throw new Error("expected fail on key widening");
  if (!String(r.reason).includes("widened")) {
    throw new Error(`expected widened reason: ${r.reason}`);
  }
});

ok("allowlist shrink: BASE_REF unresolved fails closed", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-allow-base-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
    "[]",
  );
  const r = checkAllowlistOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) {
        throw new Error("fatal: Needed a single revision");
      }
      throw new Error(`unexpected sh: ${cmd}`);
    },
  });
  if (r.ok) throw new Error("expected fail when BASE_REF missing");
});

ok("allowlist shrink: removal ok", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-allow2-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
    JSON.stringify([
      {
        consumer: "a",
        path: "flutter/a.dart",
        keys: ["items"],
        symbol: "aFn",
        fixPr: "issue-pending",
      },
    ]),
  );
  const r = checkAllowlistOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return "abc";
      return JSON.stringify([
        {
          consumer: "a",
          path: "flutter/a.dart",
          keys: ["items"],
          symbol: "aFn",
          fixPr: "issue-pending",
        },
        {
          consumer: "b",
          path: "flutter/b.dart",
          keys: ["mods"],
          symbol: "bFn",
          fixPr: "issue-pending",
        },
      ]);
    },
  });
  if (!r.ok) throw new Error(r.reason);
});

ok("nonDim shrink: growth fails", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-nondim-"));
  mkdirSync(join(root, "scripts/ci"), { recursive: true });
  writeFileSync(
    join(root, "scripts/ci/dim-link-non-dim-raw-sources.json"),
    JSON.stringify([
      { path: "flutter/a.dart", reason: "a" },
      { path: "flutter/b.dart", reason: "b" },
    ]),
  );
  const r = checkNonDimOnlyShrinks({
    repoRoot: root,
    preferredBase: "origin/main",
    sh: (cmd) => {
      if (String(cmd).includes("rev-parse")) return "abc";
      return JSON.stringify([{ path: "flutter/a.dart", reason: "a" }]);
    },
  });
  if (r.ok) throw new Error("expected nonDim growth fail");
});

ok("AUDIT-20261231-BUG-03: real git shrink gates fail on growth (no 2>/dev/null bypass)", () => {
  const root = mkdtempSync(join(tmpdir(), "dim-realgit-"));
  const runGit = (args) =>
    execFileSync("git", args, { cwd: root, encoding: "utf8" }).trim();
  try {
    runGit(["init"]);
    runGit(["config", "user.email", "ci@test.local"]);
    runGit(["config", "user.name", "ci-test"]);
    mkdirSync(join(root, "scripts/ci"), { recursive: true });
    writeFileSync(
      join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
      JSON.stringify([
        {
          consumer: "a",
          path: "flutter/a.dart",
          keys: ["items"],
          symbol: "aFn",
          fixPr: "issue-pending",
        },
      ]),
    );
    writeFileSync(
      join(root, "scripts/ci/dim-link-non-dim-raw-sources.json"),
      JSON.stringify([{ path: "flutter/a.dart", reason: "a" }]),
    );
    runGit(["add", "-A"]);
    runGit(["commit", "-m", "base"]);

    // Grow both files on disk vs HEAD.
    writeFileSync(
      join(root, "scripts/ci/dim-link-raw-keys-allowlist.json"),
      JSON.stringify([
        {
          consumer: "a",
          path: "flutter/a.dart",
          keys: ["items"],
          symbol: "aFn",
          fixPr: "issue-pending",
        },
        {
          consumer: "b",
          path: "flutter/b.dart",
          keys: ["mods"],
          symbol: "bFn",
          fixPr: "issue-pending",
        },
      ]),
    );
    writeFileSync(
      join(root, "scripts/ci/dim-link-non-dim-raw-sources.json"),
      JSON.stringify([
        { path: "flutter/a.dart", reason: "a" },
        { path: "flutter/b.dart", reason: "b" },
      ]),
    );

    const allow = checkAllowlistOnlyShrinks({
      repoRoot: root,
      preferredBase: "HEAD",
    });
    if (allow.ok) {
      throw new Error(
        `expected allowlist growth to fail against real git HEAD, got ok (${allow.reason})`,
      );
    }
    const nonDim = checkNonDimOnlyShrinks({
      repoRoot: root,
      preferredBase: "HEAD",
    });
    if (nonDim.ok) {
      throw new Error(
        `expected nonDim growth to fail against real git HEAD, got ok (${nonDim.reason})`,
      );
    }

    // Shell metacharacters in preferredBase must never execute commands.
    const sentinel = join(root, "pwned.txt");
    const payload =
      process.platform === "win32"
        ? `HEAD & echo PWNED > "${sentinel}"`
        : `HEAD; touch "${sentinel}"`;
    const inj = checkAllowlistOnlyShrinks({
      repoRoot: root,
      preferredBase: payload,
    });
    if (existsSync(sentinel)) {
      throw new Error("shell command injection executed via preferredBase");
    }
    if (inj.ok) {
      throw new Error("expected invalid injected preferredBase to fail closed");
    }
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

console.log("check-dim-link-raw-keys.self-test: ok");
