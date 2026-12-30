# CI runners

**Ticket:** FEAT-20261229-058

All Destiny GitHub Actions jobs in [`.github/workflows/`](../../.github/workflows/) run on Daniel's **Surface Book** self-hosted runner — not GitHub-hosted `ubuntu-latest` / `windows-latest`.

| | |
| --- | --- |
| Runner name | `surfacebook-destiny` |
| OS / arch | Windows x64 |
| Labels | `self-hosted`, `windows`, `surfacebook`, `destiny` |
| Service account | Windows Network Service |
| Concurrency | One runner ⇒ jobs queue and run one at a time (do not split jobs further to chase parallelism) |

## Lock

Reusable check: [`scripts/ci/check-surfacebook-runs-on.mjs`](../../scripts/ci/check-surfacebook-runs-on.mjs)  
Allowlist (future exceptions only): [`scripts/ci/surfacebook-runs-on-allowlist.json`](../../scripts/ci/surfacebook-runs-on-allowlist.json)  
Self-test: [`test/ci/check-surfacebook-runs-on.self-test.mjs`](../../test/ci/check-surfacebook-runs-on.self-test.mjs)

Every job in every `*.yml` / `*.yaml` under `.github/workflows` must use the label set above (order-insensitive). The scanner is generic so a future `pr-metadata.yml` is covered when it lands.

## Per-job tooling (not machine-wide)

| Tool | How CI gets it |
| --- | --- |
| Flutter **3.44.9** stable | Pinned `subosito/flutter-action` with `cache: true` (SDK + Pub in runner tool cache) |
| gitleaks **8.30.1** | Windows x64 zip downloaded into the job workspace with SHA-256 verification |
| Node 22 | `actions/setup-node` where a job needs a pinned Node (machine also has Node) |

Do **not** install Flutter machine-wide on the Surface Book.

## Hygiene

- `actions/checkout` with `clean: true` and `persist-credentials: false`
- Workflow `permissions: contents: read` (and `pull-requests: read` where present)
- No `pull_request_target`

## Machine prerequisites

Known already on the Surface Book: Git (Git Bash), Node.js, Python 3.12, PowerShell 7, .NET SDK 8, Go.

CI assumes from that set (no extra machine installs):

- Git Bash as the job `shell: bash`
- `curl` (Git for Windows / Windows)
- `pwsh` for Expand-Archive of the gitleaks zip
- GNU `realpath -e` from Git for Windows MSYS (ownership-guard self-test)

**None** beyond the known list.
