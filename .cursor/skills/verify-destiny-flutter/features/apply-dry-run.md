# Apply (DRY-RUN)

## Sub-features

- Resolve active Warlock target character label on build detail (`Applies to: Warlock <light> · …<last4>`).
- Trigger **Apply to character** (`builds_apply_to_character`) for a build that already has a persisted Fill In plan (`fill_in/missing_by_build.json`).
- Execute the real `runBuildsMockApplyToCharacter` → `applyToCharacter` pipeline: fetch character/vault state, compute vault-to-character transfers for planned items sitting in the vault, and dispatch bulk `EquipItems` (or per-slot `EquipItem` fallback).
- Render in-app apply summary (`8 applied, 0 failed`) while proving via the verification boundary (`lib/main_verify.dart`) that **zero** real Bungie network requests were sent and **zero** files in `VERIFY_DATA_DIR` were mutated.

## How to get to it (user POV)

1. Open the app (`Builds` tab is selected by default on the left navigation rail).
2. Click a build row that has a saved Fill In plan (in fixture `warlock_matrix.json`, row 0 is **Starfire Protocol Solar**, `matrix_0`).
3. Confirm the **Apply to character** button is enabled and the target character line (`Applies to: Warlock 2010 · …4821`) is visible.
4. Click **Apply to character**.
5. Read the resulting status text (`builds_apply_result`) showing applied/failed counts (`8 applied, 0 failed`).

## Driving it with Flutter Driver

Seed mode: `apply-dry-run` (copies `warlock_matrix.json`, `dim_armor_inventory.csv`, `dim_weapons_inventory.csv`, and `missing_by_build.json` into `VERIFY_DATA_DIR`, and serves `verify_profile_fixture.json` through the dry-run `BungieHttpTransport`).

```bash
SKILL=".cursor/skills/verify-destiny-flutter"
STATE="/tmp/verify-state-apply"
EVIDENCE="/opt/cursor/artifacts/verify-apply-dry-run"

"$SKILL/scripts/launch.sh" --state-dir "$STATE" --evidence-dir "$EVIDENCE" --mode apply-dry-run
"$SKILL/scripts/doctor.sh" --state-dir "$STATE"
"$SKILL/scripts/drive.sh" --state-dir "$STATE" --journey apply-dry-run
"$SKILL/scripts/cleanup.sh" --state-dir "$STATE" --remove-data-dir
```

Real widget keys exercised (`flutter/apps/windows_host/lib/builds_mock/`):

- `new_ui_nav_rail` — root New UI shell navigation rail ready check.
- `builds_list_section` — builds list container (`builds_mock_page.dart`).
- `builds_row_matrix_0` — first Warlock build row (`builds_mock_page.dart`).
- `builds_detail_view` — build detail pane (`builds_mock_page_build_detail.dart`).
- `builds_apply_target_label` — resolved target character label (`Applies to: Warlock 2010 · …4821`).
- `builds_apply_to_character` — **Apply to character** button.
- `builds_apply_result` — post-apply summary (`8 applied, 0 failed`).

Evidence produced in `$EVIDENCE`:

- `01_builds_list.png`, `02_apply_before.png`, `03_apply_after.png`.
- `verify_audit.jsonl` — every intercepted `BungieHttpTransport` call with `network_sent: false` (reads: `GetMembershipsForCurrentUser`, `GetProfile`; intercepted dry-run writes: `TransferItem` for vault items `9000000000000001` and `9000000000000007`, plus `EquipItems` for all 8 planned item instance IDs).
- `apply-dry-run_report.json` — UI text before/after, intercepted write list, `network_sent_count == 0`, `blocked_bungie_http_count == 0`, and `mutated_data_files == []`.

## Apply planner/executor replay (standing check)

For the Nov 23 Warlock failure classes (PRs 69–74), run the mocked standing replay (no Bungie network) as the standard Apply check:

```bash
cd flutter/packages/app
dart test test/apply_nov23_warlock_replay_test.dart
```

See the **Apply planner/executor replay** section in [`../SKILL.md`](../SKILL.md) for the 8 scenario assertions and write-surface negative check. This does **not** replace the UI dry-run journey above; it proves planner/executor outcomes against mocked inventory + manifest.

## Gotchas

- **No built-in UI dry-run mode in production:** `applyToCharacter` (`flutter/packages/app/lib/src/equip/apply_to_character.dart`) has no dry-run flag or preview dialog — clicking **Apply to character** in production immediately sends live `TransferItem` and `EquipItems` POSTs. Dry-run safety here is enforced at the existing production network boundary (`BungieHttpTransport` injected into `HostBootstrap.open` in `lib/main_verify.dart`) plus a fail-closed `HttpOverrides.global` that rejects any non-loopback socket. Never run this journey against `lib/main.dart` or `lib/main_mcp.dart` with real OAuth credentials.
- **Precondition: Fill In plan must match fixture instance IDs:** `builds_apply_to_character` is disabled when `fill_in/missing_by_build.json` has no applied items for the selected build or when OAuth sign-in is absent. The `apply-dry-run` seed mode writes `missing_by_build.json` with synthetic instance IDs `9000000000000001`–`9000000000000008` matching `verify_profile_fixture.json`.
- **Two items deliberately start in vault:** In `verify_profile_fixture.json`, `9000000000000001` (Helmet) and `9000000000000007` (Energy weapon) live in `profileInventory` (vault) while the other 6 live in `characterInventories`, so dry-run proves both `TransferItem` and `EquipItems` code paths execute.
- **Orbitron is bundled offline:** Display titles use the package `fonts:` family (Medium + SemiBold). Startup must not attempt `fonts.gstatic.com` for Orbitron; any residual non-loopback HTTP is still blocked and logged as `blocked_other_http` (never `blocked_bungie_http`).
