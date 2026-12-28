import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:destiny2_storage/destiny2_storage.dart';
import 'package:destiny2_ui_flutter/destiny2_ui_flutter.dart';
import 'package:flutter/material.dart';

import '../../builds_mock/builds_mock_derived_name.dart';
import '../../builds_mock/builds_mock_models.dart';
import '../../builds_mock/builds_mock_presentation.dart';
import '../apply/auto_backup_build.dart';
import '../apply/character_backup_build_store.dart';
import '../theme/new_ui_tokens.dart';
import '../widgets/new_ui_bungie_icon.dart';
import 'new_ui_exotic_tiles.dart';
import 'new_ui_focus_stat_chip.dart';
import 'new_ui_focus_stats.dart';
import 'new_ui_status_badge.dart';
import 'new_ui_subclass_chip.dart';

/// New-UI browse card: dense mockup pack (pad 8, row gaps 4–6).
///
/// Content order: title+status → source line → exotic tiles → loop → set chips
/// → focus chips → footer (creator · subclass). No date field on [MockBuild].
class NewUiBuildCard extends StatelessWidget {
  const NewUiBuildCard({
    super.key,
    required this.loadout,
    required this.derivedName,
    this.selected = false,
    this.onSelect,
    this.compact = false,
    this.fillInPlan,
    this.exoticArmorIconPath,
    this.exoticWeaponIconPath,
    this.armorItemsForProposedSets = const [],
    this.setBonusKeyByItemHash = const {},
    this.readinessRows = const [],
  });

  final MockBuild loadout;
  final BuildsMockDerivedName derivedName;
  final bool selected;
  final VoidCallback? onSelect;
  final bool compact;
  final FillInSavedBuildPlan? fillInPlan;
  final String? exoticArmorIconPath;
  final String? exoticWeaponIconPath;
  final List<FillInInventoryItem> armorItemsForProposedSets;
  final Map<int, String> setBonusKeyByItemHash;
  final List<MockSetReadiness> readinessRows;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final focus = selectNewUiFocusStats(loadout.stats);
    final bonuses = displaySetBonusesFor(
      loadout,
      plan: fillInPlan,
      armorItems: armorItemsForProposedSets,
      setBonusKeyByItemHash: setBonusKeyByItemHash,
    );
    final status = resolveNewUiBuildStatus(
      build: loadout,
      fillInPlan: fillInPlan,
      readinessRows: readinessRows,
    );
    final loop = loadout.loop.trim();
    final creator = (loadout.creator ?? '').trim();
    final isBackup = isAutoBackupBuild(loadout);
    final title = newUiBuildCardTitle(loadout, derivedName);
    final sourceLine = isBackup
        ? kAutoBackupSourceLine
        : (creator.isEmpty ? derivedName.sourceName : creator);
    final border =
        selected ? tokens.signal.withValues(alpha: 0.55) : tokens.hairline;

    return Material(
      key: Key('new_ui_build_card_${loadout.id}'),
      color: tokens.panelRaised,
      child: InkWell(
        onTap: onSelect,
        child: Semantics(
          button: true,
          selected: selected,
          label: title,
          // Card is one button named by title; exclude nested text so a11y
          // matches the browse semantics contract (and stays stable without
          // the old in-card scroll viewport).
          excludeSemantics: true,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(2),
            ),
            padding: const EdgeInsets.all(NewUiTokens.spaceMd),
            child: _BuildCardViewport(
              child: Column(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    title: title,
                    loadout: loadout,
                    sourceLine: isBackup
                        ? kAutoBackupSourceLine
                        : derivedName.sourceName,
                    status: status,
                    compact: compact,
                  ),
                  const SizedBox(height: NewUiTokens.spaceXs),
                  NewUiExoticRow(
                    armor: loadout.exoticArmor,
                    weapon: loadout.exoticWeapon,
                    armorIcon: exoticArmorIconPath,
                    weaponIcon: exoticWeaponIconPath,
                  ),
                  if (!isBackup && loop.isNotEmpty) ...[
                    const SizedBox(height: NewUiTokens.spaceXs),
                    Text(
                      loop,
                      key: Key('new_ui_loop_${loadout.id}'),
                      maxLines: (loadout.buildId ?? '').isEmpty ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.muted,
                        fontSize: 11,
                        height: 1.25,
                      ),
                    ),
                  ],
                  if (bonuses.isNotEmpty) ...[
                    const SizedBox(height: NewUiTokens.spaceXs),
                    Wrap(
                      spacing: NewUiTokens.spaceXs,
                      runSpacing: NewUiTokens.spaceXs,
                      children: [
                        for (final b in bonuses)
                          NewUiSetChip(label: '${b.pieces}pc ${b.setName}'),
                      ],
                    ),
                  ],
                  if (focus.isNotEmpty) ...[
                    const SizedBox(height: NewUiTokens.spaceXs),
                    Wrap(
                      key: Key('new_ui_focus_row_${loadout.id}'),
                      spacing: NewUiTokens.spaceXs,
                      runSpacing: NewUiTokens.spaceXs,
                      children: [
                        for (final s in focus)
                          NewUiFocusStatChip(
                            label: s.label,
                            value: s.value,
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: NewUiTokens.spaceXs),
                  _Footer(
                    loadout: loadout,
                    sourceLine: sourceLine,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Scroll only for extreme short harness bounds (e.g. 120×90). Normal grid
/// cells use [NewUiTokens.cardGridExtent] and must fit without scrolling —
/// scrolling at design height clipped the subclass pill at 860.
class _BuildCardViewport extends StatelessWidget {
  const _BuildCardViewport({required this.child});

  final Widget child;

  /// Padding + border already consumed outside this [LayoutBuilder].
  static const double _chromeInset = NewUiTokens.spaceMd * 2 + 2;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Compare against the *inner* design height — this builder sits inside
        // card padding, so maxHeight is ~extent-18 on a normal grid cell.
        final designInnerHeight = NewUiTokens.cardGridExtent - _chromeInset;
        if (!constraints.hasBoundedHeight ||
            constraints.maxHeight >= designInnerHeight - 0.5) {
          return child;
        }
        // Extreme short cell: keep a min layout width for exotic rows, but
        // never invent width wider than a grid cell that is already ≥240.
        final width =
            constraints.maxWidth < 240 ? 240.0 : constraints.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(child: child),
          ),
        );
      },
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.loadout, required this.sourceLine});

  final MockBuild loadout;
  final String sourceLine;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final source = Text(
      sourceLine,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: tokens.muted,
        fontSize: 10.5,
        fontFamily: 'monospace',
      ),
    );
    final buildId = (loadout.buildId ?? '').isNotEmpty
        ? Text(
            loadout.buildId!,
            key: Key('new_ui_build_id_${loadout.id}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens.muted,
              fontSize: 10,
              fontFamily: 'monospace',
            ),
          )
        : null;
    final subclass = NewUiSubclassChip(subclass: loadout.subclass);
    return LayoutBuilder(
      builder: (context, constraints) {
        final Widget row;
        if (constraints.maxWidth > 240) {
          row = Row(
            children: [
              Expanded(child: source),
              if (buildId != null) ...[
                const SizedBox(width: NewUiTokens.spaceXs),
                buildId,
                const SizedBox(width: NewUiTokens.spaceXs),
              ],
              subclass,
            ],
          );
        } else {
          // Wrap instead of a clipped horizontal Row when the cell is tight.
          row = Wrap(
            spacing: NewUiTokens.spaceXs,
            runSpacing: NewUiTokens.spaceXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (constraints.maxWidth * 0.6).clamp(80.0, 160.0),
                ),
                child: source,
              ),
              if (buildId != null) buildId,
              subclass,
            ],
          );
        }
        return KeyedSubtree(
          key: Key('new_ui_build_card_footer_${loadout.id}'),
          child: row,
        );
      },
    );
  }
}

/// Card title matches the mockup: "Exotic armor + Exotic weapon".
///
/// Auto backups use the timestamped generated name (mockup 09c).
String newUiBuildCardTitle(MockBuild loadout, BuildsMockDerivedName derived) {
  if (isAutoBackupBuild(loadout)) {
    final named = loadout.name.trim();
    if (named.isNotEmpty) return named;
  }
  final armor = loadout.exoticArmor.trim();
  final weapon = loadout.exoticWeapon.trim();
  if (armor.isNotEmpty && weapon.isNotEmpty) return '$armor + $weapon';
  if (armor.isNotEmpty) return armor;
  if (weapon.isNotEmpty) return weapon;
  final text = derived.text.trim();
  if (text.isNotEmpty) return text;
  return derived.sourceName;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.loadout,
    required this.sourceLine,
    required this.status,
    required this.compact,
  });

  final String title;
  final MockBuild loadout;
  final String sourceLine;
  final NewUiBuildStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = NewUiTokens.of(context);
    final visual = officialElementVisual(loadout.subclass);
    final iconSize = compact ? 14.0 : 16.0;
    final swatch = visual?.color ?? tokens.hairlineStrong;
    final subclassLabel = loadout.subclass.trim();
    final seal = Container(
      key: Key('new_ui_build_card_subclass_seal_${loadout.id}'),
      width: iconSize,
      height: iconSize,
      margin: const EdgeInsets.only(right: NewUiTokens.spaceSm, top: 1),
      color: visual == null ? swatch : null,
      child: visual == null
          ? null
          : NewUiBungieIcon(
              key: Key(
                'new_ui_build_card_subclass_icon_${loadout.id}',
              ),
              pathOrUrl: visual.iconPath,
              size: iconSize,
              semanticLabel:
                  subclassLabel.isEmpty ? 'Subclass' : subclassLabel,
              fallback: Center(
                child: Text(
                  subclassLabel.isNotEmpty
                      ? subclassLabel[0].toUpperCase()
                      : '?',
                  style: TextStyle(
                    fontSize: iconSize * 0.7,
                    height: 1,
                    color: visual.color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
    );
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          // Auto backup names wrap (mockup 09c); other cards stay single-line.
          maxLines: isAutoBackupBuild(loadout) ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tokens.foreground,
            fontSize: compact ? 12.5 : 13.5,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
        if ((loadout.buildId ?? '').isEmpty) ...[
          const SizedBox(height: 2),
          Text(
            sourceLine,
            maxLines: isAutoBackupBuild(loadout) ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens.muted,
              fontSize: 10.5,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ],
    );
    final badge = NewUiStatusBadge(status: status);
    // ~ "⚠ Not filled in yet" + padding. Prefer a full badge over a long
    // title; 2-col dual-pane cells (~230px) stack the badge under the title.
    const badgeReserve = 118.0;
    const minTitleInline = 100.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final sealWidth = iconSize + NewUiTokens.spaceSm;
        final canInline = constraints.maxWidth >=
            sealWidth + minTitleInline + NewUiTokens.spaceSm + badgeReserve;
        if (canInline) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              seal,
              Expanded(child: titleBlock),
              const SizedBox(width: NewUiTokens.spaceSm),
              badge,
            ],
          );
        }
        // Tight width: drop badge under the title so it never clips.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                seal,
                Expanded(child: titleBlock),
              ],
            ),
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerRight,
              child: badge,
            ),
          ],
        );
      },
    );
  }
}
