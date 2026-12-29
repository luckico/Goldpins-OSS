// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'export_file.dart';
import 'form_view.dart';
import 'industrial.dart';
import 'session.dart';
import 'store/safe_write.dart';
import 'game_data.dart';
import 'pickers.dart';
import 'pokemon_colors.dart';
import 'theme.dart';
import 'widgets.dart';
import 'icons.dart';

/// Navigation bridge connecting a modal [PokemonEditorPane] to the save workspace's back/forward stack.
class EditorNavBridge {
  const EditorNavBridge({
    required this.listenable,
    required this.tab,
    required this.activeLoc,
    required this.canBack,
    required this.canForward,
    required this.onBack,
    required this.onForward,
    required this.onTabChanged,
  });

  final Listenable listenable;
  final int Function() tab;
  final Loc? Function() activeLoc;
  final bool Function() canBack;
  final bool Function() canForward;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final ValueChanged<int> onTabChanged;
}

/// Opens the 4-tab Pokémon editor in a modal bottom sheet (compact / mobile layout).
Future<void> showEditor(
  BuildContext context,
  SessionController c,
  Loc at, {
  EditorNavBridge? nav,
}) async {
  final Map<String, Object?> detail;
  final Choices choices;
  try {
    detail = await c.detail(at);
    choices = await c.choices(at: at);
  } on Exception catch (e) {
    debugPrint('editor load failed: ${e.runtimeType}');
    return;
  }
  if (!context.mounted || detail['empty'] == true) return;
  final screen = MediaQuery.sizeOf(context);
  final isPortrait = screen.height > screen.width;
  // Use most of the vertical height in portrait so forms, IV/EV grids, and moves need far less scrolling.
  final sheetHeight = isPortrait ? math.max(740.0, screen.height * 0.92) : 740.0;
  final sheetWidth = isPortrait ? math.max(560.0, math.min(680.0, screen.width)) : 560.0;
  await showGoldpinsSheet<void>(
    context: context,
    maxWidth: sheetWidth,
    maxHeight: sheetHeight,
    builder: (context) => PokemonEditorPane(
      controller: c,
      at: at,
      detail: detail,
      choices: choices,
      isModal: true,
      nav: nav,
    ),
  );
}

/// 4-tab generation-aware Pokémon editor (Overview, Stats, Origin, Advanced; product design §6).
/// Renders inline inside the desktop inspector or inside a modal sheet on compact screens.
class PokemonEditorPane extends StatefulWidget {
  const PokemonEditorPane({
    super.key,
    required this.controller,
    required this.at,
    required this.detail,
    required this.choices,
    this.isModal = false,
    this.tab,
    this.onTabChanged,
    this.nav,
  });

  final SessionController controller;
  final Loc at;
  final Map<String, Object?> detail;
  final Choices choices;
  final bool isModal;
  final int? tab;
  final ValueChanged<int>? onTabChanged;
  final EditorNavBridge? nav;

  @override
  State<PokemonEditorPane> createState() => _PokemonEditorPaneState();
}

class _PokemonEditorPaneState extends State<PokemonEditorPane> {
  /// The inspector is rebuilt after every edit (legality fix, apply, undo); it reopens on the same tab.
  static int _lastTab = 0;
  late int _localTab = widget.nav?.tab() ?? widget.tab ?? (widget.isModal ? 0 : _lastTab);
  int get _tab => widget.nav?.tab() ?? widget.tab ?? _localTab;
  void _setTab(int v) {
    _lastTab = v;
    if (widget.nav != null) {
      widget.nav!.onTabChanged(v);
    } else if (widget.onTabChanged != null) {
      widget.onTabChanged!(v);
    } else {
      setState(() => _localTab = v);
    }
  }
  final GlobalKey _moreKey = GlobalKey();

  late int _species;
  late int _nature;
  late int _item;
  late int _ability;
  late int _ball;
  late bool _shiny;
  late int _gender;
  late List<int> _moves;
  late final TextEditingController _nickname = TextEditingController();
  late final TextEditingController _level = TextEditingController();
  late final TextEditingController _friendship = TextEditingController();
  late final TextEditingController _otName = TextEditingController();
  late final TextEditingController _htName = TextEditingController();
  late final TextEditingController _metLevel = TextEditingController();
  late final List<TextEditingController> _ivs = List.generate(6, (_) => TextEditingController());
  late final List<TextEditingController> _evs = List.generate(6, (_) => TextEditingController());

  Map<String, Object?> get _d => widget.detail;
  bool get _hasNature => (_d['has_nature'] as bool?) ?? true;
  bool get _hasAbility => (_d['has_ability'] as bool?) ?? true;
  bool get _hasHeldItem => (_d['has_held_item'] as bool?) ?? true;
  bool get _hasFriendship => (_d['has_friendship'] as bool?) ?? true;
  bool get _hasBall => (_d['has_ball'] as bool?) ?? true;
  bool get _hasMet => (_d['has_met_location'] as bool?) ?? true;
  bool get _hasSid => (_d['has_sid'] as bool?) ?? true;
  bool get _hasPid => (_d['has_pid'] as bool?) ?? true;
  int get _maxIv => (_d['max_iv'] as int?) ?? 31;
  int get _maxEv => (_d['max_ev'] as int?) ?? 252;
  int get _evTotalMax => (_d['ev_total_max'] as int?) ?? 510;

  /// Engine fields beyond the simple editor, spread over the tabs (F-11) and applied with the simple ones.
  late EngineFormController _fields = _newFields();

  EngineFormController _newFields() {
    final at = widget.at;
    return EngineFormController(
      load: () => widget.controller.getPkmFields(at),
      save: (changes) => widget.controller.setPkmFields(at, changes),
    )
      ..addListener(_onFieldsChanged)
      ..reload();
  }

  void _onFieldsChanged() {
    if (mounted) setState(() {});
  }

  String? _gameDataLang;
  late final SaveSource? _openedSource = widget.controller.source;
  bool _autoClosing = false;

  void _onControllerChanged() {
    if (!widget.isModal || _autoClosing || !mounted) return;
    if (!widget.controller.isOpen || widget.controller.source != _openedSource) {
      _autoClosing = true;
      Navigator.of(context).maybePop();
    }
  }

  void _onNavChanged() {
    if (!mounted) return;
    final nav = widget.nav;
    if (nav != null && widget.isModal && !_autoClosing && nav.activeLoc() != widget.at) {
      _autoClosing = true;
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _syncFromDetail();
    if (widget.isModal) {
      widget.controller.addListener(_onControllerChanged);
    }
    widget.nav?.listenable.addListener(_onNavChanged);
    for (final t in [_nickname, _level, _friendship, _otName, _htName, _metLevel, ..._ivs, ..._evs]) {
      t.addListener(_onTextChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = GameData.languageOf(context);
    if (lang != _gameDataLang) {
      _gameDataLang = lang;
      GameData.load(lang).then((data) {
        if (mounted && _gameDataLang == lang) setState(() => _data = data);
      });
    }
  }

  @override
  void didUpdateWidget(covariant PokemonEditorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.at != widget.at || !identical(oldWidget.detail, widget.detail)) {
      _syncFromDetail();
      if (oldWidget.at != widget.at) {
        _fields.dispose();
        _fields = _newFields();
      } else if (!_fields.saving && !_fields.hasPending) {
        _fields.reload();
      }
    }
  }

  void _syncFromDetail() {
    _species = (_d['species'] as int?) ?? 0;
    _nature = (_d['nature'] as int?) ?? 0;
    _item = (_d['held_item'] as int?) ?? 0;
    _ability = (_d['ability'] as int?) ?? 0;
    _ball = (_d['ball'] as int?) ?? 4;
    _shiny = (_d['is_shiny'] as bool?) ?? false;
    _gender = (_d['gender'] as int?) ?? 2;
    _moves = [for (final m in (_d['moves'] as List? ?? const [])) (m as Map)['id'] as int];
    while (_moves.length < 4) {
      _moves.add(0);
    }
    _nickname.text = _d['is_nicknamed'] == true ? (_d['nickname'] as String? ?? '') : '';
    _level.text = '${_d['level'] ?? 1}';
    _friendship.text = '${_d['friendship'] ?? 0}';
    _otName.text = (_d['ot_name'] as String?) ?? '';
    _htName.text = (_d['ht_name'] as String?) ?? '';
    _metLevel.text = '${_d['met_level'] ?? 0}';
    final ivs = (_d['ivs'] as List? ?? const [0, 0, 0, 0, 0, 0]);
    final evs = (_d['evs'] as List? ?? const [0, 0, 0, 0, 0, 0]);
    for (var i = 0; i < 6; i++) {
      _ivs[i].text = '${ivs[i]}';
      _evs[i].text = '${evs[i]}';
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (widget.isModal) {
      widget.controller.removeListener(_onControllerChanged);
    }
    widget.nav?.listenable.removeListener(_onNavChanged);
    for (final t in [_nickname, _level, _friendship, _otName, _htName, _metLevel, ..._ivs, ..._evs]) {
      t.removeListener(_onTextChanged);
      t.dispose();
    }
    _fields.dispose();
    super.dispose();
  }

  String _name(List<(int, String)> list, int id, String none) =>
      id == 0 ? none : list.firstWhere((e) => e.$1 == id, orElse: () => (id, '#$id')).$2;

  int _parse(TextEditingController t, int fallback) => int.tryParse(t.text.trim()) ?? fallback;

  Map<String, Object?> _changes() {
    final out = <String, Object?>{};
    if (_species != _d['species']) out['species'] = _species;
    final level = _parse(_level, (_d['level'] as int?) ?? 1);
    if (level != _d['level']) out['level'] = level;
    final nick = _nickname.text.trim();
    final oldNick = _d['is_nicknamed'] == true ? (_d['nickname'] as String? ?? '') : '';
    if (nick != oldNick) out['nickname'] = nick;
    if (_hasNature && _nature != _d['nature']) out['nature'] = _nature;
    if (_hasAbility && _ability != _d['ability']) out['ability'] = _ability;
    if (_hasHeldItem && _item != _d['held_item']) out['held_item'] = _item;
    final oldMoves = [for (final m in (_d['moves'] as List? ?? const [])) (m as Map)['id'] as int];
    if (!listEquals(_moves, oldMoves)) out['moves'] = _moves;
    if (_shiny != _d['is_shiny']) out['is_shiny'] = _shiny;
    if (_gender != _d['gender'] && _genders.contains(_gender)) out['gender'] = _gender;
    if (_hasFriendship) {
      final fr = _parse(_friendship, (_d['friendship'] as int?) ?? 0);
      if (fr != _d['friendship']) out['friendship'] = fr;
    }
    if (_hasBall && _ball != _d['ball']) out['ball'] = _ball;
    final ot = _otName.text.trim();
    if (ot.isNotEmpty && ot != (_d['ot_name'] as String? ?? '')) out['ot_name'] = ot;
    if (_d['has_handler'] == true) {
      final ht = _htName.text.trim();
      if (ht != (_d['ht_name'] as String? ?? '')) out['ht_name'] = ht;
    }
    if (_hasMet) {
      final ml = _parse(_metLevel, (_d['met_level'] as int?) ?? 0);
      if (ml != _d['met_level']) out['met_level'] = ml;
    }
    final oldIvs = (_d['ivs'] as List).cast<int>();
    final ivs = [for (var i = 0; i < 6; i++) _parse(_ivs[i], oldIvs[i])];
    if (!listEquals(ivs, oldIvs)) out['ivs'] = ivs;
    final oldEvs = (_d['evs'] as List).cast<int>();
    final evs = [for (var i = 0; i < 6; i++) _parse(_evs[i], oldEvs[i])];
    if (!listEquals(evs, oldEvs)) out['evs'] = evs;
    return out;
  }

  /// Genders the species allows (0 male, 1 female, 2 genderless); empty when the game has none.
  List<int> get _genders => [for (final g in (_d['genders'] as List? ?? const [])) g as int];

  bool _showVerboseLegality = false;

  Map<String, Object?>? get _legality => (_d['legality'] as Map?)?.cast<String, Object?>();
  bool get _isLegal => _legality?['valid'] != false;

  Future<void> _exportPkmFile() async {
    try {
      final res = await widget.controller.exportPkmFile(widget.at);
      final name = res['file_name'] as String? ?? 'pokemon.pk';
      final bytes = base64Decode(res['data'] as String);
      if (await exportBytes(name, bytes)) widget.controller.reportExported();
    } on Object catch (e) {
      debugPrint('export pkm file failed: ${e.runtimeType}');
      widget.controller.reportError(StoreErrorCode.writeFailed);
    }
  }

  Future<void> _importPkmFile() async {
    const anyFile = XTypeGroup(label: 'Pokémon', uniformTypeIdentifiers: ['public.data'], mimeTypes: ['*/*']);
    final file = await openFile(acceptedTypeGroups: const [anyFile]);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (widget.isModal) Navigator.of(context).pop();
    await widget.controller.importPkmFile(widget.at, bytes);
  }

  Future<void> _copyShowdown() async {
    try {
      final text = await widget.controller.exportShowdown(widget.at);
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        showGoldpinsToast(context, l10n.showdownCopied);
      }
    } on Exception catch (e) {
      debugPrint('export showdown failed: ${e.runtimeType}');
    }
  }

  Future<void> _showMoreMenu(bool editable) async {
    final l10n = AppLocalizations.of(context);
    final box = _moreKey.currentContext?.findRenderObject() as RenderBox?;
    final anchor = box != null
        ? box.localToGlobal(Offset(box.size.width - 190, box.size.height + 6))
        : const Offset(200, 100);
    final v = await showGoldpinsMenu<String>(
      context: context,
      anchor: anchor,
      width: 190,
      items: [
        GoldpinsMenuItem(value: 'export_file', label: l10n.exportPkmFile, icon: GoldpinsIcons.export),
        if (editable) GoldpinsMenuItem(value: 'import_file', label: l10n.importPkmFile, icon: GoldpinsIcons.file),
        GoldpinsMenuItem(value: 'copy_showdown', label: l10n.copyShowdown, icon: GoldpinsIcons.copy),
      ],
    );
    if (!mounted || v == null) return;
    switch (v) {
      case 'export_file':
        await _exportPkmFile();
      case 'import_file':
        await _importPkmFile();
      case 'copy_showdown':
        await _copyShowdown();
    }
  }

  Future<void> _fixLegality({required bool regenerate}) async {
    await widget.controller.fixLegality(widget.at, regenerate: regenerate);
    if (widget.isModal && mounted && widget.controller.errorCode == null) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _apply() async {
    final changes = _changes();
    final fields = Map.of(_fields.pending);
    if (changes.isNotEmpty) await widget.controller.setPkm(widget.at, changes);
    if (widget.controller.errorCode != null) return;
    if (fields.isNotEmpty) await _fields.apply(fields);
    if (widget.isModal && mounted && widget.controller.errorCode == null) {
      Navigator.of(context).pop();
    }
  }

  String _detailsQuery = '';

  /// Details: every remaining upstream field as one searchable list, for experts.
  Widget _buildDetails(BuildContext context, bool editable) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GoldpinsTextField(
          pill: true,
          showClear: true,
          hintText: l10n.search,
          prefixIcon: GoldpinsIcons.search,
          onChanged: (v) => setState(() => _detailsQuery = v),
        ),
        const SizedBox(height: 8),
        Text(l10n.detailsHint, style: TextStyle(fontSize: 12, color: p.inkSecondary)),
        if (_fields.loading)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: GoldpinsSpinner(size: 22)))
        else
          _sections(const ['all_fields'], editable, query: _detailsQuery, titles: false),
      ],
    );
  }

  /// Engine field sections shown on one tab, below that tab's own fields.
  Widget _sections(
    List<String> ids,
    bool editable, {
    String query = '',
    bool titles = true,
    bool folding = false,
  }) => FormSectionsView(
    controller: _fields,
    include: ids,
    editable: editable,
    choices: widget.choices,
    query: query,
    showTitles: titles,
    folding: folding,
    moves: _pendingMoves(),
    gameData: _data,
  );

  /// Move slots (1–4) changed in the moves list but not applied, so the PP rows can follow them.
  Map<int, int> _pendingMoves() {
    final saved = [for (final m in (_d['moves'] as List? ?? const [])) (m as Map)['id'] as int];
    return {
      for (var i = 0; i < _moves.length; i++)
        if (i >= saved.length || saved[i] != _moves[i]) i + 1: _moves[i],
    };
  }

  /// A new species is written at once (with any other pending edits, as one undo step) so the box,
  /// the party rail and the header show the new creature right away.
  Future<void> _pickSpecies(Choices ch) async {
    final v = await showSpeciesPicker(context, ch, current: _species);
    if (v == null || v == _species || !mounted) return;
    setState(() => _species = v);
    // The new species decides which genders are possible; the engine picks a valid one.
    final changes = _changes()..remove('gender');
    if (changes.isNotEmpty && widget.controller.editable) await widget.controller.setPkm(widget.at, changes);
  }

  /// Move numbers and ability effects for the pickers; null until loaded.
  GameData? _data;

  Future<void> _pickWith(Future<int?> picked, ValueChanged<int> onPicked) async {
    final v = await picked;
    if (v != null && mounted) setState(() => onPicked(v));
  }

  String get _previewSprite {
    final current = _d['sprite'] as String? ?? '';
    if (_shiny == (_d['is_shiny'] == true)) return current;
    return (_shiny ? _d['sprite_shiny'] : _d['sprite_fallback']) as String? ?? current;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final c = widget.controller;
    final editable = c.editable;
    final changes = _changes();
    final hasChanges = changes.isNotEmpty || _fields.hasPending;

    final gender = _gender;
    final isEgg = _d['is_egg'] == true;
    final speciesName = _d['species_name'] as String? ?? '';
    final displayTitle = isEgg
        ? l10n.egg
        : (_d['is_nicknamed'] == true && (_d['nickname'] as String?)?.isNotEmpty == true
              ? _d['nickname'] as String
              : speciesName);

    final nav = widget.nav;
    Widget buildBody(bool shortHeight) => Column(
      children: [
        if (shortHeight)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 4),
            child: Row(
              children: [
                if (widget.isModal && nav != null) ...[
                  GoldpinsIconButton(
                    tooltip: l10n.back,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.previous,
                    onPressed: nav.canBack() ? nav.onBack : null,
                  ),
                  GoldpinsIconButton(
                    tooltip: l10n.forward,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.next,
                    onPressed: nav.canForward() ? nav.onForward : null,
                  ),
                  const SizedBox(width: 4),
                ],
                ChamferBox(
                  color: _shiny ? p.shinySoft : p.field,
                  cut: GoldpinsMetrics.cutSm,
                  width: 44,
                  height: 36,
                  child: SpriteImage(_previewSprite, fallback: _d['sprite_fallback'] as String?, maxScale: 1),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Text(
                          displayTitle,
                          maxLines: 1,
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.ink),
                        ),
                        if (PokemonColors.genderIcon(gender) case final IconData icon) ...[
                          const SizedBox(width: 3),
                          Icon(icon, size: 13, color: PokemonColors.gender(gender)),
                        ],
                        const SizedBox(width: 6),
                        SilverPill(label: l10n.level((_d['level'] as int?) ?? 1)),
                        if (!isEgg)
                          for (final t in (_d['types'] as List? ?? const []).cast<int>()) ...[
                            const SizedBox(width: 4),
                            TypeTag(type: t, label: widget.choices.typeName(t)),
                          ],
                        if (_shiny) ...[
                          const SizedBox(width: 4),
                          Icon(GoldpinsIcons.shiny, size: 14, color: p.shiny),
                        ],
                        const SizedBox(width: 4),
                        GoldpinsIconButton(
                          tooltip: _isLegal ? l10n.legalityValid : l10n.legalityFlagged,
                          size: GoldpinsControlSize.sm,
                          iconSize: GoldpinsMetrics.iconSm,
                          icon: _isLegal ? GoldpinsIcons.legal : GoldpinsIcons.warning,
                          color: _isLegal ? p.inkSecondary : p.danger,
                          onPressed: () => _setTab(3),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                GoldpinsIconButton(
                  tooltip: l10n.copy,
                  size: GoldpinsControlSize.sm,
                  iconSize: GoldpinsMetrics.iconSm,
                  icon: GoldpinsIcons.copy,
                  color: p.inkSecondary,
                  onPressed: () {
                    if (widget.isModal) Navigator.of(context).pop();
                    c.copy(widget.at);
                  },
                ),
                if (editable && !(c.summary?.isSinglePkm ?? false))
                  GoldpinsIconButton(
                    tooltip: l10n.delete,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.delete,
                    color: p.danger,
                    onPressed: () {
                      if (widget.isModal) Navigator.of(context).pop();
                      c.delete(widget.at);
                    },
                  ),
                GoldpinsIconButton(
                  key: _moreKey,
                  tooltip: l10n.moreActions,
                  size: GoldpinsControlSize.sm,
                  iconSize: GoldpinsMetrics.iconSm,
                  icon: GoldpinsIcons.moreVertical,
                  color: p.inkSecondary,
                  onPressed: () => _showMoreMenu(editable),
                ),
                if (widget.isModal)
                  GoldpinsIconButton(
                    tooltip: l10n.close,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.close,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
              ],
            ),
          )
        else if (widget.isModal) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 2),
            child: Row(
              children: [
                if (nav != null) ...[
                  GoldpinsIconButton(
                    tooltip: l10n.back,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.previous,
                    onPressed: nav.canBack() ? nav.onBack : null,
                  ),
                  GoldpinsIconButton(
                    tooltip: l10n.forward,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.next,
                    onPressed: nav.canForward() ? nav.onForward : null,
                  ),
                ],
                const Spacer(),
                GoldpinsIconButton(
                  tooltip: l10n.copy,
                  size: GoldpinsControlSize.sm,
                  iconSize: GoldpinsMetrics.iconSm,
                  icon: GoldpinsIcons.copy,
                  color: p.inkSecondary,
                  onPressed: () {
                    Navigator.of(context).pop();
                    c.copy(widget.at);
                  },
                ),
                if (editable && !(c.summary?.isSinglePkm ?? false))
                  GoldpinsIconButton(
                    tooltip: l10n.delete,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.delete,
                    color: p.danger,
                    onPressed: () {
                      Navigator.of(context).pop();
                      c.delete(widget.at);
                    },
                  ),
                GoldpinsIconButton(
                  key: _moreKey,
                  tooltip: l10n.moreActions,
                  size: GoldpinsControlSize.sm,
                  iconSize: GoldpinsMetrics.iconSm,
                  icon: GoldpinsIcons.moreVertical,
                  color: p.inkSecondary,
                  onPressed: () => _showMoreMenu(editable),
                ),
                GoldpinsIconButton(
                  tooltip: l10n.close,
                  size: GoldpinsControlSize.sm,
                  iconSize: GoldpinsMetrics.iconSm,
                  icon: GoldpinsIcons.close,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
            child: Row(
              children: [
                ChamferBox(
                  color: _shiny ? p.shinySoft : p.field,
                  cut: GoldpinsMetrics.cutSm,
                  width: 56,
                  height: 48,
                  child: SpriteImage(_previewSprite, fallback: _d['sprite_fallback'] as String?, maxScale: 1),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.ink),
                            ),
                          ),
                          if (displayTitle != speciesName && speciesName.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                speciesName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: p.inkSecondary),
                              ),
                            ),
                          ],
                          if (PokemonColors.genderIcon(gender) case final IconData icon) ...[
                            const SizedBox(width: 4),
                            Icon(icon, size: 13.5, color: PokemonColors.gender(gender)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SilverPill(label: l10n.level((_d['level'] as int?) ?? 1)),
                          if (!isEgg)
                            for (final t in (_d['types'] as List? ?? const []).cast<int>())
                              TypeTag(type: t, label: widget.choices.typeName(t)),
                          if (_shiny) SilverPill(label: l10n.shiny, icon: GoldpinsIcons.shiny, tone: PillTone.shiny),
                          TactilePress(
                            onTap: () => _setTab(3),
                            borderRadius: BorderRadius.zero,
                            pressScale: 0.97,
                            builder: (_, _, _, _) => SilverPill(
                              label: _isLegal ? l10n.legalityValid : l10n.legalityFlagged,
                              icon: _isLegal ? GoldpinsIcons.legal : GoldpinsIcons.warning,
                              tone: _isLegal ? PillTone.neutral : PillTone.danger,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          if (widget.isModal)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
              child: Row(
                children: [
                  if (nav != null) ...[
                    GoldpinsIconButton(
                      tooltip: l10n.back,
                      size: GoldpinsControlSize.sm,
                      iconSize: GoldpinsMetrics.iconSm,
                      icon: GoldpinsIcons.previous,
                      onPressed: nav.canBack() ? nav.onBack : null,
                    ),
                    GoldpinsIconButton(
                      tooltip: l10n.forward,
                      size: GoldpinsControlSize.sm,
                      iconSize: GoldpinsMetrics.iconSm,
                      icon: GoldpinsIcons.next,
                      onPressed: nav.canForward() ? nav.onForward : null,
                    ),
                  ],
                  const Spacer(),
                  GoldpinsIconButton(
                    tooltip: l10n.close,
                    size: GoldpinsControlSize.sm,
                    iconSize: GoldpinsMetrics.iconSm,
                    icon: GoldpinsIcons.close,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, widget.isModal ? 4 : 12, 16, 12),
            child: Row(
              children: [
                ChamferBox(
                  color: _shiny ? p.shinySoft : p.field,
                  cut: GoldpinsMetrics.cutMd,
                  // 2x the 68x56 sprite canvas on wide layouts, 1x on phones.
                  width: GoldpinsMetrics.isCompact(context) ? 84 : 144,
                  height: GoldpinsMetrics.isCompact(context) ? 70 : 120,
                  // Follows the shiny switch before it is applied.
                  child: SpriteImage(_previewSprite, fallback: _d['sprite_fallback'] as String?),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The name has the first line to itself.
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink, letterSpacing: 0.2),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              speciesName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
                            ),
                          ),
                          if (PokemonColors.genderIcon(gender) case final IconData icon) ...[
                            const SizedBox(width: 4),
                            Icon(icon, size: 14, color: PokemonColors.gender(gender)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SilverPill(label: l10n.level((_d['level'] as int?) ?? 1)),
                          if (!isEgg)
                            for (final t in (_d['types'] as List? ?? const []).cast<int>())
                              TypeTag(type: t, label: widget.choices.typeName(t)),
                          if (_shiny) SilverPill(label: l10n.shiny, icon: GoldpinsIcons.shiny, tone: PillTone.shiny),
                          TactilePress(
                            onTap: () => _setTab(3),
                            borderRadius: BorderRadius.zero,
                            pressScale: 0.97,
                            builder: (_, _, _, _) => SilverPill(
                              label: _isLegal ? l10n.legalityValid : l10n.legalityFlagged,
                              icon: _isLegal ? GoldpinsIcons.legal : GoldpinsIcons.warning,
                              tone: _isLegal ? PillTone.neutral : PillTone.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GoldpinsIconButton(
                            tooltip: l10n.copy,
                            size: GoldpinsControlSize.sm,
                            iconSize: GoldpinsMetrics.iconSm,
                            icon: GoldpinsIcons.copy,
                            color: p.inkSecondary,
                            onPressed: () {
                              if (widget.isModal) Navigator.of(context).pop();
                              c.copy(widget.at);
                            },
                          ),
                          if (editable && !(c.summary?.isSinglePkm ?? false))
                            GoldpinsIconButton(
                              tooltip: l10n.delete,
                              size: GoldpinsControlSize.sm,
                              iconSize: GoldpinsMetrics.iconSm,
                              icon: GoldpinsIcons.delete,
                              color: p.danger,
                              onPressed: () {
                                if (widget.isModal) Navigator.of(context).pop();
                                c.delete(widget.at);
                              },
                            ),
                          GoldpinsIconButton(
                            key: _moreKey,
                            tooltip: l10n.moreActions,
                            size: GoldpinsControlSize.sm,
                            iconSize: GoldpinsMetrics.iconSm,
                            icon: GoldpinsIcons.moreVertical,
                            color: p.inkSecondary,
                            onPressed: () => _showMoreMenu(editable),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, c) => GoldpinsSegmentedControl<int>(
              compact: true,
              scrollable: c.maxWidth < 400,
              selected: _tab,
              items: [
                (0, l10n.tabOverview, null),
                (1, l10n.tabStats, null),
                (2, l10n.moves, null),
                (3, l10n.editorTabInfo, null),
                (4, l10n.editorTabAdvanced, null),
              ],
              onChanged: _setTab,
            ),
          ),
        ),
        Expanded(
          child: GoldpinsPageSwitcher(
            child: _tab == 4
                ? SingleChildScrollView(
                    key: const ValueKey(4),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: _buildDetails(context, editable),
                  )
                : SingleChildScrollView(
              key: ValueKey(_tab),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: switch (_tab) {
                0 => _buildOverview(context, editable),
                1 => _buildStats(context, editable),
                2 => _buildMoves(context, editable),
                _ => _buildAdvanced(context, editable),
              },
            ),
          ),
        ),
        if (editable || widget.isModal) ...[
          const GoldpinsDivider(),
          Builder(
            builder: (context) {
              final safeBottom = widget.isModal ? 0.0 : MediaQuery.paddingOf(context).bottom;
              final padR = shortHeight ? 16.0 : 20.0;
              return Padding(
                padding: shortHeight
                    ? EdgeInsets.fromLTRB(16, 8, padR, 8 + safeBottom)
                    : EdgeInsets.fromLTRB(16, 12, padR, (widget.isModal ? 16 : 12) + safeBottom),
                child: Row(
              children: [
                if (hasChanges && editable)
                  GoldpinsButton(
                    label: l10n.reset,
                    variant: GoldpinsButtonVariant.ghost,
                    size: GoldpinsControlSize.md,
                    onPressed: () {
                      setState(_syncFromDetail);
                      _fields.reset();
                    },
                  ),
                const Spacer(),
                if (widget.isModal) ...[
                  GoldpinsButton(
                    label: l10n.cancel,
                    variant: GoldpinsButtonVariant.ghost,
                    size: GoldpinsControlSize.md,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                ],
                if (editable)
                  GoldpinsButton(
                    label: l10n.apply,
                    variant: GoldpinsButtonVariant.primary,
                    size: GoldpinsControlSize.md,
                    onPressed: hasChanges ? _apply : null,
                  ),
                ],
              ),
            );
            },
          ),
        ],
      ],
    );

    return Padding(
      padding: EdgeInsets.only(bottom: widget.isModal ? MediaQuery.viewInsetsOf(context).bottom : 0),
      child: LayoutBuilder(
        builder: (context, constraints) => buildBody(constraints.maxHeight < 560),
      ),
    );
  }

  Widget _buildOverview(BuildContext context, bool editable) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final ch = widget.choices;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final maxNick = (_d['max_nickname_length'] as int?) ?? 12;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _PickerRow(
                  label: l10n.species,
                  value: _name(ch.species, _species, l10n.none),
                  editable: editable,
                  onTap: () => _pickSpecies(ch),
                ),
              ),
              if (_genders.isNotEmpty && _d['is_egg'] != true) ...[
                const SizedBox(width: 8),
                _GenderDropdown(
                  genders: _genders,
                  selected: _gender,
                  onChanged: editable ? (g) => setState(() => _gender = g) : null,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: GoldpinsTextField(
                controller: _nickname,
                enabled: editable,
                label: l10n.nickname,
                hintText: _d['species_name'] as String?,
                inputFormatters: [LengthLimitingTextInputFormatter(maxNick)],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: editable ? 112 : 84,
              child: GoldpinsTextField(
                controller: _level,
                enabled: editable,
                label: l10n.levelLabel,
                keyboardType: TextInputType.number,
                inputFormatters: [...digits, LengthLimitingTextInputFormatter(3)],
                suffix: editable
                    ? _TinyFillButton(
                        label: l10n.maxButton,
                        onTap: () => setState(() => _level.text = '${(_d['max_level'] as int?) ?? 100}'),
                      )
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_hasNature) ...[
          _PickerRow(
            label: l10n.nature,
            value: _name(ch.natures, _nature, l10n.none),
            trailing: NatureShifts(nature: _nature),
            editable: editable,
            onTap: () => _pickWith(showNaturePicker(context, ch, current: _nature), (v) => _nature = v),
          ),
          const SizedBox(height: 8),
        ],
        if (_hasAbility) ...[
          _PickerRow(
            label: l10n.ability,
            value: _name(ch.abilities, _ability, l10n.none),
            editable: editable,
            onTap: () => _pickWith(showAbilityPicker(context, ch, _data, current: _ability), (v) => _ability = v),
          ),
          const SizedBox(height: 8),
        ],
        if (_hasHeldItem) ...[
          _PickerRow(
            label: l10n.heldItem,
            value: _name(ch.items, _item, l10n.none),
            leading: _item == 0
                ? null
                : SizedBox(
                    width: 20,
                    height: 20,
                    child: SpriteImage('bitem_$_item', fallback: 'bitem_unk', maxScale: 1),
                  ),
            editable: editable,
            onTap: () => _pickWith(
              showItemPicker(
                context,
                ch.items,
                title: l10n.heldItem,
                current: _item,
                noneLabel: l10n.none,
                pouches: ch.itemPouches,
              ),
              (v) => _item = v,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (_hasFriendship) ...[
          const SizedBox(height: 4),
          GoldpinsTextField(
            controller: _friendship,
            enabled: editable,
            label: '${l10n.friendship} (0–255)',
            keyboardType: TextInputType.number,
            inputFormatters: [...digits, LengthLimitingTextInputFormatter(3)],
          ),
          _FieldHelp(l10n.helpFriendship),
          const SizedBox(height: 12),
        ],
        DecoratedBox(
          decoration: BoxDecoration(color: p.field),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: MergeSemantics(
              child: Row(
                children: [
                  Icon(GoldpinsIcons.shiny, size: GoldpinsMetrics.iconSm, color: _shiny ? p.shiny : p.inkMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.shiny,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                    ),
                  ),
                  GoldpinsSwitch(
                    value: _shiny,
                    semanticLabel: l10n.shiny,
                    onChanged: editable ? (v) => setState(() => _shiny = v) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        _sections(const ['condition'], editable),
      ],
    );
  }

  Widget _buildMoves(BuildContext context, bool editable) {
    final l10n = AppLocalizations.of(context);
    final ch = widget.choices;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SilverCard(
          elevation: 0,
          brackets: false,
          child: Column(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const GoldpinsDivider(),
                MoveTile(
                  ch: ch,
                  move: _moves[i],
                  lead: '${i + 1}',
                  onTap: editable
                      ? () => _pickWith(
                          showMovePicker(context, ch, _data, current: _moves[i], noneLabel: l10n.none),
                          (v) => _moves[i] = v,
                        )
                      : null,
                ),
              ],
            ],
          ),
        ),
        _sections(const ['moves_detail', 'relearn_moves', 'tech_records', 'move_shop', 'plus_moves'], editable),
      ],
    );
  }

  Widget _buildStats(BuildContext context, bool editable) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final labels = [l10n.statHp, l10n.statAtk, l10n.statDef, l10n.statSpA, l10n.statSpD, l10n.statSpe];
    final preview = (_d['stats'] as List? ?? const [0, 0, 0, 0, 0, 0]).cast<int>();
    final total = preview.fold<int>(0, (a, b) => a + b);
    final evUsed = [for (var i = 0; i < 6; i++) _parse(_evs[i], 0)].fold<int>(0, (a, b) => a + b);
    final evOver = _evTotalMax > 0 && evUsed > _evTotalMax;
    final evDigits = _maxEv > 999 ? 5 : 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _SectionLabel(l10n.statsPreview),
            const Spacer(),
            Text(
              '${l10n.statTotal} $total',
              style: tabular(TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.inkSecondary)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SilverCard(
          elevation: 0,
          brackets: false,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            children: [
              for (var i = 0; i < 6; i++) ...[
                if (i > 0) const SizedBox(height: 7),
                Row(
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(
                        labels[i],
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.inkSecondary),
                      ),
                    ),
                    Expanded(
                      child: SegmentGauge(
                        fraction: (preview[i] / 400).clamp(0.03, 1.0),
                        color: PokemonColors.stats[i],
                        height: 8,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '${preview[i]}',
                        textAlign: TextAlign.right,
                        style: tabular(TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.ink)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: _SectionLabel('${l10n.ivs} (0–$_maxIv)')),
            if (editable) ...[
              const SizedBox(width: 8),
              GoldpinsButton(
                label: l10n.maxIvs,
                variant: GoldpinsButtonVariant.ghost,
                size: GoldpinsControlSize.sm,
                onPressed: () {
                  for (final ctrl in _ivs) {
                    ctrl.text = '$_maxIv';
                  }
                },
              ),
            ],
          ],
        ),
        _FieldHelp(l10n.helpIvs),
        const SizedBox(height: 6),
        _StatGrid(labels: labels, controllers: _ivs, editable: editable, digits: digits, maxLen: 2),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(child: _SectionLabel('${l10n.evs} (0–$_maxEv)')),
            if (_evTotalMax > 0) ...[
              const SizedBox(width: 8),
              Text(
                l10n.evTotal(evUsed, _evTotalMax),
                style: tabular(
                  TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: evOver ? p.danger : p.inkSecondary),
                ),
              ),
            ],
          ],
        ),
        if (_evTotalMax > 0) ...[
          const SizedBox(height: 6),
          _AnimatedStatBar(
            fraction: (evUsed / _evTotalMax).clamp(0.0, 1.0),
            color: evOver
                ? p.danger
                : (p.isDark ? p.success.withValues(alpha: 0.72) : Color.lerp(p.success, p.surface, 0.35)!),
            trackColor: p.surfaceMuted,
            height: 4,
          ),
        ],
        _FieldHelp(l10n.helpEvs),
        const SizedBox(height: 8),
        _StatGrid(labels: labels, controllers: _evs, editable: editable, digits: digits, maxLen: evDigits),
        _sections(const ['training'], editable),
      ],
    );
  }

  /// Advanced: legality first, then who owns it (original trainer, current handler), ball and met level,
  /// then one table of the read-only facts.
  Widget _buildAdvanced(BuildContext context, bool editable) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final ch = widget.choices;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final maxOt = (_d['max_ot_length'] as int?) ?? 12;
    final exp = _d['exp'];
    final pid = _d['pid'] as String?;
    final ec = _d['ec'] as String?;
    final leg = _legality;
    final legItems = [for (final it in (leg?['items'] as List? ?? const [])) (it as Map).cast<String, Object?>()];
    final encounterName = leg?['encounter'] as String?;
    final report = leg == null ? null : (_showVerboseLegality ? leg['verbose_report'] : leg['report']) as String?;
    final rows = <Widget>[
      _InfoRow(label: l10n.trainerId, value: '${_d['tid'] ?? 0}', isNumeric: true),
      if (_hasSid) _InfoRow(label: l10n.secretId, value: '${_d['sid'] ?? 0}', isNumeric: true),
      if (_d['origin_game_name'] case final String game when game.isNotEmpty)
        _InfoRow(
          label: l10n.originGame,
          value: switch (_d['origin_generation']) {
            final int g when g > 0 => '$game · ${l10n.generationBadge(g)}',
            _ => game,
          },
        ),
      if (_hasMet && _d['met_location_name'] is String)
        _InfoRow(label: l10n.metLocation, value: _d['met_location_name'] as String),
      if (exp != null) _InfoRow(label: l10n.experience, value: '$exp', isNumeric: true),
      if (_hasPid && pid != null) _InfoRow(label: 'PID', value: '0x$pid', isNumeric: true),
      if (ec != null) _InfoRow(label: 'EC', value: '0x$ec', isNumeric: true),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (leg != null) ...[
          _SectionLabel(l10n.legalityTitle),
          const SizedBox(height: 8),
          SilverCard(
            elevation: 0,
            brackets: false,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      _isLegal ? GoldpinsIcons.legal : GoldpinsIcons.warning,
                      size: 18,
                      color: _isLegal ? p.success : p.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _isLegal ? l10n.legalityValid : l10n.legalityFlagged,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _isLegal ? p.success : p.danger,
                        ),
                      ),
                    ),
                    GoldpinsButton(
                      label: _showVerboseLegality ? l10n.legalityHideVerbose : l10n.legalityShowVerbose,
                      variant: GoldpinsButtonVariant.ghost,
                      size: GoldpinsControlSize.sm,
                      onPressed: () => setState(() => _showVerboseLegality = !_showVerboseLegality),
                    ),
                  ],
                ),
                if (encounterName != null && encounterName.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(encounterName, style: TextStyle(fontSize: 12, color: p.inkSecondary)),
                ],
                if (legItems.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final it in legItems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${it['message'] ?? ''}',
                        style: TextStyle(fontSize: 12, color: it['valid'] == false ? p.danger : p.inkSecondary),
                      ),
                    ),
                ],
                if (_showVerboseLegality && report != null && report.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(report, style: monoTabular(TextStyle(fontSize: 11, color: p.inkSecondary))),
                ],
                if (!_isLegal && editable) ...[
                  _FieldHelp(l10n.helpLegalityFix),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      GoldpinsButton(
                        label: l10n.legalityFixQuick,
                        icon: GoldpinsIcons.fix,
                        variant: GoldpinsButtonVariant.secondary,
                        size: GoldpinsControlSize.sm,
                        onPressed: () => _fixLegality(regenerate: false),
                      ),
                      GoldpinsButton(
                        label: l10n.legalityFixRegen,
                        icon: GoldpinsIcons.batch,
                        variant: GoldpinsButtonVariant.secondary,
                        size: GoldpinsControlSize.sm,
                        onPressed: () => _fixLegality(regenerate: true),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        GoldpinsTextField(
          controller: _otName,
          enabled: editable,
          label: l10n.originalTrainer,
          inputFormatters: [LengthLimitingTextInputFormatter(maxOt)],
        ),
        _FieldHelp(l10n.helpOt),
        const SizedBox(height: 12),
        if (_d['has_handler'] == true) ...[
          GoldpinsTextField(
            controller: _htName,
            enabled: editable,
            label: l10n.currentHandler,
            hintText: l10n.currentHandlerNone,
            inputFormatters: [LengthLimitingTextInputFormatter(maxOt)],
          ),
          _FieldHelp(l10n.helpCurrentHandler),
          const SizedBox(height: 12),
        ],
        if (_hasBall) ...[
          _PickerRow(
            label: l10n.ball,
            value: _name(ch.balls, _ball, l10n.none),
            leading: SizedBox(width: 20, height: 20, child: SpriteImage('_ball$_ball', maxScale: 1)),
            editable: editable,
            onTap: () => _pickWith(showBallPicker(context, ch, current: _ball), (v) => _ball = v),
          ),
          _FieldHelp(l10n.helpBall),
          const SizedBox(height: 12),
        ],
        if (_hasMet) ...[
          GoldpinsTextField(
            controller: _metLevel,
            enabled: editable,
            label: l10n.metLevel,
            keyboardType: TextInputType.number,
            inputFormatters: [...digits, LengthLimitingTextInputFormatter(3)],
          ),
          _FieldHelp(l10n.helpMetLevel),
          const SizedBox(height: 12),
        ],
        // Less used groups fold, most used first.
        const SizedBox(height: 6),
        _sections(const ['origin', 'ribbons'], editable, folding: true),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FoldCard(
            key: const ValueKey('fold-identity'),
            title: l10n.editorIdentity,
            count: rows.length,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...rows,
                if (_hasPid && pid != null)
                  Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: _FieldHelp(l10n.helpPid)),
              ],
            ),
          ),
        ),
        _sections(const ['memories', 'contest', 'super_training'], editable, folding: true),
      ],
    );
  }
}

/// One line under a field saying what changing it does (F-32).
class _FieldHelp extends StatelessWidget {
  const _FieldHelp(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Text(text, style: TextStyle(fontSize: 11.5, height: 1.35, color: p.inkMuted)),
    );
  }
}

class _AnimatedStatBar extends StatelessWidget {
  const _AnimatedStatBar({required this.fraction, required this.color, required this.trackColor, required this.height});

  final double fraction;
  final Color color;
  final Color trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ClipRect(
      child: Container(
        height: height,
        color: trackColor,
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          widthFactor: fraction,
          heightFactor: 1.0,
          child: DecoratedBox(decoration: BoxDecoration(color: color)),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Text(
      text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: labelStyle(p.inkSecondary, size: 10.5),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.label,
    required this.value,
    required this.editable,
    required this.onTap,
    this.leading,
    this.trailing,
  });
  final String label;
  final String value;

  /// Art before the value (an item or ball sprite) and a note after it (a nature's stat changes).
  final Widget? leading;
  final Widget? trailing;
  final bool editable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TactilePress(
      onTap: editable ? onTap : null,
      borderRadius: BorderRadius.zero,
      pressScale: 0.995,
      builder: (context, hovered, _, _) => AnimatedContainer(
        duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: hovered && editable ? p.fieldHover : p.field),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label.toUpperCase(), style: labelStyle(p.inkMuted, size: 10, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (leading != null) ...[leading!, const SizedBox(width: 8)],
                      Flexible(
                        child: Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: p.ink, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!, const SizedBox(width: 8)],
            if (editable) Icon(GoldpinsIcons.picker, size: GoldpinsMetrics.iconSm, color: p.inkMuted),
          ],
        ),
      ),
    );
  }
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({
    required this.labels,
    required this.controllers,
    required this.editable,
    required this.digits,
    required this.maxLen,
  });

  final List<String> labels;
  final List<TextEditingController> controllers;
  final bool editable;
  final List<TextInputFormatter> digits;
  final int maxLen;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row < 2; row++) ...[
          if (row > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var col = 0; col < 3; col++) ...[
                if (col > 0) const SizedBox(width: 8),
                Expanded(
                  child: GoldpinsTextField(
                    controller: controllers[row * 3 + col],
                    enabled: editable,
                    label: labels[row * 3 + col],
                    // Stat colour key, matching the gauges above.
                    labelMark: PokemonColors.stats[row * 3 + col],
                    keyboardType: TextInputType.number,
                    inputFormatters: [...digits, LengthLimitingTextInputFormatter(maxLen)],
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.isNumeric = false});
  final String label;
  final String value;
  final bool isNumeric;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 12.5, color: p.inkSecondary)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: isNumeric
                  ? tabular(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink))
                  : TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: p.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Searchable list of `[id, text]` choices. Returns the chosen id, or null when dismissed.
Future<int?> showChoicePicker(
  BuildContext context, {
  required String title,
  required List<(int, String)> options,
  required int current,
  String? noneLabel,
}) {
  final l10n = AppLocalizations.of(context);
  return showGoldpinsDialog<int>(
    context: context,
    title: title,
    maxWidth: 420,
    content: _ChoicePicker(options: options, current: current, noneLabel: noneLabel),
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

class _ChoicePicker extends StatefulWidget {
  const _ChoicePicker({required this.options, required this.current, this.noneLabel});
  final List<(int, String)> options;
  final int current;
  final String? noneLabel;

  @override
  State<_ChoicePicker> createState() => _ChoicePickerState();
}

class _ChoicePickerState extends State<_ChoicePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final q = _query.trim().toLowerCase();
    final aliases = Choices.aliasesOf(widget.options);
    final list = [
      if (widget.noneLabel != null && q.isEmpty) (0, widget.noneLabel!),
      for (final o in widget.options)
        if (o.$1 != 0 &&
            (q.isEmpty ||
                o.$2.toLowerCase().contains(q) ||
                (aliases[o.$1]?.toLowerCase().contains(q) ?? false) ||
                '${o.$1}' == q))
          o,
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380, maxHeight: 380),
      child: Column(
        children: [
          GoldpinsTextField(
            autofocus: true,
            showClear: true,
            prefixIcon: GoldpinsIcons.search,
            hintText: l10n.search,
            onChanged: (v) => setState(() => _query = v),
            onSubmitted: (_) {
              if (list.isNotEmpty) Navigator.of(context).pop(list.first.$1);
            },
          ),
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
                      final selected = list[i].$1 == widget.current;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Semantics(
                          selected: selected,
                          child: TactilePress(
                            onTap: () => Navigator.of(context).pop(list[i].$1),
                            borderRadius: BorderRadius.zero,
                            pressScale: 1,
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
                                  Expanded(
                                    child: Text(
                                      list[i].$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                        color: p.ink,
                                      ),
                                    ),
                                  ),
                                  if (selected) Icon(GoldpinsIcons.check, size: GoldpinsMetrics.iconSm, color: p.ink),
                                ],
                              ),
                            ),
                          ),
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

/// Tiny quick-fill button that sits inside a text field.
class _TinyFillButton extends StatelessWidget {
  const _TinyFillButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TactilePress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      semanticLabel: label,
      builder: (context, hovered, _, _) => AnimatedContainer(
        duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: hovered ? p.fieldHover : p.field),
        child: Text(label.toUpperCase(), style: labelStyle(p.inkSecondary, size: 10, weight: FontWeight.w800)),
      ),
    );
  }
}

/// Small gender dropdown: the coloured symbol; a menu of ♂/♀ when the species has both, else read-only.
class _GenderDropdown extends StatelessWidget {
  const _GenderDropdown({required this.genders, required this.selected, required this.onChanged});

  final List<int> genders;
  final int selected;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final choosable = genders.length > 1 && onChanged != null;
    String name(int g) => switch (g) {
      0 => l10n.creatureMale,
      1 => l10n.creatureFemale,
      _ => l10n.genderless,
    };
    Future<void> open(BuildContext context) async {
      final box = context.findRenderObject() as RenderBox?;
      final anchor = box == null ? Offset.zero : box.localToGlobal(Offset(0, box.size.height + 4));
      final g = await showGoldpinsMenu<int>(
        context: context,
        anchor: anchor,
        width: 72,
        items: [
          for (final g in genders)
            GoldpinsMenuItem(
              value: g,
              label: '',
              semanticLabel: name(g),
              icon: PokemonColors.genderIcon(g),
              color: PokemonColors.gender(g),
              selected: g == selected,
            ),
        ],
      );
      if (g != null) onChanged!(g);
    }

    return GoldpinsTooltip(
      message: name(selected),
      child: TactilePress(
        onTap: choosable ? () => open(context) : null,
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticButton: choosable,
        semanticLabel: '${l10n.gender}: ${name(selected)}',
        // Only the hover tint animates; the width follows [choosable] at once.
        builder: (context, hovered, _, _) {
          final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          return SizedBox(
            width: choosable ? 60 : 44,
            child: AnimatedContainer(
              duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: hovered && choosable ? p.fieldHover : p.field),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (PokemonColors.genderIcon(selected) case final IconData icon)
                    Icon(icon, size: GoldpinsMetrics.iconMd, color: PokemonColors.gender(selected))
                  else
                    Text(
                      '—',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.inkMuted),
                    ),
                  if (choosable) ...[
                    const SizedBox(width: 4),
                    Icon(GoldpinsIcons.caretDown, size: GoldpinsMetrics.iconXs, color: p.inkMuted),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
