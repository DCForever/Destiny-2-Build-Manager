# UI polish — audit

Walked Windows host primary screens with fixture data only (widget tests + golden baselines). Each finding cites the key task it serves. Low-risk fixes only in this pass; write/auth/route/CI deferred.

**Key tasks:** (1) browse/filter builds (2) open build + DIM link (3) optimize armor local (4) browse catalog (5) Bungie sign-in / inventory

## Fixed this pass

| ID | Finding | Task | Fix |
| --- | --- | --- | --- |
| F1 | Narrow Builds (~720w): `BuildsMockWeaponTable` / armor rows `RenderFlex` overflow (fixed-width slot + note + status) | 1, 2 | Flex + ellipsis rows in `builds_mock_gear_tables.dart` |
| F2 | Narrow Catalog: `_FacetGroupInline` `Row` wider than pane → filter strip overflow | 4 | `Wrap` instead of `Row` in `catalog_filter_bar.dart` |
| F3 | User-facing copy still said “Daniel's call” on Re-optimize hint | 1, 2, 3 | Replaced with “Re-optimize is not available yet.” |
| F4 | Re-optimize tab/hint visible while feature does not work | 1, 2, 3 | Hidden via `kBuildsShowReoptimizeTab` (Daniel 2026-12-05 12:11 PM PT) |

## Deferred (not low-risk / out of recipe)

| ID | Finding | Task | Why deferred |
| --- | --- | --- | --- |
| D1 | Apply-to-character disabled reasons can be dense beside action row | 2, 5 | Copy/layout near write path — keep confirmations untouched |
| D2 | Sets delete / optimize confirm dialogs — no golden yet | — | Destructive path; visual-only later |
| D3 | BuildsLibraryPage / SynergiesLibraryPage not on Windows rail | — | Deleted FEAT-20261224-002 (unmounted dead UI) |
| D4 | (resolved) Pixel goldens now assert in CI with Ahem + fixed DPR/size + no live network images | — | See harness; regenerate via `--update-goldens` on Linux |
| D5 | Long matrix load / empty matrix honesty only lightly covered | 1 | Needs matrix fixture file path inject; follow-up |
| D6 | Text scaling / 200% text — not systematically walked | all | Follow-up pass |
| D7 | Keyboard focus order on filter dropdowns | 1, 4 | Needs dedicated a11y pass |
| D8 | Catalog empty → Settings CTA contrast | 4, 5 | Restyle-adjacent; log only |

## Restyle ideas (do not ship this run)

| ID | Idea | Task |
| --- | --- | --- |
| R1 | Builds dual-pane: collapse detail under ~900w into stack / full-width detail | 1, 2 |
| R2 | Soften MOCK-UP banner once production matrix is default | 1 |
| R3 | Filter chip density / icon-only vs label at narrow | 4 |
| R4 | Settings card visual hierarchy (OAuth first without Card chrome rethink) | 5 |
| R5 | (resolved) Re-optimize: hide until it works — `kBuildsShowReoptimizeTab = false` | 3 |

## Safety check (unchanged)

- Sign in / Sign out on Settings remain visible Filled/Outlined buttons.
- Apply to character stays distinct; disabled reason still shown.
- No auth, write client, route, delete, or `.github/` edits in this pass.
- Fixtures only; no personal DIM inventory.

## Counts

| | |
| --- | --- |
| Fixed | 4 |
| Deferred | 7 |
| Restyle ideas | 4 (R5 resolved) |
| Golden PNGs | 10 |
| Screens inventoried | 24 primary + 5 other/legacy |
