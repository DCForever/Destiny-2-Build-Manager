# UI polish — all screens contract

Inventory of user-visible Flutter screens / routes for the polish pass. Primary: Windows host. Product-map IDs cited where they exist (`docs/product-map/surfaces.yaml`).

## Windows host shell

| ID | Widget | File | Nav / entry | Product-map |
| --- | --- | --- | --- | --- |
| `shell` | `Destiny2WindowsApp` | `flutter/apps/windows_host/lib/app.dart` | Root `MaterialApp` + `NavigationRail` | `shell`, `shell.nav` |
| `catalog` | `CatalogPage` | `…/lib/catalog/catalog_page.dart` | Rail: Catalog | `shell.nav.catalog`, `catalog.*` |
| `sets` | `SetsLibraryPage` | `…/lib/sets/sets_library_page.dart` | Rail: Sets | `shell.nav.sets`, `sets.*` |
| `builds` | `BuildsMockPage` | `…/lib/builds_mock/builds_mock_page.dart` | Rail: Builds | `shell.nav.builds` |
| `settings` | `SettingsPage` | `…/lib/settings/settings_page.dart` | Rail: Settings | `shell.nav.settings`, `settings.*` |

Rail order (product): **Catalog · Sets · Builds · Settings**. Loadouts / Synergy / Build compose nav destinations are retired or stub on Flutter Windows.

## Builds (primary daily path)

| ID | Widget / surface | File | Notes |
| --- | --- | --- | --- |
| `builds.list` | `BuildsMockPage` rail + grid/list | `builds_mock_page.dart` + `*_rail.dart` | Search, filters, count, cards |
| `builds.detail` | Build detail column | `builds_mock_page_build_detail.dart` | Back, title, gear, actions |
| `builds.detail.armor_pool` | `BuildsArmorPoolPanel` | `…/lib/optimize/builds_armor_pool_panel.dart` | Read-only set coverage |
| `builds.detail.optimize` | Optimize result panels | `…/lib/optimize/*` | Local CSV / plan apply |
| `builds.fill_in` | `FillInDialog` | `…/lib/fill_in/fill_in_dialog.dart` | Modal |
| `builds.bulk_fill_in` | `BulkFillInDialog` | `…/lib/builds_mock/bulk_fill_in_dialog.dart` | Settings-gated AppBar |
| `builds.apply_sign_in` | `ApplySignInDialog` | `…/lib/builds_mock/apply_sign_in_dialog.dart` | **Safety:** Bungie sign-in |
| `builds.dim_panel` | `DimLoadoutDetailsPanel` | `…/lib/dim_loadouts/dim_loadout_details_panel.dart` | DIM link presentation |

## Catalog

| ID | Surface | Notes |
| --- | --- | --- |
| `catalog.browse` | List + filters + modes | Weapons / Armor; owned vs manifest |
| `catalog.detail` | Detail pane | Weapon family / armor projection / roll targets |
| `catalog.empty` | Empty / need-sync honesty | CTAs toward Settings |

## Sets

| ID | Surface | Notes |
| --- | --- | --- |
| `sets.library` | Dual-pane library | Search / type filters |
| `sets.create` | `SetsCreateWizard` (modal) | Stepped Type → Class → Bonus → Name |
| `sets.board` | Armor board modal | Slots, totals, honesty |
| `sets.compare` | Owned compare | Fill-slot pick |
| `sets.optimize` | Optimize confirm | Confirm-only apply |
| `sets.delete` | Delete confirm | **Safety:** destructive |

## Settings

| ID | Card / section | Notes |
| --- | --- | --- |
| `settings.oauth` | `OauthAccountCard` | **Safety:** sign-in / sign-out |
| `settings.inventory` | `InventorySyncCard` | **Safety:** sync |
| `settings.dim_csv` | DIM Armor / Weapons CSV cards | Local import |
| `settings.matrix_path` | Warlock matrix path | Builds data source |
| `settings.bulk_fill_in` | Bulk Fill In gate | Default OFF |
| `settings.manifest` | Manifest status / refresh | Offline catalog |
| `settings.theme` | Appearance tile | Light / dark |

## Present in repo, not primary Windows rail

| ID | Widget | Status |
| --- | --- | --- |
| ~~`optimizer_workspace`~~ | ~~`OptimizerWorkspace`~~ | Deleted FEAT-20261224-003 (was Finish-embed only; Sets uses `SetsOptimizeConfirmShell`) |
| ~~`builds_library_legacy`~~ | ~~`BuildsLibraryPage`~~ | Deleted FEAT-20261224-002 (was unmounted) |
| ~~`synergies_library`~~ | ~~`SynergiesLibraryPage`~~ | Deleted FEAT-20261224-002 (was unmounted) |

## Other hosts

| Host | Screens |
| --- | --- |
| Mobile (`mobile_host`) | Settings-only shell (`Destiny2MobileApp`) |
| Web (`web_host`) | Jaspr app — out of this polish scope |
| Widgetbook | Use-case gallery — design host |

## Golden / flow coverage map (this pass)

Main screens at **1280×800** and **720×800** (narrow): shell Catalog, Sets, Builds list, Builds detail, Settings. Flow widget tests cover key tasks 1–5 with fixtures only.

**Screen count (Windows primary + modals/panels listed above):** 24  
**Other-host / legacy noted:** 5
