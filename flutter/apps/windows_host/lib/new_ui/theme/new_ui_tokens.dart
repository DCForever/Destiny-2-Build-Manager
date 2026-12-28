import 'package:flutter/material.dart';

/// New-UI-only design tokens (preview shell). Scoped via [NewUiTokens]
/// ThemeExtension — never mutates shared `ui_tokens` / old Flap accents.
///
/// **SSOT:** repo `design/tokens/*.elyx` (Daniel Dec 17 / FEAT-20261224-037).
/// Signal cyan / gold 100+ / panel / hairline / spacing mirror those files.
/// Drift is guarded by `test/new_ui_tokens_elyx_ssot_test.dart`.
@immutable
class NewUiTokens extends ThemeExtension<NewUiTokens> {
  const NewUiTokens({
    required this.signal,
    required this.signalStrong,
    required this.signalDim,
    required this.panel,
    required this.panelRaised,
    required this.hairline,
    required this.hairlineStrong,
    required this.foreground,
    required this.muted,
    required this.tier100Plus,
    required this.tier100PlusHatch,
    required this.danger,
  });

  /// Cyan signal — dark board `#4cc9e0`.
  static const int kSignalDark = 0xFF4CC9E0;

  /// Cyan signal — light board `#006d7e`.
  static const int kSignalLight = 0xFF006D7E;

  /// Gold face for 100+ tier `#e0b43a`.
  static const int kTier100Plus = 0xFFE0B43A;

  /// Gold hatch stroke (diagonal tier fill) `#c9971a` @ ~55%.
  static const int kTier100PlusHatch = 0x8CC9971A;

  /// Danger / Apply error — dark board `#e57373` (`design/tokens/colors.elyx`).
  static const int kDangerDark = 0xFFE57373;

  /// Danger / Apply error — light board `#b42318` (`colors.light.elyx`).
  static const int kDangerLight = 0xFFB42318;

  /// Dark rail / panel canvas `#0e141b`.
  static const int kPanelDark = 0xFF0E141B;

  /// Raised panel `#161e28`.
  static const int kPanelRaisedDark = 0xFF161E28;

  /// Hairline on dark board — white @ ~10%.
  static const int kHairlineDark = 0x1AFFFFFF;

  /// Strong hairline — white @ ~22%.
  static const int kHairlineStrongDark = 0x38FFFFFF;

  // --- Spacing scale (mockup density: 4 / 6 / 8 / 12) ---
  /// Tiny gap between stacked text / chip rows.
  static const double spaceXs = 4;

  /// Compact row gap (card sections, filter rows).
  static const double spaceSm = 6;

  /// Default padding / gutters (card pad, grid gutter, rail inset).
  static const double spaceMd = 8;

  /// Section / toolbar spacing.
  static const double spaceLg = 12;

  /// Builds library filter rail width (mockup ~25% on desktop).
  static const double buildsRailWidth = 280;

  /// Shell left nav rail width (`design/tokens/lengths.elyx` railWidth).
  static const double railWidth = 80;

  /// Dual-pane → overlay/sheet below this width
  /// (`design/tokens/numbers.elyx` layout.drawerReplace). Same breakpoint as
  /// Fill In drawer replace on build detail.
  static const double drawerReplaceWidth = 600;

  /// Sidebar build row target height.
  static const double sidebarRowHeight = 28;

  /// Browse card grid fixed extent (`design/tokens/lengths.elyx` cardGridExtent).
  ///
  /// At text scale 1.0 this is the design value. Prefer
  /// [scaledCardGridExtent] in layout so large text does not clip card content.
  /// 300 fits stacked status badge + wrapped focus chips + subclass pill at
  /// 860 dual-pane 2-col (BUG-20261228-009); was 228.
  static const double cardGridExtent = 300;

  /// [cardGridExtent] grown by the ambient text scaler (scale 1 → 300).
  static double scaledCardGridExtent(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    return cardGridExtent * scale;
  }

  /// Catalog check-column outline size (`design/tokens/lengths.elyx` checkboxSize).
  static const double checkboxSize = 14;

  /// Hairline stroke width (`design/tokens/lengths.elyx` hairline).
  static const double hairlineWidth = 1;

  final Color signal;
  final Color signalStrong;
  final Color signalDim;
  final Color panel;
  final Color panelRaised;
  final Color hairline;
  final Color hairlineStrong;
  final Color foreground;
  final Color muted;
  final Color tier100Plus;
  final Color tier100PlusHatch;
  final Color danger;

  /// Dark preview face (default new-UI shell).
  static const NewUiTokens dark = NewUiTokens(
    signal: Color(kSignalDark),
    signalStrong: Color(0xFF7ADDF0),
    signalDim: Color(0x264CC9E0),
    panel: Color(kPanelDark),
    panelRaised: Color(kPanelRaisedDark),
    hairline: Color(kHairlineDark),
    hairlineStrong: Color(kHairlineStrongDark),
    foreground: Color(0xFFF2F5F8),
    muted: Color(0xFF8B97A5),
    tier100Plus: Color(kTier100Plus),
    tier100PlusHatch: Color(kTier100PlusHatch),
    danger: Color(kDangerDark),
  );

  /// Light preview face.
  static const NewUiTokens light = NewUiTokens(
    signal: Color(kSignalLight),
    signalStrong: Color(0xFF004E5A),
    signalDim: Color(0x1F006D7E),
    panel: Color(0xFFF4F7FA),
    panelRaised: Color(0xFFFFFFFF),
    hairline: Color(0x29000000),
    hairlineStrong: Color(0x47000000),
    foreground: Color(0xFF12171D),
    muted: Color(0xFF5A6572),
    tier100Plus: Color(0xFF9A6F00),
    tier100PlusHatch: Color(0x8C9A6F00),
    danger: Color(kDangerLight),
  );

  static NewUiTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<NewUiTokens>();
    if (ext != null) return ext;
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.dark ? dark : light;
  }

  @override
  NewUiTokens copyWith({
    Color? signal,
    Color? signalStrong,
    Color? signalDim,
    Color? panel,
    Color? panelRaised,
    Color? hairline,
    Color? hairlineStrong,
    Color? foreground,
    Color? muted,
    Color? tier100Plus,
    Color? tier100PlusHatch,
    Color? danger,
  }) {
    return NewUiTokens(
      signal: signal ?? this.signal,
      signalStrong: signalStrong ?? this.signalStrong,
      signalDim: signalDim ?? this.signalDim,
      panel: panel ?? this.panel,
      panelRaised: panelRaised ?? this.panelRaised,
      hairline: hairline ?? this.hairline,
      hairlineStrong: hairlineStrong ?? this.hairlineStrong,
      foreground: foreground ?? this.foreground,
      muted: muted ?? this.muted,
      tier100Plus: tier100Plus ?? this.tier100Plus,
      tier100PlusHatch: tier100PlusHatch ?? this.tier100PlusHatch,
      danger: danger ?? this.danger,
    );
  }

  @override
  NewUiTokens lerp(ThemeExtension<NewUiTokens>? other, double t) {
    if (other is! NewUiTokens) return this;
    return NewUiTokens(
      signal: Color.lerp(signal, other.signal, t)!,
      signalStrong: Color.lerp(signalStrong, other.signalStrong, t)!,
      signalDim: Color.lerp(signalDim, other.signalDim, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      panelRaised: Color.lerp(panelRaised, other.panelRaised, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      hairlineStrong: Color.lerp(hairlineStrong, other.hairlineStrong, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      tier100Plus: Color.lerp(tier100Plus, other.tier100Plus, t)!,
      tier100PlusHatch:
          Color.lerp(tier100PlusHatch, other.tier100PlusHatch, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

/// Diagonal gold hatch painter for 100+ tier chips (new UI only).
class NewUiTier100HatchPainter extends CustomPainter {
  NewUiTier100HatchPainter({
    required this.foreground,
    required this.hatch,
  });

  final Color foreground;
  final Color hatch;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = foreground.withValues(alpha: 0.18);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(4),
      ),
      fill,
    );
    final stroke = Paint()
      ..color = hatch
      ..strokeWidth = 1;
    const step = 5.0;
    for (double x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant NewUiTier100HatchPainter oldDelegate) {
    return oldDelegate.foreground != foreground || oldDelegate.hatch != hatch;
  }
}
