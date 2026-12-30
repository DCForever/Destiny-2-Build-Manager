# Test proof · base run

**Ticket:** FEAT-20261228-014 (split FEAT-20261229-046)  
**Job name:** `test proof · base run` (`test-proof` in `.github/workflows/ci.yml`)  
**Scripts:** [`scripts/ci/test-proof-base-run.mjs`](../../scripts/ci/test-proof-base-run.mjs), [`scripts/ci/test-proof-base-run-lib.mjs`](../../scripts/ci/test-proof-base-run-lib.mjs), [`scripts/ci/test-proof-exemptions.mjs`](../../scripts/ci/test-proof-exemptions.mjs)  
**Hang list:** [`scripts/ci/test-proof-hang-exempt.json`](../../scripts/ci/test-proof-hang-exempt.json) (full repo-relative paths)  
**Self-test:** [`test/ci/test-proof-base-run.self-test.mjs`](../../test/ci/test-proof-base-run.self-test.mjs)  
**Label re-gate (no Flutter):** [`scripts/ci/check-test-proof-exemption-labels.mjs`](../../scripts/ci/check-test-proof-exemption-labels.mjs) in [`pr-metadata.yml`](./pr-metadata.md) — so `labeled` / `unlabeled` after open still enforces `risk/test-exemption` without re-running full CI.

## Rule

Changed Dart `test(...)` / `testWidgets(...)` cases (mapped from the PR’s added lines via the JSON reporter) must **fail** when run against merge-base production (overlay PR test files + new/changed `test/` helpers). A **compile / loadSuite error** counts as proof. If any **changed** test **succeeds** on base, the job fails and names `path :: testName`.

**Granularity:** per changed test name (not whole file). A file that mixes one red-first test with one weak test fails and names the weak one.

**Classification (fail closed unless noted):**

| Outcome | Meaning |
| --- | --- |
| failure / error / compile_error (loadSuite) | Proof (red on base) |
| success | Weak — job fails |
| skip / unknown result / testStart without testDone | Fail closed — **unproven** (names the test) |
| spawn timeout / signal / null status / missing binary / unparseable JSON | Fail closed (not proof) |

**Runner:** `ubuntu-latest`, Flutter 3.44.9, `timeout-minutes: 20`, per-file `spawnSync` timeout (default 180s). Permissions: `contents: read`. No `pull_request_target`.  
**Triggers:** Flutter proof runs with full CI (`opened` / `synchronize` / `reopened` / `ready_for_review` only). Exemption-label re-gate also listens to `edited` / `labeled` / `unlabeled` via [`pr-metadata.md`](./pr-metadata.md).

## Exemptions and `risk/test-exemption`

| Case | Behavior |
| --- | --- |
| PR labeled `refactor-only` | Skip proof; **requires** `risk/test-exemption` |
| Hang-list path (see JSON file) | That file exempt; **requires** `risk/test-exemption` |
| Golden-only hunks (golden APIs / `goldens/` paths only — not bare `.png`) **and** `golden-change` | That file exempt; **requires** `risk/test-exemption` |
| Hang list or `test-proof-exemptions.mjs` edited | **Requires** `risk/test-exemption` even if no suite is exempted |
| No added/changed `*_test.dart` | Pass with a note |
| Test file only deleted | Ignored |
| Push to `main` | Skip (PR-only) |
| `flutter/**/lib/` changed with no Dart test change | `::warning::` + step summary (not a failure) |

Whenever an exemption is used or exemption rules/hang list change, the job emits `::warning::` and a step-summary line naming the reason.

### Why `risk/test-exemption`?

CI cannot read Daniel’s box coding ledger. The label is the **machine-checkable stand-in for “needs a Skeptic GREEN”** on exemption use. Measure 1 also raises `risk/test-exemption` when hang-list / exemption-rule files change (see [`measure-1.md`](./measure-1.md)).

## How to satisfy the gate

1. Add or change the failing test first (red on current `main`).
2. Land production code so the test goes green on the PR head.
3. CI re-checks that each **changed** test still fails on merge-base production.

## Mutation testing (decision)

**Not shipped.** `mutation_test` via `dart pub` is not practical for this Melos/mixed dart+flutter workspace within CI time. Revisit only with an approved single-package slice.

## Required check

In-repo: `do not request review when red` **needs** `test-proof`.

**Branch protection:** add check name `test proof · base run` in GitHub rulesets (outside the repo).
