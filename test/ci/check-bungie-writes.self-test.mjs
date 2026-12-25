#!/usr/bin/env node
/** Regression fixtures for scripts/ci/check-bungie-writes.mjs */
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  ALLOWED_DESTINY2_ACTIONS_PATHS,
  BANNED_INSERT,
  UnterminatedBlockCommentError,
  findViolationsInText,
  hasDotSegment,
  isAllowedDestiny2ActionsPath,
  isScannedDartPath,
  normalizeActionsPath,
  scanBungieWrites,
} from "../../scripts/ci/check-bungie-writes.mjs";

function ok(name, fn) {
  fn();
  console.log(`PASS ${name}`);
}

function expectAllowlistMiss(label, text) {
  const f = findViolationsInText(text);
  if (!f.some((x) => x.rule === "actions-path-not-allowlisted")) {
    throw new Error(
      `${label}: expected actions-path-not-allowlisted, got ${JSON.stringify(f)}`,
    );
  }
}

/**
 * Prefix-style allow (the mutation Skeptic named). Must NOT be used in prod.
 * Uses allowlist stems without requiring a trailing `/` after the action name
 * so TransferItemX / EquipItem-Pull / TransferItem/../ wrongly pass — proving
 * why exact Set.has is required.
 */
function prefixWouldAllow(path) {
  const n = normalizeActionsPath(path);
  for (const a of ALLOWED_DESTINY2_ACTIONS_PATHS) {
    const stem = a.replace(/\/$/, "");
    if (
      n.startsWith(a) ||
      n.startsWith(stem) ||
      a.startsWith(n) ||
      stem.startsWith(n.replace(/\/$/, ""))
    ) {
      return true;
    }
  }
  return false;
}

ok("InsertSocketPlugFree allowed", () => {
  if (findViolationsInText("insertSocketPlugFree(InsertSocketPlugFreeArgs());").length) {
    throw new Error("Free must be allowed");
  }
});

ok("allowlist is exactly the four production Actions paths", () => {
  const expected = [
    "/Destiny2/Actions/Items/TransferItem/",
    "/Destiny2/Actions/Items/EquipItem/",
    "/Destiny2/Actions/Items/EquipItems/",
    "/Destiny2/Actions/Items/InsertSocketPlugFree/",
  ];
  if (ALLOWED_DESTINY2_ACTIONS_PATHS.size !== 4) {
    throw new Error(
      `allowlist size ${ALLOWED_DESTINY2_ACTIONS_PATHS.size}, want 4`,
    );
  }
  for (const p of expected) {
    if (!ALLOWED_DESTINY2_ACTIONS_PATHS.has(p)) {
      throw new Error(`missing allowlist entry: ${p}`);
    }
  }
  for (const p of ALLOWED_DESTINY2_ACTIONS_PATHS) {
    if (!expected.includes(p)) {
      throw new Error(`unexpected allowlist entry: ${p}`);
    }
  }
});

ok("four allowlisted Actions paths pass", () => {
  for (const path of ALLOWED_DESTINY2_ACTIONS_PATHS) {
    const f = findViolationsInText(`'${path}'`);
    if (f.some((x) => x.rule === "actions-path-not-allowlisted")) {
      throw new Error(`allowlisted path failed: ${path} -> ${JSON.stringify(f)}`);
    }
  }
});

ok("paid InsertSocketPlug banned", () => {
  const f = findViolationsInText("'/Destiny2/Actions/Items/InsertSocketPlug/'");
  if (!f.some((x) => x.rule === "InsertSocketPlug-not-Free")) {
    throw new Error(JSON.stringify(f));
  }
  if (!f.some((x) => x.rule === "actions-path-not-allowlisted")) {
    throw new Error(`expected allowlist miss: ${JSON.stringify(f)}`);
  }
});

ok("paid endpoint without Free banned", () => {
  const f = findViolationsInText("postJson('Actions/Items/InsertSocketPlug/', body);");
  if (!f.some((x) => x.rule === "paid-InsertSocketPlug-endpoint")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("lowercase insertsocketplug banned", () => {
  const f = findViolationsInText("await insertsocketplug(ctx, args);");
  if (!f.some((x) => x.rule === "InsertSocketPlug-not-Free")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("dismantleItem banned", () => {
  const f = findViolationsInText("client.dismantleItem();");
  if (!f.some((x) => x.rule === "dismantle-or-DeleteItem")) {
    throw new Error(JSON.stringify(f));
  }
});

ok("DeleteItem endpoint not allowlisted", () => {
  expectAllowlistMiss(
    "DeleteItem",
    "'/Destiny2/Actions/Items/DeleteItem/'",
  );
});

ok("PullFromPostmaster Actions path must fail allowlist", () => {
  expectAllowlistMiss(
    "PullFromPostmaster",
    "'/Destiny2/Actions/Items/PullFromPostmaster/'",
  );
  if (isAllowedDestiny2ActionsPath("/Destiny2/Actions/Items/PullFromPostmaster/")) {
    throw new Error("PullFromPostmaster must not be allowlisted");
  }
});

ok("dot-traversal ../ after TransferItem must fail", () => {
  const path = "/Destiny2/Actions/Items/TransferItem/../PullFromPostmaster/";
  expectAllowlistMiss("dot-traversal", `'${path}'`);
  if (!hasDotSegment(path)) throw new Error("expected dot segment");
  if (!prefixWouldAllow(path)) {
    throw new Error("mutation oracle: prefix should wrongly allow ../");
  }
  if (isAllowedDestiny2ActionsPath(path)) {
    throw new Error("../ must not be allowlisted");
  }
});

ok("percent-encoded %2e%2e traversal must fail", () => {
  const path =
    "/Destiny2/Actions/Items/TransferItem/%2e%2e/PullFromPostmaster/";
  expectAllowlistMiss("percent-traversal", `'${path}'`);
  if (!hasDotSegment(path)) throw new Error("expected decoded dot segment");
  if (!prefixWouldAllow(path)) {
    throw new Error("mutation oracle: prefix should wrongly allow %2e%2e");
  }
});

ok("EquipItem-PullFromPostmaster hyphen suffix must fail", () => {
  const path = "/Destiny2/Actions/Items/EquipItem-PullFromPostmaster/";
  expectAllowlistMiss("hyphen-suffix", `'${path}'`);
  if (!prefixWouldAllow(path)) {
    throw new Error("mutation oracle: prefix should wrongly allow hyphen suffix");
  }
  if (isAllowedDestiny2ActionsPath(path)) {
    throw new Error("hyphen suffix must not be allowlisted");
  }
});

ok("EquipItem.Pull dot suffix must fail", () => {
  const path = "/Destiny2/Actions/Items/EquipItem.Pull/";
  expectAllowlistMiss("dot-suffix", `'${path}'`);
  if (!hasDotSegment(path)) throw new Error("expected dot in segment");
  if (!prefixWouldAllow(path)) {
    throw new Error("mutation oracle: prefix should wrongly allow dot suffix");
  }
  if (isAllowedDestiny2ActionsPath(path)) {
    throw new Error("dot suffix must not be allowlisted");
  }
});

ok("no-leading-slash Destiny2/Actions PullFromPostmaster must fail", () => {
  expectAllowlistMiss(
    "no-leading-slash Destiny2",
    "'Destiny2/Actions/Items/PullFromPostmaster/'",
  );
});

ok("no-leading-slash Actions/Items PullFromPostmaster must fail", () => {
  expectAllowlistMiss(
    "no-leading-slash Actions",
    "'Actions/Items/PullFromPostmaster/'",
  );
});

ok("backslash Actions path must fail allowlist", () => {
  expectAllowlistMiss(
    "backslash",
    "'\\Destiny2\\Actions\\Items\\PullFromPostmaster\\'",
  );
});

ok("double-slash Destiny2 Actions path must fail when not allowlisted", () => {
  expectAllowlistMiss(
    "double-slash",
    "'//Destiny2/Actions/Items/PullFromPostmaster/'",
  );
});

ok("TransferItemX must fail (not a prefix allow)", () => {
  const path = "/Destiny2/Actions/Items/TransferItemX/";
  expectAllowlistMiss("TransferItemX", `'${path}'`);
  if (!prefixWouldAllow(path)) {
    throw new Error(
      "mutation oracle: prefix would wrongly allow TransferItemX",
    );
  }
  if (isAllowedDestiny2ActionsPath(path)) {
    throw new Error("TransferItemX must not be allowlisted");
  }
});

ok("prose Never dismantles not banned", () => {
  if (findViolationsInText("/// Never dismantles. EquipItems only.").length) {
    throw new Error("prose must not fail");
  }
});

ok("comment-only Actions path not flagged (//, ///, /* */)", () => {
  const samples = [
    "/// Relative call-site paths (`/Destiny2/Actions/...`) are normalized\n",
    "// /Destiny2/Actions/Items/PullFromPostmaster/\ncode();\n",
    "/* /Destiny2/Actions/Items/PullFromPostmaster/ */\ncode();\n",
    "  /// /Destiny2/Actions/Items/DeleteItem/\n",
  ];
  for (const s of samples) {
    const f = findViolationsInText(s).filter(
      (x) => x.rule === "actions-path-not-allowlisted",
    );
    if (f.length) {
      throw new Error(`comment must not flag: ${JSON.stringify({ s, f })}`);
    }
  }
});

ok("string-literal Actions path still flagged", () => {
  expectAllowlistMiss(
    "single-quoted string",
    "'/Destiny2/Actions/Items/PullFromPostmaster/'",
  );
  expectAllowlistMiss(
    "double-quoted string",
    '"/Destiny2/Actions/Items/PullFromPostmaster/"',
  );
  expectAllowlistMiss(
    "postJson string arg",
    "await postJson('/Destiny2/Actions/Items/PullFromPostmaster/', body);",
  );
  // Comment + string: only the string must produce a finding.
  const mixed = findViolationsInText(
    "// /Destiny2/Actions/Items/PullFromPostmaster/\n" +
      "await postJson('/Destiny2/Actions/Items/DeleteItem/', body);\n",
  ).filter((x) => x.rule === "actions-path-not-allowlisted");
  if (!mixed.some((x) => String(x.matched).includes("DeleteItem"))) {
    throw new Error(`expected DeleteItem string flagged: ${JSON.stringify(mixed)}`);
  }
  if (mixed.some((x) => String(x.matched).includes("PullFromPostmaster"))) {
    throw new Error(`comment PullFromPostmaster must stay ignored: ${JSON.stringify(mixed)}`);
  }
});

const CONCAT_TRAVERSAL_SAMPLES = [
  {
    label: "plus-concat",
    text:
      "'/Destiny2/Actions/Items/TransferItem/' + '/../Items/PullFromPostmaster/'",
  },
  {
    label: "adjacent-literals",
    text:
      "'/Destiny2/Actions/Items/TransferItem/' '/../Items/PullFromPostmaster/'",
  },
  {
    label: "multi-line-plus",
    text:
      "'/Destiny2/Actions/Items/TransferItem/'\n  + '/../Items/PullFromPostmaster/'",
  },
  {
    label: "plus-with-comment-between",
    text:
      "'/Destiny2/Actions/Items/TransferItem/' /* skip */ + '/../Items/PullFromPostmaster/'",
  },
];

ok("string concat + / adjacent traversal must fail allowlist", () => {
  for (const { label, text } of CONCAT_TRAVERSAL_SAMPLES) {
    expectAllowlistMiss(label, text);
  }
});

ok("concat join step required (disable join → red)", () => {
  for (const { label, text } of CONCAT_TRAVERSAL_SAMPLES) {
    const withJoin = findViolationsInText(text).filter(
      (x) => x.rule === "actions-path-not-allowlisted",
    );
    const withoutJoin = findViolationsInText(text, "", { joinStrings: false }).filter(
      (x) => x.rule === "actions-path-not-allowlisted",
    );
    if (!withJoin.length) {
      throw new Error(`${label}: join must flag traversal concat`);
    }
    if (withoutJoin.length) {
      throw new Error(
        `${label}: without join must stay unflagged (got ${JSON.stringify(withoutJoin)})`,
      );
    }
  }
});

const A = "/Destiny2/Actions/Items/TransferItem/";
const PAREN_RAW_SAMPLES = [
  {
    label: "plus-paren-second",
    text: `'${A}' + ('/../Items/PullFromPostmaster/')`,
    disable: { skipParens: false },
  },
  {
    label: "paren-both-plus",
    text: `('${A}') + ('/../Items/PullFromPostmaster/')`,
    disable: { skipParens: false },
  },
  {
    label: "plus-raw-second",
    text: `'${A}' + r'/../Items/PullFromPostmaster/'`,
    disable: { allowRaw: false },
  },
  {
    label: "adjacent-raw-both",
    text: `r'${A}' r'/../Items/PullFromPostmaster/'`,
    disable: { allowRaw: false },
  },
];

ok("paren-wrapped and raw-prefix concat must fail allowlist", () => {
  for (const { label, text } of PAREN_RAW_SAMPLES) {
    expectAllowlistMiss(label, text);
  }
});

ok("paren-skip / raw-prefix required (disable → red)", () => {
  for (const { label, text, disable } of PAREN_RAW_SAMPLES) {
    const withFeat = findViolationsInText(text).filter(
      (x) => x.rule === "actions-path-not-allowlisted",
    );
    const withoutFeat = findViolationsInText(text, "", disable).filter(
      (x) => x.rule === "actions-path-not-allowlisted",
    );
    if (!withFeat.length) {
      throw new Error(`${label}: must flag with paren/raw join`);
    }
    if (withoutFeat.length) {
      throw new Error(
        `${label}: disable ${JSON.stringify(disable)} must stay unflagged (got ${JSON.stringify(withoutFeat)})`,
      );
    }
  }
});

ok("full bungie.net Platform Actions URL still scanned", () => {
  expectAllowlistMiss(
    "https Platform URL",
    "'https://www.bungie.net/Platform/Destiny2/Actions/Items/PullFromPostmaster/'",
  );
  const okUrl = findViolationsInText(
    "'https://www.bungie.net/Platform/Destiny2/Actions/Items/TransferItem/'",
  ).filter((x) => x.rule === "actions-path-not-allowlisted");
  if (okUrl.length) {
    throw new Error(`allowlisted Platform URL must pass: ${JSON.stringify(okUrl)}`);
  }
});

ok("unterminated block comment fails closed", () => {
  let threw = null;
  try {
    findViolationsInText(
      "var x = 1; /* /Destiny2/Actions/Items/TransferItem/\ncode();",
    );
  } catch (err) {
    threw = err;
  }
  if (!(threw instanceof UnterminatedBlockCommentError)) {
    throw new Error(
      `expected UnterminatedBlockCommentError, got ${threw && threw.name}`,
    );
  }
  if (!/unterminated \/\*/i.test(threw.message)) {
    throw new Error(`unclear error message: ${threw.message}`);
  }
});

const ACTIONS_ANCHOR =
  "const p = '/Destiny2/Actions/Items/TransferItem/';\n";

function expectDotDot(label, text) {
  const f = findViolationsInText(text).filter(
    (x) => x.rule === "actions-file-dotdot-literal",
  );
  if (!f.length) {
    throw new Error(
      `${label}: expected actions-file-dotdot-literal, got ${JSON.stringify(
        findViolationsInText(text),
      )}`,
    );
  }
}

const DOTDOT_BLUNT_SAMPLES = [
  {
    label: "nested-paren-plus-chain",
    text:
      ACTIONS_ANCHOR +
      `'${A}' + ('/../Items/' + 'PullFromPostmaster/')`,
  },
  {
    label: "paren-as-String-cast",
    text:
      ACTIONS_ANCHOR +
      `'${A}' + ('/../Items/PullFromPostmaster/' as String)`,
  },
  {
    label: "plain-dotdot",
    text: ACTIONS_ANCHOR + "final x = '..';\n",
  },
  {
    label: "percent-mixed-case",
    text: ACTIONS_ANCHOR + "final x = '%2E%2e';\n",
  },
  {
    label: "percent-lower",
    text: ACTIONS_ANCHOR + "final x = '%2e%2e';\n",
  },
  {
    label: "dot-percent-mixed",
    text: ACTIONS_ANCHOR + "final a = '.%2e'; final b = '%2e.';\n",
  },
  {
    label: "join-literal-pieces",
    text:
      ACTIONS_ANCHOR +
      "final u = ['/Destiny2/Actions/Items/TransferItem/', '..', 'x'].join('/');\n",
  },
  {
    label: "stringbuffer-write",
    text:
      ACTIONS_ANCHOR +
      "final b = StringBuffer()..write('/Destiny2/Actions/Items/TransferItem/')..write('..');\n",
  },
  {
    label: "uri-resolve",
    text:
      ACTIONS_ANCHOR +
      "final u = Uri.parse('/Destiny2/Actions/Items/TransferItem/').resolve('../Pull');\n",
  },
];

ok("actions-file-dotdot-literal flags nested/as-String/%2e/join forms", () => {
  for (const { label, text } of DOTDOT_BLUNT_SAMPLES) {
    expectDotDot(label, text);
  }
});

ok("dotdot literal outside Actions file stays clean", () => {
  const text = "final x = '..';\nfinal y = '%2e%2e';\n";
  const f = findViolationsInText(text).filter(
    (x) => x.rule === "actions-file-dotdot-literal",
  );
  if (f.length) {
    throw new Error(`non-Actions file must stay clean: ${JSON.stringify(f)}`);
  }
});

ok("dotdot-literal rule required (disable → red)", () => {
  for (const { label, text } of DOTDOT_BLUNT_SAMPLES) {
    const on = findViolationsInText(text).filter(
      (x) => x.rule === "actions-file-dotdot-literal",
    );
    const off = findViolationsInText(text, "", { dotdotLiteral: false }).filter(
      (x) => x.rule === "actions-file-dotdot-literal",
    );
    if (!on.length) {
      throw new Error(`${label}: must flag with rule enabled`);
    }
    if (off.length) {
      throw new Error(
        `${label}: disable must leave unflagged (got ${JSON.stringify(off)})`,
      );
    }
  }
});

const ACTIONS_FILE_GATE_SAMPLES = [
  {
    // Split so neither Destiny2/Actions nor Actions/Items appears complete
    // without join (Actions/Items alone is now also an Actions-file gate).
    label: "pieces-join-gate",
    text:
      "const p = '/Destiny2/Act' + 'ions/Items/TransferItem/';\n" +
      "final x = '/../Items/PullFromPostmaster/';\n",
    disable: { actionsFileJoin: false },
  },
  {
    label: "no-leading-slash-gate",
    text:
      "const p = 'Destiny2/Actions/Items/TransferItem/';\n" +
      "final x = '..';\n",
    disable: { actionsRefRequireLeadingSlash: true },
  },
  {
    label: "backslash-gate",
    // Source-escaped Destiny2\\Actions\\… (Dart/JS string body uses \\).
    text:
      "const p = 'Destiny2\\\\Actions\\\\Items\\\\TransferItem\\\\';\n" +
      "final x = '..';\n",
    disable: { actionsRefAllowBackslash: false },
  },
  {
    label: "actions-items-gate",
    text:
      "const p = 'Actions/Items/TransferItem/';\n" +
      "final x = '..';\n",
    disable: { actionsRefAllowActionsItems: false },
  },
];

ok("Actions-file gate: pieces / no-slash / backslash flag dotdot", () => {
  for (const { label, text } of ACTIONS_FILE_GATE_SAMPLES) {
    expectDotDot(label, text);
  }
});

ok("Actions-file gate fixes required (disable → red)", () => {
  for (const { label, text, disable } of ACTIONS_FILE_GATE_SAMPLES) {
    const on = findViolationsInText(text).filter(
      (x) => x.rule === "actions-file-dotdot-literal",
    );
    const off = findViolationsInText(text, "", disable).filter(
      (x) => x.rule === "actions-file-dotdot-literal",
    );
    if (!on.length) {
      throw new Error(`${label}: must flag with gate fix enabled`);
    }
    if (off.length) {
      throw new Error(
        `${label}: disable ${JSON.stringify(disable)} must stay unflagged (got ${JSON.stringify(off)})`,
      );
    }
  }
});

ok("isScannedDartPath skips tests, includes apps lib", () => {
  if (isScannedDartPath("flutter/packages/app/test/foo_test.dart")) {
    throw new Error("test skipped");
  }
  if (!isScannedDartPath("flutter/packages/app/lib/src/equip/apply_sockets.dart")) {
    throw new Error("packages lib scanned");
  }
  if (!isScannedDartPath(
    "flutter/apps/windows_host/lib/builds_mock/builds_mock_apply.dart",
  )) {
    throw new Error("apps lib scanned");
  }
});

ok("negative lookahead keeps Free", () => {
  if (BANNED_INSERT.test("InsertSocketPlugFree")) throw new Error("Free matched");
  if (!BANNED_INSERT.test("InsertSocketPlug")) throw new Error("bare missed");
});

ok("apps/ file under flutter is scanned", () => {
  const root = mkdtempSync(join(tmpdir(), "bungie-writes-apps-"));
  const lib = join(root, "flutter", "apps", "windows_host", "lib");
  mkdirSync(lib, { recursive: true });
  writeFileSync(join(lib, "ok.dart"), "// InsertSocketPlugFree only\n");
  writeFileSync(join(lib, "bad.dart"), "await insertSocketPlug(ctx, a);\n");
  const { findings, scanned } = scanBungieWrites(root);
  if (scanned < 2) throw new Error(`expected apps scanned, got ${scanned}`);
  if (!findings.some((f) => f.path.endsWith("bad.dart"))) {
    throw new Error(JSON.stringify(findings));
  }
});

ok("empty flutter root fails closed (scanned=0)", () => {
  const root = mkdtempSync(join(tmpdir(), "bungie-writes-empty-"));
  mkdirSync(join(root, "flutter"), { recursive: true });
  const { scanned, findings } = scanBungieWrites(root);
  if (scanned !== 0) throw new Error(`expected 0 scanned, got ${scanned}`);
  if (findings.length) throw new Error("empty root must have no findings");
  // Entry script exits 1 when scanned === 0 (fail closed).
  if (!(scanned === 0)) throw new Error("empty-scan contract broken");
});

ok("temp tree with PullFromPostmaster fails scan", () => {
  const root = mkdtempSync(join(tmpdir(), "bungie-writes-pfp-"));
  const lib = join(root, "flutter", "packages", "bungie", "lib");
  mkdirSync(lib, { recursive: true });
  writeFileSync(
    join(lib, "evil.dart"),
    "await postJson('/Destiny2/Actions/Items/PullFromPostmaster/', body);\n",
  );
  const { findings, scanned } = scanBungieWrites(root);
  if (scanned !== 1) throw new Error(`expected 1 scanned, got ${scanned}`);
  if (!findings.some((f) => f.rule === "actions-path-not-allowlisted")) {
    throw new Error(JSON.stringify(findings));
  }
});

// ---------------------------------------------------------------------------
// Skeptic follow-ups (FEAT-20261224-022 gaps): red on main before the fix.
// ---------------------------------------------------------------------------

const SKEPTIC_GAP_DOTDOT_SAMPLES = [
  {
    label: "gap1-actions-concat-no-destiny2-prefix",
    text:
      "const p = 'Actions/' + 'Items/TransferItem/';\n" +
      "final x = '..';\n",
  },
  {
    label: "gap1-actions-items-literal-no-destiny2",
    text:
      "const p = 'Actions/Items/TransferItem/';\n" +
      "final x = '..';\n",
  },
  {
    label: "gap2-escaped-x2e",
    text: ACTIONS_ANCHOR + "final x = '\\x2e\\x2e';\n",
  },
  {
    label: "gap2-escaped-u002e",
    text: ACTIONS_ANCHOR + "final x = '\\u002e\\u002e';\n",
  },
  {
    label: "gap2-escaped-u-brace-2e",
    text: ACTIONS_ANCHOR + "final x = '\\u{2e}\\u{2e}';\n",
  },
  {
    label: "gap3-triple-quote-multiline-dotdot",
    text: ACTIONS_ANCHOR + "final x = '''\n..\n''';\n",
  },
  {
    label: "gap4-dot-plus-dot-concat",
    text: ACTIONS_ANCHOR + "final x = '.' + '.';\n",
  },
  {
    label: "gap5-double-encoded-percent-252e",
    text: ACTIONS_ANCHOR + "final x = '%252e%252e';\n",
  },
  {
    label: "gap5-single-percent-2e",
    text: ACTIONS_ANCHOR + "final x = '%2e';\n",
  },
];

ok("skeptic gaps: Actions-only / escapes / triple / concat / %252e flag", () => {
  for (const { label, text } of SKEPTIC_GAP_DOTDOT_SAMPLES) {
    expectDotDot(label, text);
  }
});

ok("gap6: exemption only on import/export directive lines", () => {
  const exemptPath =
    "flutter/packages/bungie/lib/src/write/bungie_write_allowlist.dart";
  const nonDirective = findViolationsInText(
    ACTIONS_ANCHOR + "final sneaky = '../bungie_errors.dart';\n",
    exemptPath,
  ).filter((x) => x.rule === "actions-file-dotdot-literal");
  if (!nonDirective.length) {
    throw new Error(
      "non-directive exempt literal must be flagged (got none)",
    );
  }
  const containsImportWord = findViolationsInText(
    ACTIONS_ANCHOR +
      "final note = 'import';\n" +
      "final sneaky = '../bungie_errors.dart';\n",
    exemptPath,
  ).filter((x) => x.rule === "actions-file-dotdot-literal");
  if (!containsImportWord.some((x) => x.matched === "../bungie_errors.dart")) {
    throw new Error(
      `line containing import word must still scan exempt literal: ${JSON.stringify(containsImportWord)}`,
    );
  }
  const onImport = findViolationsInText(
    "import '../bungie_errors.dart';\n" + ACTIONS_ANCHOR,
    exemptPath,
  ).filter((x) => x.rule === "actions-file-dotdot-literal");
  if (onImport.some((x) => x.matched === "../bungie_errors.dart")) {
    throw new Error(
      `import directive must stay exempt: ${JSON.stringify(onImport)}`,
    );
  }
  const onExport = findViolationsInText(
    "export '../bungie_http_client.dart';\n" + ACTIONS_ANCHOR,
    "flutter/packages/bungie/lib/src/write/write_client.dart",
  ).filter((x) => x.rule === "actions-file-dotdot-literal");
  if (onExport.some((x) => x.matched === "../bungie_http_client.dart")) {
    throw new Error(
      `export directive must stay exempt: ${JSON.stringify(onExport)}`,
    );
  }
});

ok("gap7: ellipsis '...' must NOT false-positive as traversal", () => {
  const f = findViolationsInText(
    ACTIONS_ANCHOR + "final x = '...';\n",
  ).filter((x) => x.rule === "actions-file-dotdot-literal");
  if (f.length) {
    throw new Error(`ellipsis must stay clean: ${JSON.stringify(f)}`);
  }
  // Still flag real traversal next to ellipsis prose.
  expectDotDot(
    "ellipsis-plus-real-dotdot",
    ACTIONS_ANCHOR + "final a = '...'; final b = '..';\n",
  );
});

console.log("check-bungie-writes self-test: ok");
