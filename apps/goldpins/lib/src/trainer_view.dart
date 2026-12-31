// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'editors_view.dart';
import 'form_files.dart';
import 'form_view.dart';
import 'pickers.dart';
import 'records_view.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';
import 'icons.dart';

/// SP-08: Trainer Info, Bag/Inventory, Pokédex, and Misc Save Data (Box Names, Daycare).
class TrainerWorkspaceView extends StatefulWidget {
  const TrainerWorkspaceView({
    super.key,
    required this.controller,
    required this.summary,
    this.section,
    this.onSectionChanged,
  });

  final SessionController controller;
  final SaveSummary summary;
  final int? section;
  final ValueChanged<int>? onSectionChanged;

  @override
  State<TrainerWorkspaceView> createState() => _TrainerWorkspaceViewState();
}

class _TrainerWorkspaceViewState extends State<TrainerWorkspaceView> {
  int _localSection = 0; // 0: Trainer, 1: Bag, 2: Pokédex, 3: Misc, 4: Events, 5: Hall of Fame, 6: Battle facilities
  int get _section => widget.section ?? _localSection;
  void _setSection(int v) {
    if (widget.onSectionChanged != null) {
      widget.onSectionChanged!(v);
    } else {
      setState(() => _localSection = v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = widget.controller;
    final s = widget.summary;

    final items = <(int, String, IconData?)>[
      (0, l10n.trainerTabProfile, null),
      if (s.hasBag) (1, l10n.trainerTabBag, null),
      if (s.hasPokedex) (2, l10n.trainerTabPokedex, null),
      (3, l10n.trainerTabMisc, null),
      if (s.hasEventFlags) (4, l10n.trainerTabEvents, null),
      if (s.hasHallOfFame) (5, l10n.trainerTabHallOfFame, null),
      if (s.hasBattleFacilities) (6, l10n.trainerTabBattle, null),
      (7, l10n.trainerTabEditors, null),
    ];

    return Column(
      children: [
        // Second-level tabs: plain underline tabs on the row's single bottom rule.
        ColoredBox(
          color: GoldpinsPalette.of(context).surface,
          child: Stack(
            children: [
              const SizedBox(width: double.infinity),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: GoldpinsSegmentedControl<int>(
                  compact: true,
                  scrollable: true,
                  showBaseline: false,
                  selected: _section,
                  onChanged: _setSection,
                  items: items,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GoldpinsPageSwitcher(
            child: switch (_section) {
              1 when s.hasBag => _BagSection(key: const ValueKey('tr-bag'), controller: c),
              2 when s.hasPokedex => _PokedexSection(key: const ValueKey('tr-dex'), controller: c),
              3 => _MiscSection(key: const ValueKey('tr-misc'), controller: c),
              4 when s.hasEventFlags => EventFlagsSection(key: const ValueKey('tr-events'), controller: c),
              5 when s.hasHallOfFame => HallOfFameSection(key: const ValueKey('tr-hof'), controller: c),
              6 when s.hasBattleFacilities => BattleFacilitiesSection(key: const ValueKey('tr-battle'), controller: c),
              7 => SaveEditorsSection(key: const ValueKey('tr-editors'), controller: c),
              _ => _TrainerProfileSection(key: const ValueKey('tr-profile'), controller: c),
            },
          ),
        ),
      ],
    );
  }
}

// ---- F-20: Trainer Profile & Badges ----

class _TrainerProfileSection extends StatefulWidget {
  const _TrainerProfileSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<_TrainerProfileSection> createState() => _TrainerProfileSectionState();
}

class _TrainerProfileSectionState extends State<_TrainerProfileSection> {
  Map<String, Object?>? _data;
  bool _loading = true;
  int _rev = -1;

  late final TextEditingController _name = TextEditingController();
  late final TextEditingController _tid = TextEditingController();
  late final TextEditingController _sid = TextEditingController();
  late final TextEditingController _money = TextEditingController();
  late final TextEditingController _hours = TextEditingController();
  late final TextEditingController _minutes = TextEditingController();
  late final TextEditingController _seconds = TextEditingController();
  int _gender = 0;
  int _badges = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _TrainerProfileSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load(silent: _data != null);
  }

  @override
  void dispose() {
    for (final t in [_name, _tid, _sid, _money, _hours, _minutes, _seconds]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    _rev = widget.controller.viewRevision;
    if (!silent) setState(() => _loading = true);
    try {
      final d = await widget.controller.getTrainer();
      if (!mounted) return;
      _data = d;
      _name.text = (d['name'] as String?) ?? '';
      _tid.text = '${d['tid'] ?? 0}';
      _sid.text = '${d['sid'] ?? 0}';
      _money.text = '${d['money'] ?? 0}';
      _hours.text = '${d['played_hours'] ?? 0}';
      _minutes.text = '${d['played_minutes'] ?? 0}';
      _seconds.text = '${d['played_seconds'] ?? 0}';
      _gender = (d['gender'] as int?) ?? 0;
      _badges = (d['badges'] as int?) ?? 0;
      setState(() => _loading = false);
    } on Exception {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _apply() async {
    final d = _data;
    if (d == null) return;
    final changes = <String, Object?>{
      'name': _name.text.trim(),
      'gender': _gender,
      'tid': int.tryParse(_tid.text.trim()) ?? (d['tid'] as int? ?? 0),
      if (d['has_sid'] == true) 'sid': int.tryParse(_sid.text.trim()) ?? (d['sid'] as int? ?? 0),
      'money': int.tryParse(_money.text.trim()) ?? (d['money'] as int? ?? 0),
      'played_hours': int.tryParse(_hours.text.trim()) ?? (d['played_hours'] as int? ?? 0),
      'played_minutes': int.tryParse(_minutes.text.trim()) ?? (d['played_minutes'] as int? ?? 0),
      'played_seconds': int.tryParse(_seconds.text.trim()) ?? (d['played_seconds'] as int? ?? 0),
      if (d['has_badges'] == true) 'badges': _badges,
    };
    final updated = await widget.controller.setTrainer(changes);
    if (updated != null && mounted) _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final editable = widget.controller.editable && !widget.controller.busy;
    if (_loading && _data == null) {
      return const Center(child: GoldpinsSpinner(size: 22));
    }
    final d = _data;
    if (d == null) return const SizedBox.shrink();

    final digits = [FilteringTextInputFormatter.digitsOnly];
    final hasSid = d['has_sid'] == true;
    final hasBadges = d['has_badges'] == true;
    final badgeCount = (d['badge_count'] as int?) ?? 0;
    final badgeImages = [for (final v in (d['badge_images'] as List? ?? const [])) v as int];
    final maxMoney = (d['max_money'] as int?) ?? 9999999;
    final maxNameLen = (d['max_name_length'] as int?) ?? 12;

    return SingleChildScrollView(
      padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SilverCard(
                padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InstrumentHeader(title: l10n.trainerTabProfile),
                    const SizedBox(height: 12),
                    if (GoldpinsMetrics.isCompact(context)) ...[
                      GoldpinsTextField(
                        controller: _name,
                        enabled: editable,
                        label: l10n.trainerName,
                        inputFormatters: [LengthLimitingTextInputFormatter(maxNameLen)],
                      ),
                      const SizedBox(height: 12),
                      GoldpinsSegmentedControl<int>(
                        style: GoldpinsSegmentedStyle.boxed,
                        enabled: editable,
                        selected: _gender,
                        onChanged: (v) => setState(() => _gender = v),
                        items: [
                          (0, l10n.genderMale, GoldpinsIcons.male),
                          (1, l10n.genderFemale, GoldpinsIcons.female),
                        ],
                      ),
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            flex: 2,
                            child: GoldpinsTextField(
                              controller: _name,
                              enabled: editable,
                              label: l10n.trainerName,
                              inputFormatters: [LengthLimitingTextInputFormatter(maxNameLen)],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GoldpinsSegmentedControl<int>(
                              style: GoldpinsSegmentedStyle.boxed,
                              enabled: editable,
                              selected: _gender,
                              onChanged: (v) => setState(() => _gender = v),
                              items: [
                                (0, l10n.genderMale, GoldpinsIcons.male),
                                (1, l10n.genderFemale, GoldpinsIcons.female),
                              ],
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: GoldpinsTextField(
                            controller: _tid,
                            enabled: editable,
                            label: l10n.trainerId,
                            keyboardType: TextInputType.number,
                            inputFormatters: digits,
                          ),
                        ),
                        if (hasSid) ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: GoldpinsTextField(
                              controller: _sid,
                              enabled: editable,
                              label: l10n.secretId,
                              keyboardType: TextInputType.number,
                              inputFormatters: digits,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: GoldpinsTextField(
                            controller: _money,
                            enabled: editable,
                            label: '${l10n.money} (0–$maxMoney)',
                            keyboardType: TextInputType.number,
                            inputFormatters: digits,
                          ),
                        ),
                        if (editable) ...[
                          const SizedBox(width: 10),
                          GoldpinsButton(
                            label: l10n.maxButton,
                            variant: GoldpinsButtonVariant.secondary,
                            size: GoldpinsControlSize.md,
                            onPressed: () => setState(() => _money.text = '$maxMoney'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      l10n.playTime.toUpperCase(),
                      style: labelStyle(p.inkSecondary, size: 10.5, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: GoldpinsTextField(
                            controller: _hours,
                            enabled: editable,
                            label: l10n.hoursLabel,
                            keyboardType: TextInputType.number,
                            inputFormatters: [...digits, LengthLimitingTextInputFormatter(4)],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GoldpinsTextField(
                            controller: _minutes,
                            enabled: editable,
                            label: l10n.minutesLabel,
                            keyboardType: TextInputType.number,
                            inputFormatters: [...digits, LengthLimitingTextInputFormatter(2)],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GoldpinsTextField(
                            controller: _seconds,
                            enabled: editable,
                            label: l10n.secondsLabel,
                            keyboardType: TextInputType.number,
                            inputFormatters: [...digits, LengthLimitingTextInputFormatter(2)],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (hasBadges && badgeCount > 0) ...[
                const SizedBox(height: 14),
                SilverCard(
                  padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InstrumentHeader(
                        title: l10n.badges,
                        trailing: editable
                            ? GoldpinsButton(
                                label: l10n.allBadges,
                                variant: GoldpinsButtonVariant.ghost,
                                size: GoldpinsControlSize.sm,
                                onPressed: () => setState(() => _badges = (1 << badgeCount) - 1),
                              )
                            : null,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (var i = 0; i < badgeCount; i++)
                            _BadgeToggle(
                              index: i,
                              image: i < badgeImages.length ? badgeImages[i] : null,
                              selected: (_badges & (1 << i)) != 0,
                              onChanged: editable
                                  ? (sel) => setState(() {
                                      if (sel) {
                                        _badges |= (1 << i);
                                      } else {
                                        _badges &= ~(1 << i);
                                      }
                                    })
                                  : null,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              if (editable) ...[
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: GoldpinsButton(
                    label: l10n.apply,
                    icon: GoldpinsIcons.check,
                    variant: GoldpinsButtonVariant.primary,
                    size: GoldpinsControlSize.md,
                    onPressed: _apply,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---- F-21: Bag / Inventory ----

class _BagSection extends StatefulWidget {
  const _BagSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<_BagSection> createState() => _BagSectionState();
}

class _BagSectionState extends State<_BagSection> {
  List<Map<String, Object?>> _pouches = const [];
  int _selectedPouch = 0;
  bool _loading = true;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _BagSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load(silent: _pouches.isNotEmpty);
  }

  Future<void> _load({bool silent = false}) async {
    _rev = widget.controller.viewRevision;
    if (!silent) setState(() => _loading = true);
    try {
      final res = await widget.controller.getBag();
      if (!mounted) return;
      final list = [for (final p in (res['pouches'] as List? ?? const [])) (p as Map).cast<String, Object?>()];
      setState(() {
        _pouches = list;
        if (_selectedPouch >= list.length) _selectedPouch = 0;
        _loading = false;
      });
    } on Exception {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateItems(List<Map<String, Object?>> items) async {
    final res = await widget.controller.setBagPouch(_selectedPouch, items);
    if (res != null && mounted) _load(silent: true);
  }

  Future<void> _addItem(Map<String, Object?> pouch) async {
    final l10n = AppLocalizations.of(context);
    final validRaw = pouch['valid_items'] as List? ?? const [];
    final options = [for (final e in validRaw) ((e as List)[0] as int, e[1] as String)];
    final chosen = await showItemPicker(context, options, title: l10n.addItem, current: 0);
    if (chosen == null || chosen == 0 || !mounted) return;

    final current = [
      for (final it in (pouch['items'] as List? ?? const []))
        {'id': (it as Map)['id'] as int, 'count': it['count'] as int},
    ];
    final existingIdx = current.indexWhere((e) => e['id'] == chosen);
    if (existingIdx >= 0) {
      current[existingIdx]['count'] = (current[existingIdx]['count'] as int) + 1;
    } else {
      current.add({'id': chosen, 'count': 1});
    }
    await _updateItems(current);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final editable = widget.controller.editable && !widget.controller.busy;
    if (_loading && _pouches.isEmpty) {
      return const Center(child: GoldpinsSpinner(size: 22));
    }
    if (_pouches.isEmpty) {
      return Center(
        child: Text(l10n.bagEmpty, style: TextStyle(color: p.inkMuted)),
      );
    }
    final pouch = _pouches[_selectedPouch];
    final items = [for (final it in (pouch['items'] as List? ?? const [])) (it as Map).cast<String, Object?>()];
    final maxCount = (pouch['max_count'] as int?) ?? 99;

    final padH = GoldpinsMetrics.isCompact(context) ? 12.0 : 16.0;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < _pouches.length; i++)
                GoldpinsChip(
                  label: _pouches[i]['type'] is String
                      ? pouchName(l10n, _pouches[i]['type'] as String)
                      : '#${i + 1}',
                  selected: i == _selectedPouch,
                  onSelected: (_) => setState(() => _selectedPouch = i),
                ),
              if (editable) ...[
                GoldpinsButton(
                  label: l10n.addItem,
                  icon: GoldpinsIcons.add,
                  variant: GoldpinsButtonVariant.secondary,
                  size: GoldpinsControlSize.sm,
                  onPressed: () => _addItem(pouch),
                ),
                GoldpinsButton(
                  label: l10n.giveAllItems,
                  variant: GoldpinsButtonVariant.secondary,
                  size: GoldpinsControlSize.sm,
                  onPressed: () async {
                    final res = await widget.controller.giveAllPouchItems(_selectedPouch, count: maxCount);
                    if (res != null && mounted) _load();
                  },
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(l10n.bagEmpty, style: TextStyle(fontSize: 13.5, color: p.inkMuted)),
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(padH, 4, padH, 16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final it = items[idx];
                    final id = it['id'] as int;
                    final count = it['count'] as int;
                    return SilverCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 28,
                            height: 28,
                            child: SpriteImage('bitem_$id', fallback: 'bitem_unk', maxScale: 1),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              it['name'] as String? ?? '#$id',
                              style: TextStyle(fontSize: 13.5, color: p.ink),
                            ),
                          ),
                          Text(
                            '×$count',
                            style: tabular(TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.accent)),
                          ),
                          if (editable) ...[
                            const SizedBox(width: 12),
                            GoldpinsIconButton(
                              tooltip: '-1',
                              size: GoldpinsControlSize.sm,
                              iconSize: GoldpinsMetrics.iconSm,
                              icon: GoldpinsIcons.remove,
                              onPressed: () {
                                final next = [
                                  for (final e in items) {'id': e['id'] as int, 'count': e['count'] as int},
                                ];
                                if (count <= 1) {
                                  next.removeAt(idx);
                                } else {
                                  next[idx]['count'] = count - 1;
                                }
                                _updateItems(next);
                              },
                            ),
                            const SizedBox(width: 4),
                            GoldpinsIconButton(
                              tooltip: '+1',
                              size: GoldpinsControlSize.sm,
                              iconSize: GoldpinsMetrics.iconSm,
                              icon: GoldpinsIcons.add,
                              onPressed: count >= maxCount
                                  ? null
                                  : () {
                                      final next = [
                                        for (final e in items) {'id': e['id'] as int, 'count': e['count'] as int},
                                      ];
                                      next[idx]['count'] = (count + 1).clamp(1, maxCount);
                                      _updateItems(next);
                                    },
                            ),
                            const SizedBox(width: 4),
                            GoldpinsIconButton(
                              tooltip: l10n.delete,
                              size: GoldpinsControlSize.sm,
                              iconSize: GoldpinsMetrics.iconSm,
                              icon: GoldpinsIcons.delete,
                              color: p.danger,
                              onPressed: () {
                                final next = [
                                  for (final e in items) {'id': e['id'] as int, 'count': e['count'] as int},
                                ]..removeAt(idx);
                                _updateItems(next);
                              },
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ---- F-22: Pokédex ----

class _PokedexSection extends StatefulWidget {
  const _PokedexSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<_PokedexSection> createState() => _PokedexSectionState();
}

class _PokedexSectionState extends State<_PokedexSection> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, Object?>> _entries = const [];
  int _seenCount = 0;
  int _caughtCount = 0;
  int _maxSpecies = 0;
  String _query = '';
  bool _searchOpen = false;
  bool _loading = true;
  bool _hasDetail = false;
  int _rev = -1;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
    widget.controller.hasDexDetail().then((v) {
      if (mounted && v) setState(() => _hasDetail = true);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _setEntry(int sp, {required bool seen, required bool caught}) async {
    final r = await widget.controller.setPokedexEntry(sp, seen: seen, caught: caught);
    if (r == null || !mounted) return;
    _loadSeq++;
    _rev = widget.controller.viewRevision;
    setState(() {
      _seenCount = (r['seen_count'] as int?) ?? _seenCount;
      _caughtCount = (r['caught_count'] as int?) ?? _caughtCount;
      final newSeen = r['seen'] == true;
      final newCaught = r['caught'] == true;
      for (final item in _entries) {
        if (item['species'] == sp) {
          item['seen'] = newSeen;
          item['caught'] = newCaught;
          break;
        }
      }
    });
  }

  Future<void> _runBatch(String action) async {
    final r = await widget.controller.pokedexBatch(action);
    if (r != null && mounted) await _load(silent: true);
  }

  Future<void> _openRowMenu(
    BuildContext rowContext,
    Offset anchor, {
    required int sp,
    required String name,
    required bool seen,
    required bool caught,
    required bool editable,
  }) async {
    final l10n = AppLocalizations.of(rowContext);
    final v = await showGoldpinsMenu<String>(
      context: rowContext,
      anchor: anchor,
      width: 196,
      items: [
        if (editable)
          GoldpinsMenuItem(
            value: 'seen',
            label: l10n.pokedexSeen,
            leading: const _PokeballIcon(variant: _PokeballVariant.gray, size: 16),
            selected: seen,
          ),
        if (editable)
          GoldpinsMenuItem(
            value: 'caught',
            label: l10n.pokedexCaught,
            leading: const _PokeballIcon(variant: _PokeballVariant.colored, size: 16),
            selected: caught,
          ),
        if (_hasDetail && editable) null,
        if (_hasDetail)
          GoldpinsMenuItem(
            value: 'detail',
            label: l10n.pokedexDetail,
            icon: GoldpinsIcons.more,
          ),
      ],
    );
    if (!mounted || v == null) return;
    switch (v) {
      case 'seen':
        final nextSeen = !seen;
        await _setEntry(sp, seen: nextSeen, caught: nextSeen ? caught : false);
      case 'caught':
        final nextCaught = !caught;
        await _setEntry(sp, seen: nextCaught ? true : seen, caught: nextCaught);
      case 'detail':
        await _openDetail(sp, name);
    }
  }

  Future<void> _openDetail(int species, String name) async {
    final c = widget.controller;
    final l10n = AppLocalizations.of(context);
    final maxH = math.min(520.0, math.max(260.0, MediaQuery.sizeOf(context).height * 0.62));
    await showGoldpinsDialog<void>(
      context: context,
      maxWidth: 640,
      title: '#${species.toString().padLeft(3, '0')} $name',
      content: SizedBox(
        height: maxH,
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => EngineFormView(
            load: () => c.getDexDetail(species),
            save: (changes) => c.setDexDetail(species, changes),
            editable: c.editable && !c.busy,
            revision: c.viewRevision,
            header: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(height: 64, child: SpriteImage('b_$species', maxScale: 1)),
            ),
            handlers: FormFileHandlers(act: (a) => c.dexDetailAction(species, a)),
          ),
        ),
      ),
      actions: [
        GoldpinsButton(
          label: l10n.done,
          variant: GoldpinsButtonVariant.ghost,
          size: GoldpinsControlSize.sm,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
    if (mounted) _load(silent: true);
  }

  @override
  void didUpdateWidget(covariant _PokedexSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load(silent: _entries.isNotEmpty);
  }

  Future<void> _load({bool silent = false}) async {
    final seq = ++_loadSeq;
    _rev = widget.controller.viewRevision;
    if (!silent) setState(() => _loading = true);
    try {
      final res = await widget.controller.getPokedex();
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _seenCount = (res['seen_count'] as int?) ?? 0;
        _caughtCount = (res['caught_count'] as int?) ?? 0;
        _maxSpecies = (res['max_species'] as int?) ?? 0;
        _entries = [for (final e in (res['entries'] as List? ?? const [])) (e as Map).cast<String, Object?>()];
        _loading = false;
      });
    } on Exception {
      if (mounted && seq == _loadSeq) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final editable = widget.controller.editable && !widget.controller.busy;
    if (_loading && _entries.isEmpty) {
      return const Center(child: GoldpinsSpinner(size: 22));
    }
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _entries
        : _entries
              .where((e) => (e['name'] as String? ?? '').toLowerCase().contains(q) || '${e['species']}'.contains(q))
              .toList();

    final padH = GoldpinsMetrics.isCompact(context) ? 12.0 : 16.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrowRow = constraints.maxWidth < 460;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(padH, 6, padH, 6),
              child: narrowRow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              SilverPill(label: '${l10n.pokedexSeen}: $_seenCount/$_maxSpecies'),
                              const SizedBox(width: 6),
                              SilverPill(label: '${l10n.pokedexCaught}: $_caughtCount/$_maxSpecies', tone: PillTone.accent),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              GoldpinsIconButton(
                                tooltip: l10n.search,
                                size: GoldpinsControlSize.sm,
                                iconSize: GoldpinsMetrics.iconSm,
                                icon: GoldpinsIcons.search,
                                active: _searchOpen || _query.isNotEmpty,
                                onPressed: () {
                                  setState(() {
                                    if (_searchOpen) {
                                      _searchOpen = false;
                                      _searchCtrl.clear();
                                      _query = '';
                                    } else {
                                      _searchOpen = true;
                                    }
                                  });
                                },
                              ),
                              if (editable) ...[
                                const SizedBox(width: 6),
                                GoldpinsButton(
                                  label: l10n.pokedexSeenAll,
                                  variant: GoldpinsButtonVariant.secondary,
                                  size: GoldpinsControlSize.sm,
                                  onPressed: () => _runBatch('seen_all'),
                                ),
                                const SizedBox(width: 6),
                                GoldpinsButton(
                                  label: l10n.pokedexCaughtAll,
                                  variant: GoldpinsButtonVariant.primary,
                                  size: GoldpinsControlSize.sm,
                                  onPressed: () => _runBatch('caught_all'),
                                ),
                                const SizedBox(width: 6),
                                GoldpinsButton(
                                  label: l10n.pokedexClearAll,
                                  variant: GoldpinsButtonVariant.ghost,
                                  size: GoldpinsControlSize.sm,
                                  onPressed: () => _runBatch('clear_all'),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_searchOpen || _query.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          GoldpinsTextField(
                            controller: _searchCtrl,
                            autofocus: true,
                            pill: true,
                            showClear: true,
                            hintText: l10n.search,
                            prefixIcon: GoldpinsIcons.search,
                            onChanged: (v) => setState(() => _query = v),
                          ),
                        ],
                      ],
                    )
                  : Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SilverPill(label: '${l10n.pokedexSeen}: $_seenCount / $_maxSpecies'),
                            SilverPill(label: '${l10n.pokedexCaught}: $_caughtCount / $_maxSpecies', tone: PillTone.accent),
                            SizedBox(
                              width: 200.0,
                              child: GoldpinsTextField(
                                controller: _searchCtrl,
                                pill: true,
                                showClear: true,
                                hintText: l10n.search,
                                prefixIcon: GoldpinsIcons.search,
                                onChanged: (v) => setState(() => _query = v),
                              ),
                            ),
                          ],
                        ),
                        if (editable)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              GoldpinsButton(
                                label: l10n.pokedexSeenAll,
                                variant: GoldpinsButtonVariant.secondary,
                                size: GoldpinsControlSize.sm,
                                onPressed: () => _runBatch('seen_all'),
                              ),
                              GoldpinsButton(
                                label: l10n.pokedexCaughtAll,
                                variant: GoldpinsButtonVariant.primary,
                                size: GoldpinsControlSize.sm,
                                onPressed: () => _runBatch('caught_all'),
                              ),
                              GoldpinsButton(
                                label: l10n.pokedexClearAll,
                                variant: GoldpinsButtonVariant.ghost,
                                size: GoldpinsControlSize.sm,
                                onPressed: () => _runBatch('clear_all'),
                              ),
                            ],
                          ),
                      ],
                    ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(l10n.noResults, style: TextStyle(fontSize: 13.5, color: p.inkMuted)),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(padH, 4, padH, 16),
                      itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (context, i) {
                  final e = filtered[i];
                  final sp = e['species'] as int;
                  final name = e['name'] as String? ?? '#$sp';
                  final seen = e['seen'] == true;
                  final caught = e['caught'] == true;
                  if (narrowRow) {
                    final accentColor = caught
                        ? p.signal
                        : (seen ? p.inkMuted.withValues(alpha: 0.45) : null);
                    final canMenu = editable || _hasDetail;
                    return _PokedexNarrowRow(
                      species: sp,
                      name: name,
                      seen: seen,
                      caught: caught,
                      accentColor: accentColor,
                      canMenu: canMenu,
                      seenLabel: l10n.pokedexSeen,
                      caughtLabel: l10n.pokedexCaught,
                      moreLabel: l10n.moreActions,
                      onOpenMenu: (ctx, anchor) => _openRowMenu(
                        ctx,
                        anchor,
                        sp: sp,
                        name: name,
                        seen: seen,
                        caught: caught,
                        editable: editable,
                      ),
                    );
                  }
                  return SilverCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(width: 68, height: 56, child: SpriteImage('b_$sp', maxScale: 1)),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 48,
                          child: Text(
                            '#${sp.toString().padLeft(3, '0')}',
                            style: tabular(TextStyle(fontSize: 12, color: p.inkMuted)),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, color: p.ink),
                          ),
                        ),
                        GoldpinsChip(
                          label: l10n.pokedexSeen,
                          leading: _PokeballIcon(
                            variant: seen ? _PokeballVariant.gray : _PokeballVariant.outline,
                            size: 14,
                          ),
                          selected: seen,
                          enabled: editable,
                          onSelected: (v) => _setEntry(sp, seen: v, caught: v ? caught : false),
                        ),
                        const SizedBox(width: 8),
                        GoldpinsChip(
                          label: l10n.pokedexCaught,
                          leading: _PokeballIcon(
                            variant: caught ? _PokeballVariant.colored : _PokeballVariant.outline,
                            size: 14,
                          ),
                          selected: caught,
                          enabled: editable,
                          onSelected: (v) => _setEntry(sp, seen: v ? true : seen, caught: v),
                        ),
                        if (_hasDetail) ...[
                          const SizedBox(width: 6),
                          GoldpinsButton(
                            label: l10n.pokedexDetail,
                            icon: GoldpinsIcons.more,
                            iconOnly: true,
                            variant: GoldpinsButtonVariant.ghost,
                            size: GoldpinsControlSize.sm,
                            onPressed: () => _openDetail(sp, name),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PokedexNarrowRow extends StatelessWidget {
  const _PokedexNarrowRow({
    required this.species,
    required this.name,
    required this.seen,
    required this.caught,
    required this.accentColor,
    required this.canMenu,
    required this.seenLabel,
    required this.caughtLabel,
    required this.moreLabel,
    required this.onOpenMenu,
  });

  final int species;
  final String name;
  final bool seen;
  final bool caught;
  final Color? accentColor;
  final bool canMenu;
  final String seenLabel;
  final String caughtLabel;
  final String moreLabel;
  final void Function(BuildContext context, Offset anchor) onOpenMenu;

  void _triggerFromContext(BuildContext ctx) {
    final box = ctx.findRenderObject() as RenderBox?;
    final anchor = box != null
        ? box.localToGlobal(Offset(box.size.width - 196, box.size.height + 4))
        : const Offset(160, 200);
    onOpenMenu(ctx, anchor);
  }

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return SilverCard(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: accentColor ?? const Color(0x00000000)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                child: Row(
                  children: [
                    Opacity(
                      opacity: seen || caught ? 1.0 : 0.42,
                      child: SizedBox(width: 48, height: 40, child: SpriteImage('b_$species', maxScale: 1)),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 40,
                      child: Text(
                        '#${species.toString().padLeft(3, '0')}',
                        style: tabular(TextStyle(fontSize: 11.5, color: p.inkMuted)),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: caught ? FontWeight.w600 : FontWeight.w400,
                          color: seen || caught ? p.ink : p.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (caught)
                      GoldpinsTooltip(
                        message: caughtLabel,
                        child: Semantics(
                          label: caughtLabel,
                          child: const _PokeballIcon(variant: _PokeballVariant.colored, size: 18),
                        ),
                      )
                    else if (seen)
                      GoldpinsTooltip(
                        message: seenLabel,
                        child: Semantics(
                          label: seenLabel,
                          child: const _PokeballIcon(variant: _PokeballVariant.gray, size: 18),
                        ),
                      ),
                    if (canMenu) ...[
                      const SizedBox(width: 2),
                      Builder(
                        builder: (btnCtx) => GoldpinsIconButton(
                          tooltip: moreLabel,
                          size: GoldpinsControlSize.sm,
                          iconSize: GoldpinsMetrics.iconSm,
                          icon: GoldpinsIcons.more,
                          onPressed: () => _triggerFromContext(btnCtx),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _PokeballVariant { colored, gray, outline }

/// Crisp vector Poké Ball status glyph for Pokédex rows:
/// - [colored]: Caught (red top / white bottom).
/// - [gray]: Seen only (neutral gray top / light bottom).
/// - [outline]: Unselected toggle state.
class _PokeballIcon extends StatelessWidget {
  const _PokeballIcon({required this.variant, this.size = 16});

  final _PokeballVariant variant;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _PokeballPainter(variant: variant, palette: p)),
    );
  }
}

class _PokeballPainter extends CustomPainter {
  const _PokeballPainter({required this.variant, required this.palette});

  final _PokeballVariant variant;
  final GoldpinsPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final strokeW = math.max(1.1, size.width * 0.085);
    final r = (math.min(size.width, size.height) - strokeW) / 2;
    final rect = Rect.fromCircle(center: c, radius: r);

    final Color topColor;
    final Color bottomColor;
    final Color lineColor;
    final Color centerFill;

    switch (variant) {
      case _PokeballVariant.colored:
        topColor = const Color(0xFFDF3B36);
        bottomColor = const Color(0xFFF6F6F4);
        lineColor = const Color(0xFF202226);
        centerFill = const Color(0xFFF6F6F4);
      case _PokeballVariant.gray:
        topColor = palette.isDark ? const Color(0xFF4A4D55) : palette.inkMuted;
        bottomColor = palette.isDark ? const Color(0xFFF4F4F0) : palette.surface;
        lineColor = palette.signalFg;
        centerFill = palette.isDark ? const Color(0xFFF4F4F0) : palette.surface;
      case _PokeballVariant.outline:
        topColor = const Color(0x00000000);
        bottomColor = const Color(0x00000000);
        lineColor = palette.inkMuted.withValues(alpha: 0.7);
        centerFill = const Color(0x00000000);
    }

    if (variant != _PokeballVariant.outline) {
      canvas.drawArc(rect, math.pi, math.pi, true, Paint()..color = topColor);
      canvas.drawArc(rect, 0, math.pi, true, Paint()..color = bottomColor);
    }

    final stroke = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;

    canvas.drawCircle(c, r, stroke);

    final innerR = r * 0.30;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx - innerR, c.dy), stroke);
    canvas.drawLine(Offset(c.dx + innerR, c.dy), Offset(c.dx + r, c.dy), stroke);

    if (variant != _PokeballVariant.outline) {
      canvas.drawCircle(c, innerR, Paint()..color = centerFill);
    }
    canvas.drawCircle(c, innerR, stroke);
  }

  @override
  bool shouldRepaint(covariant _PokeballPainter old) => old.variant != variant || old.palette != palette;
}

// ---- F-23: Misc Save Data (Box Names & Daycare) ----

class _MiscSection extends StatefulWidget {
  const _MiscSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<_MiscSection> createState() => _MiscSectionState();
}

class _MiscSectionState extends State<_MiscSection> {
  Map<String, Object?>? _data;
  bool _loading = true;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _MiscSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load(silent: _data != null);
  }

  Future<void> _load({bool silent = false}) async {
    _rev = widget.controller.viewRevision;
    if (!silent) setState(() => _loading = true);
    try {
      final res = await widget.controller.getMisc();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } on Exception {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _renameBox(int box, String current) async {
    final l10n = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: current);
    final next = await showGoldpinsDialog<String>(
      context: context,
      title: l10n.renameBox,
      content: GoldpinsTextField(controller: ctrl, autofocus: true),
      actions: [
        GoldpinsButton(
          label: l10n.cancel,
          variant: GoldpinsButtonVariant.ghost,
          size: GoldpinsControlSize.sm,
          onPressed: () => Navigator.of(context).pop(),
        ),
        GoldpinsButton(
          label: l10n.apply,
          variant: GoldpinsButtonVariant.primary,
          size: GoldpinsControlSize.sm,
          onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
        ),
      ],
    );
    ctrl.dispose();
    if (next == null || next.isEmpty || !mounted) return;
    final res = await widget.controller.setBoxName(box, next);
    if (res != null && mounted) _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final editable = widget.controller.editable && !widget.controller.busy;
    if (_loading && _data == null) {
      return const Center(child: GoldpinsSpinner(size: 22));
    }
    final d = _data;
    if (d == null) return const SizedBox.shrink();

    final canRename = d['can_rename_boxes'] == true;
    final boxNames = [for (final n in (d['box_names'] as List? ?? const [])) n as String?];
    final hasDaycare = d['has_daycare'] == true;
    final daycare = [for (final s in (d['daycare'] as List? ?? const [])) (s as Map).cast<String, Object?>()];

    return SingleChildScrollView(
      padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasDaycare) ...[
                SilverCard(
                  padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InstrumentHeader(title: l10n.daycareTitle),
                      const SizedBox(height: 12),
                      if (daycare.isEmpty)
                        Text(l10n.daycareEmpty, style: TextStyle(fontSize: 13.5, color: p.inkMuted))
                      else
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            // Every slot is the same size; sprites at 1x on the 68x56 canvas like the box grid.
                            for (final dc in daycare)
                              SizedBox(
                                width: 208,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: p.field),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 68,
                                          height: 56,
                                          child: dc['sprite'] is String
                                              ? SpriteImage(
                                                  dc['sprite'] as String,
                                                  fallback: dc['sprite_fallback'] as String?,
                                                  maxScale: 1,
                                                )
                                              : Center(child: Icon(GoldpinsIcons.egg, size: GoldpinsMetrics.iconLg, color: p.inkMuted)),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                dc['occupied'] == true
                                                    ? ((dc['species_name'] as String?) ?? l10n.daycareOccupied)
                                                    : l10n.emptySlot,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.ink,
                                                ),
                                              ),
                                              if (dc['level'] is int)
                                                Text(
                                                  l10n.level(dc['level'] as int),
                                                  style: tabular(TextStyle(fontSize: 11.5, color: p.inkMuted)),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (boxNames.isNotEmpty)
                SilverCard(
                  padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InstrumentHeader(title: l10n.boxNamesTitle),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (var i = 0; i < boxNames.length; i++)
                            GoldpinsButton(
                              label:
                                  '${i + 1}. ${(boxNames[i]?.isNotEmpty == true) ? boxNames[i]! : l10n.boxTitle(i + 1)}',
                              variant: GoldpinsButtonVariant.secondary,
                              size: GoldpinsControlSize.sm,
                              onPressed: (editable && canRename)
                                  ? () => _renameBox(i, boxNames[i] ?? l10n.boxTitle(i + 1))
                                  : null,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gym badge on/off: the badge art, dimmed while not earned. Falls back to its number.
class _BadgeToggle extends StatelessWidget {
  const _BadgeToggle({required this.index, required this.image, required this.selected, required this.onChanged});

  final int index;
  final int? image;
  final bool selected;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final label = '#${index + 1}';
    if (image == null) {
      return GoldpinsChip(
        label: label,
        selected: selected,
        enabled: onChanged != null,
        onSelected: (v) => onChanged?.call(v),
      );
    }
    return GoldpinsTooltip(
      message: label,
      child: Semantics(
        toggled: selected,
        child: TactilePress(
          onTap: onChanged == null ? null : () => onChanged!(!selected),
          borderRadius: BorderRadius.zero,
          semanticLabel: label,
          builder: (context, hovered, _, _) => HoverBox(
            state: selected,
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: selected ? p.surfaceElevated : (hovered ? p.fieldHover : p.field),
              boxShadow: selected ? p.cardShadow() : null,
            ),
            child: Opacity(
              opacity: selected ? 1 : 0.45,
            child: ColorFiltered(
              colorFilter: selected
                  ? const ColorFilter.mode(Color(0x00000000), BlendMode.dst)
                  : const ColorFilter.matrix([
                      0.33, 0.33, 0.33, 0, 0, //
                      0.33, 0.33, 0.33, 0, 0,
                      0.33, 0.33, 0.33, 0, 0,
                      0, 0, 0, 1, 0,
                    ]),
              child: Image.asset('assets/badges/badge_$image.png', fit: BoxFit.contain, filterQuality: FilterQuality.medium),
            ),
          ),
        ),
      ),
    ),
    );
  }
}
