// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'game_data.dart';
import 'icons.dart';
import 'pokemon_colors.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';

/// One row of a [showRichPicker] list.
class PickerEntry {
  const PickerEntry(this.id, this.label, {this.alias, this.leading, this.trailing, this.help, this.detail});

  final int id;
  final String label;

  /// Second name to search by (English when the app shows another language).
  final String? alias;
  final Widget? leading;
  final Widget? trailing;

  /// One line under the label (an ability's effect).
  final String? help;

  /// Shown under the row when its details button is pressed (a move's numbers and effect).
  final Widget? detail;
}

/// A dropdown filter above the list: [options] are (value, label); null is "any".
class PickerFilter {
  const PickerFilter({required this.anyLabel, required this.options, required this.test, this.icon, this.leading});

  final String anyLabel;
  final List<(Object, String)> options;
  final bool Function(int id, Object value) test;
  final IconData? icon;

  /// Art shown before each option in the menu (a type's colour swatch).
  final Widget Function(Object value)? leading;
}

/// An ordering of the list besides the default one; [compare] sorts entry ids.
class PickerSort {
  const PickerSort({required this.label, required this.compare});

  final String label;
  final int Function(int a, int b) compare;
}

/// Searchable list with optional per-row art, tags, help text, details and dropdown filters.
/// Returns the chosen id, or null when dismissed.
Future<int?> showRichPicker(
  BuildContext context, {
  required String title,
  required List<PickerEntry> entries,
  required int current,
  String? noneLabel,
  List<PickerFilter> filters = const [],
  List<PickerSort> sorts = const [],
  double width = 460,
}) {
  final l10n = AppLocalizations.of(context);
  return showGoldpinsDialog<int>(
    context: context,
    title: title,
    maxWidth: width + 40,
    content: _RichPicker(
      entries: entries,
      current: current,
      noneLabel: noneLabel,
      filters: filters,
      sorts: sorts,
      width: width,
    ),
    actions: [
      GoldpinsButton(
        label: l10n.cancel,
        variant: GoldpinsButtonVariant.ghost,
        size: GoldpinsControlSize.sm,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

class _RichPicker extends StatefulWidget {
  const _RichPicker({
    required this.entries,
    required this.current,
    required this.noneLabel,
    required this.filters,
    required this.sorts,
    required this.width,
  });

  final List<PickerEntry> entries;
  final int current;
  final String? noneLabel;
  final List<PickerFilter> filters;
  final List<PickerSort> sorts;
  final double width;

  @override
  State<_RichPicker> createState() => _RichPickerState();
}

class _RichPickerState extends State<_RichPicker> {
  String _query = '';
  late final List<Object?> _filterValues = List.filled(widget.filters.length, null);
  int? _expanded;
  final _filterKeys = <GlobalKey>[];
  final _sortKey = GlobalKey();

  /// Index into the picker's sorts; null is the default order.
  int? _sort;

  Future<void> _chooseSort(String defaultLabel) async {
    final box = _sortKey.currentContext?.findRenderObject() as RenderBox?;
    final anchor = box == null ? const Offset(40, 120) : box.localToGlobal(Offset(0, box.size.height + 4));
    final v = await showGoldpinsMenu<int>(
      context: context,
      anchor: anchor,
      width: 190,
      items: [
        GoldpinsMenuItem(value: -1, label: defaultLabel, selected: _sort == null),
        for (final (i, s) in widget.sorts.indexed) GoldpinsMenuItem(value: i, label: s.label, selected: _sort == i),
      ],
    );
    if (v == null || !mounted) return;
    setState(() => _sort = v < 0 ? null : v);
  }

  Future<void> _chooseFilter(int i) async {
    final f = widget.filters[i];
    final box = _filterKeys[i].currentContext?.findRenderObject() as RenderBox?;
    final anchor = box == null ? const Offset(40, 120) : box.localToGlobal(Offset(0, box.size.height + 4));
    final v = await showGoldpinsMenu<Object>(
      context: context,
      anchor: anchor,
      width: 190,
      items: [
        GoldpinsMenuItem(value: const _Any(), label: f.anyLabel, selected: _filterValues[i] == null),
        for (final (value, label) in f.options)
          GoldpinsMenuItem(
            value: value,
            label: label,
            selected: _filterValues[i] == value,
            leading: f.leading?.call(value),
          ),
      ],
    );
    if (v == null || !mounted) return;
    setState(() => _filterValues[i] = v is _Any ? null : v);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final q = _query.trim().toLowerCase();
    bool passes(PickerEntry e) {
      for (var i = 0; i < widget.filters.length; i++) {
        final v = _filterValues[i];
        if (v != null && !widget.filters[i].test(e.id, v)) return false;
      }
      return q.isEmpty ||
          e.label.toLowerCase().contains(q) ||
          (e.alias?.toLowerCase().contains(q) ?? false) ||
          '${e.id}' == q;
    }

    final filtering = _filterValues.any((v) => v != null);
    final matches = [
      for (final e in widget.entries)
        if (e.id != 0 && passes(e)) e,
    ];
    if (_sort case final int s) {
      final compare = widget.sorts[s].compare;
      // Stable: ties keep the default (alphabetical) order.
      final order = {for (final (i, e) in matches.indexed) e.id: i};
      matches.sort((a, b) {
        final c = compare(a.id, b.id);
        return c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
      });
    }
    final list = [
      if (widget.noneLabel != null && q.isEmpty && !filtering && _sort == null) PickerEntry(0, widget.noneLabel!),
      ...matches,
    ];
    while (_filterKeys.length < widget.filters.length) {
      _filterKeys.add(GlobalKey());
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.width, maxHeight: 460),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GoldpinsTextField(
            autofocus: true,
            showClear: true,
            prefixIcon: GoldpinsIcons.search,
            hintText: l10n.search,
            onChanged: (v) => setState(() => _query = v),
            onSubmitted: (_) {
              if (list.isNotEmpty) Navigator.of(context).pop(list.first.id);
            },
          ),
          if (widget.filters.isNotEmpty || widget.sorts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < widget.filters.length; i++)
                  KeyedSubtree(
                    key: _filterKeys[i],
                    child: GoldpinsChip(
                      icon: widget.filters[i].icon ?? GoldpinsIcons.filter,
                      label: _filterValues[i] == null
                          ? widget.filters[i].anyLabel
                          : widget.filters[i].options.firstWhere((o) => o.$1 == _filterValues[i]).$2,
                      selected: _filterValues[i] != null,
                      onSelected: (_) => _chooseFilter(i),
                    ),
                  ),
                if (widget.sorts.isNotEmpty)
                  KeyedSubtree(
                    key: _sortKey,
                    child: GoldpinsChip(
                      icon: GoldpinsIcons.sort,
                      label: _sort == null ? l10n.sortDefault : widget.sorts[_sort!].label,
                      selected: _sort != null,
                      onSelected: (_) => _chooseSort(l10n.sortDefault),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.noResults,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.inkMuted),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final e = list[i];
                      final selected = e.id == widget.current;
                      final open = _expanded == e.id && e.detail != null;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              selected: selected,
                              child: TactilePress(
                                onTap: () => Navigator.of(context).pop(e.id),
                                borderRadius: BorderRadius.zero,
                                pressScale: 1,
                        semanticLabel: e.label,
                        builder: (context, hovered, _, _) => HoverBox(
                          state: selected,
                          constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          color: selected
                              ? p.accentSoft
                              : hovered
                              ? p.field
                              : p.field.withValues(alpha: 0),
                          child: Row(
                            children: [
                              if (e.leading != null) ...[e.leading!, const SizedBox(width: 8)],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      e.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                        color: p.ink,
                                      ),
                                    ),
                                    if (e.help case final String help when help.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          help,
                                          style: TextStyle(fontSize: 11.5, height: 1.35, color: p.inkSecondary),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (e.trailing != null) ...[const SizedBox(width: 8), e.trailing!],
                              if (e.detail != null)
                                GoldpinsIconButton(
                                  tooltip: l10n.moveDetails,
                                  size: GoldpinsControlSize.sm,
                                  iconSize: GoldpinsMetrics.iconSm,
                                  icon: open ? GoldpinsIcons.caretUp : GoldpinsIcons.info,
                                  color: p.inkSecondary,
                                  onPressed: () => setState(() => _expanded = open ? null : e.id),
                                ),
                              if (selected) ...[
                                const SizedBox(width: 4),
                                Icon(GoldpinsIcons.check, size: GoldpinsMetrics.iconSm, color: p.ink),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (open)
                        Container(
                          margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: p.field),
                          child: e.detail,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Any {
  const _Any();
}

// ---- Pickers for each kind of choice ----

String? _alias(List<(int, String)> list, int id) => Choices.aliasesOf(list)[id];

List<PickerFilter> _typeFilter(AppLocalizations l10n, Choices ch, List<int> Function(int id) typesOf) => [
  if (ch.types.isNotEmpty)
    PickerFilter(
      anyLabel: l10n.filterAnyType,
      options: [for (final t in ch.types) (t.$1, t.$2)],
      test: (id, v) => typesOf(id).contains(v),
      leading: (v) => TypeSwatch(type: v as int),
    ),
];

/// Species with sprite and types; filters by type and generation.
Future<int?> showSpeciesPicker(BuildContext context, Choices ch, {required int current, String? noneLabel}) {
  final l10n = AppLocalizations.of(context);
  final gens = {for (final s in ch.species) ch.speciesGeneration(s.$1)}..remove(0);
  return showRichPicker(
    context,
    title: l10n.species,
    current: current,
    noneLabel: noneLabel,
    filters: [
      ..._typeFilter(l10n, ch, ch.speciesTypes),
      if (gens.length > 1)
        PickerFilter(
          anyLabel: l10n.filterAnyGeneration,
          options: [for (final g in gens.toList()..sort()) (g, l10n.generationBadge(g))],
          test: (id, v) => ch.speciesGeneration(id) == v,
        ),
    ],
    entries: [
      for (final s in ch.species)
        PickerEntry(
          s.$1,
          s.$2,
          alias: _alias(ch.species, s.$1),
          leading: SizedBox(width: 68, height: 56, child: SpriteImage('b_${s.$1}', maxScale: 1)),
          trailing: _TypeTags(types: ch.speciesTypes(s.$1), names: ch.typeName),
        ),
    ],
  );
}

/// Moves with type, category and power; filters by type and category; details show numbers and effect.
Future<int?> showMovePicker(
  BuildContext context,
  Choices ch,
  GameData? data, {
  required int current,
  String? noneLabel,
}) {
  final l10n = AppLocalizations.of(context);
  final p = GoldpinsPalette.of(context);
  String catName(MoveCategory c) => switch (c) {
    MoveCategory.physical => l10n.movePhysical,
    MoveCategory.special => l10n.moveSpecial,
    MoveCategory.status => l10n.moveStatus,
  };
  return showRichPicker(
    context,
    title: l10n.moves,
    current: current,
    noneLabel: noneLabel,
    width: 500,
    sorts: [
      if (data != null)
        PickerSort(
          label: l10n.sortPowerDesc,
          // Highest power first; moves without a power (status, fixed damage) last.
          compare: (a, b) => (data.moves[b]?.power ?? -1).compareTo(data.moves[a]?.power ?? -1),
        ),
    ],
    filters: [
      ..._typeFilter(l10n, ch, (id) => [ch.moveType(id)]),
      if (data != null)
        PickerFilter(
          anyLabel: l10n.filterAnyCategory,
          options: [
            ('damaging', l10n.moveDamaging),
            (MoveCategory.physical, l10n.movePhysical),
            (MoveCategory.special, l10n.moveSpecial),
            (MoveCategory.status, l10n.moveStatus),
          ],
          test: (id, v) {
            final m = data.moves[id];
            if (m == null) return false;
            return v == 'damaging' ? m.damaging : m.category == v;
          },
        ),
    ],
    entries: [
      for (final m in ch.moves)
        () {
          final info = data?.moves[m.$1];
          final type = ch.moveType(m.$1);
          return PickerEntry(
            m.$1,
            m.$2,
            alias: _alias(ch.moves, m.$1),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (info != null)
                  SizedBox(
                    width: 34,
                    child: Text(
                      info.power == null ? '—' : '${info.power}',
                      textAlign: TextAlign.right,
                      style: tabular(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.inkSecondary)),
                    ),
                  ),
                const SizedBox(width: 8),
                if (type >= 0) TypeTag(type: type, label: ch.typeName(type)),
              ],
            ),
            detail: info == null
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (type >= 0) TypeTag(type: type, label: ch.typeName(type)),
                          _Fact(l10n.filterCategory, catName(info.category)),
                          _Fact(l10n.movePower, info.power == null ? '—' : '${info.power}'),
                          _Fact(l10n.moveAccuracy, info.accuracy == null ? '—' : '${info.accuracy}%'),
                          _Fact(l10n.movePp, info.pp == null ? '—' : '${info.pp}'),
                          if (info.priority != 0)
                            _Fact(l10n.movePriority, info.priority > 0 ? '+${info.priority}' : '${info.priority}'),
                        ],
                      ),
                      if (data?.moveText(m.$1) case final String text) ...[
                        const SizedBox(height: 8),
                        Text(text, style: TextStyle(fontSize: 12.5, height: 1.4, color: p.ink)),
                      ],
                    ],
                  ),
          );
        }(),
    ],
  );
}

/// Natures with the raised and lowered stat, colour-coded like the stat gauges.
Future<int?> showNaturePicker(BuildContext context, Choices ch, {required int current}) {
  final l10n = AppLocalizations.of(context);
  return showRichPicker(
    context,
    title: l10n.nature,
    width: 400,
    entries: [
      for (final n in ch.natures)
        PickerEntry(
          // Nature 0 is a real nature (Hardy); shift ids by one so the picker's "none" slot stays free.
          n.$1 + 1,
          n.$2,
          trailing: NatureShifts(nature: n.$1),
        ),
    ],
    current: current + 1,
  ).then((v) => v == null ? null : v - 1);
}

/// Abilities with their effect under the name.
Future<int?> showAbilityPicker(BuildContext context, Choices ch, GameData? data, {required int current}) {
  final l10n = AppLocalizations.of(context);
  return showRichPicker(
    context,
    title: l10n.ability,
    current: current,
    entries: [
      for (final a in ch.abilities)
        PickerEntry(a.$1, a.$2, alias: _alias(ch.abilities, a.$1), help: data?.abilityText(a.$1)),
    ],
  );
}

/// Items with their sprite.
/// Localized name of a bag pocket type from the engine (`Medicine`, `Balls`, …); the raw name if unknown.
String pouchName(AppLocalizations l10n, String type) => switch (type) {
  'Items' => l10n.pouchItems,
  'KeyItems' => l10n.pouchKeyItems,
  'TMHMs' => l10n.pouchTMHMs,
  'Medicine' => l10n.pouchMedicine,
  'Berries' => l10n.pouchBerries,
  'Balls' => l10n.pouchBalls,
  'BattleItems' => l10n.pouchBattleItems,
  'MailItems' => l10n.pouchMailItems,
  'ZCrystals' => l10n.pouchZCrystals,
  'Candy' => l10n.pouchCandy,
  'Treasure' => l10n.pouchTreasure,
  'Ingredients' => l10n.pouchIngredients,
  'MegaStones' => l10n.pouchMegaStones,
  _ => type,
};

/// Items with their icons; [pouches] (the game's bag pockets) add a category filter.
Future<int?> showItemPicker(
  BuildContext context,
  List<(int, String)> items, {
  required String title,
  required int current,
  String? noneLabel,
  List<(String, Set<int>)> pouches = const [],
}) {
  // Only pockets that hold at least one of the listed items (key items, for one, cannot be held).
  final ids = {for (final it in items) it.$1};
  final usable = [
    for (final e in pouches)
      if (e.$2.any(ids.contains)) e,
  ];
  return _showItemPicker(context, items, title: title, current: current, noneLabel: noneLabel, pouches: usable);
}

Future<int?> _showItemPicker(
  BuildContext context,
  List<(int, String)> items, {
  required String title,
  required int current,
  String? noneLabel,
  required List<(String, Set<int>)> pouches,
}) => showRichPicker(
  context,
  title: title,
  current: current,
  noneLabel: noneLabel,
  width: 420,
  filters: [
    if (pouches.length > 1)
      PickerFilter(
        anyLabel: AppLocalizations.of(context).filterAnyCategory,
        options: [for (final (type, _) in pouches) (type, pouchName(AppLocalizations.of(context), type))],
        test: (id, v) => pouches.any((e) => e.$1 == v && e.$2.contains(id)),
      ),
  ],
  entries: [
    for (final it in items)
      PickerEntry(
        it.$1,
        it.$2,
        alias: _alias(items, it.$1),
        leading: SizedBox(
          width: 28,
          height: 28,
          child: SpriteImage('bitem_${it.$1}', fallback: 'bitem_unk', maxScale: 1),
        ),
      ),
  ],
);

/// Poké Balls with their sprite.
Future<int?> showBallPicker(BuildContext context, Choices ch, {required int current}) {
  final l10n = AppLocalizations.of(context);
  return showRichPicker(
    context,
    title: l10n.ball,
    current: current,
    width: 380,
    entries: [
      for (final b in ch.balls)
        PickerEntry(
          b.$1,
          b.$2,
          leading: SizedBox(width: 28, height: 28, child: SpriteImage('_ball${b.$1}', maxScale: 1)),
        ),
    ],
  );
}

class _TypeTags extends StatelessWidget {
  const _TypeTags({required this.types, required this.names});
  final List<int> types;
  final String Function(int) names;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, t) in types.indexed) ...[if (i > 0) const SizedBox(width: 4), TypeTag(type: t, label: names(t))],
    ],
  );
}

/// The raised and lowered stat of [nature], colour-coded, or "neutral".
class NatureShifts extends StatelessWidget {
  const NatureShifts({super.key, required this.nature});
  final int nature;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final stats = [l10n.statHp, l10n.statAtk, l10n.statDef, l10n.statSpA, l10n.statSpD, l10n.statSpe];
    return switch (natureEffect(nature)) {
      (final int up, final int down) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StatShift('▲ ${stats[up]}', PokemonColors.stats[up]),
          const SizedBox(width: 6),
          _StatShift('▼ ${stats[down]}', PokemonColors.stats[down]),
        ],
      ),
      null => Text(l10n.natureNeutral, style: TextStyle(fontSize: 11.5, color: p.inkSecondary)),
    };
  }
}

class _StatShift extends StatelessWidget {
  const _StatShift(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: color, width: 3)),
    ),
    child: Text(
      text,
      style: tabular(TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: GoldpinsPalette.of(context).ink)),
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(), style: labelStyle(p.inkSecondary, size: 10)),
        const SizedBox(width: 5),
        Text(
          value,
          style: tabular(TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink)),
        ),
      ],
    );
  }
}

/// A chosen move as the editor shows it everywhere: type-coloured edge, [lead] (slot number or label), name,
/// type tag and the picker mark. Tapping opens [showMovePicker] through [onTap].
class MoveTile extends StatelessWidget {
  const MoveTile({super.key, required this.ch, required this.move, required this.lead, this.onTap, this.changed = false});

  final Choices ch;
  final int move;
  final String lead;
  final VoidCallback? onTap;

  /// Staged but not applied (accent mark at the start).
  final bool changed;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final type = ch.moveType(move);
    final name = move == 0 ? '—' : ch.moves.firstWhere((m) => m.$1 == move, orElse: () => (move, '#$move')).$2;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TactilePress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      pressScale: 0.99,
      semanticLabel: '$lead $name',
      builder: (context, hovered, _, _) => AnimatedContainer(
        duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
        constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
        decoration: BoxDecoration(
          color: hovered && onTap != null ? p.field : p.field.withValues(alpha: 0),
          border: Border(
            left: BorderSide(
              width: 3,
              color: type < 0 || move == 0 ? p.field.withValues(alpha: 0) : PokemonColors.type(type),
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(9, 8, 12, 8),
        child: Row(
          children: [
            if (changed) Container(width: 2, height: 16, color: p.accent, margin: const EdgeInsets.only(right: 8)),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 20),
              child: Text(lead, style: tabular(TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.inkMuted))),
            ),
            if (lead.length > 2) const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: move == 0 ? p.inkMuted : p.ink,
                  fontWeight: move == 0 ? FontWeight.w400 : FontWeight.w500,
                ),
              ),
            ),
            if (type >= 0 && move != 0) ...[const SizedBox(width: 8), TypeTag(type: type, label: ch.typeName(type))],
            if (onTap != null) ...[const SizedBox(width: 8), Icon(GoldpinsIcons.picker, size: GoldpinsMetrics.iconSm, color: p.inkMuted)],
          ],
        ),
      ),
    );
  }
}

/// A chosen species, item, ball, nature or ability, drawn like its row in the picker (sprite, name, types or
/// stat changes) inside a field box, with the picker mark.
class PickedValue extends StatelessWidget {
  const PickedValue({super.key, required this.ch, required this.source, required this.value, this.onTap, this.width = 240});

  final Choices ch;

  /// species, items, balls, natures, abilities or types.
  final String source;
  final int value;
  final VoidCallback? onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final list = switch (source) {
      'species' => ch.species,
      'items' => ch.items,
      'balls' => ch.balls,
      'natures' => ch.natures,
      'abilities' => ch.abilities,
      'types' => ch.types,
      _ => const <(int, String)>[],
    };
    final name = list.firstWhere((o) => o.$1 == value, orElse: () => (value, value == 0 ? l10n.none : '#$value')).$2;
    final none = value == 0 && source != 'natures' && source != 'types';
    final Widget? leading = none
        ? null
        : switch (source) {
            'species' => SizedBox(width: 32, height: 28, child: SpriteImage('b_$value', maxScale: 1)),
            'items' => SizedBox(width: 20, height: 20, child: SpriteImage('bitem_$value', fallback: 'bitem_unk', maxScale: 1)),
            'balls' => SizedBox(width: 20, height: 20, child: SpriteImage('_ball$value', maxScale: 1)),
            _ => null,
          };
    final Widget? trailing = switch (source) {
      'species' when !none => _TypeTags(types: ch.speciesTypes(value), names: ch.typeName),
      'natures' => NatureShifts(nature: value),
      'types' => TypeTag(type: value, label: name),
      _ => null,
    };
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: TactilePress(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        pressScale: 0.995,
        semanticLabel: name,
        builder: (context, hovered, _, _) => AnimatedContainer(
          duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
          constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: hovered && onTap != null ? p.fieldHover : p.field),
          child: Row(
            children: [
              if (leading != null) ...[leading, const SizedBox(width: 8)],
              if (source != 'types')
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: none ? p.inkMuted : p.ink, fontWeight: FontWeight.w500),
                  ),
                )
              else
                const Spacer(),
              if (trailing != null) ...[const SizedBox(width: 8), Flexible(child: trailing)],
              if (onTap != null) ...[const SizedBox(width: 8), Icon(GoldpinsIcons.picker, size: GoldpinsMetrics.iconSm, color: p.inkMuted)],
            ],
          ),
        ),
      ),
    );
  }
}
