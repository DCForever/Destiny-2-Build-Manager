/// Pure domain library for the multiplatform Destiny 2 Build Creator port.
///
/// This package must remain free of IO and UI dependencies (Flutter, Jaspr,
/// Drift, network clients, path providers). Models (DART-002), hard evaluators
/// (DART-003), set composition constraints (BR-SLOT-008/009), soft coverage /
/// soft-stat helpers (DART-004), pure resolveVariant merge/conflict/completeness
/// (DART-005), equip-ready / wishlist vs owned-pin gates (DART-006), pure equip
/// step planner (DART-037), finishGaps / next-slot helpers (DART-007), optimizer
/// enumerate/prune/score core (DART-008), pure DIM loadout JSON builders +
/// equipReady-gated jsonOnly (DART-010), and entity presentation resolve from
/// host maps (DART-071) live here; later slices land next.
library;

// Models (DART-002 + soft input DTOs + optimizer candidates + DIM shapes)
export 'src/models/constraints.dart';
export 'src/models/coverage.dart';
export 'src/models/dim_loadout.dart';
export 'src/models/equipment.dart';
export 'src/models/failure_codes.dart';
export 'src/models/kit.dart';
export 'src/models/library.dart';
export 'src/models/optimizer.dart';
export 'src/models/pin.dart';
export 'src/models/resolved_variant.dart';
export 'src/models/set_bonus.dart';
export 'src/models/slot_claim.dart';
export 'src/models/soft_stats.dart';
export 'src/models/synergy.dart';
export 'src/models/roll_target.dart';
export 'src/models/catalog_filter_collection.dart';

// Entity presentation ref + map resolve (DART-071 / GAP-UI-DESC-01 Track A)
export 'src/models/entity_presentation.dart';

// Hard evaluators (DART-003)
export 'src/evaluators/destiny_build_constraints.dart';

// Set composition hard constraints (BR-SLOT-008/009 / DBR-CMP-007 kit hygiene)
export 'src/evaluators/destiny_set_constraints.dart';

// Catalog bucket ↔ set slot mapping + display labels (Sets UI, shared hosts)
export 'src/evaluators/set_slot_mapping.dart';

// Set package minimum occupancy (DBR-CMP-008–010 / BR-SLOT-011–014)
export 'src/evaluators/set_minimum_occupancy.dart';

// Armor set-bonus multi-goal legality + hard satisfaction (G-SET-013 / DBR-SETB-003)
export 'src/evaluators/set_bonus_goals.dart';

// Soft coverage + soft-stat helpers (DART-004)
export 'src/evaluators/soft_coverage.dart';
export 'src/evaluators/soft_stat_targets.dart';
export 'src/evaluators/stat_estimate.dart';
export 'src/evaluators/stat_nudges.dart';

// Resolve variant pure merge/conflict/completeness (DART-005)
export 'src/evaluators/resolve_variant.dart';

// Default kit bar + artifact completeness (pkg-default-three-gates)
export 'src/evaluators/default_loadout_completeness.dart';

// Per-variant effective subclass kit merge (pkg-variant-subclass-kit)
export 'src/evaluators/effective_subclass_kit.dart';

// Required synergy links hard gate (pkg-default-three-gates / DBR-SYN-010a)
export 'src/evaluators/assert_required_links.dart';

// Equip-ready / wishlist vs owned-pin gates (DART-006)
export 'src/evaluators/equip_ready.dart';

// Pure equip step planner (DART-037) — transfer/equip/artifact/fashion order
export 'src/evaluators/equip_plan.dart';

// Finish gaps / next-slot pure helpers (DART-007)
export 'src/evaluators/finish_gaps.dart';
export 'src/evaluators/finish_next_slot.dart';

// Optimizer pure core: enumerate / prune / score (DART-008)
export 'src/evaluators/optimizer_constraints.dart';
export 'src/evaluators/optimizer_enumerate.dart';
export 'src/evaluators/optimizer_prune.dart';
export 'src/evaluators/optimizer_ranking.dart';
export 'src/evaluators/optimizer_score.dart';
export 'src/evaluators/optimizer_synergy.dart';

// Optimizer pure pipeline + empty reasons (DART-035)
export 'src/evaluators/optimizer_explain_empty.dart';
export 'src/evaluators/optimizer_pipeline.dart';

// Per-build armor gap report when owned inventory cannot fully satisfy (DBD-38)
export 'src/evaluators/build_gap_report.dart';

// Creator-loadout optimizer benchmark (pure score + synthetic pool; DBD-35)
export 'src/benchmark/creator_benchmark.dart';
export 'src/benchmark/creator_benchmark_partial_spec.dart';
export 'src/benchmark/creator_benchmark_pool.dart';
export 'src/benchmark/creator_benchmark_real_inventory.dart';
export 'src/benchmark/creator_benchmark_types.dart';
export 'src/benchmark/weapon_recommend_benchmark.dart';
export 'src/benchmark/plug_recommend_benchmark.dart';


// Pure DIM loadout JSON builders + equipReady-gated jsonOnly (DART-010)
export 'src/evaluators/dim_builders.dart';

// Catalog weapon roll targets: preferred + avoid score/rank (DART-073 system)
export 'src/evaluators/roll_target_score.dart';

// Read-only Warlock community matrix (parse, exotic filter, Solipsism flag)
export 'src/warlock_matrix/derive_armor_set_from_spec.dart';
export 'src/warlock_matrix/filter_warlock_builds.dart';
export 'src/warlock_matrix/parse_armor_set_proposal.dart';
export 'src/warlock_matrix/parse_warlock_matrix.dart';
export 'src/warlock_matrix/solipsism_flag.dart';
export 'src/warlock_matrix/warlock_matrix_build.dart';

// Read-only compiled DIM loadouts cache (parse + display-only stat rank)
export 'src/dim_loadouts/cached_dim_loadout.dart';
export 'src/dim_loadouts/dim_share_url.dart';
export 'src/dim_loadouts/match_cached_dim_loadout.dart';
export 'src/dim_loadouts/parse_cached_dim_loadouts.dart';
export 'src/dim_loadouts/rank_dim_loadout_stats.dart';

// Read-only Fill In matcher (inventory snapshot → held slots; no writes)
export 'src/fill_in/armor_pool_set_coverage.dart';
export 'src/fill_in/candidates_from_dim_armor.dart';
export 'src/fill_in/fill_in_bulk.dart';
export 'src/fill_in/fill_in_cap.dart';
export 'src/fill_in/fill_in_dim_armor_csv.dart';
export 'src/fill_in/fill_in_dim_loadout.dart';
export 'src/fill_in/fill_in_dim_weapons_csv.dart';
export 'src/fill_in/fill_in_inventory.dart';
export 'src/fill_in/fill_in_match.dart';
export 'src/fill_in/fill_in_requirement.dart';
export 'src/fill_in/fill_in_result.dart';
export 'src/fill_in/fill_in_similar_weapon.dart';
export 'src/fill_in/fill_in_substitute.dart';
export 'src/fill_in/fill_in_two_plus_two.dart';
export 'src/fill_in/recommend_weapons_from_spec.dart';
export 'src/fill_in/recommend_plugs_from_spec.dart';
export 'src/fill_in/weapon_optimize.dart';

// Offline contrasting-build pilot (local fixture, synthetic proposals)
export 'src/pilot_review/pilot_board.dart';
export 'src/pilot_review/pilot_catalog.dart';
export 'src/pilot_review/pilot_csv.dart';
export 'src/pilot_review/pilot_dim_gate.dart';
export 'src/pilot_review/pilot_identity.dart';
export 'src/pilot_review/pilot_matrix.dart';
export 'src/pilot_review/pilot_perk_requirement.dart';
export 'src/pilot_review/pilot_proposals.dart';
export 'src/pilot_review/pilot_reasons.dart';
export 'src/pilot_review/pilot_review.dart';
export 'src/pilot_review/pilot_source_record.dart';
export 'src/pilot_review/pilot_text.dart';

// Read-only bundled synergy assets (coverage CSV + build-loops JSON)
export 'src/synergy_assets/build_loops.dart';
export 'src/synergy_assets/build_loops_schema.dart';
export 'src/synergy_assets/lazy_synergy_assets.dart';
export 'src/synergy_assets/parse_build_loops.dart';
export 'src/synergy_assets/parse_synergy_coverage.dart';
export 'src/synergy_assets/synergy_coverage.dart';

// Pure in-memory per-build synergy profile (tags, origins, weights; no I/O)
export 'src/synergy_profile/build_synergy_profile.dart';
export 'src/synergy_profile/synergy_profile.dart';
export 'src/synergy_profile/synergy_tag_index.dart';
export 'src/synergy_profile/youtube_video_id.dart';
