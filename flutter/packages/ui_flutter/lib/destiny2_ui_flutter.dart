/// Flutter-only Neon Network composition kit (FlapBoard layout).
///
/// Tokens remain pure in [destiny2_ui_tokens]. This package maps them into
/// ThemeData / board widgets / Google Fonts for Flutter hosts only — not Jaspr.
library;

// Presentation DTOs live in `catalog_presentation.dart` (secondary entry).
// Not re-exported here so hosts that also import destiny2_manifest/db can keep
// those type names without hide clauses (avoids new-ui boundary enforcement).
export 'src/catalog/catalog_armor_detail.dart';
export 'src/catalog/catalog_armor_grid.dart';
export 'src/catalog/catalog_empty_state.dart';
export 'src/catalog/catalog_filter_bar.dart';
export 'src/catalog/catalog_filter_collections.dart';
export 'src/catalog/catalog_group_chrome.dart';
export 'src/catalog/catalog_perk_grid.dart';
export 'src/catalog/catalog_roll_targets.dart';
export 'src/catalog/catalog_soft_error_banner.dart';
export 'src/catalog/entity_info_hotspot.dart';
export 'src/catalog/catalog_scope_control.dart';
export 'src/catalog/catalog_sort_group_sheet.dart';
export 'src/catalog/catalog_weapon_detail.dart';
export 'src/catalog/catalog_weapon_meta_strip.dart';
export 'src/catalog/catalog_scroll_spy_throttle.dart';
export 'src/catalog/catalog_weapons_grid.dart';
export 'src/catalog/catalog_weapons_workspace.dart';
export 'src/catalog/neon_facet_chip.dart';
export 'src/bungie_content_assets.dart';
export 'src/bungie_content_icon.dart';
export 'src/destiny_class_icons.dart';
export 'src/destiny_official_icons.dart';
export 'src/flap_board.dart';
export 'src/flap_column_flex.dart';
export 'src/flap_element.dart';
export 'src/flap_palette.dart';
export 'src/flap_theme.dart';
export 'src/flap_theme_toggle.dart';
export 'src/flap_tone.dart';
export 'src/item_richness.dart';
export 'src/library_workspace.dart';
export 'src/neon_atmosphere.dart';
export 'src/neon_fonts.dart';
export 'src/neon_item_card.dart';
export 'src/neon_item_detail.dart';
export 'src/neon_segmented.dart';
export 'src/unbroken_label.dart';
// Sets Armor lifecycle (UX 001-armor)
export 'src/sets/sets_models.dart';
export 'src/sets/sets_neon_chrome.dart';
export 'src/sets/sets_honesty_empty.dart';
export 'src/sets/sets_tag_multi_select.dart';
export 'src/sets/sets_bonus_family_info.dart';
export 'src/sets/sets_bonus_goals_editor.dart';
export 'src/sets/sets_armor_library_row.dart';
export 'src/sets/sets_coverage_band.dart';
export 'src/sets/sets_save_gate_banner.dart';
export 'src/sets/sets_armor_board.dart';
export 'src/sets/sets_owned_compare_table.dart';
export 'src/sets/sets_optimize_dual_range.dart';
export 'src/sets/sets_optimize_confirm_shell.dart';
export 'src/sets/sets_create_wizard.dart';
export 'src/sets/sets_delete_confirm.dart';
export 'src/sets/sets_mod_set_deep_link.dart';
export 'src/sets/sets_non_armor_thin_detail.dart';
export 'src/sets/sets_lifecycle_modal.dart';
export 'src/sets/sets_library_workspace.dart';
