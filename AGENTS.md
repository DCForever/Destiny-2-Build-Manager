# Agent guide — monorepo root

Flutter-only monorepo. Read the stack guide for the area you change.

| Area | Path | Agent guide |
| --- | --- | --- |
| Dart / Flutter / Jaspr | [`flutter/`](flutter/) | [`flutter/AGENTS.md`](flutter/AGENTS.md) |
| Shared product / domain | [`specs/`](specs/), [`docs/`](docs/) | this file + [`docs/README.md`](docs/README.md) |

`CLAUDE.md` at repo root is `@AGENTS.md` (this file).

## Shared agent rules (Layer 1)

Rules for any agent working in this repo (Copilot, Inkling, agy, Cursor, or a Grok Bot).

### Before coding
- State the goal and the smallest change that meets it in 1-2 sentences before editing.
- Keep each PR small and focused on one change.

### Safety
- Never read or print .env, anything under H:\Secrets, tokens, or API keys.
- Never copy, move, or delete files on D:, E:, Z:, or the NAS without Daniel's live OK.
- Never force-push. Never merge from a coding session (merges go through the PR merge gate after CI + Skeptic GREEN).
- If a change deletes or moves user data, migrates stored data, or touches auth or network listeners, stop and flag it for per-PR review by Daniel.

### Commit and PR contract
Every commit message and PR body states:
1. Why the change is made.
2. What changed.
3. The exact verification command and its result.
4. Any edits to tests, called out plainly.
5. The ticket: FEAT-YYYYMMDD-### or BUG-YYYYMMDD-###, or a line no-ticket: <reason>.

### Definition of done
- Local tests or a manual feature run verify the edit while coding.
- A PR is done and mergeable only when, on its exact head SHA:
  - CI is green (0 failed, 0 skipped).
  - For bot-driven PRs: Skeptic has given GREEN on that SHA, and the merge ask restates the goal, lists each pre-defined validation check with its result, and links directly to proof (CI run, test log, screenshot, or artifact) - "CI green" alone is not proof.
  - For Daniel-driven sessions: Skeptic review is optional and may be bypassed when Daniel is driving and reviewing the change directly; green CI on the head SHA and direct verification proof still apply.
- Any new commit voids earlier CI and Skeptic GREEN results.

### ProjectTracker (repo-local copy)
- Read the repo's local ProjectTracker copy at docs/projecttracker/ (Status.md and the FEAT/BUG ticket) before starting, when it exists. Do not rely on machine-specific vault paths.
- Refresh the local copy with scripts/sync-projecttracker.ps1: pass -Source <path to this project's ProjectTracker folder>, or set the PROJECTTRACKER_DIR environment variable to that folder. The destination defaults to docs/projecttracker. The script only copies; it never deletes or moves.

## Layout

Dart/Melos under `flutter/`; shared docs/Spec Kit at monorepo root (`docs/`, `specs/`, `.specify/`). **Enforced:** `node scripts/ci/check-monorepo-layout.mjs` (CI). There is no Node web product app in this repo.

Root [`package.json`](package.json) is minimal (`type: module`) for Node-based CI scripts under `scripts/ci` and `scripts/synergy`. Dart commands: **cwd = `flutter/`**.

## High-level product requirements (Obsidian)

Working product descriptions live in the **ProjectTracker** vault (not duplicated under `docs/products/`).

| | |
| --- | --- |
| Soft link | [`requirements/`](requirements/) → ProjectTracker vault |
| Recreate | `pwsh -File scripts/link-projecttracker-requirements.ps1` |
| **Read first for intent/scope** | `requirements/Projects/Destiny 2 Build Creator/` |
| Git pointer | [`docs/products/README.md`](docs/products/README.md) |

**Doc layers:** [`docs/README.md`](docs/README.md). Law: three `specs/domain-*.md` / `business-rules.md`. Shipped Spec Kit history: [`specs/_archive/`](specs/_archive/) — do not extend.

## Domain & feature rules

When **planning** or **implementing** product behavior:

1. **Read first** (domain wins on conflict): vault intent (if mounted) → [`specs/domain-business-rules.md`](specs/domain-business-rules.md) (`DBR-*`) → [`specs/domain-acceptance-criteria.md`](specs/domain-acceptance-criteria.md) (`DAC-*`) → [`specs/business-rules.md`](specs/business-rules.md) (`BR-*`).
2. **Update those docs in the same change** when you ship or decide a product rule not already captured. Do not leave rules only in commits or chat.
3. Pure UI polish stays out of domain P1/P2 gates unless it encodes product semantics.
4. New system slices: `specs/dart-*`; product: `specs/046-*`+. Align with DBR/DAC. Index: [`specs/README.md`](specs/README.md).

## UI surfaces

When changing user-visible UI (screens, tabs, modals, flows, gates): update domain rule wording in the specs above when product semantics change. Multi-platform hosts share the same DBR/DAC — do not fork rules per platform. UI/UX redesign work uses [`docs/ux-redesign/`](docs/ux-redesign/README.md).

## Spec Kit vs UI/UX

- Spec Kit (`.specify/`, live `specs/`): **non-UI / system** work. **D-LANES:** UI/UX uses [`docs/ux-redesign/`](docs/ux-redesign/README.md). Split features that need both. See [`docs/multiplatform-dart-port-decisions.md`](docs/multiplatform-dart-port-decisions.md).
- Default feature git base: `.specify/extensions/git/git-config.yml` (`base_branch`). Numbering: [`specs/_numbering.json`](specs/_numbering.json).

## Decisions

Structural layout decisions belong in ProjectTracker and, when durable for the port, [`docs/multiplatform-dart-port-decisions.md`](docs/multiplatform-dart-port-decisions.md).

## CodeGraph (query the graph before grep or full-file reads)
This repo is indexed by CodeGraph (local, .codegraph/). Before grep/find or reading whole files to
find or understand code, call the MCP tool `codegraph_explore` with a question or symbol/file names
(CLI fallback: `codegraph explore "<query>"`). It returns the relevant line-numbered source, call
paths, and what depends on a symbol. Use grep/Read only for a detail it missed, or for files it
doesn't index (PowerShell, shell, Markdown, JSON/YAML, XAML, .elyx). If a response starts with a
stale-file warning, Read those named files. If the index is missing, run `codegraph init`.
Set `DO_NOT_TRACK=1` (telemetry and update check off). Pinned version: v1.6.7.
