# Test proof · base run

**Ticket:** FEAT-20261228-014  
**Job name:** `test proof · base run` (`test-proof` in `.github/workflows/ci.yml`)  
**Scripts:** [`scripts/ci/test-proof-base-run.mjs`](../../scripts/ci/test-proof-base-run.mjs), [`scripts/ci/test-proof-base-run-lib.mjs`](../../scripts/ci/test-proof-base-run-lib.mjs)  
**Self-test:** [`test/ci/test-proof-base-run.self-test.mjs`](../../test/ci/test-proof-base-run.self-test.mjs)

## Rule

New or changed Dart test files (`flutter/**/*_test.dart`) on a pull request must **fail** when run against the merge-base’s production code (overlay only the PR’s test files and new/changed helpers under `test/`). A compile error from a new API counts as failure — that is valid red-first proof. If any such test **passes** on base, the job fails and names the file(s).

**Granularity (v1):** per test **file** (not per `test(...)` / `testWidgets(...)` name). Running `--plain-name` per case is deferred.

**Runner:** same as `flutter · dart test` (`ubuntu-latest`, Flutter 3.44.9). Permissions: `contents: read` (workflow default). No `pull_request_target`.

## Exemptions

| Case | Behavior |
| --- | --- |
| PR labeled `refactor-only` | Job passes with a clear skip message |
| No added/changed `*_test.dart` | Pass with a note (other gates cover missing tests) |
| Test file only deleted | Ignored |
| Golden-only edits in a test file **and** PR labeled `golden-change` | That file is exempt |
| Known hang suites (`entity_info_capture_*_test.dart`) | Exempt (same exclusion as `flutter · dart test`) |
| Push to `main` (non-PR) | Skip (PR-only gate) |

### How to label `refactor-only`

Apply the GitHub label `refactor-only` when the PR is intentionally refactor-only and must not be held to red-first test proof (for example pure renames with test path updates that still pass on base). Prefer keeping bug/feature tests red-first; use this label sparingly.

Create the label in the repo if it does not exist yet (`refactor-only`). `golden-change` already exists for golden lock.

## How to satisfy the gate

1. Add or change the failing test first (red on current `main`).
2. Then land production code so the test goes green on the PR head.
3. CI `test proof · base run` re-checks that the test still fails on merge-base production.

## Mutation testing (decision)

**Not shipped in this change.** The pub package [`mutation_test`](https://pub.dev/packages/mutation_test) can run incremental file lists via `dart pub` with no machine-level install, but it is not practical here yet:

- This repo is a **Melos/pub workspace** with mixed `dart test` and `flutter test` packages; the tool’s default “root `lib/` + `dart test`” assumption does not map cleanly without per-package wiring and long CI time.
- Incremental mode is **per file**, not true changed-line scoping, so a touch to a large `lib/` file still expands many mutants.
- poteto-lite’s borrowed mutator path also does not support Dart.

Ship only the base-run half for FEAT-20261228-014. Revisit mutation as an optional report-only job only if a single-package, time-bounded slice is later approved.

## Required check

In-repo: `do not request review when red` **needs** `test-proof` (same pattern as the other required jobs).

**Branch protection:** GitHub required-status-checks for `test proof · base run` live outside the repo. A human must add that check name in branch protection / rulesets when ready. This document cannot flip that UI.
