# destiny2_windows_host (DART-019…039)

**Flutter Windows** host for Destiny 2 Build Creator multiplatform port.

## What it does

- Resolves **StorageRoot** via path_provider application-support (not repo `.cache`)
- Opens a **single** Drift `AppDatabase` at `app.db`
- **Shell (UX rebuild):** nav destinations match `Destiny2WindowsApp.navLabels` in `lib/app.dart`: **Catalog · Sets · Builds · Settings**. In-game Loadouts shell retired; Synergy returns via the redesign workflows (`area-ux-redesign` → `area-implement`). See monorepo `docs/ux-redesign/README.md`.
- **Settings** (active production surface):
  - Public+PKCE **OAuth** (loopback; tokens in secure storage — not SQLite)
  - **Inventory sync** card: Sync now → full-replace into Drift; busy/error UX; 60s freshness label
  - Manifest status (cached / remote / stale / entity cache)
  - Theme (Neutral light default / Neutral dark)
- Design system: `destiny2_ui_tokens` + `destiny2_ui_flutter` (unchanged during strip)
- Legacy area page code may still exist under `lib/` for rebuild reference / direct page tests; it is **not** mounted in the shell
- **No CLIENT_SECRET**

## Run

### Bungie OAuth (required for Sign in)

The Windows host uses **Public + PKCE** and a **loopback** callback (not a server-held Confidential client).

| | DIM-style Confidential | Flutter Windows host |
|--|------------------------|----------------------|
| Client type | **Confidential** | **Public** |
| Redirect | Server callback (app-specific) | `https://127.0.0.1:8765/callback` |
| Secret | `BUNGIE_CLIENT_SECRET` on server | **Never** ship a secret |
| Refresh token | Yes (~90 days) — multi-day session | **No** (Bungie Public policy) — live access ~1h |
| After access expires | Silent refresh | Re-sign-in for **Sync / live API** only; **Catalog Owned uses local DB** |

**Why not like DIM?** DIM uses a **Confidential** Bungie app (server-held secret + refresh). This host is Public+PKCE by design (no secret on device). That is not a mapping bug — Bungie docs state Public clients do not receive `refresh_token`.

**Potential switch to Confidential desktop:** implications (secret risk, gates, UX) and Flutter implementation options (operator env secret vs local helper vs BFF) are recorded in monorepo [`docs/flutter-confidential-desktop-oauth-note.md`](../../../docs/flutter-confidential-desktop-oauth-note.md). Not the default path; ADR required before shipping.

1. Create a **second** application at <https://www.bungie.net/en/Application> (or a dedicated Public app).
2. OAuth type: **Public**.
3. Redirect URL: **`https://127.0.0.1:8765/callback`** (exact string — **https**, not http).
4. Use that app’s **Client Id** and API key for `--dart-define` / `.env.windows.local`.
5. Do **not** reuse a Confidential server redirect (`:3000/api/auth/callback`).
6. First browser visit may warn about a **self-signed certificate** (`certs/loopback-*.pem`). Choose Advanced → continue to 127.0.0.1 (local OAuth only).
7. `.\run-windows.ps1` auto-generates missing `certs/loopback-cert.pem` + `loopback-key.pem` via `openssl` + `certs/loopback.cnf` (Git for Windows openssl is fine). The private key is gitignored.

### Launch

```powershell
cd F:\Destiny2BuildCreator\flutter\apps\windows_host
flutter pub get
flutter run -d windows `
  --dart-define=BUNGIE_API_KEY=your_public_api_key `
  --dart-define=BUNGIE_CLIENT_ID=your_public_client_id `
  --dart-define=BUNGIE_REDIRECT_URI=https://127.0.0.1:8765/callback
```

Or fill gitignored `.env.windows.local` (Public app client id + API key; **no** secret required) and run `.\run-windows.ps1`.

Then: **Catalog** (weapons) or Settings → confirm **Redirect URI** shows `https://127.0.0.1:8765/callback` → Sign in → accept cert warning if prompted → **Sync now**.

### Windows path length (worktrees)

Deep worktree paths break MSBuild for plugins (e.g. `flutter_secure_storage_windows` **MSB3491** / missing `.tlog`) when paths exceed Windows **MAX_PATH 260**.

**Fix:** short junctions via monorepo scripts, then build from the short path:

```powershell
# From monorepo root
pwsh -File scripts/link-worktree-env.ps1
pwsh -File scripts/link-worktree-windows-build.ps1 -CleanLongBuilds

cd F:\d2w\entity\apps\windows_host   # or nested / filters
.\run-windows.ps1
```

Do **not** `flutter run` from long `F:\Destiny2Creator-worktrees\...` paths even when `dart test` passes.

### Flutter Driver / agent screenshots (required for area-implement Verify)

Used by [Dart MCP](https://docs.flutter.dev/ai/mcp-server#interact-with-a-running-app), `/impeccable-flutter`, and **`area-implement` Capture** so implementation PNGs land beside mockups under `docs/ux-redesign/<area>/implementation-shots/`.

**Preferred (agent):** MCP `launch_app` with `target=lib/main_mcp.dart` (enables Driver + returns DTD automatically). Then `flutter_driver` · `screenshot` per scenario. Host OAuth keys still load from `.env.windows.local` when present.

**Manual shell:**

```powershell
.\run-windows.ps1 -EnableFlutterDriver
# or:
flutter run -d windows `
  --dart-define=ENABLE_FLUTTER_DRIVER=true `
  --dart-define=BUNGIE_API_KEY=... `
  --dart-define=BUNGIE_CLIENT_ID=...
```

- Everyday entrypoint: `lib/main.dart` (driver **off** unless `ENABLE_FLUTTER_DRIVER=true`).
- Agent entrypoint: `lib/main_mcp.dart` (driver **on**).
- When driver is on, real keyboard typing may be emulated — automation only, not everyday play.

## Test

```powershell
flutter test
# Sets library slice:
# set slot mapping lives in destiny2_domain (from flutter/ Melos root):
#   dart test packages/domain/test/set_slot_mapping_test.dart
flutter test test/sets_library_page_test.dart
# Live Builds path is BuildsMockPage (legacy BuildsLibraryPage / SynergiesLibraryPage deleted):
flutter test test/builds_mock_page_test.dart test/shell_nav_loadouts_test.dart
# Armor optimizer controller + format (DART-036; OptimizerWorkspace deleted):
flutter test test/optimizer_format_test.dart test/optimizer_workspace_test.dart
# Apply-to-character lives on Builds mock (Equip panel / Copy DIM JSON panel retired).
```

## Specs

- `specs/dart-019-flutter-windows-host-skeleton/`
- `specs/dart-020-flutter-catalog-offline/`
- `specs/dart-023-flutter-windows-oauth/`
- `specs/dart-025-flutter-inventory-sync-ui/`
- `specs/dart-026-flutter-catalog-owned/`
- `specs/dart-029-flutter-design-tokens/`
- `specs/dart-030-flutter-sets-library-ui/`
- `specs/dart-031-flutter-synergy-library-ui/`
- `specs/dart-032-flutter-build-identity-ui/`
- `specs/dart-033-flutter-variant-compose-ui/`
- `specs/dart-034-flutter-soft-guidance-ui/`
- `specs/dart-036-flutter-optimizer-ui/`
- `specs/dart-038-flutter-equip-ui/`
- `specs/dart-039-flutter-dim-export-ui/`
