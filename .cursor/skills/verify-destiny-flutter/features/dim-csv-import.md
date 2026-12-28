# DIM CSV import

## Sub-features

- Navigate to **Settings** (`settings_page`) via the left navigation rail (`Settings` destination).
- View current import status for **DIM Armor CSV** (`dim_armor_csv_import_card`, `dim_armor_csv_import_status`) and **DIM Weapons CSV** (`dim_weapons_csv_import_card`, `dim_weapons_csv_import_status`), plus target private cache paths (`dim_armor_csv_import_cache_path`, `dim_weapons_csv_import_cache_path`).
- Select or enter a source `.csv` file path (`dim_armor_csv_import_source_field` / `dim_armor_csv_import_browse`, `dim_weapons_csv_import_source_field` / `dim_weapons_csv_import_browse`) and click **Import** (`dim_armor_csv_import_import`, `dim_weapons_csv_import_import`) to copy/parse the CSV read-only into `VERIFY_DATA_DIR/fill_in/dim_{armor,weapons}_inventory.csv`.

## How to get to it (user POV)

1. Open the app and click **Settings** in the left navigation rail.
2. Scroll down to the **Data migration** section containing **DIM Armor CSV** and **DIM Weapons CSV**.
3. Pick or enter the path to an exported DIM Armor CSV file and click **Import** (source file is read-only and never moved or deleted).
4. Confirm the card status updates from `not imported yet` to the imported row count and the cache file exists under `<dataDir>/fill_in/dim_armor_inventory.csv`.
5. Repeat for **DIM Weapons CSV**.

## Driving it with Flutter Driver

Seed mode: `dim-csv-import` (places source CSVs under `$DATA_DIR/seed_sources/dim_{armor,weapons}_inventory.csv` with an empty `$DATA_DIR/fill_in/` cache).

```bash
SKILL=".cursor/skills/verify-destiny-flutter"
STATE="/tmp/verify-state-dim-csv"
EVIDENCE="/opt/cursor/artifacts/verify-dim-csv-import"

"$SKILL/scripts/launch.sh" --state-dir "$STATE" --evidence-dir "$EVIDENCE" --mode dim-csv-import
"$SKILL/scripts/doctor.sh" --state-dir "$STATE"
"$SKILL/scripts/drive.sh" --state-dir "$STATE" --journey dim-csv-import
"$SKILL/scripts/cleanup.sh" --state-dir "$STATE" --remove-data-dir
```

Real widget keys (`flutter/apps/windows_host/lib/settings/settings_page.dart`, `dim_csv_import_card.dart`, `path_file_field.dart`):

- `new_ui_nav_rail` + text `Settings` — navigates to `settings_page`.
- `settings_page` + descendant `ListView` — scrollable Settings body.
- `dim_armor_csv_import_card`, `dim_armor_csv_import_source_field`, `dim_armor_csv_import_browse`, `dim_armor_csv_import_import`, `dim_armor_csv_import_status`.
- `dim_weapons_csv_import_card`, `dim_weapons_csv_import_source_field`, `dim_weapons_csv_import_browse`, `dim_weapons_csv_import_import`, `dim_weapons_csv_import_status`.

Current status: **`drive.sh --journey dim-csv-import` types fixture CSV paths into the source fields and taps Import** (field tap focuses for typing; only the Browse icon opens the native picker).

## Gotchas

- **Type paths into the source field; do not tap Browse in headless Driver:** `PathFileField` focuses the `TextField` on tap so Driver can `enterText` a fixture path (e.g. `$DATA_DIR/seed_sources/dim_weapons_inventory.csv`). Only the adjacent Browse folder icon opens `defaultOpenFilePathPicker` → `file_selector_linux` → modal `GtkFileChooserNative`. Tapping Browse under headless Xvfb still blocks the Flutter Driver event loop until dismissed — use typed paths for the dim-csv-import journey.
- **Lazy `ListView` requires `scrollUntilVisible` with a small `dyScroll`:** `SettingsPage` renders its cards inside a `ListView`. Cards below the fold are not built until scrolled into view, so `driver.scrollIntoView` hangs. Use `driver.scrollUntilVisible` against the `ListView` inside `settings_page`, target the source field key (not only Import), and keep `dyScroll` small (about `-80`) so large steps do not overshoot the DIM cards off-screen (off-screen taps time out).
- **Known UI contrast bug visible in Settings (`01_dim_csv_before.png`):** When the entity cache is empty, `entity_cache_empty_warning` (`settings_page.dart`) sets `Card(color: Theme.of(context).colorScheme.tertiaryContainer)` (black in light theme) without setting the `Text` color to `onTertiaryContainer`, rendering dark text on a black card.
