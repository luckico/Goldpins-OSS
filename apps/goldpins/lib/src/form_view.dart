// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'form_files.dart';
import 'form_labels.dart';
import 'game_data.dart';
import 'icons.dart';
import 'pickers.dart';
import 'pokemon_colors.dart';
import 'records_view.dart' show NumberField;
import 'session.dart';
import 'sprite_pack.dart';
import 'theme.dart';
import 'widgets.dart';

/// One field of an engine form (F-11 advanced fields, F-23 save editors).
class FormFieldSpec {
  FormFieldSpec(Map<String, Object?> j)
    : key = j['key'] as String,
      label = j['label'] as String,
      text = j['text'] as String?,
      kind = j['kind'] as String,
      value = j['value'],
      min = (j['min'] as num?)?.toInt() ?? 0,
      max = (j['max'] as num?)?.toInt() ?? 0,
      maxLength = (j['max_length'] as num?)?.toInt() ?? 64,
      source = j['source'] as String?,
      sprite = j['sprite'] as String?,
      options = [for (final o in (j['options'] as List? ?? const [])) ((o as List)[0] as int, o[1] as String)],
      readOnly = j['readonly'] == true;

  final String key;
  final String label;
  final String? text;
  final String kind;
  final Object? value;
  final int min;
  final int max;
  final int maxLength;
  final String? source;

  /// Sprite atlas name shown before the label (a species or item the field is about).
  final String? sprite;
  final List<(int, String)> options;
  final bool readOnly;
}

class FormSectionSpec {
  FormSectionSpec(Map<String, Object?> j)
    : title = j['title'] as String,
      text = j['text'] as String?,
      sprite = j['sprite'] as String?,
      fields = [for (final f in (j['fields'] as List? ?? const [])) FormFieldSpec((f as Map).cast())],
      actions = [for (final a in (j['actions'] as List? ?? const [])) FormActionSpec((a as Map).cast())],
      files = [for (final f in (j['files'] as List? ?? const [])) FormFileSpec((f as Map).cast())];

  final String title;
  final String? text;

  /// Sprite for the whole section (a raid's or roamer's species).
  final String? sprite;
  final List<FormFieldSpec> fields;
  final List<FormActionSpec> actions;
  final List<FormFileSpec> files;

  bool get hasExtras => actions.isNotEmpty || files.isNotEmpty;
}

/// Loaded form plus the changes not yet applied. Several views can show parts of one form
/// (the creature editor spreads its sections over its tabs and applies them together).
class EngineFormController extends ChangeNotifier {
  EngineFormController({required this.load, required this.save});

  final Future<Map<String, Object?>> Function() load;
  final Future<Map<String, Object?>?> Function(Map<String, Object?> changes) save;

  List<FormSectionSpec> sections = const [];

  /// Buttons for the whole form.
  List<FormActionSpec> actions = const [];
  final Map<String, Object?> pending = {};
  bool loading = true;
  bool saving = false;

  /// Bumped whenever values are replaced, so inputs rebuild with the new values.
  int generation = 0;
  bool _disposed = false;

  bool get hasPending => pending.isNotEmpty;

  FormSectionSpec? section(String title) {
    for (final s in sections) {
      if (s.title == title) return s;
    }
    return null;
  }

  void _take(Map<String, Object?> json) {
    sections = [for (final s in (json['sections'] as List? ?? const [])) FormSectionSpec((s as Map).cast())];
    actions = [for (final a in (json['actions'] as List? ?? const [])) FormActionSpec((a as Map).cast())];
    pending.clear();
    generation++;
  }

  /// Shows a form the engine returned after a button or file import.
  void replace(Map<String, Object?> json) {
    if (_disposed) return;
    _take(json);
    notifyListeners();
  }

  Future<void> reload() async {
    try {
      final json = await load();
      if (_disposed) return;
      _take(json);
    } on Object {
      // Keep what is shown; the caller reports engine errors.
    }
    loading = false;
    if (!_disposed) notifyListeners();
  }

  /// Applies [changes] (default: everything pending). Returns false when the engine refused.
  Future<bool> apply([Map<String, Object?>? changes]) async {
    final send = changes ?? Map.of(pending);
    if (send.isEmpty) return true;
    saving = true;
    notifyListeners();
    final r = await save(send);
    if (_disposed) return r != null;
    saving = false;
    if (r != null) _take(r);
    notifyListeners();
    return r != null;
  }

  void set(FormFieldSpec f, Object? v) {
    if (v == f.value) {
      pending.remove(f.key);
    } else {
      pending[f.key] = v;
    }
    notifyListeners();
  }

  void reset() {
    if (pending.isEmpty) return;
    pending.clear();
    generation++;
    notifyListeners();
  }

  Object? valueOf(FormFieldSpec f) => pending.containsKey(f.key) ? pending[f.key] : f.value;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

bool _matches(FormFieldSpec f, String q, AppLocalizations l10n) {
  if (q.isEmpty) return true;
  return fieldLabel(l10n, f.label, f.text).toLowerCase().contains(q) ||
      f.label.toLowerCase().contains(q) ||
      (f.text?.toLowerCase().contains(q) ?? false);
}

/// The named sections of a form as plain cards, for embedding in a scrolling page.
/// Fields only: changes are staged in [controller] and applied by the page.
class FormSectionsView extends StatelessWidget {
  const FormSectionsView({
    super.key,
    required this.controller,
    required this.include,
    required this.editable,
    this.choices,
    this.query = '',
    this.showTitles = true,
    this.folding = false,
    this.moves,
    this.gameData,
  });

  final EngineFormController controller;
  final List<String> include;
  final bool editable;
  final Choices? choices;
  final String query;
  final bool showTitles;

  /// Each section is a closed fold card with its title in the header.
  final bool folding;

  /// Moves picked in the editor but not applied yet, by slot (1–4); PP rows follow them.
  final Map<int, int>? moves;

  /// Base PP of moves, for those previews.
  final GameData? gameData;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final p = GoldpinsPalette.of(context);
      final q = query.trim().toLowerCase();
      final cards = <Widget>[];
      for (final id in include) {
        final s = controller.section(id);
        if (s == null) continue;
        final fields = [
          for (final f in s.fields)
            if (_matches(f, q, l10n)) f,
        ];
        if (fields.isEmpty) continue;
        final blocks = fieldBlocks(
          fields,
          controller,
          editable: editable && !controller.saving,
          choices: choices,
          moves: moves,
          gameData: gameData,
        );
        if (folding) {
          cards.add(
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FoldCard(
                key: ValueKey('fold-${s.title}'),
                title: sectionTitle(l10n, s.title, s.text),
                count: fields.length,
                changed: fields.where((f) => controller.pending.containsKey(f.key)).length,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Rows in a fold need no rules between them.
                    ...blocks,
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          );
          continue;
        }
        cards.add(
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showTitles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      sectionTitle(l10n, s.title, s.text),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.inkSecondary),
                    ),
                  ),
                if (showTitles)
                  SilverCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: blocks,
                    ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: blocks,
                  ),
              ],
            ),
          ),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards);
    },
  );
}

/// Skeleton placeholder matching [EngineFormView]'s search bar + field rows for smooth loading.
class GoldpinsFormSkeleton extends StatelessWidget {
  const GoldpinsFormSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final padH = GoldpinsMetrics.isCompact(context) ? 12.0 : 16.0;
    return GoldpinsShimmer(
      child: Padding(
        padding: EdgeInsets.fromLTRB(padH, 12, padH, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GoldpinsSkeletonBar(height: GoldpinsMetrics.controlMd),
            const SizedBox(height: 16),
            for (var i = 0; i < 6; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    GoldpinsSkeletonBar(width: i.isEven ? 116 : 92, height: 14),
                    const Spacer(),
                    GoldpinsSkeletonBar(width: i % 3 == 0 ? 52 : 124, height: GoldpinsMetrics.controlMd),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A card whose body folds under a header (title, changed count, item count); closed unless [initiallyOpen].
class FoldCard extends StatefulWidget {
  const FoldCard({
    super.key,
    required this.title,
    required this.child,
    this.count,
    this.changed = 0,
    this.initiallyOpen = false,
  });

  final String title;
  final Widget child;
  final int? count;
  final int changed;
  final bool initiallyOpen;

  @override
  State<FoldCard> createState() => _FoldCardState();
}

class _FoldCardState extends State<FoldCard> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return SilverCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _open,
            child: TactilePress(
              onTap: () => setState(() => _open = !_open),
              borderRadius: BorderRadius.zero,
              pressScale: 1,
              semanticLabel: widget.title,
            builder: (context, hovered, pressed, focused) => HoverBox(
              state: _open,
              constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: hovered ? p.field : p.field.withValues(alpha: 0),
              child: Row(
                children: [
                  Icon(_open ? GoldpinsIcons.caretUp : GoldpinsIcons.caretDown, size: GoldpinsMetrics.iconXs, color: p.inkMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink),
                    ),
                  ),
                  if (widget.changed > 0) Text('${widget.changed}', style: tabular(TextStyle(fontSize: 12, color: p.accent))),
                  if (widget.count != null) ...[
                    const SizedBox(width: 8),
                    Text('${widget.count}', style: tabular(TextStyle(fontSize: 12, color: p.inkMuted))),
                  ],
                ],
              ),
            ),
          ),
          ),
          if (_open) ...[const GoldpinsDivider(), widget.child],
        ],
      ),
    );
  }
}

/// A whole form on its own page: search, folding sections and one Apply for all pending changes (F-23).
class EngineFormView extends StatefulWidget {
  const EngineFormView({
    super.key,
    required this.load,
    required this.save,
    required this.editable,
    this.choices,
    this.hint,
    this.revision = 0,
    this.handlers = const FormFileHandlers(),
    this.header,
  });

  final Future<Map<String, Object?>> Function() load;
  final Future<Map<String, Object?>?> Function(Map<String, Object?> changes) save;
  final bool editable;
  final Choices? choices;
  final String? hint;

  /// Buttons and files of the form.
  final FormFileHandlers handlers;

  /// Shown above the sections (a species picture and name).
  final Widget? header;

  /// Reload when this changes (undo, redo, another edit).
  final int revision;

  @override
  State<EngineFormView> createState() => _EngineFormViewState();
}

class _EngineFormViewState extends State<EngineFormView> {
  late final EngineFormController _c = EngineFormController(load: widget.load, save: widget.save)..reload();
  final Set<int> _open = {0};
  String _query = '';

  @override
  void didUpdateWidget(covariant EngineFormView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision && !_c.saving) _c.reload();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => AnimatedSwitcher(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOut,
        child: _c.loading
            ? const KeyedSubtree(key: ValueKey('form-skeleton'), child: GoldpinsFormSkeleton())
            : KeyedSubtree(key: const ValueKey('form-content'), child: _build(context)),
      ),
    );
  }

  Widget _build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final q = _query.trim().toLowerCase();
    final editable = widget.editable && !_c.saving;
    final visible = <(int, FormSectionSpec, List<FormFieldSpec>)>[
      for (final (i, s) in _c.sections.indexed)
        if ([
              for (final f in s.fields)
                if (_matches(f, q, l10n)) f,
            ]
            case final fs
            when fs.isNotEmpty ||
                (s.hasExtras && (q.isEmpty || sectionTitle(l10n, s.title, s.text).toLowerCase().contains(q))))
          (i, s, fs),
    ];
    final extrasEditable = widget.editable && !_c.saving && !_c.hasPending;

    final padH = GoldpinsMetrics.isCompact(context) ? 12.0 : 16.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: GoldpinsTextField(
                  pill: true,
                  showClear: true,
                  hintText: l10n.search,
                  prefixIcon: GoldpinsIcons.search,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              if (_c.hasPending) ...[
                const SizedBox(width: 8),
                GoldpinsButton(
                  label: l10n.reset,
                  variant: GoldpinsButtonVariant.ghost,
                  size: GoldpinsControlSize.md,
                  onPressed: _c.saving ? null : _c.reset,
                ),
                const SizedBox(width: 8),
                GoldpinsButton(
                  label: l10n.formApplyCount(_c.pending.length),
                  icon: GoldpinsIcons.check,
                  variant: GoldpinsButtonVariant.primary,
                  size: GoldpinsControlSize.md,
                  onPressed: editable ? () => _c.apply() : null,
                ),
              ],
            ],
          ),
        ),
        if (widget.hint != null)
          Padding(
            padding: EdgeInsets.fromLTRB(padH, 0, padH, 8),
            child: Text(widget.hint!, style: TextStyle(fontSize: 12, color: p.inkSecondary)),
          ),
        ?widget.header,
        if (_c.actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FormActionsRow(
              actions: _c.actions,
              handlers: widget.handlers,
              enabled: extrasEditable,
              onDone: _c.replace,
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(l10n.noResults, style: TextStyle(fontSize: 13.5, color: p.inkMuted)),
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(padH, 4, padH, 16),
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final (index, s, fields) = visible[i];
                    final open = q.isNotEmpty || _open.contains(index) || visible.length == 1;
                    final changed = fields.where((f) => _c.pending.containsKey(f.key)).length;
                    final title = sectionTitle(l10n, s.title, s.text);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SilverCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TactilePress(
                              onTap: () =>
                                  setState(() => _open.contains(index) ? _open.remove(index) : _open.add(index)),
                              borderRadius: BorderRadius.zero,
                              pressScale: 1,
                              semanticLabel: title,
                              builder: (context, hovered, pressed, focused) => HoverBox(
                                state: open,
                                constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                color: hovered ? p.field : p.field.withValues(alpha: 0),
                                child: Row(
                                  children: [
                                    Icon(
                                      open ? GoldpinsIcons.caretUp : GoldpinsIcons.caretDown,
                                      size: GoldpinsMetrics.iconXs,
                                      color: p.inkMuted,
                                    ),
                                    const SizedBox(width: 8),
                                    if (s.sprite != null) ...[
                                      SizedBox(width: 28, height: 28, child: SpriteImage(s.sprite!, maxScale: 1)),
                                      const SizedBox(width: 8),
                                    ],
                                    Expanded(
                                      child: Text(
                                        title,
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink),
                                      ),
                                    ),
                                    if (changed > 0)
                                      Text('$changed', style: tabular(TextStyle(fontSize: 12, color: p.accent))),
                                    if (fields.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        '${fields.length}',
                                        style: tabular(TextStyle(fontSize: 12, color: p.inkMuted)),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            if (open) ...[
                              const GoldpinsDivider(),
                              ...fieldBlocks(fields, _c, editable: editable, choices: widget.choices),
                              for (final f in s.files)
                                FormFileRow(
                                  key: ValueKey('file-${f.id}'),
                                  file: f,
                                  handlers: widget.handlers,
                                  enabled: extrasEditable,
                                  onDone: _c.replace,
                                  revision: _c.generation,
                                ),
                              if (s.actions.isNotEmpty)
                                FormActionsRow(
                                  actions: s.actions,
                                  handlers: widget.handlers,
                                  enabled: extrasEditable,
                                  onDone: _c.replace,
                                ),
                              const SizedBox(height: 8),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// A section's fields as rows. Compact groups replace one row per field: the six markings become one row of
/// toggles, each move's PP and PP Ups one row, and on/off ribbons one grid of sprite toggles. Contest stats
/// carry their condition colour. Everything else is one plain row per field.
List<Widget> fieldBlocks(
  List<FormFieldSpec> fields,
  EngineFormController c, {
  required bool editable,
  Choices? choices,
  Map<int, int>? moves,
  GameData? gameData,
}) {
  final out = <Widget>[];
  final markings = [
    for (final f in fields)
      if (f.label == 'Marking' || f.label == 'MarkingColor') f,
  ];
  final ribbons = [
    for (final f in fields)
      if (f.label == 'Ribbon' && f.kind == 'bool' && f.sprite != null) f,
  ];
  final byKey = {for (final f in fields) f.key: f};
  var markingsDone = false;
  var ribbonsDone = false;
  for (final f in fields) {
    if (markings.contains(f)) {
      if (!markingsDone) out.add(_MarkingsRow(fields: markings, c: c, editable: editable));
      markingsDone = true;
      continue;
    }
    if (ribbons.contains(f)) {
      if (!ribbonsDone) {
        out.add(_RibbonGrid(fields: ribbons, c: c, editable: editable));
      }
      ribbonsDone = true;
      continue;
    }
    if (f.label == 'MovePPUps' && byKey.containsKey(f.key.replaceFirst('_PPUps', '_PP'))) continue;
    final ups = f.label == 'MovePP' ? byKey[f.key.replaceFirst('_PP', '_PPUps')] : null;
    if (ups != null) {
      final slot = int.tryParse(RegExp(r'^Move(\d)_PP$').firstMatch(f.key)?.group(1) ?? '');
      final picked = slot == null ? null : moves?[slot];
      // An empty slot with no move picked has nothing to show.
      if (picked == 0 || (picked == null && f.text == '—')) continue;
      out.add(
        _PPRow(
          pp: f,
          ups: ups,
          c: c,
          editable: editable,
          move: picked,
          moveName: picked == null ? null : choices?.moves.where((m) => m.$1 == picked).map((m) => m.$2).firstOrNull,
          basePP: picked == null ? null : gameData?.moves[picked]?.pp,
        ),
      );
      continue;
    }
    out.add(
      _FieldRow(
        key: ValueKey('${f.key}#${c.generation}'),
        spec: f,
        value: c.valueOf(f),
        changed: c.pending.containsKey(f.key),
        editable: editable && !f.readOnly,
        choices: choices,
        tint: _contestColors[f.label],
        onChanged: (v) => c.set(f, v),
      ),
    );
  }
  if (ribbonsDone && editable) {
    final counts = [for (final f in fields) if (f.label == 'RibbonCount' && !f.readOnly) f];
    out.add(_RibbonActions(fields: [...ribbons, ...counts], c: c));
  }
  return out;
}

/// Gives or clears every ribbon of the section at once (staged like any other change).
class _RibbonActions extends StatelessWidget {
  const _RibbonActions({required this.fields, required this.c});
  final List<FormFieldSpec> fields;
  final EngineFormController c;

  void _setAll(bool on) {
    for (final f in fields) {
      if (f.readOnly) continue;
      c.set(f, f.kind == 'bool' ? on : (on ? f.max : f.min));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          GoldpinsButton(
            label: l10n.ribbonsClearAll,
            variant: GoldpinsButtonVariant.ghost,
            size: GoldpinsControlSize.sm,
            onPressed: () => _setAll(false),
          ),
          const SizedBox(width: 6),
          GoldpinsButton(
            label: l10n.ribbonsGiveAll,
            variant: GoldpinsButtonVariant.secondary,
            size: GoldpinsControlSize.sm,
            onPressed: () => _setAll(true),
          ),
        ],
      ),
    );
  }
}

/// Contest condition colours (cool, beauty, cute, clever, tough; sheen is silver).
final _contestColors = <String, Color>{
  'ContestCool': PokemonColors.contest[0],
  'ContestBeauty': PokemonColors.contest[1],
  'ContestCute': PokemonColors.contest[2],
  'ContestSmart': PokemonColors.contest[3],
  'ContestTough': PokemonColors.contest[4],
  'ContestSheen': PokemonColors.contest[5],
};

/// Marking colours in the games that have two (blue, pink).
const _markBlue = PokemonColors.markBlue;
const _markPink = PokemonColors.markPink;

Widget _changeBar(GoldpinsPalette p, bool on) => on
    ? Container(width: 2, height: 16, color: p.accent, margin: const EdgeInsets.only(right: 8))
    : const SizedBox.shrink();

/// Square toggle used by markings: fixed size so rows of them line up.
class _SquareToggle extends StatelessWidget {
  const _SquareToggle({
    required this.glyph,
    required this.color,
    required this.active,
    required this.changed,
    this.onTap,
    this.label,
  });

  final String glyph;
  final Color color;
  final bool active;
  final bool changed;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final dim = GoldpinsMetrics.touch ? GoldpinsMetrics.controlSm : 32.0;
    final fg = active ? color : p.inkMuted;
    return TactilePress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      semanticLabel: label,
      builder: (context, hovered, pressed, focused) => HoverBox(
        state: (active, changed),
        width: dim,
        height: dim,
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.16) : (hovered ? p.fieldHover : p.field),
        ),
        child: Stack(
          children: [
            Center(child: _MarkingShape(glyph: glyph, color: fg, size: 13)),
            if (changed)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2,
                child: ColoredBox(color: p.accent),
              ),
          ],
        ),
      ),
    );
  }
}

class _MarkingShape extends StatelessWidget {
  const _MarkingShape({required this.glyph, required this.color, required this.size});

  final String glyph;
  final Color color;
  final double size;

  static bool _isKnown(String g) => const {'●', '○', '▲', '△', '■', '□', '♥', '♡', '★', '☆', '◆', '♦', '◇'}.contains(g);

  @override
  Widget build(BuildContext context) {
    if (!_isKnown(glyph)) {
      return Text(
        glyph,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: size + 2, height: 1, color: color),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MarkingShapePainter(glyph: glyph, color: color)),
    );
  }
}

class _MarkingShapePainter extends CustomPainter {
  const _MarkingShapePainter({required this.glyph, required this.color});

  final String glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true
      ..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final r = math.min(w, h) / 2;

    switch (glyph) {
      case '●' || '○':
        canvas.drawCircle(Offset(cx, cy), r * 0.88, paint);
      case '▲' || '△':
        // Geometrically centered equilateral triangle inside box.
        final triH = h * 0.86;
        final triW = triH * 1.12;
        final topY = cy - triH / 2;
        final botY = cy + triH / 2;
        final path = Path()
          ..moveTo(cx, topY)
          ..lineTo(cx + triW / 2, botY)
          ..lineTo(cx - triW / 2, botY)
          ..close();
        canvas.drawPath(path, paint);
      case '■' || '□':
        final side = r * 1.56;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, cy), width: side, height: side), const Radius.circular(1.5)),
          paint,
        );
      case '♥' || '♡':
        final s = r * 0.96;
        final path = Path()
          ..moveTo(cx, cy + s * 0.86)
          ..cubicTo(cx - s * 1.15, cy + s * 0.15, cx - s * 1.12, cy - s * 0.86, cx - s * 0.45, cy - s * 0.86)
          ..cubicTo(cx - s * 0.14, cy - s * 0.86, cx, cy - s * 0.56, cx, cy - s * 0.42)
          ..cubicTo(cx, cy - s * 0.56, cx + s * 0.14, cy - s * 0.86, cx + s * 0.45, cy - s * 0.86)
          ..cubicTo(cx + s * 1.12, cy - s * 0.86, cx + s * 1.15, cy + s * 0.15, cx, cy + s * 0.86)
          ..close();
        canvas.drawPath(path, paint);
      case '★' || '☆':
        final outer = r * 0.98;
        final inner = outer * 0.44;
        final path = Path();
        for (var i = 0; i < 10; i++) {
          final rad = i.isEven ? outer : inner;
          final angle = -math.pi / 2 + i * math.pi / 5;
          final pt = Offset(cx + rad * math.cos(angle), cy + rad * math.sin(angle) + r * 0.06);
          if (i == 0) {
            path.moveTo(pt.dx, pt.dy);
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        }
        path.close();
        canvas.drawPath(path, paint);
      case '◆' || '♦' || '◇':
        final d = r * 0.92;
        final path = Path()
          ..moveTo(cx, cy - d)
          ..lineTo(cx + d * 0.86, cy)
          ..lineTo(cx, cy + d)
          ..lineTo(cx - d * 0.86, cy)
          ..close();
        canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkingShapePainter old) => old.glyph != glyph || old.color != color;
}

class _MarkingsRow extends StatelessWidget {
  const _MarkingsRow({required this.fields, required this.c, required this.editable});

  final List<FormFieldSpec> fields;
  final EngineFormController c;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final changed = fields.any((f) => c.pending.containsKey(f.key));
    return _RowFrame(
      children: [
        _changeBar(p, changed),
        Expanded(
          child: Text(fieldLabel(l10n, 'Marking', null), style: TextStyle(fontSize: 13, color: p.ink)),
        ),
        for (final (i, f) in fields.indexed) ...[if (i > 0) const SizedBox(width: 4), _toggle(f, p)],
      ],
    );
  }

  Widget _toggle(FormFieldSpec f, GoldpinsPalette p) {
    final v = c.valueOf(f);
    final can = editable && !f.readOnly;
    if (f.kind == 'bool') {
      final on = v == true;
      return _SquareToggle(
        glyph: f.text ?? '',
        color: p.ink,
        active: on,
        changed: c.pending.containsKey(f.key),
        label: f.text,
        onTap: can ? () => c.set(f, !on) : null,
      );
    }
    // Colour markings cycle off → blue → pink.
    final n = (v as num?)?.toInt() ?? 0;
    return _SquareToggle(
      glyph: f.text ?? '',
      color: n == 2 ? _markPink : _markBlue,
      active: n != 0,
      changed: c.pending.containsKey(f.key),
      label: f.text,
      onTap: can ? () => c.set(f, (n + 1) % 3) : null,
    );
  }
}

/// One move: its current PP (follows the PP Ups) and a short PP Ups menu.
class _PPRow extends StatelessWidget {
  const _PPRow({
    required this.pp,
    required this.ups,
    required this.c,
    required this.editable,
    this.move,
    this.moveName,
    this.basePP,
  });

  final FormFieldSpec pp;
  final FormFieldSpec ups;
  final EngineFormController c;
  final bool editable;

  /// A different move picked for this slot and not applied yet: its name and base PP.
  final int? move;
  final String? moveName;
  final int? basePP;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final up = (c.valueOf(ups) as num?)?.toInt() ?? 0;
    final staged = c.pending.containsKey(ups.key);
    // With PP Ups staged, show the PP the move will have once applied (refilled to the new maximum).
    // A newly picked move is refilled too: base PP raised by a fifth per PP Up.
    final preview = move != null
        ? (basePP == null ? null : basePP! * (5 + up) ~/ 5)
        : staged
        ? pp.options.where((o) => o.$1 == up).map((o) => int.tryParse(o.$2)).firstOrNull
        : null;
    final shown = preview ?? (pp.value as num?)?.toInt() ?? 0;
    return _RowFrame(
      children: [
        _changeBar(p, staged || move != null),
        Expanded(
          child: Text(moveName ?? pp.text ?? '', style: TextStyle(fontSize: 13, color: p.ink)),
        ),
        Text(l10n.movePp, style: TextStyle(fontSize: 11.5, color: p.inkMuted)),
        const SizedBox(width: 6),
        SizedBox(
          width: 28,
          child: Text(
            '$shown',
            textAlign: TextAlign.right,
            style: tabular(TextStyle(fontSize: 13, color: preview != null ? p.ink : p.inkSecondary)),
          ),
        ),
        const SizedBox(width: 12),
        GoldpinsTooltip(
          message: fieldLabel(l10n, 'MovePPUps', null),
          child: SizedBox(
            width: 72,
            child: GoldpinsSelect<int>(
              value: up,
              enabled: editable && !ups.readOnly,
              options: [for (var i = ups.min; i <= ups.max; i++) (i, '+$i')],
              semanticLabel: fieldLabel(l10n, 'MovePPUps', pp.text),
              onChanged: (x) => c.set(ups, x),
            ),
          ),
        ),
      ],
    );
  }
}

/// On/off ribbons as a grid of sprites: grey when not earned, in colour when earned.
class _RibbonGrid extends StatelessWidget {
  const _RibbonGrid({required this.fields, required this.c, required this.editable});

  final List<FormFieldSpec> fields;
  final EngineFormController c;
  final bool editable;

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 0.35, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: LayoutBuilder(
        builder: (context, box) {
          // Whole columns of at least 44 pt that fill the width exactly, so both edges line up.
          const gap = 4.0;
          final cols = ((box.maxWidth + gap) / (44 + gap)).floor().clamp(1, 64);
          final cell = ((box.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final f in fields)
                Builder(
                  builder: (context) {
                    final on = c.valueOf(f) == true;
                    final changed = c.pending.containsKey(f.key);
                    final image = Image(
                      image: SpritePackImage(f.sprite!),
                      width: 36,
                      height: 36,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.none,
                      errorBuilder: (_, _, _) => Icon(GoldpinsIcons.creature, size: 18, color: p.inkMuted),
                    );
                    return GoldpinsTooltip(
                      message: f.text ?? f.key,
                      child: TactilePress(
                        onTap: editable && !f.readOnly ? () => c.set(f, !on) : null,
                        borderRadius: BorderRadius.zero,
                        semanticLabel: f.text,
                        builder: (context, hovered, pressed, focused) => Container(
                          width: cell,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: hovered ? p.fieldHover : (on ? p.field : null),
                            border: Border(
                              bottom: BorderSide(color: changed ? p.accent : const Color(0x00000000), width: 2),
                            ),
                          ),
                          child: on ? image : ColorFiltered(colorFilter: _grey, child: image),
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Shared row geometry so compact rows line up with plain field rows.
class _RowFrame extends StatelessWidget {
  const _RowFrame({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
      child: Row(children: children),
    ),
  );
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({
    super.key,
    required this.spec,
    required this.value,
    required this.changed,
    required this.editable,
    required this.choices,
    required this.onChanged,
    this.tint,
  });

  /// Colour mark for the field (contest conditions); also draws a small level bar.
  final Color? tint;
  final FormFieldSpec spec;
  final Object? value;
  final bool changed;
  final bool editable;
  final Choices? choices;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final label = fieldLabel(l10n, spec.label, spec.text);
    if (spec.kind == 'choice' && spec.source == 'moves' && spec.options.isEmpty && choices != null) {
      final v = (value as num?)?.toInt() ?? 0;
      return MoveTile(
        ch: choices!,
        move: v,
        lead: spec.label == 'MoveSlot' ? (spec.text ?? label) : label,
        changed: changed,
        onTap: editable ? () => _pick(context, l10n, v) : null,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
        child: Row(
          children: [
            if (changed) Container(width: 2, height: 18, color: p.accent, margin: const EdgeInsets.only(right: 8)),
            if (spec.sprite != null) ...[
              SizedBox(width: 24, height: 24, child: SpriteImage(spec.sprite!, maxScale: 1)),
              const SizedBox(width: 8),
            ],
            if (tint != null) ...[Container(width: 10, height: 10, color: tint), const SizedBox(width: 8)],
            Expanded(
              child: Text(label, style: TextStyle(fontSize: 13, color: spec.readOnly ? p.inkSecondary : p.ink)),
            ),
            if (tint != null && spec.max > 0) ...[
              _LevelBar(color: tint!, fraction: (((value as num?)?.toDouble() ?? 0) / spec.max).clamp(0, 1)),
              const SizedBox(width: 12),
            ] else
              const SizedBox(width: 10),
            _editor(context, l10n, p),
          ],
        ),
      ),
    );
  }

  Widget _editor(BuildContext context, AppLocalizations l10n, GoldpinsPalette p) {
    switch (spec.kind) {
      case 'bool':
        return GoldpinsSwitch(value: value == true, onChanged: editable ? onChanged : null);
      case 'int':
        final v = (value as num?)?.toInt() ?? 0;
        if (spec.readOnly) return Text('$v', style: tabular(TextStyle(fontSize: 13, color: p.inkSecondary)));
        return NumberField(value: v, min: spec.min, max: spec.max, enabled: editable, onSubmitted: onChanged);
      case 'hex':
      case 'float':
      case 'text':
      case 'date':
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: spec.kind == 'text' ? 200 : 150),
          child: _TextValue(
            initial: _textOf(value),
            enabled: editable,
            numeric: spec.kind != 'text',
            maxLength: spec.kind == 'text' ? spec.maxLength : 24,
            onSubmitted: (s) {
              final parsed = _parse(s);
              if (parsed case (true, final v)) {
                onChanged(v);
                return true;
              }
              return false;
            },
          ),
        );
      case 'choice':
        final v = (value as num?)?.toInt() ?? 0;
        if (spec.options.isNotEmpty) {
          // A trainer's gender: two symbol toggles instead of a long menu.
          if (spec.options.length == 2 && spec.options[0].$2 == '♂' && spec.options[1].$2 == '♀') {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final g in const [0, 1]) ...[
                  if (g > 0) const SizedBox(width: 4),
                  _GenderToggle(gender: g, selected: v == g, onTap: editable ? () => onChanged(g) : null),
                ],
              ],
            );
          }
          final options = [for (final (id, t) in spec.options) (id, translatedText(l10n, t))];
          if (!options.any((o) => o.$1 == v)) options.insert(0, (v, '$v'));
          if (options.length <= 24) {
            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: GoldpinsSelect<int>(value: v, enabled: editable, options: options, onChanged: (x) => onChanged(x)),
            );
          }
          return _PickButton(
            label: options.firstWhere((o) => o.$1 == v, orElse: () => (v, '$v')).$2,
            enabled: editable,
            onTap: () async {
              final picked = await showRichPicker(
                context,
                title: fieldLabel(l10n, spec.label, spec.text),
                entries: [for (final o in options) PickerEntry(o.$1, o.$2)],
                current: v,
              );
              if (picked != null) onChanged(picked);
            },
          );
        }
        if (choices == null) {
          return Text('$v', style: tabular(TextStyle(fontSize: 13, color: p.inkSecondary)));
        }
        return PickedValue(
          ch: choices!,
          source: spec.source ?? '',
          value: v,
          onTap: editable ? () => _pick(context, l10n, v) : null,
        );
      default:
        return Text(_textOf(value), style: TextStyle(fontSize: 13, color: p.inkSecondary));
    }
  }

  /// Opens the same picker the simple editor uses for this kind of value.
  Future<void> _pick(BuildContext context, AppLocalizations l10n, int v) async {
    final ch = choices!;
    final title = fieldLabel(l10n, spec.label, spec.text);
    final picked = await switch (spec.source) {
      'moves' => GameData.load(
        GameData.languageOf(context),
      ).then((data) => context.mounted ? showMovePicker(context, ch, data, current: v, noneLabel: l10n.none) : null),
      'abilities' => GameData.load(
        GameData.languageOf(context),
      ).then((data) => context.mounted ? showAbilityPicker(context, ch, data, current: v) : null),
      'species' => showSpeciesPicker(context, ch, current: v, noneLabel: l10n.none),
      'items' => showItemPicker(context, ch.items, title: title, current: v, noneLabel: l10n.none),
      'natures' => showNaturePicker(context, ch, current: v),
      'balls' => showBallPicker(context, ch, current: v),
      _ => showRichPicker(
        context,
        title: title,
        entries: [for (final o in _source(ch, spec.source)) PickerEntry(o.$1, o.$2)],
        current: v,
      ),
    };
    if (picked != null) onChanged(picked);
  }

  String _textOf(Object? v) => switch (spec.kind) {
    'hex' => v == null ? '' : '0x${(v as num).toInt().toRadixString(16).toUpperCase()}',
    _ => v?.toString() ?? '',
  };

  (bool, Object?) _parse(String s) {
    final t = s.trim();
    switch (spec.kind) {
      case 'hex':
        final h = t.toLowerCase().startsWith('0x') ? t.substring(2) : t;
        final v = int.tryParse(h, radix: 16);
        return v == null || v < spec.min || v > spec.max ? (false, null) : (true, v);
      case 'float':
        final v = double.tryParse(t);
        return v == null ? (false, null) : (true, v);
      case 'date':
        if (t.isEmpty) return (true, null);
        final ok = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t) && DateTime.tryParse(t) != null;
        return ok ? (true, t) : (false, null);
      default:
        return (true, t);
    }
  }

  static List<(int, String)> _source(Choices? ch, String? source) => switch (source) {
    'species' => ch?.species ?? const [],
    'moves' => ch?.moves ?? const [],
    'items' => ch?.items ?? const [],
    'natures' => ch?.natures ?? const [],
    'balls' => ch?.balls ?? const [],
    'abilities' => ch?.abilities ?? const [],
    'types' => ch?.types ?? const [],
    _ => const [],
  };
}

/// Opens a long list in the picker; drawn like a dropdown (value left, caret right).
class _PickButton extends StatelessWidget {
  const _PickButton({required this.label, required this.enabled, required this.onTap});

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      width: 200,
      child: TactilePress(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticLabel: label,
        builder: (context, hovered, _, _) => AnimatedContainer(
          duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
          height: GoldpinsMetrics.controlMd,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: !enabled ? p.field.withValues(alpha: 0.03) : (hovered ? p.fieldHover : p.field),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: enabled ? p.ink : p.inkMuted),
                ),
              ),
              Icon(GoldpinsIcons.caretDown, size: GoldpinsMetrics.iconXs, color: enabled ? p.inkSecondary : p.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// ♂ or ♀ as a square toggle in its gender colour.
class _GenderToggle extends StatelessWidget {
  const _GenderToggle({required this.gender, required this.selected, this.onTap});
  final int gender;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final color = PokemonColors.gender(gender)!;
    return Semantics(
      selected: selected,
      child: TactilePress(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticLabel: gender == 0 ? l10n.creatureMale : l10n.creatureFemale,
        builder: (context, hovered, _, _) => HoverBox(
          state: selected,
          width: GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 40,
          height: GoldpinsMetrics.controlMd,
          alignment: Alignment.center,
          color: selected ? color.withValues(alpha: 0.18) : (hovered && onTap != null ? p.fieldHover : p.field),
          child: Icon(
            PokemonColors.genderIcon(gender),
            size: GoldpinsMetrics.iconMd,
            color: selected ? color : p.inkMuted,
          ),
        ),
      ),
    );
  }
}

/// Text input that submits on Enter or when focus leaves; invalid input reverts.
class _TextValue extends StatefulWidget {
  const _TextValue({
    required this.initial,
    required this.enabled,
    required this.numeric,
    required this.maxLength,
    required this.onSubmitted,
  });

  final String initial;
  final bool enabled;
  final bool numeric;
  final int maxLength;
  final bool Function(String) onSubmitted;

  @override
  State<_TextValue> createState() => _TextValueState();
}

class _TextValueState extends State<_TextValue> {
  late final TextEditingController _text = TextEditingController(text: widget.initial);
  final FocusNode _focus = FocusNode(skipTraversal: true);

  void _commit(String s) {
    if (!widget.onSubmitted(s)) {
      _text.text = widget.initial;
    }
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _text.text != widget.initial) _commit(_text.text);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    skipTraversal: true,
    child: GoldpinsTextField(
      controller: _text,
      enabled: widget.enabled,
      monospace: widget.numeric,
      inputFormatters: [LengthLimitingTextInputFormatter(widget.maxLength)],
      onSubmitted: _commit,
    ),
  );
}

class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.color, required this.fraction});
  final Color color;
  final double fraction;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 4,
    color: color.withValues(alpha: 0.18),
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: fraction,
      child: Container(color: color),
    ),
  );
}
