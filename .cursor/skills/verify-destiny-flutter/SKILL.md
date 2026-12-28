---
name: verify-destiny-flutter
description: Launch, health-check, drive, and capture end-to-end verification evidence for the Destiny 2 Build Creator Flutter desktop app (flutter/apps/windows_host, package destiny2_windows_host) on Linux desktop under Xvfb using Flutter Driver and an offline dry-run Bungie boundary. Use whenever verifying Flutter UI flows, Apply dry-run, Fill In, Builds library, Settings, or feature-toggle changes without touching live Bungie APIs or user data.
---

# Verify Destiny 2 Flutter Desktop App

End-to-end verification harness for `flutter/apps/windows_host` (`destiny2_windows_host`) on a headless Linux desktop VM (Xvfb + Flutter Linux runner + `flutter_driver`).

## Hard Safety Guarantees

- **Zero live Bungie network traffic:** `lib/main_verify.dart` installs a fail-closed `HttpOverrides.global` that rejects and logs every non-loopback HTTP/HTTPS connection and forces `followRedirects = false` on loopback requests, and injects a dry-run `BungieHttpTransport` into the real production `HttpBungieProfileClient` + `HttpBungieWriteClient` via `HostBootstrap.open(...)`.
- **Zero Bungie writes:** `TransferItem`, `EquipItem`, `EquipItems`, and `InsertSocketPlugFree` are intercepted at `BungieHttpTransport` before any socket opens (`network_sent: false`) and recorded as JSONL in `verify_audit.jsonl`.
- **Zero OAuth secrets or user data:** Auth uses in-memory `MemoryTokenStore` + `MemoryClientCredentialStore` with non-secret synthetic tokens, and `StorageRoot` is pinned to an isolated temp dir created by `launch.sh` under `${TMPDIR:-/tmp}/verify-destiny.XXXXXX` stamped with `.verify-destiny-owned`. Both `main_verify.dart` and `cleanup.sh` refuse any directory lacking a valid ownership marker. Never point `VERIFY_DATA_DIR` at a developer's real AppData/home directory.

## Launch

`launch.sh` creates a fresh isolated data directory via `mktemp -d "${TMPDIR:-/tmp}/verify-destiny.XXXXXX"` (or refuses any caller `--data-dir` that already exists or sits outside that prefix), seeds it via `seed-data.sh`, writes the session ID to `.verify-destiny-owned`, starts an isolated `Xvfb` display, launches `flutter run -d linux -t lib/main_verify.dart`, waits for the VM Service URI, and **does not succeed until the app is actually usable** (`check_driver_ready.dart` confirms `driver.checkHealth() == ok` AND `new_ui_nav_rail` is present).

```bash
SKILL=".cursor/skills/verify-destiny-flutter"
STATE="/tmp/verify-state-apply"
EVIDENCE="/opt/cursor/artifacts/verify-apply-dry-run"

"$SKILL/scripts/launch.sh" \
  --state-dir "$STATE" \
  --evidence-dir "$EVIDENCE" \
  --mode apply-dry-run
```

- **Seed modes (`--mode`):**
  - `apply-dry-run` (default) — seeds `warlock_matrix.json`, DIM Armor + Weapons CSV caches, and `fill_in/missing_by_build.json` matching `fixtures/verify_profile_fixture.json`, with `VERIFY_FIXTURE_SESSION=1`.
  - `fill-in` — seeds `warlock_matrix.json` and DIM Armor + Weapons CSV caches, with no `missing_by_build.json` or `optimize_by_build.json`.
  - `builds-library` — seeds `warlock_matrix.json` and source CSVs with no pre-seeded Fill In plan.
  - `dim-csv-import` — seeds `warlock_matrix.json` and source CSVs under `seed_sources/` with an empty `fill_in/` cache.
- **Ready signal:** `launch.sh` prints `LAUNCH_OK vm_url=... display=... app_pid=... wrapper_pid=... xvfb_pid=...` only after `check_driver_ready.dart` reports `driver_ready: ok (health=ok, new_ui_nav_rail=present)`.
- **Teardown:** always run `cleanup.sh --state-dir "$STATE"` after every run (including failed runs); see **Cleanup** below.

## Doctor

One read-only health check that verifies every precondition before driving:

```bash
"$SKILL/scripts/doctor.sh" --state-dir "$STATE"
```

Checks performed (read-only; exits non-zero if any check fails):

1. **Processes up:** `xvfb`, `flutter_wrapper`, and `app_binary` PIDs recorded in `$STATE/session.env` are all alive.
2. **Right build:** built binary `flutter/apps/windows_host/build/linux/x64/debug/bundle/destiny2_windows_host` exists, is not older than `lib/main_verify.dart`, and matches the session's `lib/main_verify.dart` target + git HEAD.
3. **Port ours:** the VM Service loopback TCP port from `VM_URL` is owned by a PID inside our session's process tree (verified via `lsof`, with `ss` fallback).
4. **Driver usable:** `check_driver_ready.dart` connects to `VM_URL`, asserts `checkHealth() == ok`, and sees `new_ui_nav_rail`.
5. **Offline boundary clean:** `verify_audit.jsonl` has `network_sent == true` count `0` and `blocked_bungie_http` count `0`.

## Drive

Run a user-POV journey through real Flutter Driver (`flutter_driver`) interactions against `VM_URL`:

```bash
"$SKILL/scripts/drive.sh" --state-dir "$STATE" --journey apply-dry-run
```

Available journeys (see [`features/README.md`](features/README.md) for per-feature keys, steps, and gotchas):

- `apply-dry-run` — opens `builds_row_matrix_0`, asserts target character label (`builds_apply_target_label`), taps `builds_apply_to_character`, asserts `builds_apply_result` (`8 applied, 0 failed`), verifies intercepted dry-run `TransferItem` + `EquipItems` with `network_sent_count == 0` and `mutated_data_files == []`.
- `fill-in` — opens `builds_row_matrix_0`, taps `builds_fill_in_button`, verifies `builds_optimize_toast`, confirms `fill_in/missing_by_build.json` and `fill_in/optimize_by_build.json` are created with zero Bungie calls.
- `builds-library` — asserts `builds_count` (`Showing 3 of 3 builds`), filters via `builds_search_field` (`Nezarec` → `Showing 1 of 3 builds`), opens `builds_row_matrix_1`, confirms `builds_detail_view`, navigates back via `builds_detail_back`.
- `dim-csv-import` — navigates to Settings (`settings_page`), scrolls the `ListView` to the DIM CSV cards, types fixture CSV paths into the source fields, imports Armor + Weapons, and asserts `fill_in/` cache files (see [`features/dim-csv-import.md`](features/dim-csv-import.md)).

### Harness selector rules

- Always prefer stable `ValueKey`s (`find.byValueKey(...)`) or semantics labels (`find.bySemanticsLabel(...)`) over screen coordinates.
- For lazy `ListView` screens such as `SettingsPage`, use `driver.scrollUntilVisible(listFinder, itemFinder, dyScroll: -200)` instead of `driver.scrollIntoView`.
- Never call internal controllers/setters to simulate user clicks, and never weaken an assertion to make a broken precondition pass.

## Evidence

Pass `--evidence-dir /opt/cursor/artifacts/<run-name>` to `launch.sh` so all artifacts land outside `$STATE` and `$DATA` and survive cleanup.

Every journey captures:

1. **Before/after screenshots** (`01_*.png`, `02_*.png`, `03_*.png`) captured via `driver.screenshot()`.
2. **Structured JSON report** (`<journey>_report.json`) recording:
   - exact UI text read before and after the user action,
   - filesystem diff of `VERIFY_DATA_DIR` (`mutated_data_files`, SHA-256 + byte size before/after),
   - parsed audit summary (`network_sent_count`, `blocked_bungie_http_count`, `blocked_other_http_count`, `bungie_read_count`, `bungie_write_count`, and every intercepted write endpoint + request payload).
3. **Network & write audit log** (`verify_audit.jsonl`) emitted directly by `lib/main_verify.dart`:
   - `kind: "bungie_transport"` entries for every `BungieHttpTransport` call (`network_sent: false`),
   - `kind: "blocked_http"` entries for any non-loopback socket attempted by Dart/Flutter (e.g. blocked `fonts.gstatic.com` requests).

### Proving dry-run by observation

For `apply-dry-run`, verify all four checks in `apply-dry-run_report.json` and `verify_audit.jsonl`:

- `network_sent_count == 0` (no transport request touched the network).
- `blocked_bungie_http_count == 0` (no fallback HTTP attempt tried to reach `bungie.net`).
- `bungie_writes` contains the expected `TransferItem` (for vault items) and `EquipItems` calls with `network_sent: false`.
- `mutated_data_files == []` (no file in `VERIFY_DATA_DIR` was created, modified, or deleted).

### Mocking rule

Mocks/stubs are permitted **only** at existing production boundaries (`BungieHttpTransport` + `TokenStore` + `ClientCredentialStore` passed into `HostBootstrap.open`, plus `HttpOverrides.global`). Never mock widget state, controllers, or domain logic inside the running app.

## Cleanup

Kill **only** the exact PIDs recorded in `$STATE/session.env` (`app_pid`, `wrapper_pid`, `xvfb_pid`, plus children of `wrapper_pid`). **Never** kill processes by name (`pkill`/`killall`). Evidence under `--evidence-dir` is intentionally preserved.

When `--remove-data-dir` is passed, `cleanup.sh` deletes `DATA_DIR` **only** if it is a real directory (not a symlink), resolves via `realpath` under `${TMPDIR:-/tmp}/verify-destiny.*`, and contains a non-symlink `.verify-destiny-owned` file matching `SESSION_ID`. Otherwise it refuses, exits non-zero, and deletes nothing.

```bash
"$SKILL/scripts/cleanup.sh" --state-dir "$STATE" --remove-data-dir
```

`cleanup.sh` prints `CLEANUP_OK evidence_dir=<path> surviving_files=<N>` and exits non-zero if any recorded PID is still alive or if the evidence directory lost its files. Always run `cleanup.sh` after failed attempts before starting a new launch.

## Feature Toggles

Every **new feature** in this repository ships behind an on/off toggle (bug fixes do not require a toggle). When verifying any feature guarded by a toggle:

1. Run the verification journey with the toggle **OFF** first — capture before/after evidence proving existing behavior is unchanged and the new surface stays hidden/inert.
2. Run the verification journey with the toggle **ON** — capture before/after evidence proving the new feature works end-to-end, respects all offline/dry-run safety assertions, and produces only expected data-dir side effects.
3. Save both runs under separate evidence directories (e.g. `verify-<feature>-toggle-off/` and `verify-<feature>-toggle-on/`) and link both in the PR summary.

## Helpers

All helper scripts live under `.cursor/skills/verify-destiny-flutter/scripts/` and are executable:

| Script | Invocation | Purpose |
| --- | --- | --- |
| `seed-data.sh` | `.cursor/skills/verify-destiny-flutter/scripts/seed-data.sh <empty-data-dir> [apply-dry-run\|fill-in\|builds-library\|dim-csv-import]` | Populates an isolated empty `VERIFY_DATA_DIR` from `fixtures/` without touching real user paths. |
| `launch.sh` | `.cursor/skills/verify-destiny-flutter/scripts/launch.sh --state-dir <dir> --evidence-dir <dir> [--data-dir <nonexistent-path>] [--mode <mode>] [--timeout 120]` | Creates isolated data dir under `${TMPDIR:-/tmp}/verify-destiny.*` (or refuses existing path), seeds data, stamps `.verify-destiny-owned`, starts Xvfb, runs `lib/main_verify.dart`, waits for `check_driver_ready.dart`, writes `$STATE/session.env`. |
| `doctor.sh` | `.cursor/skills/verify-destiny-flutter/scripts/doctor.sh --state-dir <dir>` | Read-only check: processes alive, binary matches repo, VM Service port owned by session tree, Flutter Driver healthy, audit log clean. |
| `drive.sh` | `.cursor/skills/verify-destiny-flutter/scripts/drive.sh --state-dir <dir> --journey <apply-dry-run\|fill-in\|builds-library\|dim-csv-import>` | Drives the named journey via `drive_journey.dart` and writes screenshots + `<journey>_report.json` to `$EVIDENCE_DIR`. |
| `cleanup.sh` | `.cursor/skills/verify-destiny-flutter/scripts/cleanup.sh --state-dir <dir> [--remove-data-dir]` | Kills only PIDs in `$STATE/session.env`, removes `DATA_DIR` only if real dir under `${TMPDIR:-/tmp}/verify-destiny.*` with matching `.verify-destiny-owned`, and verifies evidence files survive. |
| `test_ownership_guards.sh` | `.cursor/skills/verify-destiny-flutter/scripts/test_ownership_guards.sh` | Self-test (also run in CI) proving `cleanup.sh` refuses `$HOME`, `/`, repo root, unmarked dir, symlink, and wrong session id, and `launch.sh` refuses non-empty existing dirs. |
| `check_driver_ready.dart` | `dart run --packages=flutter/.dart_tool/package_config.json .cursor/skills/verify-destiny-flutter/scripts/check_driver_ready.dart <vm-service-url> [timeout-sec]` | Connects via `FlutterDriver.connect`, checks `health == ok` and `new_ui_nav_rail`. |
| `drive_journey.dart` | `dart run --packages=flutter/.dart_tool/package_config.json .cursor/skills/verify-destiny-flutter/scripts/drive_journey.dart <vm-url> <journey> <data-dir> <evidence-dir> <audit-log>` | Executes user-POV Flutter Driver steps, captures screenshots, diffs `VERIFY_DATA_DIR`, and parses `verify_audit.jsonl`. |

## Environment Prerequisites (Linux VM)

The Linux desktop runner (`flutter/apps/windows_host/linux/`) requires standard Flutter Linux desktop build packages plus `xvfb` and `lsof`. On Ubuntu 24.04 with clang-18:

```bash
sudo apt-get update && sudo apt-get install -y \
  clang cmake ninja-build pkg-config \
  libgtk-3-dev libsqlite3-dev libjsoncpp-dev libstdc++-14-dev \
  xvfb lsof
```

*(Note: package installation was verified on this cloud VM; exact distro package names are unverified on other Linux targets until run there.)*

## Apply planner/executor replay (standing check)

Standing verification for Daniel’s Nov 23, 2026 Warlock Apply failure classes (fixes in PRs 69–74). This is a **mocked** Dart unit replay — no Bungie network, OAuth, or live writes. Use it as the standard Apply planner/executor check before asking anyone to re-test Apply by hand.

```bash
cd flutter/packages/app
dart test test/apply_nov23_warlock_replay_test.dart
```

What it covers (each scenario asserts pass/fail against the mocked inventory + manifest):

1. Vault / full character bucket — make-room eviction of an unlocked unequipped item then equip; locked-full bucket reports `Character slot full; no unlocked item to move` (not “tried to free a slot”).
2. Subclass plugs (Nova Warp, Empowering Rift, Chaos Accelerant, Feed the Void) accepted via plug-set allow lists — not `Does not fit`.
3. Fragments (Echo of Harvest, Echo of Undermining) find sockets from target aspect `fragmentCapacity`.
4. Armor energy — Empty Mod Socket outgoing cost is 0 (no `Armor energy cost unknown`); genuine over-budget mods report `Not enough armor energy`.
5. Stat/tuning mods (`+Class / -Melee`) resolve to the tuning socket.
6. Cosmetics — Cruelty Song planned once; locked Electro-Brass → `Not unlocked`; unlocked ornament inserts.
7. Already-desired plugs → `Already set` with zero `InsertSocketPlugFree` calls.
8. Exotic labels format once (`Exotic weapon`, `Stay Frosty (Exotic weapon)`) — never stacked suffixes.
9. Negative write-surface assert — planned/executed kinds are only transfer / equip / equipItems / insertSocketPlugFree (no dismantle/delete).

Pair with the UI dry-run journey (`drive.sh --journey apply-dry-run`) when you need end-to-end evidence that the host boundary also sends zero live Bungie writes. The replay above is the standing **planner/executor** proof for the Nov 23 failure classes.

## Feature Map

See [`features/README.md`](features/README.md) for per-feature user flows, widget keys, and known gotchas.
