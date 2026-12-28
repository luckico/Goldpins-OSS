// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'icons.dart';
import 'locale_controller.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';

/// Event flag categories in display order; keys come from the engine.
const eventFlagTypes = [
  'story',
  'gift',
  'encounter',
  'trainer',
  'rebattle',
  'hidden_item',
  'fly',
  'feature',
  'achievement',
  'statistic',
  'misc',
];

String eventFlagTypeLabel(AppLocalizations l10n, String type) => switch (type) {
  'story' => l10n.flagTypeStory,
  'gift' => l10n.flagTypeGift,
  'encounter' => l10n.flagTypeEncounter,
  'trainer' => l10n.flagTypeTrainer,
  'rebattle' => l10n.flagTypeRebattle,
  'hidden_item' => l10n.flagTypeHiddenItem,
  'fly' => l10n.flagTypeFly,
  'feature' => l10n.flagTypeFeature,
  'achievement' => l10n.flagTypeAchievement,
  'statistic' => l10n.flagTypeStatistic,
  _ => l10n.flagTypeMisc,
};

/// F-23: named event flags and values of the game, grouped by category.
class EventFlagsSection extends StatefulWidget {
  const EventFlagsSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<EventFlagsSection> createState() => _EventFlagsSectionState();
}

class _EventFlagsSectionState extends State<EventFlagsSection> {
  List<Map<String, Object?>> _flags = const [];
  List<Map<String, Object?>> _values = const [];
  bool _showValues = false;
  String? _type;
  String _query = '';
  bool _loading = true;
  int _rev = -1;

  static const _systemFilter = '#system';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EventFlagsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load();
  }

  Future<void> _load() async {
    _rev = widget.controller.viewRevision;
    try {
      final e = await widget.controller.getEvents();
      if (mounted) {
        setState(() {
          _flags = e.flags;
          _values = e.values;
          if (_flags.isEmpty && _values.isNotEmpty) _showValues = true;
          if (_values.isEmpty) _showValues = false;
          _loading = false;
        });
      }
    } on Exception {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _matches(Map<String, Object?> f, String q) {
    if (_type == _systemFilter) {
      if (f['group'] != 'system') return false;
    } else if (_type != null && f['type'] != _type) {
      return false;
    }
    return q.isEmpty || (f['name'] as String).toLowerCase().contains(q) || '${f['index']}' == q;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    if (_loading) return const Center(child: GoldpinsSpinner(size: 22));
    final editable = widget.controller.editable && !widget.controller.busy;
    final source = _showValues ? _values : _flags;
    final present = {for (final f in source) f['type'] as String};
    final hasSystem = source.any((f) => f['group'] == 'system');
    final q = _query.trim().toLowerCase();
    final shown = [for (final f in source) if (_matches(f, q)) f];

    final padH = GoldpinsMetrics.isCompact(context) ? 12.0 : 16.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_flags.isNotEmpty && _values.isNotEmpty)
                SizedBox(
                  width: 180,
                  child: GoldpinsSegmentedControl<bool>(
                    compact: true,
                    selected: _showValues,
                    onChanged: (v) => setState(() {
                      _showValues = v;
                      _type = null;
                    }),
                    items: [(false, l10n.eventTabFlags, null), (true, l10n.eventTabValues, null)],
                  ),
                ),
              SizedBox(
                width: 200,
                child: GoldpinsTextField(
                  pill: true,
                  showClear: true,
                  hintText: l10n.search,
                  prefixIcon: GoldpinsIcons.search,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              if (present.length > 1 || hasSystem) ...[
                GoldpinsChip(label: l10n.filterAll, selected: _type == null, onSelected: (_) => setState(() => _type = null)),
                for (final t in eventFlagTypes)
                  if (present.contains(t))
                    GoldpinsChip(
                      label: eventFlagTypeLabel(l10n, t),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                if (hasSystem)
                  GoldpinsChip(
                    label: l10n.flagGroupSystem,
                    selected: _type == _systemFilter,
                    onSelected: (_) => setState(() => _type = _systemFilter),
                  ),
              ],
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(padH, 0, padH, 8),
          child: Text(
            _showValues ? l10n.eventValuesHint : l10n.eventFlagsHint,
            style: TextStyle(fontSize: 12, color: p.inkSecondary),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Center(child: Text(l10n.noResults, style: TextStyle(fontSize: 13.5, color: p.inkMuted)))
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(padH, 4, padH, 16),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, i) {
                    final f = shown[i];
                    final id = f['id'] as String;
                    return SilverCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 52,
                              child: Text('${f['index']}', style: tabular(TextStyle(fontSize: 12, color: p.inkMuted))),
                            ),
                            Expanded(
                              child: Text(f['name'] as String, style: TextStyle(fontSize: 13.5, color: p.ink)),
                            ),
                            const SizedBox(width: 8),
                            if (_showValues)
                              _EventValueEditor(
                                key: ValueKey('$id-${f['value']}'),
                                entry: f,
                                enabled: editable,
                                onChanged: (v) async {
                                  final r = await widget.controller.setEventValue(id, v);
                                  if (r != null && mounted) _load();
                                },
                              )
                            else
                              GoldpinsSwitch(
                                value: f['value'] == true,
                                semanticLabel: f['name'] as String? ?? '#$id',
                                onChanged: editable
                                    ? (v) async {
                                        final r = await widget.controller.setEventFlag(id, v);
                                        if (r != null && mounted) _load();
                                      }
                                    : null,
                              ),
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

/// A named value: a picker when the game names its states, otherwise a number within the stored range.
class _EventValueEditor extends StatelessWidget {
  const _EventValueEditor({super.key, required this.entry, required this.enabled, required this.onChanged});

  final Map<String, Object?> entry;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final value = entry['value'] as int;
    final options = [
      for (final o in (entry['options'] as List? ?? const []))
        ((o as Map)['value'] as int, '${o['value']} · ${o['name']}'),
    ];
    if (options.isNotEmpty) {
      if (!options.any((o) => o.$1 == value)) options.insert(0, (value, l10n.eventValueOther(value)));
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: GoldpinsMetrics.isCompact(context) ? 156 : 220),
        child: GoldpinsSelect<int>(value: value, options: options, enabled: enabled, onChanged: onChanged),
      );
    }
    return NumberField(
      value: value,
      min: entry['min'] as int,
      max: entry['max'] as int,
      enabled: enabled,
      onSubmitted: onChanged,
    );
  }
}

/// Integer input that submits on Enter or when focus leaves; out-of-range input reverts.
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onSubmitted,
    this.width = 120,
  });

  final int value;
  final int min;
  final int max;
  final bool enabled;
  final ValueChanged<int> onSubmitted;
  final double width;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final TextEditingController _text = TextEditingController(text: '${widget.value}');
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        // Typing replaces the old number instead of appending to it.
        _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      } else {
        _submit(_text.text);
      }
    });
  }

  @override
  void didUpdateWidget(covariant NumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_focus.hasFocus) _text.text = '${widget.value}';
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(String raw) {
    final v = int.tryParse(raw.trim());
    if (v == null || v < widget.min || v > widget.max) {
      _text.text = '${widget.value}';
      return;
    }
    if (v != widget.value) widget.onSubmitted(v);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      child: Focus(
        focusNode: _focus,
        skipTraversal: true,
        child: GoldpinsTextField(
          controller: _text,
          enabled: widget.enabled,
          monospace: true,
          hintText: '${widget.min}–${widget.max}',
          keyboardType: TextInputType.numberWithOptions(signed: widget.min < 0),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(widget.min < 0 ? r'^-?\d*' : r'^\d*'))],
          onSubmitted: _submit,
        ),
      ),
    );
  }
}

String battleFacilityLabel(AppLocalizations l10n, String id) => switch (id) {
  'frontier' => l10n.battleFacilityFrontier,
  'tower' => l10n.battleFacilityTower,
  'subway' => l10n.battleFacilitySubway,
  'maison' => l10n.battleFacilityMaison,
  'tree' => l10n.battleFacilityTree,
  'dome' => l10n.battleFacilityDome,
  'palace' => l10n.battleFacilityPalace,
  'arena' => l10n.battleFacilityArena,
  'factory' => l10n.battleFacilityFactory,
  'pike' => l10n.battleFacilityPike,
  'pyramid' => l10n.battleFacilityPyramid,
  'hall' => l10n.battleFacilityHall,
  'castle' => l10n.battleFacilityCastle,
  'arcade' => l10n.battleFacilityArcade,
  _ => id,
};

String battleRecordLabel(AppLocalizations l10n, Map<String, Object?> r) {
  final stat = switch (r['stat']) {
    'bp' => l10n.battlePoints,
    'current' => l10n.battleStatCurrent,
    'best' => l10n.battleStatBest,
    'wins' => l10n.battleStatWins,
    'rank' => l10n.battleStatRank,
    'championships' => l10n.battleStatChampionships,
    'swaps_current' => l10n.battleStatSwapsCurrent,
    'swaps_best' => l10n.battleStatSwapsBest,
    'cleared' => l10n.battleStatCleared,
    'cp_current' => l10n.battleStatCpCurrent,
    'cp_best' => l10n.battleStatCpBest,
    final s => '$s',
  };
  final mode = switch (r['mode']) {
    'single' => l10n.battleModeSingle,
    'double' => l10n.battleModeDouble,
    'triple' => l10n.battleModeTriple,
    'rotation' => l10n.battleModeRotation,
    'multi' => l10n.battleModeMulti,
    'multi_npc' => l10n.battleModeMultiNpc,
    'multi_friends' => l10n.battleModeMultiFriends,
    'multi_link' => l10n.battleModeMultiLink,
    'wifi' => l10n.battleModeWifi,
    _ => null,
  };
  final level = switch (r['level']) {
    'lv50' => l10n.battleLevel50,
    'open' => l10n.battleLevelOpen,
    _ => null,
  };
  return [mode, level, if (r['super'] == true) l10n.battleSuper, stat].whereType<String>().join(' · ');
}

/// F-23: battle points and streak records of the game's battle facility.
class BattleFacilitiesSection extends StatefulWidget {
  const BattleFacilitiesSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<BattleFacilitiesSection> createState() => _BattleFacilitiesSectionState();
}

class _BattleFacilitiesSectionState extends State<BattleFacilitiesSection> {
  List<Map<String, Object?>>? _facilities;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant BattleFacilitiesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load();
  }

  Future<void> _load() async {
    _rev = widget.controller.viewRevision;
    try {
      final f = await widget.controller.getBattleFacilities();
      if (mounted) setState(() => _facilities = f);
    } on Exception {
      if (mounted) setState(() => _facilities = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final facilities = _facilities;
    if (facilities == null) return const Center(child: GoldpinsSpinner(size: 22));
    final editable = widget.controller.editable && !widget.controller.busy;
    return ListView.separated(
      padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 16),
      itemCount: facilities.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final f = facilities[i];
        return SilverCard(
          padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(GoldpinsIcons.trophy, size: GoldpinsMetrics.iconSm, color: p.inkSecondary),
                  const SizedBox(width: 8),
                  Text(
                    battleFacilityLabel(l10n, f['id'] as String),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final r in [for (final r in f['records'] as List) (r as Map).cast<String, Object?>()])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(battleRecordLabel(l10n, r), style: TextStyle(fontSize: 13, color: p.ink)),
                      ),
                      const SizedBox(width: 8),
                      NumberField(
                        key: ValueKey('${r['id']}-${r['value']}'),
                        value: r['value'] as int,
                        min: 0,
                        max: r['max'] as int,
                        enabled: editable,
                        width: 112,
                        onSubmitted: (v) async {
                          final res = await widget.controller.setBattleRecord(r['id'] as String, v);
                          if (res != null && mounted) _load();
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// F-23: Hall of Fame teams, newest record numbers as stored by the game. Read-only.
class HallOfFameSection extends StatefulWidget {
  const HallOfFameSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<HallOfFameSection> createState() => _HallOfFameSectionState();
}

class _HallOfFameSectionState extends State<HallOfFameSection> {
  List<Map<String, Object?>>? _teams;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HallOfFameSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.viewRevision != _rev) _load();
  }

  void _load() {
    _rev = widget.controller.viewRevision;
    widget.controller.getHallOfFame().then(
      (t) {
        if (mounted) setState(() => _teams = t);
      },
      onError: (Object _) {
        if (mounted) setState(() => _teams = const []);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final teams = _teams;
    if (teams == null) return const Center(child: GoldpinsSpinner(size: 22));
    if (teams.isEmpty) {
      return Center(child: Text(l10n.hallOfFameEmpty, style: TextStyle(color: p.inkMuted)));
    }
    return ListView.separated(
      padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 16),
      itemCount: teams.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final t = teams[i];
        final members = [for (final m in t['members'] as List) (m as Map).cast<String, Object?>()];
        return SilverCard(
          padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(GoldpinsIcons.trophy, size: GoldpinsMetrics.iconSm, color: p.inkSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      switch (t['kind']) {
                        'first' => l10n.hallOfFameFirst,
                        'latest' => l10n.hallOfFameLatest,
                        'entered' => l10n.hallOfFameEntered,
                        _ => l10n.hallOfFameEntry(t['number'] as int),
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                    ),
                  ),
                  if (DateTime.tryParse(t['date'] as String? ?? '') case final date?) ...[
                    const SizedBox(width: 8),
                    Text(
                      DateFormat.yMMMd(AppLocaleController.intlDateLocale(Localizations.localeOf(context))).format(date),
                      style: tabular(TextStyle(fontSize: 12, color: p.inkMuted)),
                    ),
                  ],
                ],
              ),
              if (members.isNotEmpty) const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in members)
                    SizedBox(
                      width: 92,
                      child: Column(
                        children: [
                          SizedBox(
                            width: 68,
                            height: 56,
                            child: SpriteImage(m['sprite'] as String, fallback: m['sprite_fallback'] as String?, maxScale: 1),
                          ),
                          Text(
                            (m['nickname'] as String?)?.isNotEmpty == true
                                ? m['nickname'] as String
                                : m['species_name'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.ink),
                          ),
                          if ((m['level'] as int) > 0)
                            Text(
                              l10n.level(m['level'] as int),
                              style: tabular(TextStyle(fontSize: 11.5, color: p.inkMuted)),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
