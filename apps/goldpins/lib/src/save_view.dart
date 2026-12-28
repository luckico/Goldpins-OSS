// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'industrial.dart';
import 'database_view.dart';
import 'editor.dart';
import 'gifts_view.dart';
import 'game_theme.dart';
import 'native_shell.dart';
import 'pickers.dart';
import 'pokemon_colors.dart';
import 'pokemon_library_view.dart';
import 'session.dart';
import 'store/layout_prefs.dart';
import 'theme.dart';
import 'trainer_view.dart';
import 'widgets.dart';
import 'icons.dart';

/// Adaptive workspace for an open save (product design §6):
/// - Wide (>= 880 px): Left rail (Party + Box navigator), Center (Box header + Grid), Right (4-tab Inspector).
/// - Compact (< 880 px): Party strip (when present) + Box header + Grid + Modal editor sheet.
/// Box grid column count; the same rule as the grid delegate, so keyboard navigation matches what is drawn.
/// More width yields more columns while slots stay close to one size.
int boxGridColumns(double width, {double spacing = 8, double maxExtent = GoldpinsMetrics.slotTarget + 12}) {
  if (width <= 0) return 1;
  return ((width + spacing) / (maxExtent + spacing)).ceil().clamp(2, 16);
}

class SaveView extends StatefulWidget {
  const SaveView({
    super.key,
    required this.controller,
    required this.summary,
    required this.box,
    this.workspaceTab,
    this.onWorkspaceTabChanged,
    this.trainerSection,
    this.onTrainerSectionChanged,
    this.canNavBack = false,
    this.canNavForward = false,
    this.onNavBack,
    this.onNavForward,
    this.editorTab,
    this.onEditorTabChanged,
    this.onOpenModalEditor,
  });

  final SessionController controller;
  final SaveSummary summary;
  final BoxPage box;
  final int? workspaceTab;
  final ValueChanged<int>? onWorkspaceTabChanged;
  final int? trainerSection;
  final ValueChanged<int>? onTrainerSectionChanged;
  final bool canNavBack;
  final bool canNavForward;
  final VoidCallback? onNavBack;
  final VoidCallback? onNavForward;
  final int? editorTab;
  final ValueChanged<int>? onEditorTabChanged;
  final ValueChanged<Loc>? onOpenModalEditor;

  @override
  State<SaveView> createState() => _SaveViewState();
}

class _SaveViewState extends State<SaveView> {
  int _localWorkspaceTab = 0; // 0: Boxes, 1: Trainer, 2: Encounters, 3: Batch, 4: Showdown, 5: Gifts, 6: Library
  int get _workspaceTab => widget.workspaceTab ?? _localWorkspaceTab;
  void _setWorkspaceTab(int v) {
    if (widget.onWorkspaceTabChanged != null) {
      widget.onWorkspaceTabChanged!(v);
    } else {
      setState(() => _localWorkspaceTab = v);
    }
  }
  final _library = PokemonLibraryList();
  Loc? _selected;
  String _filter = '';
  bool _filterIllegalOnly = false;
  bool _filterShinyOnly = false;
  int? _filterType;
  List<(int, String)> _types = const [];

  /// Multi-select (F-12): on while [_selecting]; desktop modifier-clicks also add to it.
  bool _selecting = false;
  final Set<Loc> _picked = {};
  Map<String, Object?>? _inspectorDetail;
  Choices? _inspectorChoices;
  int _loadedRevision = -1;
  // A different file is a new source; undo, redo and edits keep it.
  late SaveSource? _seenSource = _c.source;
  Loc? _loadedLoc;
  bool _loadingInspector = false;
  bool _inspectorError = false;

  // Wide layout pane widths, adjustable by dragging their inner edges and remembered across launches.
  static const _leftDefault = 208.0, _leftMin = 176.0, _leftMax = 320.0;
  static const _rightDefault = 400.0, _rightMin = 360.0, _rightMax = 520.0;
  static const _centerMin = 380.0;
  double _leftWidth = LayoutPrefs.cached('save.left') ?? _leftDefault;
  double _rightWidth = LayoutPrefs.cached('save.right') ?? _rightDefault;

  Future<void> _loadPaneWidths() async {
    final v = await LayoutPrefs().load();
    if (!mounted) return;
    setState(() {
      _leftWidth = (v['save.left'] ?? _leftWidth).clamp(_leftMin, _leftMax);
      _rightWidth = (v['save.right'] ?? _rightWidth).clamp(_rightMin, _rightMax);
    });
  }

  void _savePaneWidths() => LayoutPrefs().save({'save.left': _leftWidth, 'save.right': _rightWidth});

  SessionController get _c => widget.controller;
  SaveSummary get _s => widget.summary;
  BoxPage get _box => widget.box;

  @override
  void initState() {
    super.initState();
    _pickInitialSelection();
    _loadTypes();
    _loadPaneWidths();
  }

  Future<void> _loadTypes() async {
    if (!_c.isOpen) return;
    try {
      final ch = await _c.choices();
      if (mounted) setState(() => _types = ch.types);
    } on Exception {
      // Type filter stays hidden.
    }
  }

  void _endSelection() => setState(() {
    _selecting = false;
    _picked.clear();
  });

  bool get _modifierHeld {
    final k = HardwareKeyboard.instance;
    return k.isMetaPressed || k.isControlPressed || k.isShiftPressed;
  }

  void _togglePick(Slot slot) {
    if (slot.isEmpty || slot.locked) return;
    setState(() {
      _selecting = true;
      if (!_picked.remove(slot.loc)) _picked.add(slot.loc);
    });
  }

  void _pickAllInBox() => setState(() {
    for (final s in _box.slots) {
      if (!s.isEmpty && !s.locked && _matchesFilter(s)) _picked.add(s.loc);
    }
  });

  List<Loc> get _pickedList => _picked.toList();

  Future<void> _moveSelection() async {
    final l10n = AppLocalizations.of(context);
    final target = await showChoicePicker(
      context,
      title: l10n.moveToBox,
      options: [for (var i = 0; i < _s.boxCount; i++) (i + 1, _boxLabel(l10n, i))],
      current: _box.index + 1,
    );
    if (target == null || target == 0 || !mounted) return;
    final res = await _c.moveMany(_pickedList, target - 1);
    if (res != null && mounted) _endSelection();
  }

  Future<void> _deleteSelection() async {
    final res = await _c.deleteMany(_pickedList);
    if (res != null && mounted) _endSelection();
  }

  Future<void> _batchSelection() async {
    await showSelectionBatchDialog(context, _c, _pickedList);
  }

  @override
  void didUpdateWidget(covariant SaveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final otherSave = oldWidget.summary.gameId != widget.summary.gameId || !identical(_c.source, _seenSource);
    _seenSource = _c.source;
    if (otherSave) {
      _picked.clear();
      _selecting = false;
      _loadTypes();
    }
    // An edit also refreshes the summary; keep the selection unless the save changed or the slot is gone.
    final keep = !otherSave && _selected != null && !(_findSlot(_selected!)?.isEmpty ?? true);
    if ((oldWidget.summary != widget.summary && !keep) || _selected == null) {
      _pickInitialSelection();
    } else if (_c.viewRevision != _loadedRevision || _selected != _loadedLoc) {
      _refreshInspector();
    }
  }

  void _pickInitialSelection() {
    Loc? target;
    if (_s.hasParty) {
      target = _c.party.where((s) => !s.isEmpty).firstOrNull?.loc;
    }
    target ??= _box.slots.where((s) => !s.isEmpty).firstOrNull?.loc;
    _selected = target;
    _refreshInspector();
  }

  Future<void> _refreshInspector() async {
    final loc = _selected;
    final rev = _c.viewRevision;
    final slotChanged = _loadedLoc != loc;
    _loadedLoc = loc;
    _loadedRevision = rev;
    if (loc == null || !_c.isOpen) {
      if (mounted) {
        setState(() {
          _inspectorDetail = null;
          _inspectorError = false;
        });
      }
      return;
    }
    final slot = _findSlot(loc);
    if (slot == null || slot.isEmpty) {
      if (mounted) {
        setState(() {
          _inspectorDetail = null;
          _inspectorError = false;
        });
      }
      return;
    }
    setState(() {
      if (slotChanged) _inspectorDetail = null;
      _inspectorError = false;
      _loadingInspector = true;
    });
    try {
      final detail = await _c.detail(loc);
      final choices = await _c.choices(at: loc);
      if (!mounted || _selected != loc || _c.viewRevision != rev) return;
      setState(() {
        _inspectorDetail = detail['empty'] == true ? null : detail;
        _inspectorChoices = choices;
        _loadingInspector = false;
        _inspectorError = false;
      });
    } on Exception {
      if (mounted && _selected == loc) {
        setState(() {
          _inspectorDetail = null;
          _loadingInspector = false;
          _inspectorError = true;
        });
      }
    }
  }

  Slot? _findSlot(Loc loc) {
    if (loc.isParty) {
      return loc.slot >= 0 && loc.slot < _c.party.length ? _c.party[loc.slot] : null;
    }
    if (loc.box == _box.index && loc.slot >= 0 && loc.slot < _box.slots.length) {
      return _box.slots[loc.slot];
    }
    return null;
  }

  void _selectSlot(Slot slot, {required bool isWide}) {
    if (_c.busy) return;
    if (_selecting || (_modifierHeld && _c.editable)) {
      _togglePick(slot);
      return;
    }
    if (slot.isEmpty) {
      setState(() {
        _selected = slot.loc;
        _inspectorDetail = null;
      });
      return;
    }
    setState(() => _selected = slot.loc);
    if (isWide) {
      _refreshInspector();
    } else if (widget.onOpenModalEditor != null) {
      widget.onOpenModalEditor!(slot.loc);
    } else {
      showEditor(context, _c, slot.loc);
    }
  }

  void _longPressEmptySlot(Slot slot) {
    if (_c.busy || _selecting || !slot.isEmpty || !_c.editable || slot.locked) return;
    setState(() {
      _selected = slot.loc;
      _inspectorDetail = null;
    });
    _showEmptySlotActions(slot.loc);
  }

  String _boxLabel(AppLocalizations l10n, int index) {
    final raw = index < _c.boxNames.length ? _c.boxNames[index] : null;
    return (raw == null || raw.isEmpty) ? l10n.boxTitle(index + 1) : raw;
  }

  String _typeName(int id) => _types.firstWhere((t) => t.$1 == id, orElse: () => (id, '#$id')).$2;

  /// Column count of the box grid as last laid out; arrow-key navigation follows it.
  int _cols = 6;

  int _gridColumns() => _cols;

  bool _matchesFilter(Slot slot) {
    if (slot.isEmpty) return false;
    if (_filterIllegalOnly && slot.isLegal) return false;
    if (_filterShinyOnly && !slot.isShiny) return false;
    if (_filterType != null && !slot.types.contains(_filterType)) return false;
    final q = _filter.trim().toLowerCase();
    if (q.isEmpty) return true;
    return slot.speciesName.toLowerCase().contains(q) || (slot.nickname?.toLowerCase().contains(q) ?? false);
  }

  bool get _hasActiveFilter =>
      _filter.trim().isNotEmpty || _filterIllegalOnly || _filterShinyOnly || _filterType != null;

  bool get _isEditingText => FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  KeyEventResult _handleGridKeyEvent(KeyEvent event, {required bool isWide}) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_workspaceTab != 0 || !_s.hasBox || _box.slots.isEmpty || _isEditingText || _c.busy) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final cols = _gridColumns();
    if (key == LogicalKeyboardKey.escape && _selecting) {
      _endSelection();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _moveBoxSelection(-1, isWide: isWide);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _moveBoxSelection(1, isWide: isWide);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveBoxSelection(-cols, isWide: isWide);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveBoxSelection(cols, isWide: isWide);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp || key == LogicalKeyboardKey.bracketLeft) {
      _stepBox(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.bracketRight) {
      _stepBox(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      final loc = _selected;
      if (!isWide && loc != null) {
        final slot = _findSlot(loc);
        if (slot != null) _selectSlot(slot, isWide: false);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      final loc = _selected;
      if (loc != null && _c.editable) {
        final slot = _findSlot(loc);
        if (slot != null && !slot.isEmpty && !slot.locked) {
          _c.delete(loc);
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  void _moveBoxSelection(int delta, {required bool isWide}) {
    final len = _box.slots.length;
    if (len == 0) return;
    final cur = (_selected != null && !_selected!.isParty && _selected!.box == _box.index) ? _selected!.slot : -1;
    final nextIdx = cur < 0 ? 0 : (cur + delta).clamp(0, len - 1);
    if (nextIdx == cur && cur >= 0) return;
    final slot = _box.slots[nextIdx];
    setState(() => _selected = slot.loc);
    if (isWide) _refreshInspector();
  }

  void _stepBox(int delta) {
    if (_s.boxCount <= 1 || _c.busy) return;
    final next = (_box.index + delta) % _s.boxCount;
    _c.showBox(next < 0 ? next + _s.boxCount : next);
  }

  Future<void> _importPkmFileTo(Loc loc) async {
    const anyFile = XTypeGroup(label: 'Pokémon', uniformTypeIdentifiers: ['public.data'], mimeTypes: ['*/*']);
    final files = await openFiles(acceptedTypeGroups: const [anyFile]);
    if (files.isEmpty || !mounted) return;
    if (files.length == 1 && !files.first.name.toLowerCase().endsWith('.zip')) {
      final bytes = await files.first.readAsBytes();
      await _c.importPkmFile(loc, bytes);
      return;
    }
    final items = <(String, Uint8List)>[];
    for (final f in files) {
      items.add((f.name, await f.readAsBytes()));
    }
    final res = await _c.importPkmBatch(
      items,
      box: loc.isParty ? _box.index : loc.box,
      startSlot: loc.isParty ? 0 : loc.slot,
    );
    if (res != null && mounted) {
      final l10n = AppLocalizations.of(context);
      showGoldpinsToast(context, l10n.batchImportResult((res['imported'] as int?) ?? 0, (res['skipped'] as int?) ?? 0));
    }
  }

  Future<void> _showBatchImportMenu(BuildContext anchor) async {
    final l10n = AppLocalizations.of(context);
    final canPickFolder = Platform.isMacOS || Platform.isWindows || Platform.isLinux;
    final box = anchor.findRenderObject() as RenderBox?;
    final pos = box == null ? Offset.zero : box.localToGlobal(Offset(0, box.size.height + 4));
    final choice = await showGoldpinsMenu<String>(
      context: context,
      anchor: pos,
      width: 220,
      items: [
        GoldpinsMenuItem(value: 'files', label: l10n.importPkmFile, icon: GoldpinsIcons.file),
        if (canPickFolder) GoldpinsMenuItem(value: 'folder', label: l10n.importFromFolder, icon: GoldpinsIcons.openFolder),
      ],
    );
    if (!mounted || choice == null) return;
    Map<String, Object?>? res;
    if (choice == 'files') {
      const anyFile = XTypeGroup(label: 'Pokémon', uniformTypeIdentifiers: ['public.data'], mimeTypes: ['*/*']);
      final files = await openFiles(acceptedTypeGroups: const [anyFile]);
      if (files.isEmpty || !mounted) return;
      final items = <(String, Uint8List)>[];
      for (final f in files) {
        items.add((f.name, await f.readAsBytes()));
      }
      res = await _c.importPkmBatch(items, box: _box.index);
    } else if (choice == 'folder') {
      final dir = await getDirectoryPath();
      if (dir == null || !mounted) return;
      res = await _c.importPkmFromFolder(dir, box: _box.index);
    }
    if (res != null && mounted) {
      showGoldpinsToast(context, l10n.batchImportResult((res['imported'] as int?) ?? 0, (res['skipped'] as int?) ?? 0));
    }
  }

  Future<void> _createPokemonIn(Loc loc, {required bool isWide}) async {
    if (_c.busy || !_c.editable) return;
    Choices ch;
    try {
      ch = await _c.choices();
    } on Exception {
      return;
    }
    if (!mounted) return;
    final species = await showSpeciesPicker(context, ch, current: 0);
    if (species == null || species <= 0 || !mounted) return;
    final res = await _c.createPokemon(loc, species);
    if (res == null || !mounted) return;
    setState(() => _selected = loc);
    if (isWide) {
      await _refreshInspector();
    } else if (widget.onOpenModalEditor != null) {
      widget.onOpenModalEditor!(loc);
    } else {
      await showEditor(context, _c, loc);
    }
  }

  Future<void> _showEmptySlotActions(Loc loc) async {
    if (_s.isPkmBundle) return;
    final l10n = AppLocalizations.of(context);
    final action = await showGoldpinsDialog<String>(
      context: context,
      title: l10n.emptySlot,
      maxWidth: 340,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GoldpinsButton(
            icon: GoldpinsIcons.add,
            label: l10n.createPokemon,
            variant: GoldpinsButtonVariant.primary,
            size: GoldpinsControlSize.md,
            onPressed: () => Navigator.of(context).pop('create'),
          ),
          if (_c.clipboard != null) ...[
            const SizedBox(height: 8),
            GoldpinsButton(
              icon: GoldpinsIcons.paste,
              label: l10n.paste,
              variant: GoldpinsButtonVariant.secondary,
              size: GoldpinsControlSize.md,
              onPressed: () => Navigator.of(context).pop('paste'),
            ),
          ],
          const SizedBox(height: 8),
          GoldpinsButton(
            icon: GoldpinsIcons.file,
            label: l10n.importPkmFile,
            variant: GoldpinsButtonVariant.secondary,
            size: GoldpinsControlSize.md,
            onPressed: () => Navigator.of(context).pop('import'),
          ),
          const SizedBox(height: 8),
          GoldpinsButton(
            icon: GoldpinsIcons.search,
            label: l10n.pickFromEncounters,
            variant: GoldpinsButtonVariant.ghost,
            size: GoldpinsControlSize.md,
            onPressed: () => Navigator.of(context).pop('encounters'),
          ),
        ],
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
    if (!mounted || action == null) return;
    switch (action) {
      case 'create':
        await _createPokemonIn(loc, isWide: false);
      case 'paste':
        await _c.paste(loc);
      case 'import':
        await _importPkmFileTo(loc);
      case 'encounters':
        _setWorkspaceTab(2);
    }
  }

  Widget _buildSinglePkmWorkspace(BuildContext context, NativeShellState shell) {
    final p = GoldpinsPalette.of(context);
    final pad = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        shell.hasVerticalBar ? 8 : 12,
        shell.hasVerticalBar ? 16 : 8,
        shell.hasVerticalBar ? 8 : 12,
        math.max(12, pad.bottom),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(GoldpinsMetrics.radiusMd),
              border: Border.all(color: p.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: _buildInspector(context),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shell = NativeShellScope.of(context);
    final media = MediaQuery.sizeOf(context);
    if (_s.isSinglePkm) {
      return _buildSinglePkmWorkspace(context, shell);
    }
    final isBundle = _s.isPkmBundle;
    final hasGifts = !isBundle && _s.hasMysteryGifts;
    final tab = isBundle
        ? ((_workspaceTab == 0 || _workspaceTab == 3) ? _workspaceTab : 0)
        : ((!hasGifts && _workspaceTab == 5) ? 0 : _workspaceTab);
    final narrowTabs = media.width < 640;
    // On short landscape with native bar active (e.g. Duo cover landscape), the native vertical bar
    // already provides the section menu so hiding the extra horizontal strip preserves vertical space.
    final hideTabStrip = shell.hasVerticalBar && media.height < 520;

    return Padding(
      padding: EdgeInsets.only(
        left: shell.hasVerticalBar ? 8 : 0,
        right: shell.hasVerticalBar ? 8 : 0,
        top: shell.hasVerticalBar ? 16 : 0,
        bottom: shell.hasVerticalBar ? 12 : 0,
      ),
      child: Column(
      children: [
        if (!hideTabStrip)
          Padding(
            padding: EdgeInsets.fromLTRB(
              shell.active && !shell.hasVerticalBar ? 20 : 12,
              2,
              shell.active && !shell.hasVerticalBar ? 20 : 12,
              0,
            ),
            child: Row(
              children: [
                if (shell.hasVerticalBar) ...[
                  if (GameTheme.forGame(_s.gameId, _s.generation).code case final String code when code.isNotEmpty) ...[
                    CodeChip(code),
                    const SizedBox(width: 8),
                  ],
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 132),
                    child: Text(
                      _s.gameName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: GoldpinsPalette.of(context).ink),
                    ),
                  ),
                  if (media.width >= 480 && (widget.onNavBack != null || widget.onNavForward != null)) ...[
                    const SizedBox(width: 4),
                    GoldpinsIconButton(
                      tooltip: l10n.back,
                      size: GoldpinsControlSize.sm,
                      iconSize: GoldpinsMetrics.iconSm,
                      icon: GoldpinsIcons.previous,
                      onPressed: widget.canNavBack ? widget.onNavBack : null,
                    ),
                    GoldpinsIconButton(
                      tooltip: l10n.forward,
                      size: GoldpinsControlSize.sm,
                      iconSize: GoldpinsMetrics.iconSm,
                      icon: GoldpinsIcons.next,
                      onPressed: widget.canNavForward ? widget.onNavForward : null,
                    ),
                  ],
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GoldpinsSegmentedControl<int>(
                      compact: true,
                      showBaseline: false,
                      scrollable: true,
                      selected: tab,
                      onChanged: _setWorkspaceTab,
                      items: [
                        for (final (v, label, icon) in [
                          (0, l10n.workspaceTabBoxes, GoldpinsIcons.boxes),
                          if (!isBundle) (1, l10n.workspaceTabTrainer, GoldpinsIcons.trainer),
                          if (!isBundle) (2, l10n.dbTabEncounters, GoldpinsIcons.database),
                          (3, l10n.dbTabBatch, GoldpinsIcons.batch),
                          if (!isBundle) (4, l10n.dbTabShowdown, GoldpinsIcons.paste),
                          if (hasGifts) (5, l10n.workspaceTabGifts, GoldpinsIcons.gift),
                          if (!isBundle) (6, l10n.workspaceTabLibrary, GoldpinsIcons.archive),
                        ])
                          (v, narrowTabs && v != tab ? '' : label, icon),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: GoldpinsPageSwitcher(
            child: switch (tab) {
              1 => TrainerWorkspaceView(
                key: const ValueKey('ws-trainer'),
                controller: _c,
                summary: _s,
                section: widget.trainerSection,
                onSectionChanged: widget.onTrainerSectionChanged,
              ),
              2 => EncounterDatabaseView(key: const ValueKey('ws-enc'), controller: _c),
              3 => BatchEditorView(key: const ValueKey('ws-batch'), controller: _c, currentBox: _box.index),
              4 => ShowdownImportView(key: const ValueKey('ws-showdown'), controller: _c, currentBox: _box.index),
              5 when hasGifts => GiftsWorkspaceView(key: const ValueKey('ws-gifts'), controller: _c),
              6 => PokemonLibraryView(
                key: const ValueKey('ws-library'),
                controller: _c,
                currentBox: _box.index,
                list: _library,
              ),
              _ => LayoutBuilder(
                key: const ValueKey('ws-boxes'),
                builder: (context, constraints) {
                  final wideThreshold = GoldpinsMetrics.touch ? 1040.0 : 880.0;
                  final isWide = constraints.maxWidth >= wideThreshold;
                  final padding = MediaQuery.paddingOf(context);
                  final vDiv = shell.verticalDivision;
                  final hDiv = shell.horizontalDivision;
                  final hasVerticalFold = vDiv != null &&
                      constraints.maxWidth >= 600 &&
                      (vDiv.left - padding.left) > 240 &&
                      (constraints.maxWidth - (vDiv.right - padding.left)) > 240;
                  final hasHorizontalFold = !hasVerticalFold &&
                      hDiv != null &&
                      constraints.maxHeight >= 560 &&
                      (hDiv.top - padding.top) > 200 &&
                      (constraints.maxHeight - (hDiv.bottom - padding.top)) > 200;
                  final bookModeFallback = !hasVerticalFold &&
                      !hasHorizontalFold &&
                      !isWide &&
                      shell.hasVerticalBar &&
                      constraints.maxWidth >= 780 &&
                      constraints.maxHeight < 720;
                  final tabletPortraitSplit = !isWide &&
                      !hasVerticalFold &&
                      !hasHorizontalFold &&
                      !bookModeFallback &&
                      constraints.maxWidth >= 600 &&
                      constraints.maxHeight >= 720;
                  final inlineInspector =
                      isWide || hasVerticalFold || hasHorizontalFold || bookModeFallback || tabletPortraitSplit;

                  Widget body;
                  if (hasVerticalFold) {
                    final leftW = (vDiv.left - padding.left).clamp(240.0, constraints.maxWidth - 264.0);
                    final gutterW = vDiv.width.clamp(12.0, 48.0);
                    body = _buildDualPaneHorizontal(context, leftWidth: leftW, gutterWidth: gutterW);
                  } else if (hasHorizontalFold) {
                    final topH = (hDiv.top - padding.top).clamp(200.0, constraints.maxHeight - 220.0);
                    final gutterH = hDiv.height.clamp(12.0, 48.0);
                    body = _buildDualPaneVertical(context, topHeight: topH, gutterHeight: gutterH);
                  } else if (bookModeFallback) {
                    final leftW = ((constraints.maxWidth - 24.0) * 0.5).clamp(320.0, 520.0);
                    body = _buildDualPaneHorizontal(context, leftWidth: leftW, gutterWidth: 24.0);
                  } else if (isWide) {
                    body = _buildWideLayout(context);
                  } else if (tabletPortraitSplit) {
                    // Give the docked portrait inspector ~54% height so editing feels spacious, not cramped.
                    final inspectorH = (constraints.maxHeight * 0.54).clamp(440.0, 620.0);
                    final topH = (constraints.maxHeight - inspectorH - 8.0).clamp(280.0, constraints.maxHeight * 0.56);
                    body = _buildDualPaneVertical(context, topHeight: topH, gutterHeight: 8);
                  } else {
                    body = _buildCompactLayout(context);
                  }

                  return Focus(
                    autofocus: true,
                    onKeyEvent: (_, event) => _handleGridKeyEvent(event, isWide: inlineInspector),
                    child: body,
                  );
                },
              ),
            },
          ),
        ),
      ],
    ),
    );
  }

  /// Dual-pane horizontal split used for iPhone Duo unfolded landscape (hinge-safe)
  /// and short cover landscape (side-by-side box grid + inline inspector).
  Widget _buildDualPaneHorizontal(
    BuildContext context, {
    required double leftWidth,
    required double gutterWidth,
    bool compactParty = true,
  }) {
    final p = GoldpinsPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: leftWidth,
          child: Column(
            children: [
              if (compactParty && _s.hasParty) _buildCompactPartyStrip(context),
              Expanded(child: _buildBoxStage(context, isWide: true)),
            ],
          ),
        ),
        SizedBox(
          width: gutterWidth,
          child: ColoredBox(color: p.rail),
        ),
        Expanded(
          child: ColoredBox(
            color: p.surface,
            child: _buildInspector(context),
          ),
        ),
      ],
    );
  }

  /// Dual-pane vertical split used for iPhone Duo unfolded portrait (horizontal crease)
  /// and iPad mini portrait (top box grid + docked lower inline inspector).
  Widget _buildDualPaneVertical(
    BuildContext context, {
    required double topHeight,
    required double gutterHeight,
  }) {
    final p = GoldpinsPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: topHeight,
          child: Column(
            children: [
              if (_s.hasParty) _buildCompactPartyStrip(context),
              Expanded(child: _buildBoxStage(context, isWide: true)),
            ],
          ),
        ),
        SizedBox(
          height: gutterHeight,
          child: ColoredBox(color: p.rail),
        ),
        Expanded(
          child: ColoredBox(
            color: p.surface,
            child: _buildInspector(context),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactPartyStrip(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Row(
            children: [
              Text(l10n.partyTitle.toUpperCase(), style: labelStyle(p.ink, size: 10.5)),
              const SizedBox(width: 8),
              SilverPill(label: l10n.boxOccupancy(_s.partyCount, 6)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: SizedBox(
            height: 76,
            child: Row(
              children: [
                for (final s in _c.party)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: SlotTile(
                        controller: _c,
                        slot: s,
                        selected: !_selecting && _selected == s.loc,
                        picked: _picked.contains(s.loc),
                        dimmed: false,
                        compact: true,
                        onTap: () => _selectSlot(s, isWide: true),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWideLayout(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Keep the box stage at least _centerMin wide: shrink the side panes, right first, when needed.
              final total = constraints.maxWidth;
              final left = _leftWidth.clamp(_leftMin, _leftMax).toDouble();
              final right = _rightWidth.clamp(_rightMin, math.max(_rightMin, total - left - _centerMin)).toDouble();
              final leftFit = left.clamp(_leftMin, math.max(_leftMin, total - right - _centerMin)).toDouble();
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: leftFit,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: p.surface),
                      child: _LeftRail(
                        controller: _c,
                        summary: _s,
                        currentBox: _box.index,
                        selected: _selecting ? null : _selected,
                        picked: _picked,
                        boxLabel: (i) => _boxLabel(AppLocalizations.of(context), i),
                        onSelectSlot: (slot) => _selectSlot(slot, isWide: true),
                      ),
                    ),
                  ),
                  _PaneResizer(
                    onDrag: (dx) => setState(
                      () => _leftWidth = (leftFit + dx).clamp(_leftMin, math.min(_leftMax, total - right - _centerMin)),
                    ),
                    onEnd: _savePaneWidths,
                    onReset: () {
                      setState(() => _leftWidth = _leftDefault);
                      _savePaneWidths();
                    },
                  ),
                  Expanded(child: _buildBoxStage(context, isWide: true)),
                  _PaneResizer(
                    onDrag: (dx) => setState(
                      () => _rightWidth = (right - dx).clamp(
                        _rightMin,
                        math.min(_rightMax, total - leftFit - _centerMin),
                      ),
                    ),
                    onEnd: _savePaneWidths,
                    onReset: () {
                      setState(() => _rightWidth = _rightDefault);
                      _savePaneWidths();
                    },
                  ),
                  SizedBox(
                    width: right,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: p.surface),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [Expanded(child: _buildInspector(context))],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        _buildTelemetryBar(context),
      ],
    );
  }

  Widget _buildTelemetryBar(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final shell = NativeShellScope.of(context);
    final mediaPad = MediaQuery.paddingOf(context);
    final loc = _selected;
    final slot = loc == null ? null : _findSlot(loc);
    final filledCount = _box.slots.where((s) => !s.isEmpty).length;
    final coord = loc == null
        ? '—'
        : loc.isParty
        ? 'PARTY ${(loc.slot + 1).toString().padLeft(2, '0')}'
        : 'BOX ${(_box.index + 1).toString().padLeft(2, '0')} · SLOT ${(loc.slot + 1).toString().padLeft(2, '0')}';
    final subject = slot == null || slot.isEmpty
        ? null
        : '${slot.isEgg ? AppLocalizations.of(context).egg : slot.displayName} · LV.${slot.level}';

    final bottomInset = shell.active ? math.max(mediaPad.bottom, 8.0) : 0.0;
    final sideH = shell.active ? math.max(28.0, math.max(mediaPad.left, mediaPad.right) + 16.0) : 14.0;
    return Container(
      padding: EdgeInsets.fromLTRB(sideH, 0, sideH, bottomInset),
      decoration: BoxDecoration(color: p.rail),
      child: SizedBox(
        height: 24,
        child: Row(
          children: [
            Container(width: 6, height: 6, color: p.signal),
            const SizedBox(width: 8),
            Text(coord, style: labelStyle(p.inkSecondary, size: 10, weight: FontWeight.w700)),
          if (subject != null) ...[
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                subject,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoTabular(TextStyle(fontSize: 10.5, color: p.ink, fontWeight: FontWeight.w600)),
              ),
            ),
          ] else
            const Spacer(),
            Text(
              '${filledCount.toString().padLeft(2, '0')}/${_box.slots.length.toString().padLeft(2, '0')}',
              style: labelStyle(p.inkMuted, size: 10, weight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactLayout(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          children: [
            if (_s.hasParty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    Text(l10n.partyTitle.toUpperCase(), style: labelStyle(p.ink, size: 11)),
                    const SizedBox(width: 8),
                    SilverPill(label: l10n.boxOccupancy(_s.partyCount, 6)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: SizedBox(
                  height: 88,
                  child: Row(
                    children: [
                      for (final s in _c.party)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: SlotTile(
                              controller: _c,
                              slot: s,
                              selected: !_selecting && _selected == s.loc,
                              picked: _picked.contains(s.loc),
                              dimmed: false,
                              compact: true,
                              onTap: () => _selectSlot(s, isWide: false),
                              onLongPress: s.isEmpty && _c.editable && !s.locked
                                  ? () => _longPressEmptySlot(s)
                                  : null,
                              onCreate: s.isEmpty && _c.editable && !s.locked
                                  ? () => _createPokemonIn(s.loc, isWide: false)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            Expanded(child: _buildBoxStage(context, isWide: false)),
          ],
        ),
      ),
    );
  }

  Widget _buildBoxStage(BuildContext context, {required bool isWide}) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final last = _s.boxCount > 0 ? _s.boxCount - 1 : 0;
    final title = _boxLabel(l10n, _box.index);
    final filledCount = _box.slots.where((s) => !s.isEmpty).length;

    return Column(
      children: [
        if (_s.hasBox)
          Padding(
            padding: EdgeInsets.fromLTRB(isWide ? 16 : 12, 8, isWide ? 16 : 12, 8),
            child: SizedBox(
              height: GoldpinsMetrics.controlMd,
              child: LayoutBuilder(
                builder: (context, bar) {
                  final showPill = bar.maxWidth >= 480;
                  final showSearch = bar.maxWidth >= 440;
                  return Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            _BoxArrow(
                              tooltip: l10n.previousBox,
                              icon: GoldpinsIcons.previous,
                              enabled: !_c.busy && _s.boxCount > 1,
                              onTap: () => _c.showBox(_box.index == 0 ? last : _box.index - 1),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink),
                              ),
                            ),
                            if (showPill) ...[
                              const SizedBox(width: 8),
                              SilverPill(label: l10n.boxOccupancy(filledCount, _box.slots.length)),
                            ],
                            const SizedBox(width: 4),
                            _BoxArrow(
                              tooltip: l10n.nextBox,
                              icon: GoldpinsIcons.next,
                              enabled: !_c.busy && _s.boxCount > 1,
                              onTap: () => _c.showBox(_box.index == last ? 0 : _box.index + 1),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      GoldpinsIconButton(
                        tooltip: l10n.filterIllegalOnly,
                        size: GoldpinsControlSize.sm,
                        iconSize: GoldpinsMetrics.iconSm,
                        icon: GoldpinsIcons.warning,
                        active: _filterIllegalOnly,
                        activeColor: p.danger,
                        onPressed: () => setState(() => _filterIllegalOnly = !_filterIllegalOnly),
                      ),
                      const SizedBox(width: 4),
                      GoldpinsIconButton(
                        tooltip: l10n.filterShinyOnly,
                        size: GoldpinsControlSize.sm,
                        iconSize: GoldpinsMetrics.iconSm,
                        icon: GoldpinsIcons.shiny,
                        active: _filterShinyOnly,
                        activeColor: p.shiny,
                        onPressed: () => setState(() => _filterShinyOnly = !_filterShinyOnly),
                      ),
                      if (_types.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Builder(
                          builder: (anchor) => GoldpinsIconButton(
                            tooltip: _filterType == null ? l10n.filterType : _typeName(_filterType!),
                            size: GoldpinsControlSize.sm,
                            iconSize: GoldpinsMetrics.iconSm,
                            icon: GoldpinsIcons.filter,
                            active: _filterType != null,
                            onPressed: () async {
                              final v = await pickTypeFilter(anchor, _types, _filterType);
                              if (v != null && mounted) setState(() => _filterType = v < 0 ? null : v);
                            },
                          ),
                        ),
                      ],
                      if (_c.editable && !_s.isPkmBundle && bar.maxWidth >= 360) ...[
                        const SizedBox(width: 4),
                        Builder(
                          builder: (anchor) => GoldpinsIconButton(
                            tooltip: l10n.batchImportPkm,
                            size: GoldpinsControlSize.sm,
                            iconSize: GoldpinsMetrics.iconSm,
                            icon: GoldpinsIcons.download,
                            onPressed: _c.busy ? null : () => _showBatchImportMenu(anchor),
                          ),
                        ),
                      ],
                      if (_c.editable) ...[
                        const SizedBox(width: 4),
                        GoldpinsIconButton(
                          tooltip: l10n.selectMultiple,
                          size: GoldpinsControlSize.sm,
                          iconSize: GoldpinsMetrics.iconSm,
                          icon: GoldpinsIcons.select,
                          active: _selecting,
                          onPressed: () => _selecting ? _endSelection() : setState(() => _selecting = true),
                        ),
                      ],
                      if (showSearch) ...[
                        const SizedBox(width: 8),
                        SizedBox(
                          width: isWide ? 156 : 120,
                          child: GoldpinsTextField(
                            pill: true,
                            showClear: true,
                            hintText: l10n.filterBox,
                            prefixIcon: GoldpinsIcons.search,
                            onChanged: (v) => setState(() => _filter = v),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        Expanded(
          child: !_s.hasBox
              ? Center(
                  child: Text(l10n.emptySlotHint, style: TextStyle(color: p.inkMuted)),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final hPad = isWide ? 16.0 : 12.0;
                    _cols = boxGridColumns(constraints.maxWidth - hPad * 2);
                    return GridView.builder(
                      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 16),
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: GoldpinsMetrics.slotTarget + 12,
                        childAspectRatio: 0.9,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                      ),
                      itemCount: _box.slots.length,
                      itemBuilder: (context, i) {
                        final slot = _box.slots[i];
                        final matches = _matchesFilter(slot);
                        return SlotTile(
                          controller: _c,
                          slot: slot,
                          selected: !_selecting && _selected == slot.loc,
                          picked: _picked.contains(slot.loc),
                          dimmed: _hasActiveFilter && !matches,
                          emphasizeIllegal: _filterIllegalOnly,
                          onTap: () => _selectSlot(slot, isWide: isWide),
                          onLongPress: !isWide && slot.isEmpty && _c.editable && !slot.locked
                              ? () => _longPressEmptySlot(slot)
                              : null,
                          onCreate: slot.isEmpty && _c.editable && !slot.locked && !_s.isPkmBundle
                              ? () => _createPokemonIn(slot.loc, isWide: isWide)
                              : null,
                          onImportFile: _c.editable && !slot.locked && !_s.isPkmBundle
                              ? () => _importPkmFileTo(slot.loc)
                              : null,
                        );
                      },
                    );
                  },
                ),
        ),
        if (_selecting) _buildSelectionBar(context, isWide: isWide),
      ],
    );
  }

  Widget _buildSelectionBar(BuildContext context, {required bool isWide}) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final any = _picked.isNotEmpty && !_c.busy && _c.editable;
    return DecoratedBox(
      decoration: BoxDecoration(color: p.surface, boxShadow: p.floatShadow),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isWide ? 16 : 12, vertical: 8),
          child: LayoutBuilder(
            builder: (context, bar) {
              // Labels only when every button fits with its text.
              final labelled = bar.maxWidth >= 820;
              Widget action(String label, IconData icon, VoidCallback? onTap, {bool danger = false}) => Padding(
                padding: const EdgeInsets.only(left: 8),
                child: labelled
                    ? GoldpinsButton(
                        label: label,
                        icon: icon,
                        variant: danger ? GoldpinsButtonVariant.danger : GoldpinsButtonVariant.secondary,
                        size: GoldpinsControlSize.sm,
                        onPressed: onTap,
                      )
                    : GoldpinsIconButton(
                        tooltip: label,
                        icon: icon,
                        size: GoldpinsControlSize.sm,
                        iconSize: GoldpinsMetrics.iconSm,
                        color: danger ? p.danger : null,
                        onPressed: onTap,
                      ),
              );
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.selectedCount(_picked.length),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink),
                    ),
                  ),
                  action(l10n.selectAllInBox, GoldpinsIcons.selectAll, _c.busy ? null : _pickAllInBox),
                  if (_s.hasBox && !_s.isPkmBundle) action(l10n.moveToBox, GoldpinsIcons.moveTo, any ? _moveSelection : null),
                  action(l10n.batchEditSelected, GoldpinsIcons.batch, any ? _batchSelection : null),
                  action(l10n.delete, GoldpinsIcons.delete, any ? _deleteSelection : null, danger: true),
                  action(l10n.done, GoldpinsIcons.close, _endSelection),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildInspector(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final loc = _selected;
    if (_loadingInspector && _inspectorDetail == null) {
      return const Center(child: GoldpinsSpinner(size: 22));
    }
    if (_inspectorError && loc != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(GoldpinsIcons.error, size: GoldpinsMetrics.iconXl, color: p.danger),
              const SizedBox(height: 12),
              Text(
                l10n.errorGeneric,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: p.inkSecondary),
              ),
              const SizedBox(height: 12),
              GoldpinsButton(
                label: l10n.refresh,
                icon: GoldpinsIcons.refresh,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.md,
                onPressed: _refreshInspector,
              ),
            ],
          ),
        ),
      );
    }
    if (loc != null && _loadedLoc == loc && _inspectorDetail != null && _inspectorChoices != null) {
      return PokemonEditorPane(
        key: ValueKey('${loc.box}:${loc.slot}:$_loadedRevision'),
        controller: _c,
        at: loc,
        detail: _inspectorDetail!,
        choices: _inspectorChoices!,
        tab: widget.editorTab,
        onTabChanged: widget.onEditorTabChanged,
      );
    }
    final selectedSlot = loc == null ? null : _findSlot(loc);
    final canPasteHere =
        selectedSlot != null && selectedSlot.isEmpty && !selectedSlot.locked && _c.clipboard != null && _c.editable;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChamferBox(
              color: p.field,
              width: 56,
              height: 56,
              child: Icon(GoldpinsIcons.creature, size: GoldpinsMetrics.iconXl, color: p.inkMuted),
            ),
            const SizedBox(height: 12),
            Text(
              selectedSlot != null && selectedSlot.isEmpty ? l10n.emptySlotHint : l10n.selectSlotHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: p.inkSecondary),
            ),
            if (!_s.isPkmBundle && selectedSlot != null && selectedSlot.isEmpty && !selectedSlot.locked && _c.editable) ...[
              const SizedBox(height: 16),
              GoldpinsButton(
                icon: GoldpinsIcons.add,
                label: l10n.createPokemon,
                variant: GoldpinsButtonVariant.primary,
                size: GoldpinsControlSize.md,
                onPressed: () => _createPokemonIn(loc!, isWide: true),
              ),
            ],
            if (!_s.isPkmBundle && canPasteHere) ...[
              const SizedBox(height: 8),
              GoldpinsButton(
                icon: GoldpinsIcons.paste,
                label: l10n.paste,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.md,
                onPressed: () => _c.paste(loc!),
              ),
            ],
            if (!_s.isPkmBundle && selectedSlot != null && selectedSlot.isEmpty && !selectedSlot.locked && _c.editable) ...[
              const SizedBox(height: 8),
              GoldpinsButton(
                icon: GoldpinsIcons.file,
                label: l10n.importPkmFile,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.md,
                onPressed: () => _importPkmFileTo(loc!),
              ),
              const SizedBox(height: 8),
              GoldpinsButton(
                icon: GoldpinsIcons.search,
                label: l10n.pickFromEncounters,
                variant: GoldpinsButtonVariant.ghost,
                size: GoldpinsControlSize.md,
                onPressed: () => _setWorkspaceTab(2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LeftRail extends StatelessWidget {
  const _LeftRail({
    required this.controller,
    required this.summary,
    required this.currentBox,
    required this.selected,
    required this.picked,
    required this.boxLabel,
    required this.onSelectSlot,
  });

  final SessionController controller;
  final SaveSummary summary;
  final int currentBox;
  final Loc? selected;
  final Set<Loc> picked;
  final String Function(int index) boxLabel;
  final ValueChanged<Slot> onSelectSlot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (summary.hasParty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Text(l10n.partyTitle.toUpperCase(), style: labelStyle(p.ink, size: 11)),
                const Spacer(),
                SilverPill(label: l10n.boxOccupancy(summary.partyCount, 6)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                childAspectRatio: 0.86,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: controller.party.length,
              itemBuilder: (context, i) {
                final slot = controller.party[i];
                return SlotTile(
                  controller: controller,
                  slot: slot,
                  selected: selected == slot.loc,
                  picked: picked.contains(slot.loc),
                  dimmed: false,
                  compact: true,
                  onTap: () => onSelectSlot(slot),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (summary.hasBox) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(l10n.boxesTitle.toUpperCase(), style: labelStyle(p.ink, size: 11)),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
              itemCount: summary.boxCount,
              itemBuilder: (context, i) {
                final active = i == currentBox;
                return DragTarget<Loc>(
                  onWillAcceptWithDetails: (_) {
                    if (!controller.busy && !active) controller.showBox(i);
                    return false;
                  },
                  builder: (context, candidates, _) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: TactilePress(
                      onTap: controller.busy || active ? null : () => controller.showBox(i),
                      borderRadius: BorderRadius.zero,
                      pressScale: 0.99,
                      builder: (context, hovered, _, _) => HoverBox(
                        state: active,
                        height: GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 32,
                        // The current box: a faint wash and a 3 pt line on the left; the 3 pt comes out of the
                        // left padding so the label does not move.
                        padding: EdgeInsets.only(left: active ? 9 : 12, right: 12),
                        decoration: BoxDecoration(
                          color: active || candidates.isNotEmpty || hovered ? p.field : p.field.withValues(alpha: 0),
                          border: active ? Border(left: BorderSide(color: p.signalLine, width: 3)) : null,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                boxLabel(i),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  color: p.ink,
                                ),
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
          ),
        ],
      ],
    );
  }
}

/// Box arrow that also flips the box when a dragged Pokémon hovers over it.
class _BoxArrow extends StatelessWidget {
  const _BoxArrow({required this.tooltip, required this.icon, required this.enabled, required this.onTap});
  final String tooltip;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return DragTarget<Loc>(
      onWillAcceptWithDetails: (_) {
        if (enabled) onTap();
        return false;
      },
      builder: (context, _, _) => GoldpinsIconButton(
        tooltip: tooltip,
        size: GoldpinsControlSize.sm,
        iconSize: GoldpinsMetrics.iconSm,
        icon: icon,
        color: p.ink,
        onPressed: enabled ? onTap : null,
      ),
    );
  }
}

class SlotTile extends StatelessWidget {
  const SlotTile({
    super.key,
    required this.controller,
    required this.slot,
    required this.selected,
    required this.dimmed,
    required this.onTap,
    this.onLongPress,
    this.onCreate,
    this.onImportFile,
    this.compact = false,
    this.picked = false,
    this.emphasizeIllegal = false,
  });

  final SessionController controller;

  /// Solid legality badge (while filtering for flagged creatures); otherwise an outlined one.
  final bool emphasizeIllegal;
  final Slot slot;
  final bool selected;
  final bool picked;
  final bool dimmed;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onCreate;
  final VoidCallback? onImportFile;
  final bool compact;

  Future<void> _menu(BuildContext context, Offset at) async {
    final l10n = AppLocalizations.of(context);
    final c = controller;
    final v = await showGoldpinsMenu<String>(
      context: context,
      anchor: at,
      width: 180,
      items: [
        if (slot.isEmpty && onCreate != null)
          GoldpinsMenuItem(value: 'create', label: l10n.createPokemon, icon: GoldpinsIcons.add),
        if (onImportFile != null)
          GoldpinsMenuItem(value: 'import_file', label: l10n.importPkmFile, icon: GoldpinsIcons.file),
        if (!slot.isEmpty) GoldpinsMenuItem(value: 'edit', label: l10n.editPokemon, icon: GoldpinsIcons.edit),
        if (!slot.isEmpty) GoldpinsMenuItem(value: 'copy', label: l10n.copy, icon: GoldpinsIcons.copy),
        GoldpinsMenuItem(
          value: 'paste',
          label: l10n.paste,
          icon: GoldpinsIcons.paste,
          enabled: c.clipboard != null && c.editable && !slot.locked,
        ),
        if (!slot.isEmpty)
          GoldpinsMenuItem(
            value: 'delete',
            label: l10n.delete,
            icon: GoldpinsIcons.delete,
            enabled: c.editable && !slot.locked,
            danger: true,
          ),
      ],
    );
    if (!context.mounted || v == null) return;
    switch (v) {
      case 'create':
        onCreate?.call();
      case 'import_file':
        onImportFile?.call();
      case 'edit':
        onTap();
      case 'copy':
        await c.copy(slot.loc);
      case 'paste':
        await c.paste(slot.loc);
      case 'delete':
        await c.delete(slot.loc);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final l10n = AppLocalizations.of(context);
    final canDrag = c.editable && !c.busy && !slot.isEmpty && !slot.locked;

    Widget face({bool highlight = false, bool hovered = false}) => _SlotFace(
      slot: slot,
      highlight: highlight,
      hovered: hovered,
      selected: selected,
      picked: picked,
      compact: compact,
      emphasizeIllegal: emphasizeIllegal,
    );

    Widget tile(bool hovered) => DragTarget<Loc>(
      onWillAcceptWithDetails: (d) => c.editable && !c.busy && !slot.locked && d.data != slot.loc,
      onAcceptWithDetails: (d) => c.move(d.data, slot.loc),
      builder: (context, candidates, _) => face(highlight: candidates.isNotEmpty, hovered: hovered),
    );

    Widget interactive = TactilePress(
      onTap: c.busy ? null : onTap,
      onLongPress: c.busy ? null : onLongPress,
      onSecondaryTapDown: c.busy ? null : (d) => _menu(context, d.globalPosition),
      borderRadius: BorderRadius.zero,
      pressScale: 0.97,
      semanticLabel: slot.isEmpty
          ? [l10n.emptySlot, if (slot.locked) l10n.lockedSlot].join(', ')
          : [
              slot.isEgg ? l10n.egg : slot.displayName,
              if (!slot.isEgg) l10n.level(slot.level),
              if (slot.isShiny) l10n.shiny,
              if (!slot.isLegal) l10n.legalityFlagged,
              if (slot.locked) l10n.lockedSlot,
            ].join(', '),
      builder: (context, hovered, _, _) {
        final content = tile(hovered);
        if (!canDrag) return content;
        final feedback = Transform.scale(
          scale: 1.08,
          child: SizedBox(width: 72, height: 72, child: SpriteImage(slot.sprite, fallback: slot.spriteFallback)),
        );
        final ghost = Opacity(opacity: 0.28, child: face());
        return GoldpinsMetrics.touch
            ? LongPressDraggable<Loc>(data: slot.loc, feedback: feedback, childWhenDragging: ghost, child: content)
            : Draggable<Loc>(data: slot.loc, feedback: feedback, childWhenDragging: ghost, child: content);
      },
    );

    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedOpacity(
      duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
      opacity: dimmed ? 0.25 : 1.0,
      child: interactive,
    );
  }
}

class _SlotFace extends StatelessWidget {
  const _SlotFace({
    required this.slot,
    required this.highlight,
    required this.hovered,
    required this.selected,
    required this.picked,
    required this.compact,
    required this.emphasizeIllegal,
  });

  final bool emphasizeIllegal;
  final Slot slot;
  final bool highlight;
  final bool hovered;
  final bool selected;
  final bool picked;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final active = highlight || selected || picked;
    final fillColor = highlight || picked
        ? p.accentSoft
        : (slot.isEmpty
              ? (hovered ? p.field : p.ink.withValues(alpha: 0.03))
              : (hovered ? Color.lerp(p.surface, p.ink, 0.04)! : p.surface));

    // Selection is a 2 pt ring drawn outside the tile, so the layout never shifts.
    Widget frame(Widget child) => HoverBox(
      state: (active, slot.isEmpty),
      decoration: BoxDecoration(
        color: fillColor,
        // Outside stroke: only the edge changes, even on an empty slot's see-through fill.
        border: active
            ? Border.all(color: p.signalLine, width: 2, strokeAlign: BorderSide.strokeAlignOutside)
            : null,
        boxShadow: active && !slot.isEmpty ? p.selectionGlow : null,
      ),
      child: child,
    );

    if (slot.isEmpty) {
      return frame(
        Stack(
          children: [if (slot.locked) Center(child: Icon(GoldpinsIcons.lock, size: 14, color: p.inkMuted))],
        ),
      );
    }

    final label = slot.isEgg ? l10n.egg : slot.displayName;
    final nameSize = compact ? 10.0 : 11.0;
    final hpMax = slot.hpMax;
    final hasHp = hpMax != null && hpMax > 0;
    // Party slots carry an HP gauge under the name; everything above moves up to make room.
    final lift = hasHp ? 5.0 : 0.0;
    final showLevel = !compact && !slot.isEgg;
    final showTypes = !slot.isEgg && slot.types.isNotEmpty;
    final typeMark = compact ? 5.0 : 6.0;
    return frame(
      Stack(
        children: [
          // Level and a small square per type, top left.
          if (!picked && (showLevel || showTypes))
            Positioned(
              top: compact ? 3 : 4,
              left: 4,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showLevel) ...[
                    Text(l10n.levelShort(slot.level), style: labelStyle(p.inkSecondary, size: 10, weight: FontWeight.w600)),
                    if (showTypes) const SizedBox(width: 4),
                  ],
                  if (showTypes)
                    for (final (i, t) in slot.types.indexed) ...[
                      if (i > 0) const SizedBox(width: 2),
                      SizedBox.square(dimension: typeMark, child: ColoredBox(color: PokemonColors.type(t))),
                    ],
                ],
              ),
            ),
          Positioned.fill(
            top: compact ? 2 : 8,
            bottom: (compact ? 16 : 20) + lift,
            left: 2,
            right: 2,
            child: SpriteImage(slot.sprite, fallback: slot.spriteFallback),
          ),
          Positioned(
            left: 4,
            right: 4,
            bottom: (compact ? 3 : 5) + lift,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: nameSize, fontWeight: FontWeight.w600, color: p.ink, height: 1.1),
            ),
          ),
          if (slot.isShiny)
            Positioned(
              top: 4,
              right: 4,
              child: Icon(GoldpinsIcons.shiny, size: compact ? 10 : 12, color: p.shiny),
            ),
          if (!slot.isLegal)
            Positioned(
              top: 4,
              right: slot.isShiny ? (compact ? 16 : 20) : 4,
              child: GoldpinsTooltip(
                message: l10n.legalityFlagged,
                child: Container(
                  width: compact ? 12 : 14,
                  height: compact ? 12 : 14,
                  decoration: BoxDecoration(color: emphasizeIllegal ? p.alert : p.alert.withValues(alpha: 0.2)),
                  alignment: Alignment.center,
                  child: Text(
                    '!',
                    style: labelStyle(
                      emphasizeIllegal
                          ? (p.alert.computeLuminance() > 0.35
                              ? const Color(0xFF0D0E10)
                              : const Color(0xFFFAFAF8))
                          : p.alertInk,
                      size: 10,
                      weight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
          // Party HP as a plain bar under the name.
          if (hasHp)
            Positioned(
              left: 8,
              right: 8,
              bottom: compact ? 3 : 4,
              child: ValueBar(
                fraction: (slot.hp ?? hpMax) / hpMax,
                color: PokemonColors.hp((slot.hp ?? hpMax) / hpMax, p),
              ),
            ),
          if (picked)
            Positioned(
              top: 3,
              left: 3,
              child: Container(
                width: compact ? 14 : 16,
                height: compact ? 14 : 16,
                color: p.signal,
                child: Icon(GoldpinsIcons.check, size: compact ? 10 : 12, color: p.signalFg),
              ),
            ),
          if (slot.locked)
            Positioned(
              bottom: (compact ? 16 : 20) + lift,
              left: 4,
              child: GoldpinsTooltip(
                message: l10n.lockedSlot,
                child: Icon(GoldpinsIcons.lock, size: 12, color: p.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Drag handle on a pane edge: drag to resize, double-click to restore the default width.
/// A 6 pt strip between the panes; a neutral line fades in while hovered or dragged.
class _PaneResizer extends StatefulWidget {
  const _PaneResizer({required this.onDrag, required this.onEnd, required this.onReset});

  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;
  final VoidCallback onReset;

  @override
  State<_PaneResizer> createState() => _PaneResizerState();
}

class _PaneResizerState extends State<_PaneResizer> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final active = _hovered || _dragging;
    return SizedBox(
      width: 8,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => setState(() => _dragging = true),
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onEnd();
          },
          onDoubleTap: widget.onReset,
          child: Center(
            child: AnimatedContainer(
              duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
              width: active ? 3 : 0,
              color: active ? p.ink.withValues(alpha: 0.25) : p.ink.withValues(alpha: 0),
            ),
          ),
        ),
      ),
    );
  }
}
