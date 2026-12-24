import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../builds_mock/builds_mock_build_id_links.dart';
import '../../builds_mock/builds_mock_derived_name.dart';
import '../../builds_mock/builds_mock_gear_tables.dart';
import '../../builds_mock/builds_mock_models.dart';
import '../../builds_mock/builds_mock_presentation.dart';
import '../../optimize/builds_optimize_apply.dart';
import '../../optimize/builds_optimize_controller.dart';
import '../builds/new_ui_build_card.dart';
import '../builds/new_ui_status_badge.dart';
import '../builds/new_ui_subclass_chip.dart';
import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_bungie_icon.dart';
import 'creator_claims_section.dart';
import 'new_ui_armor_pool_tab.dart';
import 'new_ui_fill_in_drawer.dart';
import 'new_ui_fill_in_dry_run.dart';
import 'new_ui_gap_report_tab.dart';
import 'new_ui_set_bonus_perk_line.dart';
import 'new_ui_set_bonuses_panel.dart';
import 'new_ui_stats_panel.dart';
import 'new_ui_subclass_tab.dart';
import 'new_ui_weapons_tab.dart';
import 'overview_source_and_armor.dart';
import 'subclass_plug_presentation.dart';

enum NewUiDetailTab {
  overview,
  subclass,
  weapons,
  armorPool,
  gapReport,
}

/// New-UI build detail: breadcrumb header, action group, five tabs.
///
/// Overview is fully laid out. Other tabs reuse existing content when present,
/// else a compact empty state. Tab switches keep [build] selected (parent
/// owns selection).
class NewUiBuildDetailPage extends StatefulWidget {
  const NewUiBuildDetailPage({
    super.key,
    required this.build,
    required this.derivedName,
    required this.onApply,
    required this.applyEnabled,
    this.applyLabel = 'Apply to character',
    this.onFillIn,
    this.onOptimize,
    this.fillInEnabled = false,
    this.optimizeEnabled = false,
    this.fillInPlan,
    this.armorItems = const [],
    this.setBonusKeyByItemHash = const {},
    this.setBonusDescriptionsBySetAndPieces = const {},
    this.readinessRows = const [],
    this.statTargets = const {},
    this.statsUnavailableReason,
    this.exoticArmorIconPath,
    this.subclassAbilities = const [],
    this.subclassAspects = const [],
    this.subclassFragments = const [],
    this.gapReport,
    this.optimizeController,
    this.applying = false,
    this.applyProgress,
    this.applyError,
    this.applyTargetLabel,
    this.applyDisabledReason,
    this.optimizeDisabledReason,
    this.initialTab = NewUiDetailTab.overview,
    this.onOpenDimLink,
    this.artifactPerks = const [],
    this.armorModsBySlot = const {},
    this.onUseOptimizeResult,
    this.onCancelOptimize,
    this.onFillInApply,
    this.onFillInSaveMissing,
    this.onFillInUndo,
    this.weaponRecommendations,
    this.onAddWeaponToBuild,
    this.onFindInCatalog,
    this.setBonusPerkNamesByLowerKey = const {},
    this.fillInPreviewDiffs,
    this.computeFillInPreview,
    this.onSaveAsBuild,
    this.buildIdLinks = const MockBuildIdLinks(),
    this.onOpenBuild,
    this.onClose,
  });

  final MockBuild build;
  final BuildsMockDerivedName derivedName;
  final VoidCallback onApply;
  final bool applyEnabled;
  final String applyLabel;
  final VoidCallback? onFillIn;
  final VoidCallback? onOptimize;
  /// Promote an auto-backup to a user build (optional rename dialog upstream).
  final VoidCallback? onSaveAsBuild;

  /// Return to the Builds grid (back button, Esc, breadcrumb).
  final VoidCallback? onClose;
  final bool fillInEnabled;
  final bool optimizeEnabled;
  final FillInSavedBuildPlan? fillInPlan;
  final List<FillInInventoryItem> armorItems;
  final Map<int, String> setBonusKeyByItemHash;

  /// Catalog perk descriptions keyed by set name + pieces (see
  /// [setBonusDescriptionKey]). Empty → name-only set-bonus cards.
  final Map<String, String> setBonusDescriptionsBySetAndPieces;

  /// Catalog 2pc/4pc perk titles for Armor pool result subtitles.
  final Map<String, SetBonusCatalogPerkNames> setBonusPerkNamesByLowerKey;

  /// Test inject: dry-run diffs shown when the Fill In drawer opens.
  final List<FillInSlotDiff>? fillInPreviewDiffs;

  /// Live host: compute the same preview as the legacy Fill In dialog
  /// without writing the build, plan, or inventory. Null → keep honest
  /// empty-plan steps (or [fillInPreviewDiffs] when injected).
  final Future<List<FillInSlotDiff>?> Function()? computeFillInPreview;
  final List<MockSetReadiness> readinessRows;
  final Map<MockStatId, int> statTargets;
  final String? statsUnavailableReason;

  /// Exotic armor Bungie icon path for the detail header seal.
  ///
  /// Same resolution path as grid exotic tiles ([resolveBuildsMockSegmentIcons]).
  /// Null → keep the element-color seal fallback.
  final String? exoticArmorIconPath;
  final MockBuildIdLinks buildIdLinks;
  final void Function(String rowId)? onOpenBuild;

  final List<SubclassPlugPresentation> subclassAbilities;
  final List<SubclassPlugPresentation> subclassAspects;
  final List<SubclassPlugPresentation> subclassFragments;
  final BuildGapReport? gapReport;
  final BuildsOptimizeController? optimizeController;
  final bool applying;
  final Widget? applyProgress;
  final String? applyError;
  final String? applyTargetLabel;
  final String? applyDisabledReason;
  final String? optimizeDisabledReason;
  final NewUiDetailTab initialTab;

  /// Test inject; defaults to [launchUrl] for [allowedDimShareUri] only.
  final Future<void> Function(Uri uri)? onOpenDimLink;
  final List<String> artifactPerks;
  /// DIM mods grouped by armor wire (`helmet`…`class_item`) plus optional
  /// `general` when catalog general/tuning or truly unknown.
  final Map<String, List<String>> armorModsBySlot;
  final Future<void> Function(int index)? onUseOptimizeResult;
  final VoidCallback? onCancelOptimize;

  /// Drawer Apply — falls back to [onFillIn] when null.
  final VoidCallback? onFillInApply;

  /// Optional drawer actions (existing Fill In save / Optimize undo paths).
  final VoidCallback? onFillInSaveMissing;
  final VoidCallback? onFillInUndo;

  final List<NewUiWeaponRecommendation>? weaponRecommendations;
  final void Function(NewUiWeaponRecommendation)? onAddWeaponToBuild;

  /// Existing Catalog nav path for Gap "Find in Catalog".
  final void Function(String setBonusKey)? onFindInCatalog;

  @override
  State<NewUiBuildDetailPage> createState() => _NewUiBuildDetailPageState();
}

class _NewUiBuildDetailPageState extends State<NewUiBuildDetailPage> {
  late NewUiDetailTab _tab;
  bool _fillInDrawerOpen = false;
  List<FillInSlotDiff> _fillInPreviewDiffs = const [];
  int _fillInPreviewGeneration = 0;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  @override
  void didUpdateWidget(covariant NewUiBuildDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.build.id != widget.build.id) {
      _tab = NewUiDetailTab.overview;
      _fillInDrawerOpen = false;
      _fillInPreviewDiffs = const [];
      _fillInPreviewGeneration++;
    }
  }

  bool get _fillInActionAvailable =>
      widget.onFillInApply != null || widget.onFillIn != null;

  Future<void> _openFillInDrawer() async {
    if (!widget.fillInEnabled) return;
    final generation = ++_fillInPreviewGeneration;
    final injected = widget.fillInPreviewDiffs;
    if (injected != null) {
      setState(() {
        _fillInDrawerOpen = true;
        _fillInPreviewDiffs = List<FillInSlotDiff>.unmodifiable(injected);
      });
      return;
    }
    setState(() {
      _fillInDrawerOpen = true;
      _fillInPreviewDiffs = const [];
    });
    final compute = widget.computeFillInPreview;
    if (compute == null) return;
    try {
      final diffs = await compute();
      if (!mounted || generation != _fillInPreviewGeneration) return;
      setState(() {
        _fillInPreviewDiffs =
            List<FillInSlotDiff>.unmodifiable(diffs ?? const []);
      });
    } catch (error, stackTrace) {
      debugPrint('Fill In preview compute failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  void _closeFillInDrawer() {
    if (!_fillInDrawerOpen) return;
    _fillInPreviewGeneration++;
    setState(() {
      _fillInDrawerOpen = false;
      _fillInPreviewDiffs = const [];
    });
  }

  void _onFillInApply() {
    _fillInPreviewGeneration++;
    setState(() {
      _fillInDrawerOpen = false;
      _fillInPreviewDiffs = const [];
    });
    (widget.onFillInApply ?? widget.onFillIn)?.call();
  }

  void _handleEscape() {
    if (_fillInDrawerOpen) {
      _closeFillInDrawer();
      return;
    }
    widget.onClose?.call();
  }

  bool get _rankBySynergy =>
      widget.optimizeController?.rankBySynergy ?? false;

  void _onSynergyChanged(bool value) {
    widget.optimizeController?.setRankBySynergy(value);
    setState(() {});
  }

  /// Header Optimize: open Armor pool (results live there) then run the
  /// existing local kit search. Never a silent no-op on Overview.
  void _onOptimizePressed() {
    setState(() => _tab = NewUiDetailTab.armorPool);
    widget.onOptimize?.call();
  }

  SoftStatTargets get _armorPoolStatTargets => SoftStatTargets({
        for (final e in widget.statTargets.entries)
          if (armorStatFromMockStatId(e.key) case final name?) name: e.value,
      });

  bool get _setsOk =>
      widget.build.setBonuses.isNotEmpty ||
      (widget.build.armorSetProposal ?? '').trim().isNotEmpty;

  bool get _weaponsOk {
    final rows = buildsMockWeaponRows(
      build: widget.build,
      plan: widget.fillInPlan,
    );
    return rows.any(
      (r) =>
          r.itemName.trim().isNotEmpty && !r.itemName.startsWith('Not in'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: tokens.panel,
          child: Column(
            key: Key('new_ui_build_detail_${widget.build.id}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              NewUiTokens.spaceLg,
              NewUiTokens.spaceMd,
              NewUiTokens.spaceLg,
              0,
            ),
            child: _Header(
              loadout: widget.build,
              derivedName: widget.derivedName,
              fillInPlan: widget.fillInPlan,
              readinessRows: widget.readinessRows,
              exoticArmorIconPath: widget.exoticArmorIconPath,
              onApply: widget.onApply,
              applyEnabled: widget.applyEnabled,
              applyLabel: widget.applying ? 'Applying…' : widget.applyLabel,
              onFillIn: _fillInActionAvailable ? _openFillInDrawer : null,
              onOptimize:
                  widget.onOptimize == null ? null : _onOptimizePressed,
              fillInEnabled: widget.fillInEnabled,
              optimizeEnabled: widget.optimizeEnabled,
              onOpenDimLink: widget.onOpenDimLink,
              onSaveAsBuild: widget.onSaveAsBuild,
              buildIdLinks: widget.buildIdLinks,
              onOpenBuild: widget.onOpenBuild,
              onClose: widget.onClose,
            ),
          ),
          // Compact host/apply caption — only when Apply is actually disabled
          // (or a target/optimize note is present). Avoid a tall spacer row.
          if ((!widget.applyEnabled &&
                  (widget.applyDisabledReason ?? '').trim().isNotEmpty) ||
              (widget.applyTargetLabel ?? '').trim().isNotEmpty ||
              (widget.optimizeDisabledReason ?? '').trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                NewUiTokens.spaceLg,
                NewUiTokens.spaceXs,
                NewUiTokens.spaceLg,
                0,
              ),
              child: Text(
                [
                  if ((widget.applyTargetLabel ?? '').trim().isNotEmpty)
                    widget.applyTargetLabel!.trim(),
                  if (!widget.applyEnabled &&
                      (widget.applyDisabledReason ?? '').trim().isNotEmpty)
                    widget.applyDisabledReason!.trim(),
                  if ((widget.optimizeDisabledReason ?? '').trim().isNotEmpty)
                    widget.optimizeDisabledReason!.trim(),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.muted,
                  fontSize: 10,
                  height: 1.1,
                ),
              ),
            ),
          if (widget.applyError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                NewUiTokens.spaceLg,
                NewUiTokens.spaceXs,
                NewUiTokens.spaceLg,
                0,
              ),
              child: Text(
                widget.applyError!,
                key: const Key('new_ui_apply_error'),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 11,
                ),
              ),
            ),
          if (widget.applyProgress != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                NewUiTokens.spaceLg,
                NewUiTokens.spaceSm,
                NewUiTokens.spaceLg,
                0,
              ),
              child: widget.applyProgress!,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              NewUiTokens.spaceLg,
              NewUiTokens.spaceSm,
              NewUiTokens.spaceLg,
              0,
            ),
            child: _TabStrip(
              tab: _tab,
              gapCount: widget.gapReport?.gaps.length ?? 0,
              onChanged: (t) => setState(() => _tab = t),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                NewUiTokens.spaceLg,
                NewUiTokens.spaceMd,
                NewUiTokens.spaceLg,
                NewUiTokens.spaceMd,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    _detailBody(context, constraints.maxWidth),
              ),
            ),
          ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailBody(BuildContext context, double maxWidth) {
    if (!_fillInDrawerOpen) return _tabBody(context);
    final drawer = NewUiFillInDrawer(
      buildTitle: newUiBuildCardTitle(widget.build, widget.derivedName),
      rankBySynergy: _rankBySynergy,
      onSynergyChanged: _onSynergyChanged,
      exoticOk: widget.build.exoticArmor.trim().isNotEmpty,
      subclassOk: widget.build.subclass.trim().isNotEmpty,
      setsOk: _setsOk,
      statsOk: widget.build.stats.isNotEmpty,
      weaponsOk: _weaponsOk,
      steps: newUiFillInDryRunSteps(
        build: widget.build,
        plan: widget.fillInPlan,
        diffs: _fillInPreviewDiffs,
        rankBySynergy: _rankBySynergy,
      ),
      onApply: _onFillInApply,
      onSaveMissing: widget.onFillInSaveMissing,
      onUndo: widget.onFillInUndo,
      onClose: _closeFillInDrawer,
      applying: widget.applying,
      width: maxWidth < 380 ? maxWidth : 380,
    );
    if (maxWidth < 600) return drawer;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _tabBody(context)),
        drawer,
      ],
    );
  }

  Widget _tabBody(BuildContext context) {
    switch (_tab) {
      case NewUiDetailTab.overview:
        return _OverviewTab(
          loadout: widget.build,
          fillInPlan: widget.fillInPlan,
          armorItems: widget.armorItems,
          setBonusKeyByItemHash: widget.setBonusKeyByItemHash,
          setBonusDescriptionsBySetAndPieces:
              widget.setBonusDescriptionsBySetAndPieces,
          statTargets: widget.statTargets,
          statsUnavailableReason: widget.statsUnavailableReason,
        );
      case NewUiDetailTab.subclass:
        return NewUiSubclassTab(
          subclass: widget.build.subclass,
          abilities: widget.subclassAbilities,
          aspects: widget.subclassAspects,
          fragments: widget.subclassFragments,
          rankBySynergy: _rankBySynergy,
          onSynergyChanged: _onSynergyChanged,
          armorModsBySlot: widget.armorModsBySlot,
          artifactPerks: widget.artifactPerks,
        );
      case NewUiDetailTab.weapons:
        return NewUiWeaponsTab(
          loadout: widget.build,
          fillInPlan: widget.fillInPlan,
          rankBySynergy: _rankBySynergy,
          onSynergyChanged: _onSynergyChanged,
          synergyRecommendations: widget.weaponRecommendations,
          onAddToBuild: widget.onAddWeaponToBuild,
        );
      case NewUiDetailTab.armorPool:
        final c = widget.optimizeController;
        if (c == null) {
          return const _EmptyTab(
            key: Key('new_ui_detail_armor_pool_empty'),
            message: 'Armor pool unavailable.',
          );
        }
        return NewUiArmorPoolTab(
          controller: c,
          guardianClass: GuardianClass.warlock,
          statTargets: _armorPoolStatTargets,
          setBonusKeyByItemHash: widget.setBonusKeyByItemHash,
          setBonusPerkNamesByLowerKey: widget.setBonusPerkNamesByLowerKey,
          onUseResult:
              widget.onUseOptimizeResult ?? (int index) async {},
          onCancel: widget.onCancelOptimize ?? () {},
        );
      case NewUiDetailTab.gapReport:
        return NewUiGapReportTab(
          report: widget.gapReport,
          stats: widget.build.stats,
          targets: widget.statTargets,
          onFindInCatalog: widget.onFindInCatalog,
          onOpenWeapons: () => setState(() => _tab = NewUiDetailTab.weapons),
        );
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.loadout,
    required this.derivedName,
    required this.fillInPlan,
    required this.readinessRows,
    required this.onApply,
    required this.applyEnabled,
    required this.applyLabel,
    this.exoticArmorIconPath,
    this.onFillIn,
    this.onOptimize,
    this.fillInEnabled = false,
    this.optimizeEnabled = false,
    this.onOpenDimLink,
    this.onSaveAsBuild,
    this.buildIdLinks = const MockBuildIdLinks(),
    this.onOpenBuild,
    this.onClose,
  });

  final MockBuild loadout;
  final BuildsMockDerivedName derivedName;
  final FillInSavedBuildPlan? fillInPlan;
  final List<MockSetReadiness> readinessRows;
  final String? exoticArmorIconPath;
  final VoidCallback onApply;
  final bool applyEnabled;
  final String applyLabel;
  final VoidCallback? onFillIn;
  final VoidCallback? onOptimize;
  final bool fillInEnabled;
  final bool optimizeEnabled;
  final Future<void> Function(Uri uri)? onOpenDimLink;
  final VoidCallback? onSaveAsBuild;
  final MockBuildIdLinks buildIdLinks;
  final void Function(String rowId)? onOpenBuild;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final title = newUiBuildCardTitle(loadout, derivedName);
    final status = resolveNewUiBuildStatus(
      build: loadout,
      fillInPlan: fillInPlan,
      readinessRows: readinessRows,
    );
    final classLabel = derivedName.classLabel ?? 'Warlock';
    final element =
        loadout.subclass.trim().isEmpty ? '—' : loadout.subclass.trim();
    final creator = (loadout.creator ?? '').trim();
    final source = derivedName.sourceName;
    final meta = [
      if (source.isNotEmpty) source,
      if (creator.isNotEmpty) creator,
    ].join(' · ');
    final visual = officialElementVisual(loadout.subclass);
    final seal = visual?.color ?? tokens.hairlineStrong;
    final exoticIcon = (exoticArmorIconPath ?? '').trim();
    final hasExoticIcon = exoticIcon.isNotEmpty;

    // 02-detail: actions share the title row (right). Meta + tags stack under
    // the title only. Wrap may reflow actions when the row is too narrow.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (onClose != null) ...[
              IconButton(
                key: const Key('new_ui_detail_back'),
                tooltip: 'Back to Builds',
                icon: Icon(Icons.arrow_back, size: 18, color: tokens.muted),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: onClose,
              ),
              const SizedBox(width: NewUiTokens.spaceXs),
            ],
            Expanded(
              child: _DetailBreadcrumb(
                classLabel: classLabel,
                element: element,
                onBuildsTap: onClose,
              ),
            ),
          ],
        ),
        const SizedBox(height: NewUiTokens.spaceXs),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              key: const Key('new_ui_detail_element_seal'),
              width: 28,
              height: 28,
              margin: const EdgeInsets.only(right: NewUiTokens.spaceMd),
              color: hasExoticIcon ? null : seal,
              child: hasExoticIcon
                  ? NewUiBungieIcon(
                      key: const Key('new_ui_detail_exotic_armor_icon'),
                      pathOrUrl: exoticIcon,
                      size: 28,
                      semanticLabel: loadout.exoticArmor.trim().isEmpty
                          ? 'Exotic armor'
                          : loadout.exoticArmor.trim(),
                      fallback: ColoredBox(color: seal),
                    )
                  : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    key: const Key('new_ui_detail_title'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.foreground,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      key: const Key('new_ui_detail_source'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if ((loadout.buildId ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      loadout.buildId!,
                      key: const Key('new_ui_detail_build_id'),
                      style: TextStyle(
                        color: tokens.muted,
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                  const SizedBox(height: NewUiTokens.spaceXs),
                  Wrap(
                    spacing: NewUiTokens.spaceSm,
                    runSpacing: NewUiTokens.spaceXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      NewUiSubclassChip(subclass: loadout.subclass),
                      NewUiStatusBadge(status: status),
                      if ((loadout.possibleReplacementFor ?? '').isNotEmpty)
                        _ReplacementLinkChip(
                          key: Key(
                            'new_ui_replacement_for_${loadout.possibleReplacementFor}',
                          ),
                          label:
                              'Possible replacement for ${loadout.possibleReplacementFor}',
                          targetRowId: buildIdLinks.rowIdFor(
                            loadout.possibleReplacementFor,
                          ),
                          onOpenBuild: onOpenBuild,
                        ),
                      for (final replacementId
                          in buildIdLinks.replacementsFor(loadout.buildId))
                        _ReplacementLinkChip(
                          key: Key(
                            'new_ui_possible_replacement_$replacementId',
                          ),
                          label: 'Possible replacement: $replacementId',
                          targetRowId: buildIdLinks.rowIdFor(replacementId),
                          onOpenBuild: onOpenBuild,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: NewUiTokens.spaceMd),
            Flexible(
              child: _ActionGroup(
                dimLink: loadout.dimLink,
                onFillIn: onFillIn,
                onOptimize: onOptimize,
                onApply: onApply,
                fillInEnabled: fillInEnabled,
                optimizeEnabled: optimizeEnabled,
                applyEnabled: applyEnabled,
                applyLabel: applyLabel,
                buildId: loadout.id,
                onOpenDimLink: onOpenDimLink,
                onSaveAsBuild: onSaveAsBuild,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ReplacementLinkChip extends StatelessWidget {
  const _ReplacementLinkChip({
    super.key,
    required this.label,
    required this.targetRowId,
    this.onOpenBuild,
  });

  final String label;
  final String? targetRowId;
  final void Function(String rowId)? onOpenBuild;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final rowId = targetRowId;
    final callback = onOpenBuild;
    final found = rowId != null;
    final clickable = found && callback != null;
    final text = found ? label : '$label (not found)';
    return Semantics(
      button: clickable,
      enabled: clickable,
      label: text,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: clickable ? () => callback(rowId) : null,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: tokens.hairlineStrong),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Text(
              text,
              style: TextStyle(
                color: tokens.muted,
                fontSize: 10,
                fontWeight: clickable ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionGroup extends StatelessWidget {
  const _ActionGroup({
    required this.dimLink,
    required this.onApply,
    required this.applyEnabled,
    required this.applyLabel,
    required this.buildId,
    this.onFillIn,
    this.onOptimize,
    this.fillInEnabled = false,
    this.optimizeEnabled = false,
    this.onOpenDimLink,
    this.onSaveAsBuild,
  });

  final String? dimLink;
  final VoidCallback onApply;
  final bool applyEnabled;
  final String applyLabel;
  final String buildId;
  final VoidCallback? onFillIn;
  final VoidCallback? onOptimize;
  final bool fillInEnabled;
  final bool optimizeEnabled;
  final Future<void> Function(Uri uri)? onOpenDimLink;
  final VoidCallback? onSaveAsBuild;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    // Material buttons default to Orbitron labelLarge (tofu in goldens). Pin
    // the same body face as surrounding detail Text — Inter Regular/Medium.
    final bodyFamily =
        Theme.of(context).textTheme.bodyMedium?.fontFamily ??
        Theme.of(context).textTheme.labelMedium?.fontFamily;
    TextStyle actionLabel({required Color color}) => TextStyle(
          fontFamily: bodyFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: color,
          height: 1.1,
        );
    final dimUri = allowedDimShareUri(dimLink);
    return Wrap(
      key: const Key('new_ui_detail_actions'),
      spacing: NewUiTokens.spaceSm,
      runSpacing: NewUiTokens.spaceXs,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        if (dimUri != null)
          TextButton(
            key: Key('new_ui_detail_dim_$buildId'),
            style: TextButton.styleFrom(
              foregroundColor: tokens.muted,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () async {
              // Re-validate at press time; never launch the raw string.
              final safe = allowedDimShareUri(dimLink);
              if (safe == null) return;
              final open = onOpenDimLink;
              if (open != null) {
                await open(safe);
                return;
              }
              await launchUrl(safe, mode: LaunchMode.externalApplication);
            },
            child: Text('DIM link', style: actionLabel(color: tokens.muted)),
          ),
        if (onSaveAsBuild != null)
          OutlinedButton(
            key: Key('new_ui_detail_save_as_build_$buildId'),
            onPressed: onSaveAsBuild,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 28),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
              side: BorderSide(color: tokens.hairlineStrong),
              foregroundColor: tokens.foreground,
            ),
            child: Text(
              'Save as build',
              style: actionLabel(color: tokens.foreground),
            ),
          ),
        if (onFillIn != null)
          OutlinedButton(
            key: Key('builds_mock_fill_in_$buildId'),
            onPressed: fillInEnabled ? onFillIn : null,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 28),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
              side: BorderSide(color: tokens.hairlineStrong),
              foregroundColor: tokens.foreground,
            ),
            child: Text(
              'Fill In',
              style: actionLabel(
                color: fillInEnabled ? tokens.foreground : tokens.muted,
              ),
            ),
          ),
        if (onOptimize != null)
          OutlinedButton(
            key: Key('builds_mock_optimize_$buildId'),
            onPressed: optimizeEnabled ? onOptimize : null,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 28),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
              side: BorderSide(color: tokens.hairlineStrong),
              foregroundColor: tokens.foreground,
            ),
            child: Text(
              'Optimize',
              style: actionLabel(
                color: optimizeEnabled ? tokens.foreground : tokens.muted,
              ),
            ),
          ),
        FilledButton(
          key: Key('builds_mock_apply_character_$buildId'),
          onPressed: applyEnabled ? onApply : null,
          style: FilledButton.styleFrom(
            backgroundColor: tokens.signal,
            foregroundColor: tokens.panel,
            disabledBackgroundColor: tokens.hairlineStrong,
            disabledForegroundColor: tokens.muted,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minimumSize: const Size(0, 28),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
          child: Text(
            applyLabel,
            style: actionLabel(
              color: applyEnabled ? tokens.panel : tokens.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.tab,
    required this.onChanged,
    required this.gapCount,
  });

  final NewUiDetailTab tab;
  final ValueChanged<NewUiDetailTab> onChanged;
  final int gapCount;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final items = <(NewUiDetailTab, String)>[
      (NewUiDetailTab.overview, 'Overview'),
      (NewUiDetailTab.subclass, 'Subclass'),
      (NewUiDetailTab.weapons, 'Weapons'),
      (NewUiDetailTab.armorPool, 'Armor pool'),
      (
        NewUiDetailTab.gapReport,
        gapCount > 0 ? 'Gap report [$gapCount]' : 'Gap report',
      ),
    ];
    return Container(
      key: const Key('new_ui_detail_tabs'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in items)
            _Tab(
              label: item.$2,
              selected: tab == item.$1,
              onTap: () => onChanged(item.$1),
              tabKey: Key('new_ui_detail_tab_${item.$1.name}'),
            ),
        ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.tabKey,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Key tabKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return InkWell(
      key: tabKey,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: NewUiTokens.spaceMd,
          vertical: NewUiTokens.spaceSm,
        ),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? tokens.signal : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? tokens.foreground : tokens.muted,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _DetailBreadcrumb extends StatelessWidget {
  const _DetailBreadcrumb({
    required this.classLabel,
    required this.element,
    this.onBuildsTap,
  });

  final String classLabel;
  final String element;
  final VoidCallback? onBuildsTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final muted = TextStyle(color: tokens.muted, fontSize: 10.5);
    final link = TextStyle(
      color: tokens.signal,
      fontSize: 10.5,
      fontWeight: FontWeight.w600,
    );
    return Row(
      key: const Key('new_ui_detail_breadcrumb'),
      children: [
        if (onBuildsTap != null)
          InkWell(
            key: const Key('new_ui_detail_breadcrumb_builds'),
            onTap: onBuildsTap,
            child: Text('Builds', style: link),
          )
        else
          Text('Builds', style: muted),
        Flexible(
          child: Text(
            ' / $classLabel / $element',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
        ),
      ],
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.loadout,
    required this.fillInPlan,
    required this.armorItems,
    required this.setBonusKeyByItemHash,
    required this.setBonusDescriptionsBySetAndPieces,
    required this.statTargets,
    this.statsUnavailableReason,
  });

  final MockBuild loadout;
  final FillInSavedBuildPlan? fillInPlan;
  final List<FillInInventoryItem> armorItems;
  final Map<int, String> setBonusKeyByItemHash;
  final Map<String, String> setBonusDescriptionsBySetAndPieces;
  final Map<MockStatId, int> statTargets;
  final String? statsUnavailableReason;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final bonuses = displaySetBonusesFor(
      loadout,
      plan: fillInPlan,
      armorItems: armorItems,
      setBonusKeyByItemHash: setBonusKeyByItemHash,
    );
    final armorRows = overviewArmorRows(build: loadout, plan: fillInPlan);
    final weaponRows = buildsMockWeaponRows(build: loadout, plan: fillInPlan);
    final creator = (loadout.creator ?? '').trim();
    final does = (loadout.does ?? '').trim();
    final note = (loadout.note ?? '').trim();
    final proposal = (loadout.armorSetProposal ?? '').trim();
    final loop = loadout.loop.trim();
    final hasGameplayLoop = mockBuildHasGameplayLoop(loadout);
    final sourceTitle = loadout.name.trim();
    final sourceDescription = does.isNotEmpty ? does : note;

    return ListView(
      key: const Key('new_ui_detail_overview'),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 720;
            final loopPanel = _Panel(
              key: Key(
                hasGameplayLoop
                    ? 'new_ui_detail_loop'
                    : 'new_ui_detail_source_panel',
              ),
              title: hasGameplayLoop ? 'LOOP' : 'SOURCE',
              trailing: hasGameplayLoop && creator.isNotEmpty
                  ? 'Source: $creator'
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasGameplayLoop)
                    Text(
                      loop,
                      style: TextStyle(
                        color: tokens.foreground,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    )
                  else ...[
                    Text(
                      sourceTitle.isEmpty ? '—' : sourceTitle,
                      key: const Key('new_ui_detail_source_title'),
                      style: TextStyle(
                        color: tokens.foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    if (sourceDescription.isNotEmpty) ...[
                      const SizedBox(height: NewUiTokens.spaceXs),
                      Text(
                        sourceDescription,
                        key: const Key('new_ui_detail_source_description'),
                        style: TextStyle(
                          color: tokens.foreground,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: NewUiTokens.spaceSm),
                  _Kv(label: 'Does', value: does.isEmpty ? '—' : does),
                  _Kv(
                    label: 'Set proposal',
                    value: proposal.isEmpty
                        ? (bonuses.isEmpty
                            ? '—'
                            : bonuses
                                .map((b) => '${b.pieces}pc ${b.setName}')
                                .join(' + '))
                        : proposal,
                  ),
                  _Kv(
                    label: 'Subclass',
                    value: loadout.subclass.trim().isEmpty
                        ? '—'
                        : loadout.subclass.trim(),
                  ),
                ],
              ),
            );
            final statsPanel = NewUiStatsPanel(
              stats: loadout.stats,
              targets: statTargets,
              unavailableReason: statsUnavailableReason,
            );
            final armorPanel = _Panel(
              key: const Key('new_ui_detail_armor'),
              title: 'ARMOR',
              trailing: 'Pieces chosen for the sets below',
              child: _ArmorTable(rows: armorRows),
            );
            final setPanel = NewUiSetBonusesPanel(
              active: bonuses,
              descriptionsBySetAndPieces: setBonusDescriptionsBySetAndPieces,
            );
            final weaponsPanel = _Panel(
              title: 'WEAPONS',
              child: _WeaponTable(rows: weaponRows),
            );
            final claims = CreatorClaimsSection(
              claims: loadout.creatorClaims,
            );

            // Mockup stack gap ≈ 16px (2 × spaceMd). Independent columns so
            // Armor sits under Loop instead of aligning under tall Stats.
            const stackGap = SizedBox(height: NewUiTokens.spaceMd * 2);

            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  loopPanel,
                  stackGap,
                  statsPanel,
                  stackGap,
                  armorPanel,
                  stackGap,
                  setPanel,
                  stackGap,
                  weaponsPanel,
                  if (loadout.creatorClaims.isNotEmpty) ...[
                    stackGap,
                    claims,
                  ],
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          loopPanel,
                          stackGap,
                          armorPanel,
                          stackGap,
                          weaponsPanel,
                        ],
                      ),
                    ),
                    const SizedBox(width: NewUiTokens.spaceMd),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          statsPanel,
                          stackGap,
                          setPanel,
                        ],
                      ),
                    ),
                  ],
                ),
                if (loadout.creatorClaims.isNotEmpty) ...[
                  stackGap,
                  claims,
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final String? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(NewUiTokens.spaceMd),
      decoration: BoxDecoration(
        color: tokens.panelRaised,
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  color: tokens.foreground,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const Spacer(),
              if ((trailing ?? '').trim().isNotEmpty)
                Flexible(
                  child: Text(
                    trailing!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: tokens.muted,
                      fontSize: 10.5,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: NewUiTokens.spaceSm),
          child,
        ],
      ),
    );
  }
}

class _Kv extends StatelessWidget {
  const _Kv({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(color: tokens.muted, fontSize: 10.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: tokens.foreground, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArmorTable extends StatelessWidget {
  const _ArmorTable({required this.rows});

  final List<BuildsMockArmorRow> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    if (rows.isEmpty) {
      return Text(
        'No armor pieces',
        style: TextStyle(color: tokens.muted, fontSize: 11),
      );
    }
    Text style(String t, {Color? color, FontWeight? weight}) => Text(
          t,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color ?? tokens.foreground,
            fontSize: 10.5,
            fontWeight: weight ?? FontWeight.w400,
          ),
        );
    return Column(
      key: const Key('new_ui_detail_armor_table'),
      children: [
        Row(
          children: [
            Expanded(flex: 2, child: style('SLOT', color: tokens.muted)),
            Expanded(flex: 4, child: style('PIECE', color: tokens.muted)),
            Expanded(flex: 3, child: style('SET', color: tokens.muted)),
            Expanded(flex: 2, child: style('TOP STAT', color: tokens.muted)),
            Expanded(flex: 2, child: style('WHERE', color: tokens.muted)),
          ],
        ),
        Divider(height: NewUiTokens.spaceMd, color: tokens.hairline),
        for (final row in rows) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: style(row.slotLabel.toUpperCase(), color: tokens.muted),
                ),
                Expanded(
                  flex: 4,
                  child: style(
                    row.itemName,
                    color: row.isExotic
                        ? tokens.tier100Plus
                        : tokens.foreground,
                    weight: row.isExotic ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: style(
                    row.isExotic
                        ? 'Exotic'
                        : (row.setName.isEmpty ? '—' : row.setName),
                    color: tokens.muted,
                  ),
                ),
                Expanded(
                  flex: 2,
                  // Top-stat abbreviation is not on MockSlotAssignment — omit.
                  child: style('—'),
                ),
                Expanded(
                  flex: 2,
                  child: style(
                    _whereLabel(row.status),
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String _whereLabel(BuildsMockSlotStatus status) {
    switch (status) {
      case BuildsMockSlotStatus.held:
        return 'Equipped';
      case BuildsMockSlotStatus.filled:
        return 'Filled in';
      case BuildsMockSlotStatus.proposed:
        return 'Proposed';
      case BuildsMockSlotStatus.missing:
        return 'Missing';
      case BuildsMockSlotStatus.none:
        return '—';
    }
  }
}

class _WeaponTable extends StatelessWidget {
  const _WeaponTable({required this.rows});

  final List<BuildsMockWeaponRow> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Column(
      key: const Key('new_ui_detail_weapons_table'),
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text(
                    row.slotLabel.toUpperCase(),
                    style: TextStyle(
                      color: tokens.muted,
                      fontSize: 10.5,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    row.itemName,
                    style: TextStyle(
                      color: row.itemName.startsWith('Not in')
                          ? tokens.muted
                          : tokens.foreground,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                if (row.note.isNotEmpty)
                  Flexible(
                    child: Text(
                      row.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tokens.muted, fontSize: 10.5),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EmptyTab extends StatelessWidget {
  const _EmptyTab({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    return Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: tokens.muted, fontSize: 12),
      ),
    );
  }
}
