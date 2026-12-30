# PR metadata workflow

**Ticket:** FEAT-20261229-046  
**Workflow:** [`.github/workflows/pr-metadata.yml`](../../.github/workflows/pr-metadata.yml)  
**Companion:** [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) (full CI — code-change events only)  
**Split guard:** [`scripts/ci/check-pr-metadata-split.mjs`](../../scripts/ci/check-pr-metadata-split.mjs) · self-test [`test/ci/check-pr-metadata-split.self-test.mjs`](../../test/ci/check-pr-metadata-split.self-test.mjs)

## Why

Measured 2026-12-28: half of CI runs (15/30) and ~half of runner-minutes repeated the same commit because `ci.yml` listened to `pull_request` types `labeled`, `unlabeled`, and `edited`. Applying `risk/ci-runner` or editing a ProjectTracker ticket line must re-gate **metadata**, not rebuild Flutter.

## Triggers

| Workflow | `pull_request` types | `push` |
| --- | --- | --- |
| `ci.yml` | `opened`, `synchronize`, `reopened`, `ready_for_review` | `main` / `master` |
| `pr-metadata.yml` | those four **plus** `edited`, `labeled`, `unlabeled` | — |

`pr-metadata.yml` uses concurrency group `pr-metadata-${{ github.event.pull_request.number }}` with `cancel-in-progress: true`. Full CI cancellation is a separate ticket.

## Jobs

| Job | What it checks |
| --- | --- |
| `pr metadata · labels title body` | ProjectTracker ticket; Measure 1 size/risk (with `PR_LABELS`); `risk/ci-runner` gate; test-proof **exemption-label** re-gate (no Flutter); split self-test |

Permissions: `contents: read`, `pull-requests: read`. No `pull_request_target`. Title/body are read from `$GITHUB_EVENT_PATH` inside Node — never interpolated into `run:`.

## Test-proof split

- **Flutter red-first proof** stays in `ci.yml` (`test proof · base run`). It reads labels from `$GITHUB_EVENT_PATH` (no `github.event.pull_request.labels` expression in `ci.yml`).
- **Exemption label decision** also runs in `pr-metadata.yml` via [`scripts/ci/check-test-proof-exemption-labels.mjs`](../../scripts/ci/check-test-proof-exemption-labels.mjs) so adding `refactor-only` / `risk/test-exemption` / `golden-change` after open still re-gates without waking Flutter CI.

See [`test-proof.md`](./test-proof.md).
