// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'game_theme.dart';
import 'icons.dart';
import 'industrial.dart';
import 'locale_controller.dart';
import 'messages.dart';
import 'session.dart';
import 'store/recent_files.dart';
import 'theme.dart';
import 'widgets.dart';

/// Game modules hub: launches directly into supported game modules; expanding a module splits the
/// dual-leaf Pokédex shell around its center Poké-Latch to reveal the save drop slot and recents.
class ModulesView extends StatefulWidget {
  const ModulesView({
    super.key,
    required this.controller,
    required this.onOpenFile,
    this.onOpenFolder,
    this.onOpenRecent,
  });

  final SessionController controller;
  final VoidCallback onOpenFile;
  final VoidCallback? onOpenFolder;
  final ValueChanged<RecentSaveEntry>? onOpenRecent;

  @override
  State<ModulesView> createState() => _ModulesViewState();
}

class _ModulesViewState extends State<ModulesView> {
  bool _pokemonExpanded = false;
  int _expandSeq = 0;

  void _togglePokemon() {
    setState(() {
      _pokemonExpanded = !_pokemonExpanded;
      if (_pokemonExpanded) _expandSeq++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.engineError != null) {
      final l10n = AppLocalizations.of(context);
      final p = GoldpinsPalette.of(context);
      return DotGridBackdrop(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: GoldpinsMetrics.pagePadding(context),
              child: SilverCard(
                padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                child: Row(
                  children: [
                    Icon(GoldpinsIcons.error, size: GoldpinsMetrics.iconLg, color: p.danger),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        errorMessage(l10n, c.engineError!),
                        style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return DotGridBackdrop(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: ListView(
            padding: GoldpinsMetrics.pagePadding(context),
            children: [
              _PokemonPokedexShell(
                expanded: _pokemonExpanded,
                expandSeq: _expandSeq,
                controller: c,
                onToggle: _togglePokemon,
                onOpenFile: widget.onOpenFile,
                onOpenFolder: widget.onOpenFolder,
                onOpenRecent: widget.onOpenRecent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dual-leaf Pokédex shell: upper armored gate + flat game-style Poké-Latch seam + recessed inner
/// save chamber + lower armored gate with supported systems and flush flat gold pins.
class _PokemonPokedexShell extends StatefulWidget {
  const _PokemonPokedexShell({
    required this.expanded,
    required this.expandSeq,
    required this.controller,
    required this.onToggle,
    required this.onOpenFile,
    this.onOpenFolder,
    this.onOpenRecent,
  });

  final bool expanded;
  final int expandSeq;
  final SessionController controller;
  final VoidCallback onToggle;
  final VoidCallback onOpenFile;
  final VoidCallback? onOpenFolder;
  final ValueChanged<RecentSaveEntry>? onOpenRecent;

  @override
  State<_PokemonPokedexShell> createState() => _PokemonPokedexShellState();
}

class _PokemonPokedexShellState extends State<_PokemonPokedexShell> with TickerProviderStateMixin {
  static String _systemLabel(String id) => id == 'switch' ? 'Switch' : id.toUpperCase();
  // Official Pokémon of the Year top-4 popularity fallback when no recent save is present:
  // #1 Greninja (658), #2 Lucario (448), #3 Mimikyu (778), #4 Charizard (6).
  static const _popularSprites = ['b_658', 'b_448', 'b_778', 'b_6'];
  static const _topShape = ChamferBorder(cut: 16, corners: {Corner.topRight});
  static const _bottomShape = ChamferBorder(cut: 16, corners: {Corner.bottomLeft});

  List<String> _resolveStageSprites() {
    for (final entry in widget.controller.recentFiles) {
      if (entry.partySprites.isNotEmpty) return entry.partySprites;
      if (entry.sprite != null && entry.sprite!.isNotEmpty) return [entry.sprite!];
    }
    return _popularSprites;
  }

  bool _hovered = false;
  bool _focused = false;

  late final AnimationController _unlockAnim;
  late final Animation<double> _wobbleAngle;
  late final Animation<double> _wobbleScale;

  @override
  void initState() {
    super.initState();
    _unlockAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 440));
    _wobbleAngle = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: -0.24).chain(CurveTween(curve: Curves.easeOut)), weight: 25),
      TweenSequenceItem(tween: Tween(begin: -0.24, end: 0.17).chain(CurveTween(curve: Curves.easeInOut)), weight: 33),
      TweenSequenceItem(tween: Tween(begin: 0.17, end: -0.05).chain(CurveTween(curve: Curves.easeInOut)), weight: 24),
      TweenSequenceItem(tween: Tween(begin: -0.05, end: 0.0).chain(CurveTween(curve: Curves.easeOut)), weight: 18),
    ]).animate(_unlockAnim);
    _wobbleScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.92).chain(CurveTween(curve: Curves.easeOut)), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 0.92, end: 1.06).chain(CurveTween(curve: Curves.easeInOut)), weight: 33),
      TweenSequenceItem(tween: Tween(begin: 1.06, end: 0.99).chain(CurveTween(curve: Curves.easeInOut)), weight: 24),
      TweenSequenceItem(tween: Tween(begin: 0.99, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 18),
    ]).animate(_unlockAnim);
  }

  @override
  void didUpdateWidget(covariant _PokemonPokedexShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduced && widget.expanded != oldWidget.expanded) {
      if (widget.expanded) {
        _unlockAnim.forward(from: 0);
      } else {
        _unlockAnim.stop();
        _unlockAnim.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _unlockAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final base = GoldpinsPalette.of(context);
    final p = base.withGame(GameTheme.pokemon.color);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isDark = p.isDark;
    final crimsonSoft = p.signal.withValues(alpha: isDark ? 0.12 : 0.075);
    final seamColor = isDark ? const Color(0xFF0D0E10) : const Color(0xFF18191D);
    final recentCount = widget.controller.recentFiles.length;
    final recentText = recentCount > 0 ? l10n.moduleRecentCount(recentCount) : l10n.moduleNoRecent;

    return GoldpinsTheme(
      palette: p,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 700;

          final topGateAndLatch = Semantics(
            container: true,
            explicitChildNodes: true,
            button: true,
            toggled: widget.expanded,
            label: l10n.modulePokemonName,
            child: FocusableActionDetector(
              mouseCursor: SystemMouseCursors.click,
              onShowFocusHighlight: (f) => setState(() => _focused = f),
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
                SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
              },
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
                  widget.onToggle();
                  return null;
                }),
              },
              child: MouseRegion(
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onToggle,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            decoration: ShapeDecoration(
                              color: p.surface,
                              shape: _focused
                                  ? ChamferBorder(
                                      cut: 16,
                                      corners: const {Corner.topRight},
                                      side: BorderSide(color: p.signalLine, width: 2),
                                    )
                                  : _topShape,
                              shadows: p.cardShadow(raised: _hovered),
                            ),
                            child: ClipPath(
                              clipper: const ShapeBorderClipper(shape: _topShape),
                              child: _buildTopContent(
                                context,
                                l10n: l10n,
                                p: p,
                                recentText: recentText,
                                narrow: narrow,
                                reduced: reduced,
                                crimsonSoft: crimsonSoft,
                              ),
                            ),
                          ),
                          // Equatorial dark seam
                          Container(height: 4, color: seamColor),
                        ],
                      ),
                      // Flat game-style Poké Ball centered on the equatorial seam
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: -16,
                        child: Center(
                          child: AnimatedBuilder(
                            animation: _unlockAnim,
                            builder: (context, child) {
                              final hoverScale = _hovered && !reduced ? 1.06 : 1.0;
                              final animScale = _unlockAnim.isAnimating ? _wobbleScale.value : 1.0;
                              final angle = _unlockAnim.isAnimating ? _wobbleAngle.value : 0.0;
                              return Transform.rotate(
                                angle: angle,
                                child: AnimatedScale(
                                  duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  scale: hoverScale * animScale,
                                  child: child,
                                ),
                              );
                            },
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0.0, end: widget.expanded ? 1.0 : 0.0),
                              duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
                              curve: Curves.easeOutCubic,
                              builder: (context, openT, _) => SizedBox(
                                width: 36,
                                height: 36,
                                child: CustomPaint(
                                  painter: _GamePokeballPainter(openProgress: openT),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          final lowerHalf = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _PokedexInnerChamber(
                expanded: widget.expanded,
                expandSeq: widget.expandSeq,
                controller: widget.controller,
                onOpenFile: widget.onOpenFile,
                onOpenRecent: widget.onOpenRecent,
              ),
              _buildBottomGate(
                p: p,
                narrow: narrow,
                reduced: reduced,
              ),
            ],
          );

          // VerticalDirection.up lays out topGateAndLatch at the top while painting it AFTER
          // lowerHalf so the 36px Poké Ball protrudes cleanly over the chamber & bottom gate.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            verticalDirection: VerticalDirection.up,
            children: [
              lowerHalf,
              topGateAndLatch,
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopContent(
    BuildContext context, {
    required AppLocalizations l10n,
    required GoldpinsPalette p,
    required String recentText,
    required bool narrow,
    required bool reduced,
    required Color crimsonSoft,
  }) {
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildInfoColumn(
            context,
            l10n: l10n,
            p: p,
            recentText: recentText,
            narrow: true,
            reduced: reduced,
          ),
          if (!widget.expanded)
            SizedBox(
              height: 108,
              child: _PokemonVisualStage(
                sprites: _resolveStageSprites(),
                hovered: _hovered,
                expanded: widget.expanded,
                reduced: reduced,
                signalColor: p.signal,
                washColor: crimsonSoft,
                isDark: p.isDark,
                compact: true,
              ),
            ),
        ],
      );
    }

    return Stack(
      children: [
        SizedBox(
          width: double.infinity,
          child: AnimatedPadding(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.only(right: widget.expanded ? 248 : 352),
            child: _buildInfoColumn(
              context,
              l10n: l10n,
              p: p,
              recentText: recentText,
              narrow: false,
              reduced: reduced,
            ),
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            width: widget.expanded ? 248 : 352,
            child: _PokemonVisualStage(
              sprites: _resolveStageSprites(),
              hovered: _hovered,
              expanded: widget.expanded,
              reduced: reduced,
              signalColor: p.signal,
              washColor: crimsonSoft,
              isDark: p.isDark,
              compact: false,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoColumn(
    BuildContext context, {
    required AppLocalizations l10n,
    required GoldpinsPalette p,
    required String recentText,
    required bool narrow,
    required bool reduced,
  }) {
    final expandDur = reduced ? Duration.zero : const Duration(milliseconds: 280);
    return AnimatedPadding(
      duration: expandDur,
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(
        narrow ? 20 : 24,
        widget.expanded ? 18 : (narrow ? 18 : 22),
        narrow ? 20 : 24,
        widget.expanded ? 22 : 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CodeChip(GameTheme.pokemon.code, color: p.signal, foreground: p.signalFg),
              SilverPill(label: l10n.statusReady, led: LedState.ready, tone: PillTone.success),
              Text(recentText.toUpperCase(), style: labelStyle(p.inkMuted)),
            ],
          ),
          SizedBox(height: widget.expanded ? 8 : 12),
          AnimatedDefaultTextStyle(
            duration: expandDur,
            curve: Curves.easeOutCubic,
            style: TextStyle(
              fontSize: widget.expanded ? 21 : 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              height: 1.15,
              color: p.ink,
            ),
            child: Text(l10n.modulePokemonName, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          SizedBox(height: widget.expanded ? 12 : 16),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GoldpinsButton(
                label: l10n.openSave,
                icon: GoldpinsIcons.file,
                variant: GoldpinsButtonVariant.primary,
                size: GoldpinsControlSize.md,
                onPressed: widget.controller.busy ? null : widget.onOpenFile,
              ),
              if (widget.onOpenFolder != null)
                GoldpinsButton(
                  label: l10n.openFolder,
                  icon: GoldpinsIcons.openFolder,
                  variant: GoldpinsButtonVariant.secondary,
                  size: GoldpinsControlSize.md,
                  onPressed: widget.controller.busy ? null : widget.onOpenFolder,
                ),
              _ExpandCueChip(
                label: widget.expanded ? l10n.moduleCollapseBay : l10n.moduleExpandBay,
                expanded: widget.expanded,
                hovered: _hovered,
                reduced: reduced,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomGate({
    required GoldpinsPalette p,
    required bool narrow,
    required bool reduced,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        child: Container(
          decoration: ShapeDecoration(
            color: p.surface,
            shape: _bottomShape,
            shadows: p.cardShadow(raised: false),
          ),
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: _bottomShape),
            child: Stack(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(narrow ? 20 : 24, 12, narrow ? 20 : 124, 14),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final s in widget.controller.engineInfo?.systems ?? const <String>[])
                        CartridgeBadge(label: _systemLabel(s)),
                    ],
                  ),
                ),
                // 4 flush flat rectangular matte gold pins along the bottom-right rim
                Positioned(
                  right: 24,
                  bottom: 0,
                  child: IgnorePointer(
                    child: _GoldPinsRail(
                      lit: _hovered || widget.expanded,
                      reduced: reduced,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandCueChip extends StatelessWidget {
  const _ExpandCueChip({
    required this.label,
    required this.expanded,
    required this.hovered,
    required this.reduced,
  });

  final String label;
  final bool expanded;
  final bool hovered;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return AnimatedContainer(
      duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
      height: GoldpinsMetrics.controlMd,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: hovered ? p.fieldHover : p.field,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle(hovered ? p.ink : p.inkSecondary, size: 11, weight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 6),
          AnimatedRotation(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 280),
            curve: Curves.easeOutBack,
            turns: expanded ? 0.5 : 0.0,
            child: Icon(GoldpinsIcons.caretDown, size: 16, color: hovered ? p.ink : p.inkSecondary),
          ),
        ],
      ),
    );
  }
}

/// Right-hand visual stage: flat filled Poké Ball watermark silhouette + real pixel sprite constellation.
class _PokemonVisualStage extends StatelessWidget {
  const _PokemonVisualStage({
    required this.sprites,
    required this.hovered,
    required this.expanded,
    required this.reduced,
    required this.signalColor,
    required this.washColor,
    required this.isDark,
    required this.compact,
  });

  final List<String> sprites;
  final bool hovered;
  final bool expanded;
  final bool reduced;
  final Color signalColor;
  final Color washColor;
  final bool isDark;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dur = reduced ? Duration.zero : const Duration(milliseconds: 300);
    final baseOpacity = isDark ? 0.11 : 0.085;
    final watermarkOpacity = hovered ? 0.13 : (expanded ? 0.11 : baseOpacity);
    final visible = sprites.take(compact ? 4 : (expanded ? 4 : 6)).toList();
    final dense = visible.length >= 5;
    final leadIndex = visible.length == 1 ? 0 : (visible.length <= 3 ? visible.length ~/ 2 : 0);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0x00000000), washColor],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            right: compact ? -18 : -28,
            child: AnimatedRotation(
              duration: reduced ? Duration.zero : const Duration(milliseconds: 560),
              curve: Curves.easeOutExpo,
              turns: expanded ? 0.125 : (hovered ? 0.06 : 0.0),
              child: AnimatedScale(
                duration: dur,
                curve: Curves.easeOutCubic,
                scale: expanded ? 0.90 : (hovered ? 1.04 : 1.0),
                child: AnimatedOpacity(
                  duration: dur,
                  opacity: watermarkOpacity,
                  child: SizedBox(
                    width: compact ? 156 : 196,
                    height: compact ? 156 : 196,
                    child: CustomPaint(painter: _PokeFilledWatermarkPainter(color: signalColor)),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomCenter,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < visible.length; i++)
                    _HopSprite(
                      name: visible[i],
                      width: i == leadIndex
                          ? (expanded ? 82 : (compact ? 88 : (dense ? 82 : 102)))
                          : (expanded ? 64 : (dense ? 64 : 74)),
                      height: i == leadIndex
                          ? (expanded ? 68 : (compact ? 72 : (dense ? 68 : 84)))
                          : (expanded ? 54 : (dense ? 54 : 62)),
                      hopY: hovered ? (i == leadIndex ? -8 : -5) : 0,
                      hopX: hovered ? (i - (visible.length - 1) / 2.0) * 1.8 : 0,
                      scale: hovered && i == leadIndex ? 1.06 : 1.0,
                      duration: reduced ? Duration.zero : Duration(milliseconds: 260 + i * 35),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HopSprite extends StatelessWidget {
  const _HopSprite({
    required this.name,
    required this.width,
    required this.height,
    required this.hopY,
    required this.hopX,
    this.scale = 1.0,
    required this.duration,
  });

  final String name;
  final double width;
  final double height;
  final double hopY;
  final double hopX;
  final double scale;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final m = Matrix4.identity()
      ..translateByDouble(hopX, hopY, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutBack,
      transform: m,
      transformAlignment: Alignment.bottomCenter,
      width: width,
      height: height,
      child: SpriteImage(name, maxScale: 2),
    );
  }
}

/// Four flat, sharp-cornered matte gold contact fingers flush at the bottom edge.
class _GoldPinsRail extends StatelessWidget {
  const _GoldPinsRail({required this.lit, required this.reduced});

  final bool lit;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          AnimatedContainer(
            duration: reduced ? Duration.zero : Duration(milliseconds: 180 + i * 30),
            curve: Curves.easeOutCubic,
            width: 16,
            height: lit ? 8 : 5,
            color: lit ? p.goldPinActive : p.goldPinIdle,
          ),
        ],
      ],
    );
  }
}

/// Recessed inner chamber revealed between the upper and lower Pokédex gates.
class _PokedexInnerChamber extends StatelessWidget {
  const _PokedexInnerChamber({
    required this.expanded,
    required this.expandSeq,
    required this.controller,
    required this.onOpenFile,
    this.onOpenRecent,
  });

  final bool expanded;
  final int expandSeq;
  final SessionController controller;
  final VoidCallback onOpenFile;
  final ValueChanged<RecentSaveEntry>? onOpenRecent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final dur = reduced ? Duration.zero : const Duration(milliseconds: 420);
    final date = DateFormat.yMMMd(AppLocaleController.intlDateLocale(Localizations.localeOf(context))).add_jm();
    final recent = controller.recentFiles;
    final bayBg = p.isDark ? const Color(0xFF121316) : const Color(0xFFE6E7EB);
    final topCrease = p.isDark ? const Color(0x2E000000) : const Color(0x0B0D0E10);
    final bottomCrease = p.isDark ? const Color(0x24000000) : const Color(0x080D0E10);

    return AnimatedSize(
      duration: dur,
      curve: Curves.easeOutExpo,
      alignment: Alignment.topCenter,
      child: !expanded
          ? const SizedBox(width: double.infinity, height: 0)
          : ColoredBox(
              color: bayBg,
              child: Stack(
                children: [
                  AnimatedOpacity(
                    duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
                    opacity: expanded ? 1.0 : 0.0,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CartridgeDropSlot(
                            busy: controller.busy,
                            onTap: onOpenFile,
                          ),
                          const SizedBox(height: GoldpinsMetrics.gapLg),
                          InstrumentHeader(
                            title: l10n.recentFilesTitle,
                            subtitle: '${recent.length}',
                            trailing: recent.isNotEmpty
                                ? GoldpinsButton(
                                    label: l10n.clearRecent,
                                    variant: GoldpinsButtonVariant.ghost,
                                    size: GoldpinsControlSize.sm,
                                    onPressed: controller.busy ? null : controller.clearRecent,
                                  )
                                : null,
                          ),
                          const SizedBox(height: GoldpinsMetrics.gapMd),
                          if (recent.isEmpty)
                            SilverCard(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    color: p.field,
                                    alignment: Alignment.center,
                                    child: Icon(GoldpinsIcons.empty, size: GoldpinsMetrics.iconXl, color: p.inkMuted),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    l10n.moduleRecentEmptyTitle,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                                  ),
                                  const SizedBox(height: 16),
                                  GoldpinsButton(
                                    label: l10n.openSave,
                                    icon: GoldpinsIcons.openFolder,
                                    variant: GoldpinsButtonVariant.secondary,
                                    size: GoldpinsControlSize.md,
                                    onPressed: controller.busy ? null : onOpenFile,
                                  ),
                                ],
                              ),
                            )
                          else
                            LayoutBuilder(
                              builder: (context, constraints) {
                                const gap = GoldpinsMetrics.gapMd;
                                final cols = ((constraints.maxWidth + gap) / (292 + gap)).floor().clamp(1, 3);
                                final rows = <Widget>[];
                                for (var i = 0; i < recent.length; i += cols) {
                                  if (i > 0) rows.add(const SizedBox(height: gap));
                                  rows.add(
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        for (var j = 0; j < cols; j++) ...[
                                          if (j > 0) const SizedBox(width: gap),
                                          Expanded(
                                            child: i + j < recent.length
                                                ? _StaggeredEntrance(
                                                    key: ValueKey('recent-$expandSeq-${recent[i + j].path}'),
                                                    index: i + j,
                                                    reduced: reduced,
                                                    child: GameSaveCard(
                                                      game: GameTheme.forGame(
                                                        recent[i + j].gameId,
                                                        recent[i + j].generation,
                                                      ),
                                                      title: recent[i + j].gameTitle ?? recent[i + j].name,
                                                      generation: recent[i + j].generation,
                                                      meta: recent[i + j].gameTitle == null ? '' : recent[i + j].name,
                                                      footnote: date.format(recent[i + j].openedAt),
                                                      enabled: !controller.busy && onOpenRecent != null,
                                                      onTap: () => onOpenRecent?.call(recent[i + j]),
                                                      onRemove: controller.busy
                                                          ? null
                                                          : () => controller.removeRecent(recent[i + j]),
                                                      sprite: recent[i + j].sprite,
                                                    ),
                                                  )
                                                : const SizedBox.shrink(),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                }
                                return Column(children: rows);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Clean 6px recessed edge crease at top & bottom (never muddy in light mode)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 6,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [topCrease, const Color(0x00000000)],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: 6,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [bottomCrease, const Color(0x00000000)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _CartridgeDropSlot extends StatelessWidget {
  const _CartridgeDropSlot({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return TactilePress(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.zero,
      pressScale: 0.992,
      semanticLabel: l10n.moduleDropOrPick,
      builder: (context, hovered, _, _) => CustomPaint(
        foregroundPainter: _DashedRectPainter(
          color: hovered ? p.signalLine : p.ink.withValues(alpha: 0.14),
        ),
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: hovered ? p.surfaceElevated : p.surface,
            boxShadow: p.cardShadow(raised: hovered),
          ),
          child: Row(
            children: [
              ChamferBox(
                width: 40,
                height: 40,
                cut: GoldpinsMetrics.cutControl,
                color: p.field,
                child: Center(child: Icon(GoldpinsIcons.download, size: 20, color: p.ink)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  l10n.moduleDropOrPick,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink),
                ),
              ),
              const SizedBox(width: 12),
              GoldpinsButton(
                label: l10n.moduleChooseFile,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.md,
                onPressed: busy ? null : onTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaggeredEntrance extends StatelessWidget {
  const _StaggeredEntrance({
    super.key,
    required this.index,
    required this.reduced,
    required this.child,
  });

  final int index;
  final bool reduced;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reduced) return child;
    final delayMs = (index * 45).clamp(0, 320);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 240 + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        final total = 240 + delayMs;
        final start = delayMs / total;
        final t = ((value - start) / (1 - start)).clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * 14), child: child),
        );
      },
      child: child,
    );
  }
}

/// Recent save card with game-color left accent strip, motif watermark on hover, and sprite hop.
class GameSaveCard extends StatelessWidget {
  const GameSaveCard({
    super.key,
    required this.game,
    required this.title,
    this.system = '',
    required this.generation,
    required this.meta,
    required this.footnote,
    required this.enabled,
    required this.onTap,
    this.onRemove,
    this.sprite,
  });

  final GameTheme game;
  final String? sprite;
  final String title;
  final String system;
  final int generation;
  final String meta;
  final String footnote;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context).withGame(game.color);

    return GoldpinsTheme(
      palette: p,
      child: HoldEnabled(
        enabled: enabled,
        builder: (context, shownEnabled) {
          final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          return TactilePress(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.zero,
            pressScale: 0.978,
            builder: (context, hovered, pressed, _) => Opacity(
              opacity: shownEnabled ? 1.0 : 0.5,
              child: AnimatedContainer(
                duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
                constraints: const BoxConstraints(minHeight: 120),
                decoration: BoxDecoration(
                  color: hovered ? p.surfaceElevated : p.surface,
                  boxShadow: p.cardShadow(raised: hovered && !pressed),
                ),
                child: IntrinsicHeight(
                  child: Stack(
                    children: [
                      // Subtle game-generation motif watermark revealed on hover
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
                            opacity: hovered ? 0.14 : 0.055,
                            child: CustomPaint(
                              painter: GameMotifPainter(motif: game.motif, color: p.signal),
                            ),
                          ),
                        ),
                      ),
                      // Game-color left accent strip
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          child: AnimatedContainer(
                            duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
                            width: hovered ? 5 : 3,
                            color: p.signal,
                          ),
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.only(
                                      right: onRemove != null ? GoldpinsMetrics.controlSm + 4 : 0,
                                    ),
                                    child: Row(
                                      children: [
                                        if (game.code.isNotEmpty) ...[
                                          CodeChip(game.code, color: p.signal, foreground: p.signalFg),
                                          const SizedBox(width: 8),
                                        ],
                                        if (generation > 0)
                                          Flexible(child: SilverPill(label: l10n.generationBadge(generation))),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.ink),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        meta.isEmpty ? footnote : meta,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: tabular(TextStyle(fontSize: 12, color: p.inkSecondary)),
                                      ),
                                      if (meta.isNotEmpty)
                                        Text(
                                          footnote,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: monoTabular(TextStyle(fontSize: 10.5, color: p.inkMuted)),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (sprite case final String name when name.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: SizedBox(
                                width: 84,
                                child: Center(
                                  child: AnimatedContainer(
                                    duration: reduced ? Duration.zero : const Duration(milliseconds: 240),
                                    curve: Curves.easeOutBack,
                                    transform: Matrix4.identity()
                                      ..translateByDouble(0, hovered && !reduced ? -4 : 0, 0, 1)
                                      ..scaleByDouble(
                                        hovered && !reduced ? 1.07 : 1.0,
                                        hovered && !reduced ? 1.07 : 1.0,
                                        1,
                                        1,
                                      ),
                                    transformAlignment: Alignment.center,
                                    width: 76,
                                    height: 60,
                                    child: SpriteImage(name),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (onRemove != null)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: GoldpinsIconButton(
                            tooltip: l10n.delete,
                            size: GoldpinsControlSize.sm,
                            iconSize: GoldpinsMetrics.iconXs,
                            icon: GoldpinsIcons.close,
                            color: p.inkMuted,
                            onPressed: onRemove,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Flat game-style Poké Ball center latch (crisp red upper half, white lower half, dark belt,
/// flat concentric release button that lights gold when unlocked).
class _GamePokeballPainter extends CustomPainter {
  const _GamePokeballPainter({required this.openProgress});

  final double openProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 36.0;
    canvas.save();
    canvas.scale(s, s);

    const ink = Color(0xFF18191D);
    const red = Color(0xFFD33428);
    const white = Color(0xFFF6F7F8);
    const lowerShade = Color(0xFFDFE2E7);
    const unlockedGold = Color(0xFFF2C200);

    // Outer dark ring
    canvas.drawCircle(const Offset(18, 18), 17.5, Paint()..color = ink);

    // Inner clipped hemispheres
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: const Offset(18, 18), radius: 15.0)));

    final dy = openProgress * 1.0;

    // Upper flat red half + subtle flat crescent highlight
    canvas.save();
    canvas.translate(0, -dy);
    canvas.drawRect(const Rect.fromLTWH(2, 2, 32, 16), Paint()..color = red);
    final highlight = Paint()
      ..color = const Color(0x73FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(18, 18), radius: 11.2),
      math.pi * 1.14,
      math.pi * 0.24,
      false,
      highlight,
    );
    canvas.restore();

    // Lower flat white half + flat bottom rim shade
    canvas.save();
    canvas.translate(0, dy);
    canvas.drawRect(const Rect.fromLTWH(2, 18, 32, 16), Paint()..color = white);
    canvas.drawRect(const Rect.fromLTWH(2, 29.5, 32, 4.5), Paint()..color = lowerShade);
    canvas.restore();

    // Equatorial dark belt
    canvas.drawRect(const Rect.fromLTWH(2, 16, 32, 4), Paint()..color = ink);
    canvas.restore();

    // Classic flat concentric center button
    canvas.drawCircle(const Offset(18, 18), 6.2, Paint()..color = ink);
    canvas.drawCircle(const Offset(18, 18), 4.1, Paint()..color = white);
    final coreColor = Color.lerp(white, unlockedGold, openProgress)!;
    canvas.drawCircle(const Offset(18, 18), 2.2, Paint()..color = coreColor);
    canvas.drawCircle(
      const Offset(18, 18),
      2.2,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_GamePokeballPainter old) => old.openProgress != openProgress;
}

/// Solid filled Poké Ball silhouette watermark (upper & lower filled arcs + solid center circle).
class _PokeFilledWatermarkPainter extends CustomPainter {
  const _PokeFilledWatermarkPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2;
    final outerR = r * 0.87;
    final innerR = r * 0.37;
    final dotR = r * 0.215;
    final halfGap = r * 0.10;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Upper filled half minus equatorial band & center cutout
    final outerCircle = Path()..addOval(Rect.fromCircle(center: c, radius: outerR));
    final cutout = Path()
      ..addOval(Rect.fromCircle(center: c, radius: innerR))
      ..addRect(Rect.fromLTRB(c.dx - outerR - 2, c.dy - halfGap, c.dx + outerR + 2, c.dy + halfGap));
    final arcs = Path.combine(PathOperation.difference, outerCircle, cutout);

    canvas.drawPath(arcs, paint);
    canvas.drawCircle(c, dotR, paint);
  }

  @override
  bool shouldRepaint(_PokeFilledWatermarkPainter old) => old.color != color;
}

class _DashedRectPainter extends CustomPainter {
  const _DashedRectPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    const dash = 6.0;
    const gap = 4.0;
    void drawDashed(Offset a, Offset b) {
      final total = (b - a).distance;
      final dir = (b - a) / total;
      var d = 0.0;
      while (d < total) {
        final end = math.min(d + dash, total);
        canvas.drawLine(a + dir * d, a + dir * end, paint);
        d += dash + gap;
      }
    }

    final r = Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1);
    drawDashed(r.topLeft, r.topRight);
    drawDashed(r.topRight, r.bottomRight);
    drawDashed(r.bottomRight, r.bottomLeft);
    drawDashed(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(_DashedRectPainter old) => old.color != color;
}
