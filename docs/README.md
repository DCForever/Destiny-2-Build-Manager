# Documentation map

One place to see **what is live**, **where it is authored**, and **how layers relate**.

This monorepo is **Flutter-only**. Domain law and Obsidian PRDs are the product SSoT; UI chrome work lives under [`ux-redesign/`](./ux-redesign/).

## Layers (one job each)

| # | Layer | Author here | Do not use it for |
| --- | --- | --- | --- |
| 1 | **PRD / product intent** | Obsidian `Projects/Destiny 2 Build Creator/` (Domains, Areas, Destiny Objects). Junction: [`../requirements/`](../requirements/). Git pointer: [`products/README.md`](./products/README.md) | Enforceable IDs, tickets |
| 2 | **Domain law** | [`../specs/domain-business-rules.md`](../specs/domain-business-rules.md), [`domain-acceptance-criteria.md`](../specs/domain-acceptance-criteria.md), [`business-rules.md`](../specs/business-rules.md) | Product narrative, UI chrome |
| 3 | **UI / UX chrome** | [`ux-redesign/`](./ux-redesign/) | Replacing layers 1–2 |
| 4 | **This slice** | Vault `Features/` + Spec Kit **system only** (`specs/dart-NNN-*`) | Replacing layers 1–2 |
| 5 | **Ops / architecture** | [`architecture/README.md`](./architecture/README.md) + living `multiplatform-dart-*.md` | Product law |
| — | **Synergy coverage (static)** | [`synergy/`](./synergy/) — verb scan of entity-store descriptions for Daniel review | Optimizer / UI |
| — | **CI runners / gates** | [`ci/runners.md`](./ci/runners.md), [`ci/measure-1.md`](./ci/measure-1.md), [`ci/test-proof.md`](./ci/test-proof.md) | Product law |
| — | **History** | [`../specs/_archive/`](../specs/_archive/), [`_archive/`](./_archive/) | New work |

**Precedence:** domain law wins on conflict with PRD prose and with feature BRs. When PRD **meaning** changes, update the vault note **and** law IDs in the same change. Vault→law **re-sync of the full packs is a gated follow-on** (product notes are still `draft`).

**Whole-product framing:** [`../PRODUCT.md`](../PRODUCT.md) (purpose, positioning). Visual language: [`../DESIGN.md`](../DESIGN.md). Agent operating rules: [`../AGENTS.md`](../AGENTS.md).

## Change requests

| Layer you are changing | File the CR |
| --- | --- |
| PRD / product intent | Vault note from `Templates/Change Request.md` (`CR-YYYYMMDD-###`) |
| Law, ops, this git doc | GitHub issue template **Docs change request** (`docs-cr`) |

Do **not** invent a parallel PRD tree under git — change the Obsidian note (and domain IDs when meaning changes).

## What agents should open

1. This file.
2. Vault product notes for intent (if `requirements/` is mounted).
3. The three `specs/domain-*.md` / `business-rules.md` files for IDs.
4. [`ux-redesign/`](./ux-redesign/) when UI chrome or area rebuild changes.
5. Active Spec Kit folder — **not** `_archive/`.
