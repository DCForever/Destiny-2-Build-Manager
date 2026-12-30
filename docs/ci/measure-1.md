# Measure 1 — impact / reversibility

Portable size-risk core (desk-dashboard origin; Destiny adaptations below).

**Module:** [`scripts/ci/measure1.mjs`](../../scripts/ci/measure1.mjs)

**CLI wrapper (Destiny):** [`scripts/ci/measure-size-risk.mjs`](../../scripts/ci/measure-size-risk.mjs)  
**Lib bridge:** [`scripts/ci/measure-size-risk-lib.mjs`](../../scripts/ci/measure-size-risk-lib.mjs)  
**Weakened-tests / ci-runner gates:** same resolve helper.  
**Workflow:** runs in [`.github/workflows/pr-metadata.yml`](../../.github/workflows/pr-metadata.yml) (listens to `labeled` / `unlabeled` / `edited` as well as code-change PR events) — see [`pr-metadata.md`](./pr-metadata.md). Full CI (`ci.yml`) no longer re-runs Measure 1 on label-only edits.  
**Test-proof (red-first):** [`docs/ci/test-proof.md`](./test-proof.md) — new/changed Dart tests must fail on merge-base production.  
**Base ref:** always `merge-base(origin/main, HEAD)` via [`scripts/ci/sizeRiskResolve.mjs`](../../scripts/ci/sizeRiskResolve.mjs) (never `github.event.before` / PR base SHA alone).

**Ticket:** no-ticket validation-only port (DBD-79); FEAT ticket filed on merge.  
**Upstream:** desk-dashboard FEAT-20261218-001 / PR #76 (`0c265e4d`).

## Decisions (Daniel, 2026-12-18 1:56 PM ET, Skeptic's chat)

- Build Measure 1 only for now.
- Design-only and static-only PRs auto-merge on green CI.
- New APIs or routes do **not** need his live OK, but each must be documented and he must be told (`new-surface`).
- Strong proof can lower a PR's tier (FEAT-NEW-17 / later).
- **No line counts drive size or tier.** LOC may still be reported as a number.

## Destiny path / flag adaptations

| Area | Destiny-specific |
| --- | --- |
| Runtime roots | `flutter/` + `.dart`; also `scripts/` (non-ci) |
| CI-runner paths | `.github/`, `scripts/ci/`, `test/ci/` (detector self-tests) |
| Lockfiles / generated | `pubspec.lock`, `.dart_tool/` |
| dest-write | **Any** protected-root path in runtime code (`D:`/`E:`/`Z:`, `/Volumes/`, vault) — main rule restored (no write-callee required). Also Bungie write APIs + write/copy callees (`openWrite`, `copy`/`copySync`, `robocopy`/`cp`/`rsync`/`xcopy`, `shutil.copy`) for caller-supplied paths |
| auth-secrets | Path + symbols; **also** quoted secret keys on raw added lines (`json['refresh_token']`, `String.fromEnvironment('CLIENT_SECRET')`, …). Non-lockfile `.json` (e.g. `flutter/config/auth.json`) is runtime. Markdown stays exempt |
| deletes | Dart `.delete` / `.deleteSync` / `.rename` / `.renameSync`, `dismantle` / `DeleteItem`, `rm` flags in any order (`rm -v -rf`), `find -delete` / `find -exec rm`, `rimraf` / `rimraf.sync` |
| migrations | `schemaVersion`, DDL, drift / `destiny2_db.dart` paths |
| network-bind | `listen` / `.bind` call expressions, `0.0.0.0`, `InternetAddress.any*` — **not** `HOST\s*=` (fixes #146 `btnGhost = frame`) |
| Labels | Destiny slash form: `size/small`, `risk/ci-runner` |
| Full-file deletes | Name-status `D` raises `deletes`; removed bodies of deleted files are **not** re-scanned for auth/dest-write (fixes #153 prose/API false positives) |

## What is scanned

- **ADDED** runtime-code lines (comments stripped) for most signals.
- **REMOVED** lines on **modifications** for `guard-removed`, `dest-write` / delete APIs, and migration DDL.
- String literals are stripped for symbol matches so prose cannot false-flag.
- JSON `description` / `readme` field values are cleared before scan.
- Excluded from runtime scans: `.elyx`, `.svg`, `.css`, Markdown, test fixtures,
  lockfiles, generated trees, `.github` / `scripts/ci` / `test/ci` content
  (those paths still raise `ci-runner` by path).
- Files under `design/` that are **not** `.elyx` / `.svg` / `.css` (for example
  `design/tool.js`) **are** runtime and are scanned.

## Signals → labels

| Internal flag | GitHub label | Meaning |
| --- | --- | --- |
| `deletes` | `risk/deletes` | git name-status `D`/`R` of a runtime file **or shipped static** (`.elyx` / `.svg` / `.css`), removed exported symbols, **or** delete APIs in added/removed runtime code |
| `migrations` | `risk/migrations` | schema / store-format path, or DDL / `schemaVersion` in runtime code |
| `dest-write` | `risk/dest-write` | Any protected-root path in runtime code, Bungie write APIs, or write/copy to caller-supplied path |
| `auth` | `risk/auth-secrets` | auth / oauth path, secret-key symbols, or quoted secret keys in runtime (incl. config `.json`) |
| `ci-runner` | `risk/ci-runner` | paths under `.github`, `scripts/ci`, `test/ci` |
| `network-bind` | `risk/network-bind` | `listen(...)` or `.bind(...)` **call expressions** only — not the word `host` |
| `guard-removed` | `risk/guard-removed` | removed-line deletion of an auth/validation/throw-or-return-early guard |
| `test-weakening` | `risk/test-weakening` | from the existing weakened-tests heuristic |
| `test-exemption` | `risk/test-exemption` | hang-list / exemption-rule files changed **or** an exemption is *used* (refactor-only label, golden-change+golden-only test hunk, or hang-listed test in the diff). Sets `REVIEW_REQUIRED=true`. **Skeptic GREEN stand-in** (CI cannot read the box ledger) |

### Extra labels (not live-OK gates)

| Label | Meaning |
| --- | --- |
| `static-only` | Every changed path is `.elyx` / `.svg` / `.css`. A **deleted** file is never static. |
| `new-surface` | Informational list of new `method + path` rows (desk route-table pattern; rare in Flutter-only PRs) |

### Size

- `size/small` — no risk flags
- `size/medium` — one or more risk flags
- `size/large` — **reserved**. Measure 1 does not assign Large from LOC or from
  flag count today. Whether risk flags alone should require Daniel's live merge
  OK is an **open question for Daniel**; this gate does not change behavior for
  that question (Medium still labels; merge policy stays outside Measure 1).
  Fail-closed unresolved base may still print `SIZE=Large` as a sentinel and
  exit non-zero — that is not Measure 1 classification.

## Golden cases (Destiny)

| Case | Before (regex/LOC) | After (Measure 1) |
| --- | --- | --- |
| #146 `btnGhost = frame` in `.elyx` | `risk/network-bind` via `HOST\s*=` | no `network-bind` |
| #153 remove Node/web | auth/dest-write/network-bind from removed prose | only real `deletes` + `ci-runner` (and similar) |
| High LOC, no flags | `size/large` | `size/small` |
| Any risk flag | often still `size/small` if ≤300 LOC | `size/medium` |

Fixtures: [`fixtures/measure1/`](../../fixtures/measure1/).

## Verify

```bash
node test/ci/measure1-golden.self-test.mjs
node test/ci/measure-size-risk.self-test.mjs
node scripts/ci/measure-size-risk.mjs origin/main
```
