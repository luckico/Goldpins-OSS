// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'native_shell.dart';

/// Spacing, size, stroke and corner tokens shared by every screen.
/// 4 pt base grid; corners are square, the signature shape is the chamfer (see industrial.dart).
abstract final class GoldpinsMetrics {
  /// Control heights. Touch platforms get at least 44 pt for anything tappable on its own.
  static bool get touch =>
      defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;
  static double get controlSm => touch ? 44.0 : 28.0;
  static double get controlMd => touch ? 44.0 : 36.0;
  static double get controlLg => touch ? 48.0 : 44.0;

  /// Standard icon sizes (Material Symbols).
  static const double iconXs = 14.0;
  static const double iconSm = 16.0;
  static const double iconMd = 18.0;
  static const double iconLg = 20.0;
  static const double iconXl = 24.0;

  static const double radiusXs = 0.0;
  static const double radiusSm = 0.0;
  static const double radiusMd = 0.0;
  static const double radiusLg = 0.0;
  static const double radiusXl = 0.0;

  /// Chamfer sizes for panels (large), medium containers, controls, and tags (small).
  static const double cutLg = 14.0;
  static const double cutMd = 8.0;
  static const double cutControl = 6.0;
  static const double cutSm = 5.0;

  /// Hover highlight: appears after a short pause (so sweeping the pointer across a list does not
  /// flicker) and fades in; it is always a neutral ink tint, never the accent colour.
  static const Duration hoverDelay = Duration(milliseconds: 60);
  static const Duration hoverFade = Duration(milliseconds: 150);

  /// A control that turns disabled keeps looking enabled this long. Actions such as save or open make the
  /// app busy for a moment; without the hold every button would blink to its disabled look and back.
  static const Duration holdDisabled = Duration(milliseconds: 350);

  static const double strokeHairline = 1.0;
  static const double strokeStrong = 1.0;
  static const double strokeFocus = 2.0;

  static const double pagePadH = 28.0;

  /// Gap between the page title bar and the first block: the bar has no rule under it, so space alone
  /// separates them and must stay small.
  static const double pageTopPad = 6.0;
  static const double mobilePadH = 16.0;
  static const double cardPad = 16.0;
  static const double gapXs = 4.0;
  static const double gapSm = 8.0;
  static const double gapMd = 12.0;
  static const double gapLg = 20.0;
  static const double gapXl = 28.0;

  /// Target slot width for the responsive box grid; column count follows the available width.
  static const double slotTarget = 84.0;

  static bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

  static double topPadFor(BuildContext context) =>
      NativeShellScope.of(context).active ? 24.0 : pageTopPad;

  static double sidePadFor(BuildContext context) {
    final shell = NativeShellScope.of(context);
    if (shell.hasVerticalBar) return 24.0;
    return isCompact(context) ? mobilePadH : pagePadH;
  }

  static EdgeInsets pagePadding(BuildContext context, {double bottom = 40.0}) {
    final compact = isCompact(context);
    final native = NativeShellScope.of(context).active;
    final bottomInset = native ? MediaQuery.paddingOf(context).bottom : 0.0;
    final side = sidePadFor(context);
    return EdgeInsets.fromLTRB(
      side,
      topPadFor(context),
      side,
      (compact ? 28.0 : bottom) + bottomInset,
    );
  }
}

/// Palettes ([light], [dark]): cool paper ground (or cool charcoal dark), lifted panels, high-contrast ink and one
/// yellow accent. Borderless: layers are told apart by tone, spacing and a soft lift ([cardShadow], [floatShadow]); no
/// outlines or gradients. `signal` marks primary actions, the current selection and section codes; `accent` is the
/// ink-safe emphasis colour for text and icons.
@immutable
class GoldpinsPalette {
  const GoldpinsPalette({
    required this.canvas,
    required this.rail,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceMuted,
    required this.dockBg,
    required this.dockSurface,
    required this.dockBorder,
    required this.dockInk,
    required this.dockInkMuted,
    required this.glass,
    required this.glassBorder,
    required this.hairline,
    required this.hairlineStrong,
    required this.specular,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.accent,
    required this.accentSoft,
    required this.accentFg,
    required this.signal,
    required this.signalFg,
    required this.signalLine,
    required this.alert,
    required this.alertInk,
    required this.shiny,
    required this.shinySoft,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.successSoft,
  });

  final Color canvas;
  final Color rail;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceMuted;
  final Color dockBg;
  final Color dockSurface;
  final Color dockBorder;
  final Color dockInk;
  final Color dockInkMuted;
  final Color glass;
  final Color glassBorder;
  final Color hairline;
  final Color hairlineStrong;
  final Color specular;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color accent;
  final Color accentSoft;
  final Color accentFg;
  final Color signal;
  final Color signalFg;

  /// [signal] darkened until it reads as a line on paper (3:1): selection rails, underlines, focus, outlines.
  /// [signal] itself is for fills only.
  final Color signalLine;

  /// NERV-style warning orange: section numbers, unsaved state, alerts.
  final Color alert;

  /// [alert] dark enough for text and thin marks on paper (4.5:1).
  final Color alertInk;
  final Color shiny;
  final Color shinySoft;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color successSoft;

  static const _yellow = Color(0xFFF2C200);
  static const _black = Color(0xFF0D0E10);

  /// Neon yellow of the dark palette: purer and brighter than [_yellow], which is tuned for paper.
  static const _neon = Color(0xFFFCEE0A);

  static const light = GoldpinsPalette(
    canvas: Color(0xFFF1F2F4),
    rail: Color(0xFFE7E8EB),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFE6E7EA),
    dockBg: _black,
    dockSurface: Color(0xFF26272B),
    dockBorder: Color(0x26FFFFFF),
    dockInk: Color(0xFFF4F4F2),
    dockInkMuted: Color(0xFF9C9C97),
    glass: Color(0xFFF1F2F4),
    glassBorder: Color(0xFFD5D7DB),
    hairline: Color(0xFFD5D7DB),
    hairlineStrong: Color(0xFF7E8187),
    specular: Color(0x00FFFFFF),
    ink: _black,
    inkSecondary: Color(0xFF42454B),
    inkMuted: Color(0xFF5B5E65),
    accent: _black,
    accentSoft: Color(0x33F2C200),
    accentFg: Color(0xFFFFFFFF),
    signal: _yellow,
    signalFg: _black,
    signalLine: Color(0xFF8A6D00),
    alert: Color(0xFFC46A00),
    alertInk: Color(0xFF9A5300),
    shiny: Color(0xFF7A5C00),
    shinySoft: Color(0x26F2C200),
    danger: Color(0xFFA83226),
    dangerSoft: Color(0x1FA83226),
    success: Color(0xFF16704F),
    successSoft: Color(0x1F16704F),
  );

  /// Dark counterpart: cool charcoal ground (not black) with clear luminance steps, paper-white ink and a neon
  /// yellow used sparingly. Raised layers are lit along their top edge instead of casting shadows.
  static const dark = GoldpinsPalette(
    canvas: Color(0xFF16171A),
    rail: Color(0xFF111215),
    surface: Color(0xFF1E1F23),
    surfaceElevated: Color(0xFF26282C),
    surfaceMuted: Color(0xFF24252A),
    dockBg: Color(0xFF000000),
    dockSurface: Color(0xFF26282C),
    dockBorder: Color(0x1FFFFFFF),
    dockInk: Color(0xFFF4F4F0),
    dockInkMuted: Color(0xFF94969C),
    glass: Color(0xFF16171A),
    glassBorder: Color(0xFF303237),
    hairline: Color(0xFF303237),
    hairlineStrong: Color(0xFF777980),
    specular: Color(0x00FFFFFF),
    ink: Color(0xFFF4F4F0),
    inkSecondary: Color(0xFFB4B6BB),
    inkMuted: Color(0xFF94969C),
    accent: Color(0xFFF4F4F0),
    accentSoft: Color(0x2EFCEE0A),
    accentFg: Color(0xFF16171A),
    signal: _neon,
    signalFg: _black,
    signalLine: _neon,
    alert: Color(0xFFFF9F1C),
    alertInk: Color(0xFFFFB547),
    shiny: Color(0xFFF5D547),
    shinySoft: Color(0x29FCEE0A),
    danger: Color(0xFFFF6B5E),
    dangerSoft: Color(0x29FF6B5E),
    success: Color(0xFF2EE6A0),
    successSoft: Color(0x242EE6A0),
  );

  /// True for [dark] and palettes derived from it.
  bool get isDark => canvas.computeLuminance() < 0.2;

  /// Re-marks the palette with a game's identity colour: signal fills and the selection tint.
  GoldpinsPalette withGame(Color game) {
    final color = fillFor(game, canvas, surface, toward: ink);
    return GoldpinsPalette(
    canvas: canvas,
    rail: rail,
    surface: surface,
    surfaceElevated: surfaceElevated,
    surfaceMuted: surfaceMuted,
    dockBg: dockBg,
    dockSurface: dockSurface,
    dockBorder: dockBorder,
    dockInk: dockInk,
    dockInkMuted: dockInkMuted,
    glass: glass,
    glassBorder: glassBorder,
    hairline: hairline,
    hairlineStrong: hairlineStrong,
    specular: specular,
    ink: ink,
    inkSecondary: inkSecondary,
    inkMuted: inkMuted,
    accent: accent,
    accentSoft: color.withValues(alpha: 0.22),
    accentFg: accentFg,
    signal: color,
    signalFg: _foregroundFor(color),
    signalLine: lineFor(color, canvas, toward: ink, also: surface),
    alert: alert,
    alertInk: alertInk,
    shiny: shiny,
    shinySoft: shinySoft,
    danger: danger,
    dangerSoft: dangerSoft,
    success: success,
    successSoft: successSoft,
  );
  }

  /// Moves a fill [c] toward [toward] until it stands apart from both page grounds (1.5:1), so a white
  /// game's chip or button does not vanish on paper, nor a black game's on graphite.
  static Color fillFor(Color c, Color ground, Color also, {required Color toward}) {
    var out = c;
    bool weak(Color x) => _ratio(x, ground) < 1.5 || _ratio(x, also) < 1.5;
    for (var t = 0.0; t <= 1.0 && weak(out); t += 0.02) {
      out = Color.lerp(c, toward, t)!;
    }
    return out;
  }

  /// Moves [c] toward [toward] (black on paper, the light ink on graphite) until it has 3.2:1 against
  /// [ground]; colours that already pass are kept.
  /// [also] is a second ground the line must read on too (panels are lighter than the canvas in dark).
  static Color lineFor(Color c, Color ground, {Color toward = _black, Color? also}) {
    var out = c;
    bool weak(Color x) => _ratio(x, ground) < 3.2 || (also != null && _ratio(x, also) < 3.2);
    for (var t = 0.0; t <= 1.0 && weak(out); t += 0.05) {
      out = Color.lerp(c, toward, t)!;
    }
    return out;
  }

  static double _ratio(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
  }

  static Color _foregroundFor(Color c) {
    const light = Color(0xFFFAFAF8);
    final l = c.computeLuminance();
    double ratio(Color o) {
      final lo = o.computeLuminance();
      return (l > lo ? l + 0.05 : lo + 0.05) / (l > lo ? lo + 0.05 : l + 0.05);
    }

    // Black on a mid-tone reads muddy even at 4.5:1, so black needs a light fill (7:1).
    if (ratio(_black) >= 7) return _black;
    return ratio(light) >= ratio(_black) ? light : _black;
  }

  /// Borderless input/chip fill: a faint ink wash that reads on both canvas and paper.
  Color get field => ink.withValues(alpha: isDark ? 0.06 : 0.055);
  Color get fieldHover => ink.withValues(alpha: isDark ? 0.10 : 0.09);

  /// Flat matte hardware gold-pin tokens for module cartridge edges.
  Color get goldPinIdle => isDark ? const Color(0x47D4AF37) : const Color(0x4DC9A227);
  Color get goldPinActive => isDark ? const Color(0xFFD4AF37) : const Color(0xFFC9A227);

  /// Resting panel lift: replaces the 1 pt outline. Hover raises it slightly.
  /// Light: a soft lift under the panel. Dark: no shadow (it only muddies near-black); a 1 pt rim of
  /// light along the top edge instead, brighter when raised.
  List<BoxShadow> cardShadow({bool raised = false}) => isDark
      ? [
          BoxShadow(
            color: const Color(0xFFFFFFFF).withValues(alpha: raised ? 0.13 : 0.07),
            offset: const Offset(0, -1),
          ),
        ]
      : [
          BoxShadow(
            color: ink.withValues(alpha: raised ? 0.07 : 0.05),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
          BoxShadow(
            color: ink.withValues(alpha: raised ? 0.10 : 0.05),
            blurRadius: raised ? 22 : 14,
            offset: Offset(0, raised ? 8 : 4),
          ),
        ];

  /// Floating layers: dialogs, menus, sheets, tooltips. Dark adds the top rim and a deep shadow that
  /// separates the layer from the dimmed page beneath.
  List<BoxShadow> get floatShadow => isDark
      ? [
          BoxShadow(color: const Color(0xFFFFFFFF).withValues(alpha: 0.12), offset: const Offset(0, -1)),
          const BoxShadow(color: Color(0xB3000000), blurRadius: 40, offset: Offset(0, 16)),
        ]
      : [
          BoxShadow(color: ink.withValues(alpha: 0.08), blurRadius: 3, offset: const Offset(0, 1)),
          BoxShadow(color: ink.withValues(alpha: 0.16), blurRadius: 36, offset: const Offset(0, 14)),
        ];

  /// Selection glow for dark: a faint halo in [signal] around the selection ring. None on paper.
  List<BoxShadow> get selectionGlow =>
      isDark ? [BoxShadow(color: signal.withValues(alpha: 0.28), blurRadius: 12)] : const [];

  static GoldpinsPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GoldpinsTheme>()?.palette ?? light;
}

/// Inherited theme providing [GoldpinsPalette] and base typography without Material Design.
class GoldpinsTheme extends InheritedWidget {
  const GoldpinsTheme({super.key, required this.palette, required super.child});

  final GoldpinsPalette palette;

  @override
  bool updateShouldNotify(GoldpinsTheme oldWidget) => palette != oldWidget.palette;
}

/// Tabular numerals for levels, stats, play time, hex offsets and IDs.
TextStyle tabular(TextStyle? base) =>
    (base ?? const TextStyle()).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// Monospace tabular style for raw byte inspection and offsets.
TextStyle monoTabular(TextStyle? base) => tabular(base).copyWith(
  fontFamily: 'SF Mono',
  fontFamilyFallback: const ['JetBrains Mono', 'Menlo', 'Consolas', 'Microsoft YaHei UI', 'Roboto Mono', 'monospace'],
);

/// Micro label: small, crisp monospace capitals. Callers pass already upper-cased text.
TextStyle labelStyle(Color color, {double size = 10.5, FontWeight weight = FontWeight.w700}) =>
    monoTabular(TextStyle(fontSize: size, fontWeight: weight, letterSpacing: size * 0.1, color: color, height: 1.2));
