// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'game_data.dart';
import 'industrial.dart';
import 'pickers.dart';
import 'pokemon_colors.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';
import 'icons.dart';

/// SP-09: Encounter Database & Generator (F-16), Showdown Importer (F-13), and Batch Editor (F-15).
// ---- F-16: Encounter Database Search & Legal Generation ----

enum _EncounterLayout { list, grid }

class EncounterDatabaseView extends StatefulWidget {
  const EncounterDatabaseView({super.key, required this.controller});
  final SessionController controller;

  @override
  State<EncounterDatabaseView> createState() => _EncounterDatabaseViewState();
}

class _EncounterDatabaseViewState extends State<EncounterDatabaseView> {
  /// Width from which the detail sits beside the results; below it, details open in a sheet.
  static const double _splitWidth = 820;

  Choices? _choices;
  int _species = 0;
  bool _shiny = false;
  bool _searching = false;
  List<Map<String, Object?>> _results = const [];
  int _rev = -1;
  _EncounterLayout _layout = _EncounterLayout.list;
  int? _selected;
  final Map<int, Future<Map<String, Object?>>> _details = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onSessionChanged);
    _rev = widget.controller.viewRevision;
    _loadChoices();
  }

  @override
  void didUpdateWidget(covariant EncounterDatabaseView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onSessionChanged);
      widget.controller.addListener(_onSessionChanged);
      _rev = widget.controller.viewRevision;
      _loadChoices();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (_rev != widget.controller.viewRevision) {
      _rev = widget.controller.viewRevision;
      _loadChoices(refreshResults: _species != 0);
    }
  }

  Future<void> _loadChoices({bool refreshResults = false}) async {
    try {
      final ch = await widget.controller.choices();
      if (!mounted) return;
      setState(() => _choices = ch);
      if (refreshResults && _species != 0) {
        final list = await widget.controller.searchEncounters(_species, limit: 40);
        if (mounted) {
          setState(() {
            _results = list;
            _details.clear();
            if (_selected != null && _selected! >= list.length) _selected = null;
          });
        }
      }
    } on Exception {
      // Ignore if session closed.
    }
  }

  Future<void> _pickSpecies() async {
    final ch = _choices;
    if (ch == null) return;
    final picked = await showSpeciesPicker(context, ch, current: _species);
    if (picked == null || picked == 0 || !mounted) return;
    setState(() {
      _species = picked;
      _searching = true;
      _selected = null;
      _details.clear();
    });
    try {
      final list = await widget.controller.searchEncounters(picked, limit: 40);
      if (!mounted) return;
      setState(() {
        _results = list;
        _searching = false;
      });
    } on Exception {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<Map<String, Object?>> _detail(int index) =>
      _details.putIfAbsent(index, () => widget.controller.encounterDetail(_species, index));

  void _select(int index, {required bool split}) {
    setState(() => _selected = index);
    if (!split) _openSheet(index);
  }

  void _openSheet(int index) {
    showGoldpinsSheet<void>(
      context: context,
      builder: (ctx) => _EncounterDetailPane(
        key: ValueKey(('sheet', _species, index)),
        choices: _choices!,
        summary: _results[index],
        detail: _detail(index),
        onGenerate: _canGenerate ? () => _generate(index) : null,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  bool get _canGenerate => widget.controller.editable && !widget.controller.busy;

  void _generate(int index) => widget.controller.generateEncounter(_species, index, shiny: _shiny);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final compact = GoldpinsMetrics.isCompact(context);
    final spName = _species == 0
        ? ''
        : (_choices?.species.firstWhere((e) => e.$1 == _species, orElse: () => (_species, '#$_species')).$2 ??
              '#$_species');

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: GoldpinsButton(
                        label: _species == 0 ? l10n.species : spName,
                        icon: GoldpinsIcons.search,
                        iconOnly: _species == 0,
                        variant: GoldpinsButtonVariant.secondary,
                        size: GoldpinsControlSize.md,
                        onPressed: _choices == null ? null : _pickSpecies,
                      ),
                    ),
                    const SizedBox(width: 8),
                    GoldpinsChip(
                      label: l10n.shiny,
                      icon: GoldpinsIcons.shiny,
                      height: GoldpinsMetrics.controlMd,
                      selected: _shiny,
                      onSelected: (v) => setState(() => _shiny = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GoldpinsIconButton(
                tooltip: l10n.encounterViewList,
                size: GoldpinsControlSize.md,
                iconSize: 18,
                icon: GoldpinsIcons.viewList,
                active: _layout == _EncounterLayout.list,
                onPressed: () => setState(() => _layout = _EncounterLayout.list),
              ),
              const SizedBox(width: 4),
              GoldpinsIconButton(
                tooltip: l10n.encounterViewGrid,
                size: GoldpinsControlSize.md,
                iconSize: 18,
                icon: GoldpinsIcons.viewGrid,
                active: _layout == _EncounterLayout.grid,
                onPressed: () => setState(() => _layout = _EncounterLayout.grid),
              ),
            ],
          ),
        ),
        const GoldpinsDivider(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final split = c.maxWidth >= _splitWidth && _results.isNotEmpty && !_searching;
              final results = _buildResults(context, split: split);
              if (!split) return results;
              final sel = _selected;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: results),
                  SizedBox(
                    width: 360,
                    child: ColoredBox(
                      color: GoldpinsPalette.of(context).surface,
                      child: sel == null || sel >= _results.length
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  l10n.encounterSelectHint,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: GoldpinsPalette.of(context).inkMuted),
                                ),
                              ),
                            )
                          : _EncounterDetailPane(
                              key: ValueKey((_species, sel, _rev)),
                              choices: _choices!,
                              summary: _results[sel],
                              detail: _detail(sel),
                              onGenerate: _canGenerate ? () => _generate(sel) : null,
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context, {required bool split}) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final compact = GoldpinsMetrics.isCompact(context);
    if (_searching) return const Center(child: GoldpinsSpinner(size: 22));
    if (_species == 0) {
      // Empty state: the search entry itself.
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(GoldpinsIcons.search, size: 32, color: p.inkMuted),
              const SizedBox(height: 12),
              Text(l10n.selectSpeciesPrompt, textAlign: TextAlign.center, style: TextStyle(color: p.inkSecondary)),
              const SizedBox(height: 16),
              GoldpinsButton(
                label: l10n.encounterPickSpecies,
                icon: GoldpinsIcons.search,
                variant: GoldpinsButtonVariant.primary,
                size: GoldpinsControlSize.md,
                onPressed: _choices == null ? null : _pickSpecies,
              ),
            ],
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.noEncountersFound, textAlign: TextAlign.center, style: TextStyle(color: p.inkMuted)),
              const SizedBox(height: 14),
              GoldpinsButton(
                label: l10n.encounterPickSpecies,
                icon: GoldpinsIcons.search,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.md,
                onPressed: _pickSpecies,
              ),
            ],
          ),
        ),
      );
    }
    final pad = EdgeInsets.all(compact ? 12 : 16);
    if (_layout == _EncounterLayout.grid) {
      return GridView.builder(
        padding: pad,
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 104,
          mainAxisExtent: 112,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: _results.length,
        itemBuilder: (context, i) => _EncounterHoverCard(
          card: _EncounterSummaryCard(choices: _choices, enc: _results[i]),
          child: _EncounterTile(
            enc: _results[i],
            selected: split && _selected == i,
            onTap: () => _select(i, split: split),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: pad,
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) => _EncounterRow(
        enc: _results[i],
        selected: split && _selected == i,
        onTap: () => _select(i, split: split),
        onGenerate: _canGenerate ? () => _generate(i) : null,
      ),
    );
  }
}

String _levelText(AppLocalizations l10n, Map<String, Object?> enc) {
  final lvMin = enc['level_min'] as int? ?? 1;
  final lvMax = enc['level_max'] as int? ?? lvMin;
  return lvMin == lvMax ? l10n.level(lvMin) : 'Lv.$lvMin–$lvMax';
}

Widget _sprite(Map<String, Object?> enc, double size) => SizedBox(
  width: size,
  height: size,
  child: SpriteImage(enc['sprite'] as String? ?? '', fallback: enc['sprite_fallback'] as String?),
);

/// List row: sprite, species, method · game · location · level, and Generate.
class _EncounterRow extends StatelessWidget {
  const _EncounterRow({required this.enc, required this.selected, required this.onTap, this.onGenerate});
  final Map<String, Object?> enc;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onGenerate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final sub = [
      enc['type'] as String? ?? '',
      if (enc['version_name'] is String) enc['version_name'] as String,
      if (enc['location_name'] is String) enc['location_name'] as String,
      _levelText(l10n, enc),
    ].where((e) => e.isNotEmpty).join(' · ');
    return TactilePress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      pressScale: 0.995,
      semanticLabel: '${enc['species_name']} $sub',
      builder: (context, hovered, _, _) => HoverBox(
        state: selected,
        decoration: BoxDecoration(
          color: selected ? Color.alphaBlend(p.field, p.surface) : (hovered ? p.surfaceElevated : p.surface),
          boxShadow: p.cardShadow(),
          border: Border(left: BorderSide(width: 3, color: selected ? p.signalLine : p.field.withValues(alpha: 0))),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
        child: Row(
          children: [
            _sprite(enc, 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          enc['species_name'] as String? ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink),
                        ),
                      ),
                      if (enc['is_shiny'] == true) ...[
                        const SizedBox(width: 8),
                        Icon(GoldpinsIcons.shiny, size: GoldpinsMetrics.iconXs, color: p.shiny),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(sub, style: TextStyle(fontSize: 12, color: p.inkSecondary)),
                ],
              ),
            ),
            if (onGenerate != null) ...[
              const SizedBox(width: 12),
              GoldpinsButton(
                label: l10n.generateToBox,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.sm,
                onPressed: onGenerate,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Grid tile: sprite and level; the hover card carries the rest.
class _EncounterTile extends StatelessWidget {
  const _EncounterTile({required this.enc, required this.selected, required this.onTap});
  final Map<String, Object?> enc;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final game = enc['version_name'] as String?;
    return TactilePress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      semanticLabel: '${enc['species_name']} ${_levelText(l10n, enc)}',
      builder: (context, hovered, _, _) => HoverBox(
        state: selected,
        decoration: BoxDecoration(
          color: selected ? Color.alphaBlend(p.field, p.surface) : (hovered ? p.surfaceElevated : p.surface),
          boxShadow: p.cardShadow(),
          border: Border(bottom: BorderSide(width: 2, color: selected ? p.signalLine : p.field.withValues(alpha: 0))),
        ),
        padding: const EdgeInsets.all(8),
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: Center(
                    child: FittedBox(fit: BoxFit.scaleDown, child: _sprite(enc, 64)),
                  ),
                ),
                Text(
                  _levelText(l10n, enc),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabular(TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.ink)),
                ),
                if (game != null)
                  Text(
                    game,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: p.inkMuted),
                  ),
              ],
            ),
            if (enc['is_shiny'] == true)
              Positioned(top: 0, right: 0, child: Icon(GoldpinsIcons.shiny, size: 13, color: p.shiny)),
          ],
        ),
      ),
    );
  }
}

/// Quick look shown on hover (pointer) or long press (touch): species, types and where it comes from.
class _EncounterSummaryCard extends StatelessWidget {
  const _EncounterSummaryCard({required this.choices, required this.enc});
  final Choices? choices;
  final Map<String, Object?> enc;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final ch = choices;
    final species = enc['species'] as int? ?? 0;
    final types = ch?.speciesTypes(species) ?? const <int>[];
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _sprite(enc, 48),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      enc['species_name'] as String? ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                    ),
                    if (types.isNotEmpty && ch != null) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 4,
                        children: [for (final t in types) TypeTag(type: t, label: ch.typeName(t))],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _FactRow(label: l10n.encounterMethod, value: enc['type'] as String? ?? '—'),
          if (enc['version_name'] is String) _FactRow(label: l10n.encounterGame, value: enc['version_name'] as String),
          if (enc['location_name'] is String)
            _FactRow(label: l10n.encounterLocation, value: enc['location_name'] as String),
          _FactRow(label: l10n.levelLabel, value: _levelText(l10n, enc)),
        ],
      ),
    );
  }
}

/// Shows [card] beside [child] after a short hover; on touch screens a long press opens it as a popover.
class _EncounterHoverCard extends StatefulWidget {
  const _EncounterHoverCard({required this.card, required this.child});
  final Widget card;
  final Widget child;

  @override
  State<_EncounterHoverCard> createState() => _EncounterHoverCardState();
}

class _EncounterHoverCardState extends State<_EncounterHoverCard> {
  static const double _width = 260;
  OverlayEntry? _entry;
  Timer? _timer;

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), _show);
  }

  void _show() {
    if (!mounted || _entry != null) return;
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || overlay == null || overlayBox == null) return;
    final p = GoldpinsPalette.of(context);
    final targetRect = box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    final card = widget.card;
    _entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: CustomSingleChildLayout(
          delegate: _HoverCardPositionDelegate(target: targetRect, cardWidth: _width),
          child: GoldpinsTheme(
            palette: p,
            child: ChamferBox(
              color: p.surface,
              cut: GoldpinsMetrics.cutMd,
              corners: const {Corner.bottomRight},
              elevation: 1,
              child: DefaultTextStyle(
                style: TextStyle(fontSize: 13, color: p.ink, decoration: TextDecoration.none),
                child: card,
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  void _hide() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (GoldpinsMetrics.touch) {
      return GestureDetector(
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;
          showGoldpinsPopover(
            context: context,
            anchor: box.localToGlobal(Offset(0, box.size.height + 4)),
            width: _width,
            child: widget.card,
          );
        },
        child: widget.child,
      );
    }
    return MouseRegion(
      onEnter: (_) => _schedule(),
      onExit: (_) => _hide(),
      child: Listener(onPointerDown: (_) => _hide(), child: widget.child),
    );
  }
}

class _HoverCardPositionDelegate extends SingleChildLayoutDelegate {
  const _HoverCardPositionDelegate({required this.target, required this.cardWidth});

  final Rect target;
  final double cardWidth;

  static const double _margin = 8.0;
  static const double _gap = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final w = math.max(0.0, math.min(cardWidth, constraints.maxWidth - _margin * 2));
    return BoxConstraints(minWidth: w, maxWidth: w, maxHeight: math.max(0.0, constraints.maxHeight - _margin * 2));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = target.right + _gap;
    final left = right + childSize.width <= size.width - _margin
        ? right
        : math.max(_margin, target.left - childSize.width - _gap);
    final maxTop = math.max(_margin, size.height - childSize.height - _margin);
    final top = target.top.clamp(_margin, maxTop).toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_HoverCardPositionDelegate old) => old.target != target || old.cardWidth != cardWidth;
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.label, required this.value, this.trailing});
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: TextStyle(fontSize: 12, color: p.inkSecondary)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: p.ink)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// What one encounter gives: where it comes from, fixed traits, starting moves, abilities and base stats.
class _EncounterDetailPane extends StatefulWidget {
  const _EncounterDetailPane({
    super.key,
    required this.choices,
    required this.summary,
    required this.detail,
    this.onGenerate,
    this.onClose,
  });

  final Choices choices;
  final Map<String, Object?> summary;
  final Future<Map<String, Object?>> detail;
  final VoidCallback? onGenerate;
  final VoidCallback? onClose;

  @override
  State<_EncounterDetailPane> createState() => _EncounterDetailPaneState();
}

class _EncounterDetailPaneState extends State<_EncounterDetailPane> {
  Future<(Map<String, Object?>, GameData)>? _future;
  String? _lang;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = GameData.languageOf(context);
    if (lang != _lang || _future == null) {
      _lang = lang;
      _future = _load(lang);
    }
  }

  Future<(Map<String, Object?>, GameData)> _load(String lang) async =>
      (await widget.detail, await GameData.load(lang));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final onClose = widget.onClose;
    return FutureBuilder<(Map<String, Object?>, GameData)>(
      future: _future,
      builder: (context, snap) {
        final Widget body;
        if (snap.hasError) {
          body = Padding(
            padding: const EdgeInsets.all(24),
            child: Text(l10n.encounterDetailError, style: TextStyle(color: p.inkMuted)),
          );
        } else if (!snap.hasData) {
          body = const Padding(padding: EdgeInsets.all(32), child: Center(child: GoldpinsSpinner(size: 20)));
        } else {
          body = _content(context, snap.data!.$1, snap.data!.$2);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: body)),
            const GoldpinsDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (onClose != null)
                    GoldpinsButton(
                      label: l10n.done,
                      variant: GoldpinsButtonVariant.secondary,
                      size: GoldpinsControlSize.md,
                      onPressed: onClose,
                    ),
                  GoldpinsButton(
                    label: l10n.generateToBox,
                    icon: GoldpinsIcons.add,
                    variant: GoldpinsButtonVariant.primary,
                    size: GoldpinsControlSize.md,
                    onPressed: widget.onGenerate,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _content(BuildContext context, Map<String, Object?> d, GameData data) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final types = [for (final t in (d['types'] as List? ?? const [])) t as int];
    final moves = [for (final m in (d['moves'] as List? ?? const [])) (m as Map)['id'] as int];
    final abilities = [for (final a in (d['abilities'] as List? ?? const [])) (a as Map).cast<String, Object?>()];
    final base = [for (final v in (d['base_stats'] as List? ?? const [])) v as int];
    final statNames = [l10n.statHp, l10n.statAtk, l10n.statDef, l10n.statSpA, l10n.statSpD, l10n.statSpe];
    final gender = d['fixed_gender'] as int?;
    final flawless = d['flawless_ivs'] as int? ?? 0;
    final sectionGap = const SizedBox(height: 16);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _sprite(d, 72),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d['species_name'] as String? ?? '',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.ink),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [for (final t in types) TypeTag(type: t, label: widget.choices.typeName(t))],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _FactRow(label: l10n.encounterMethod, value: d['type'] as String? ?? '—'),
        if (d['version_name'] is String) _FactRow(label: l10n.encounterGame, value: d['version_name'] as String),
        if (d['location_name'] is String) _FactRow(label: l10n.encounterLocation, value: d['location_name'] as String),
        _FactRow(label: l10n.levelLabel, value: _levelText(l10n, d)),
        if (d['fixed_nature'] is String) _FactRow(label: l10n.nature, value: d['fixed_nature'] as String),
        if (gender != null)
          _FactRow(
            label: l10n.gender,
            value: switch (gender) {
              0 => l10n.creatureMale,
              1 => l10n.creatureFemale,
              _ => l10n.genderless,
            },
            trailing: gender == 2
                ? null
                : Icon(
                    gender == 0 ? GoldpinsIcons.male : GoldpinsIcons.female,
                    size: GoldpinsMetrics.iconSm,
                    color: gender == 0 ? PokemonColors.male : PokemonColors.female,
                  ),
          ),
        if (d['fixed_ball'] is String) _FactRow(label: l10n.ball, value: d['fixed_ball'] as String),
        if (d['held_item'] is String) _FactRow(label: l10n.heldItem, value: d['held_item'] as String),
        if (d['shiny'] == 'always' || d['shiny'] == 'never' || flawless > 0) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (d['shiny'] == 'always') SilverPill(label: l10n.encounterShinyAlways),
              if (d['shiny'] == 'never') SilverPill(label: l10n.encounterShinyNever),
              if (flawless > 0) SilverPill(label: l10n.encounterFlawlessIvs(flawless)),
            ],
          ),
        ],
        if (moves.isNotEmpty) ...[
          sectionGap,
          InstrumentHeader(title: d['fixed_moves'] == true ? l10n.encounterFixedMoves : l10n.encounterStartingMoves),
          const SizedBox(height: 6),
          for (final (i, m) in moves.indexed) ...[
            if (i > 0) const SizedBox(height: 2),
            MoveTile(ch: widget.choices, move: m, lead: '${i + 1}'),
          ],
        ],
        if (abilities.isNotEmpty) ...[
          sectionGap,
          InstrumentHeader(title: l10n.encounterAbilities),
          const SizedBox(height: 6),
          for (final a in abilities)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          a['name'] as String? ?? '',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink),
                        ),
                      ),
                      if (a['hidden'] == true) ...[
                        const SizedBox(width: 8),
                        Text(l10n.encounterHiddenAbility.toUpperCase(), style: labelStyle(p.inkMuted, size: 10)),
                      ],
                    ],
                  ),
                  if (data.abilityText(a['id'] as int) case final text?)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(text, style: TextStyle(fontSize: 12, color: p.inkSecondary)),
                    ),
                ],
              ),
            ),
        ],
        if (base.length == 6) ...[
          sectionGap,
          InstrumentHeader(
            title: l10n.encounterBaseStats,
            trailing: Text(
              '${l10n.statTotal} ${base.fold<int>(0, (a, b) => a + b)}',
              style: tabular(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.inkSecondary)),
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < 6; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(statNames[i], style: TextStyle(fontSize: 12, color: p.inkSecondary)),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${base[i]}',
                      textAlign: TextAlign.right,
                      style: tabular(TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.ink)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ValueBar(fraction: base[i] / 255, color: PokemonColors.stats[i], height: 5),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

// ---- F-15: AOT-Safe Batch Editor & Box Sort ----

class BatchEditorView extends StatelessWidget {
  const BatchEditorView({super.key, required this.controller, required this.currentBox});
  final SessionController controller;
  final int currentBox;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SilverCard(
            padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InstrumentHeader(title: l10n.dbTabBatch),
                const SizedBox(height: 14),
                BatchEditForm(controller: controller, currentBox: currentBox),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs the batch editor on the Pokémon picked in the box (F-12).
Future<void> showSelectionBatchDialog(BuildContext context, SessionController controller, List<Loc> selection) {
  final l10n = AppLocalizations.of(context);
  return showGoldpinsDialog<void>(
    context: context,
    title: l10n.selectionBatchTitle(selection.length),
    maxWidth: 560,
    content: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
      child: SingleChildScrollView(
        child: BatchEditForm(
          controller: controller,
          currentBox: controller.box?.index ?? 0,
          selection: selection,
          onDone: () => Navigator.of(context).pop(),
        ),
      ),
    ),
  );
}

/// Batch edit form. With [selection] it acts on those slots only and offers no scope or sorting.
class BatchEditForm extends StatefulWidget {
  const BatchEditForm({super.key, required this.controller, required this.currentBox, this.selection, this.onDone});
  final SessionController controller;
  final int currentBox;
  final List<Loc>? selection;
  final VoidCallback? onDone;

  @override
  State<BatchEditForm> createState() => _BatchEditFormState();
}

class _BatchEditFormState extends State<BatchEditForm> {
  String _scope = 'box';
  String _action = 'max_ivs';
  String _sortBy = 'species';
  bool _shinyOnly = false;
  bool _illegalOnly = false;
  int? _type;
  bool _setShinyValue = true;
  late final TextEditingController _level = TextEditingController(text: '100');
  late final TextEditingController _friendship = TextEditingController(text: '255');
  String? _lastResult;
  List<(int, String)> _types = const [];
  int _rev = -1;

  bool get _forSelection => widget.selection != null;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onSessionChanged);
    _rev = widget.controller.viewRevision;
    _loadTypes();
  }

  @override
  void didUpdateWidget(covariant BatchEditForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onSessionChanged);
      widget.controller.addListener(_onSessionChanged);
      _rev = widget.controller.viewRevision;
      _loadTypes();
    }
  }

  void _onSessionChanged() {
    if (_rev != widget.controller.viewRevision) {
      _rev = widget.controller.viewRevision;
      _loadTypes();
    }
  }

  void _loadTypes() {
    if (widget.controller.isOpen) {
      widget.controller.choices().then((c) {
        if (mounted) setState(() => _types = c.types);
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onSessionChanged);
    _level.dispose();
    _friendship.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final sel = widget.selection;
    final req = <String, Object?>{
      'scope': sel != null ? 'selection' : _scope,
      if (sel != null) 'locs': [for (final l in sel) l.toJson()],
      'box': widget.currentBox,
      'action': _action,
      if (_action == 'sort_box') 'sort_by': _sortBy,
      if (_action == 'set_level') 'level': int.tryParse(_level.text.trim()) ?? 100,
      if (_action == 'set_friendship') 'friendship': int.tryParse(_friendship.text.trim()) ?? 255,
      if (_action == 'set_shiny') 'shiny': _setShinyValue,
      'filter': {'shiny_only': _shinyOnly, 'illegal_only': _illegalOnly, 'exclude_eggs': true, 'type': ?_type},
    };
    final res = await widget.controller.batchEdit(req);
    if (res != null && mounted) {
      final l10n = AppLocalizations.of(context);
      setState(() {
        _lastResult = l10n.batchResultSummary(res['matched'] as int? ?? 0, res['modified'] as int? ?? 0);
      });
      widget.onDone?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final isBundle = widget.controller.summary?.isPkmBundle ?? false;
    final editable = widget.controller.editable && !widget.controller.busy;
    final label = labelStyle(p.inkSecondary, size: 10.5, weight: FontWeight.w600);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_forSelection) ...[
          Text(l10n.batchScope.toUpperCase(), style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in [
                ('box', l10n.scopeCurrentBox),
                ('all_boxes', l10n.scopeAllBoxes),
                if (!isBundle) ('party', l10n.partyTitle),
                ('all', l10n.scopeAll),
              ])
                GoldpinsChip(
                  label: entry.$2,
                  selected: _scope == entry.$1,
                  onSelected: (_) => setState(() => _scope = entry.$1),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Text(l10n.batchAction.toUpperCase(), style: label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in [
              ('max_ivs', l10n.maxIvs),
              ('clear_evs', l10n.batchClearEvs),
              ('set_level', l10n.batchSetLevel),
              ('set_shiny', l10n.batchSetShiny),
              ('set_friendship', l10n.batchSetFriendship),
              if (!isBundle) ('set_ot_to_trainer', l10n.batchSetOt),
              ('fix_legality', l10n.legalityFixQuick),
              ('heal_pp', l10n.batchHealPp),
              if (!_forSelection && !isBundle) ('sort_box', l10n.batchSortBox),
            ])
              GoldpinsChip(
                label: entry.$2,
                selected: _action == entry.$1,
                onSelected: (_) => setState(() => _action = entry.$1),
              ),
          ],
        ),
        if (_action == 'set_level') ...[
          const SizedBox(height: 12),
          GoldpinsTextField(
            controller: _level,
            label: l10n.levelLabel,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
          ),
        ],
        if (_action == 'set_friendship') ...[
          const SizedBox(height: 12),
          GoldpinsTextField(
            controller: _friendship,
            label: '${l10n.friendship} (0–255)',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
          ),
        ],
        if (_action == 'set_shiny') ...[
          const SizedBox(height: 12),
          GoldpinsSwitchRow(
            label: l10n.shiny,
            value: _setShinyValue,
            onChanged: (v) => setState(() => _setShinyValue = v),
          ),
        ],
        if (_action == 'sort_box') ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in [
                ('species', l10n.species),
                ('level', l10n.levelLabel),
                ('shiny', l10n.shiny),
                ('name', l10n.trainerName),
              ])
                GoldpinsChip(
                  label: s.$2,
                  selected: _sortBy == s.$1,
                  onSelected: (_) => setState(() => _sortBy = s.$1),
                ),
            ],
          ),
        ],
        if (_action != 'sort_box' && !_forSelection) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GoldpinsChip(
                label: l10n.filterShinyOnly,
                icon: GoldpinsIcons.shiny,
                selected: _shinyOnly,
                onSelected: (v) => setState(() => _shinyOnly = v),
              ),
              GoldpinsChip(
                label: l10n.filterIllegalOnly,
                icon: GoldpinsIcons.warning,
                selected: _illegalOnly,
                onSelected: (v) => setState(() => _illegalOnly = v),
              ),
              if (_types.isNotEmpty)
                Builder(
                  builder: (chipContext) => GoldpinsChip(
                    label: _type == null
                        ? l10n.filterType
                        : _types.firstWhere((t) => t.$1 == _type, orElse: () => (_type!, '#$_type')).$2,
                    icon: GoldpinsIcons.filter,
                    selected: _type != null,
                    onSelected: (_) async {
                      final v = await pickTypeFilter(chipContext, _types, _type);
                      if (v != null && mounted) setState(() => _type = v < 0 ? null : v);
                    },
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                _lastResult ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: p.inkSecondary, fontWeight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: 12),
            GoldpinsButton(
              label: l10n.batchRun,
              icon: GoldpinsIcons.play,
              variant: GoldpinsButtonVariant.primary,
              size: GoldpinsControlSize.md,
              onPressed: editable ? _run : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// Menu of types under [context]'s widget. Returns the type id, -1 for "any type", or null when dismissed.
Future<int?> pickTypeFilter(BuildContext context, List<(int, String)> types, int? current) {
  final l10n = AppLocalizations.of(context);
  final box = context.findRenderObject() as RenderBox?;
  final anchor = box == null ? Offset.zero : box.localToGlobal(Offset(0, box.size.height + 4));
  return showGoldpinsMenu<int>(
    context: context,
    anchor: anchor,
    width: 180,
    items: [
      GoldpinsMenuItem(value: -1, label: l10n.filterAnyType, selected: current == null),
      null,
      for (final t in types) GoldpinsMenuItem(value: t.$1, label: t.$2, selected: current == t.$1),
    ],
  );
}

// ---- F-13: Showdown Text Import ----

class ShowdownImportView extends StatefulWidget {
  const ShowdownImportView({super.key, required this.controller, required this.currentBox});
  final SessionController controller;
  final int currentBox;

  @override
  State<ShowdownImportView> createState() => _ShowdownImportViewState();
}

class _ShowdownImportViewState extends State<ShowdownImportView> {
  late final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Loc? _firstEmptyInCurrentBox() {
    final b = widget.controller.box;
    if (b != null) {
      for (final s in b.slots) {
        if (s.isEmpty && !s.locked) return s.loc;
      }
    }
    return null;
  }

  Future<void> _import() async {
    final raw = _text.text.trim();
    if (raw.isEmpty) return;
    final target = _firstEmptyInCurrentBox() ?? Loc(widget.currentBox, 0);
    await widget.controller.importShowdown(target, raw);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final editable = widget.controller.editable && !widget.controller.busy;

    return SingleChildScrollView(
      padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SilverCard(
            padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InstrumentHeader(title: l10n.dbTabShowdown),
                const SizedBox(height: 12),
                GoldpinsTextField(
                  controller: _text,
                  enabled: editable,
                  minLines: 8,
                  maxLines: 14,
                  monospace: true,
                  hintText: l10n.showdownPlaceholder,
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    GoldpinsButton(
                      label: l10n.paste,
                      icon: GoldpinsIcons.paste,
                      variant: GoldpinsButtonVariant.secondary,
                      size: GoldpinsControlSize.md,
                      onPressed: editable
                          ? () async {
                              final clip = await Clipboard.getData(Clipboard.kTextPlain);
                              if (clip?.text != null && mounted) setState(() => _text.text = clip!.text!);
                            }
                          : null,
                    ),
                    GoldpinsButton(
                      label: l10n.importShowdown,
                      icon: GoldpinsIcons.download,
                      variant: GoldpinsButtonVariant.primary,
                      size: GoldpinsControlSize.md,
                      onPressed: editable ? _import : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
