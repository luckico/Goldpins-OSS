// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'backups_dialog.dart';
import 'cheats/cheats_view.dart';
import 'controls.dart';
import 'direct_update.dart';
import 'direct_update_dialog.dart';
import 'export_file.dart';
import 'editor.dart';
import 'entry_dialog.dart';
import 'game_theme.dart';
import 'incoming.dart';
import 'locale_controller.dart';
import 'messages.dart';
import 'modules_view.dart';
import 'native_shell.dart';
import 'save_view.dart';
import 'session.dart';
import 'settings_view.dart';
import 'store/recent_files.dart';
import 'store/safe_write.dart';
import 'industrial.dart';
import 'theme.dart';
import 'widgets.dart';
import 'icons.dart';

/// Top-level game-agnostic shell destinations.
enum AppDestination { modules, cheats, settings }

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller, this.localeController, this.incoming});

  final SessionController controller;
  final AppLocaleController? localeController;
  final IncomingFiles? incoming;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String? _language;
  static const _unsetLoc = Object();
  AppDestination _destination = AppDestination.modules;
  final List<({int workspaceTab, int trainerSection, Loc? modalEditorLoc, int editorTab})> _saveNavHistory = [
    (workspaceTab: 0, trainerSection: 0, modalEditorLoc: null, editorTab: 0),
  ];
  int _saveNavIndex = 0;
  final ValueNotifier<int> _navVersion = ValueNotifier<int>(0);
  Loc? _showingModalLoc;
  bool _viewingSave = false;
  bool _wasOpen = false;
  final GlobalKey _moreMenuKey = GlobalKey();
  final _nativeShell = NativeShellController();
  StreamSubscription<void>? _incomingSub;
  bool _takingIncoming = false;
  String? _lastErrorToast;

  int get _workspaceTab => _saveNavHistory[_saveNavIndex].workspaceTab;
  int get _trainerSection => _saveNavHistory[_saveNavIndex].trainerSection;
  Loc? get _modalEditorLoc => _saveNavHistory[_saveNavIndex].modalEditorLoc;
  int get _editorTab => _saveNavHistory[_saveNavIndex].editorTab;
  bool get _canNavBack => _saveNavIndex > 0;
  bool get _canNavForward => _saveNavIndex + 1 < _saveNavHistory.length;

  void _resetSaveNav() {
    _saveNavHistory
      ..clear()
      ..add((workspaceTab: 0, trainerSection: 0, modalEditorLoc: null, editorTab: 0));
    _saveNavIndex = 0;
    _navVersion.value++;
  }

  void _navigateSave({
    int? workspaceTab,
    int? trainerSection,
    Object? modalEditorLoc = _unsetLoc,
    int? editorTab,
  }) {
    final cur = _saveNavHistory[_saveNavIndex];
    final next = (
      workspaceTab: workspaceTab ?? cur.workspaceTab,
      trainerSection: trainerSection ?? cur.trainerSection,
      modalEditorLoc: identical(modalEditorLoc, _unsetLoc) ? cur.modalEditorLoc : modalEditorLoc as Loc?,
      editorTab: editorTab ?? cur.editorTab,
    );
    if (next == cur) return;
    setState(() {
      if (_saveNavIndex + 1 < _saveNavHistory.length) {
        _saveNavHistory.removeRange(_saveNavIndex + 1, _saveNavHistory.length);
      }
      _saveNavHistory.add(next);
      _saveNavIndex = _saveNavHistory.length - 1;
    });
    _navVersion.value++;
    _scheduleModalEditorSync();
  }

  void _navBack() {
    if (!_canNavBack) return;
    setState(() => _saveNavIndex--);
    _navVersion.value++;
    _scheduleModalEditorSync();
  }

  void _navForward() {
    if (!_canNavForward) return;
    setState(() => _saveNavIndex++);
    _navVersion.value++;
    _scheduleModalEditorSync();
  }

  void _scheduleModalEditorSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_c.isOpen || !_viewingSave) return;
      final target = _modalEditorLoc;
      if (target != null && _showingModalLoc == null) {
        _openTrackedModalEditor(target);
      }
    });
  }

  Future<void> _openTrackedModalEditor(Loc loc) async {
    _showingModalLoc = loc;
    final bridge = EditorNavBridge(
      listenable: _navVersion,
      tab: () => _editorTab,
      activeLoc: () => _modalEditorLoc,
      canBack: () => _canNavBack,
      canForward: () => _canNavForward,
      onBack: _navBack,
      onForward: _navForward,
      onTabChanged: (t) => _navigateSave(editorTab: t),
    );
    await showEditor(context, _c, loc, nav: bridge);
    final closedLoc = _showingModalLoc;
    _showingModalLoc = null;
    if (!mounted || !_c.isOpen || !_viewingSave) return;
    if (_modalEditorLoc == closedLoc) {
      // User manually closed the drawer (close button or barrier): record the close in navigation history.
      _navigateSave(modalEditorLoc: null);
    } else if (_modalEditorLoc != null) {
      // History moved to a different Pokémon modal: open it now that the previous sheet dismissed.
      _scheduleModalEditorSync();
    }
  }

  SessionController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _wasOpen = _c.isOpen;
    _viewingSave = _c.isOpen;
    _c.addListener(_onSessionChanged);
    _c.chooseEntry = _chooseEntry;
    _nativeShell.onSelectDestination = _onNativeDestination;
    _nativeShell.onSelectWorkspaceTab = (tab) {
      if (mounted) _navigateSave(workspaceTab: tab);
    };
    _nativeShell.onAction = _onNativeAction;
    _nativeShell.refresh();
    final incoming = widget.incoming;
    if (incoming != null) {
      _incomingSub = incoming.available.listen((_) => _takeIncoming());
      // A file that launched the app arrives before this listener exists.
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeIncoming());
    }
    if (kDirectUpdateEnabled && widget.localeController?.autoCheckUpdates == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _autoCheckForUpdate());
    }
  }

  Future<void> _autoCheckForUpdate() async {
    final service = DirectUpdateService();
    final result = await service.checkForUpdate();
    if (!mounted) return;
    if (result is UpdateAvailable) {
      await showDirectUpdateDialog(context, service: service, initialUpdate: result);
    }
  }

  /// Opens files or folders dropped on the window or sent with "Open with".
  /// When a full editable save is open, dropped Pokémon file(s) / ZIP / folder import directly into the current box.
  Future<void> _takeIncoming() async {
    final incoming = widget.incoming;
    if (incoming == null || _takingIncoming || !mounted) return;
    _takingIncoming = true;
    try {
      final files = await incoming.take();
      if (files.isEmpty || !mounted) return;
      if (_viewingSave && _c.isOpen && !(_c.summary?.isPkmSession ?? true) && _c.editable && (_c.summary?.hasBox ?? false)) {
        final imported = await _c.tryImportDroppedIntoOpenSave(files, box: _c.box?.index ?? 0);
        if (imported != null) {
          if (mounted) {
            final l10n = AppLocalizations.of(context);
            showGoldpinsToast(
              context,
              l10n.batchImportResult((imported['imported'] as int?) ?? 0, (imported['skipped'] as int?) ?? 0),
            );
          }
          return;
        }
      }
      if (!mounted || !await _confirmDiscard()) return;
      await _c.openIncomingFiles(files);
      if (mounted && _c.isOpen && _c.errorCode == null) {
        setState(() {
          _viewingSave = true;
          _resetSaveNav();
        });
      }
    } finally {
      _takingIncoming = false;
    }
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onSessionChanged);
      widget.controller.addListener(_onSessionChanged);
      oldWidget.controller.chooseEntry = null;
      widget.controller.chooseEntry = _chooseEntry;
      _wasOpen = _c.isOpen;
      _viewingSave = _c.isOpen;
      _resetSaveNav();
    }
  }

  @override
  void dispose() {
    _navVersion.dispose();
    _incomingSub?.cancel();
    _nativeShell.dispose();
    _c.removeListener(_onSessionChanged);
    if (_c.chooseEntry == _chooseEntry) _c.chooseEntry = null;
    super.dispose();
  }

  void _onNativeDestination(String id) {
    final dest = AppDestination.values.where((d) => d.name == id).firstOrNull;
    if (dest != null && mounted) _selectDestination(dest);
  }

  Future<void> _onNativeAction(String action) async {
    if (!mounted) return;
    switch (action) {
      case 'close':
        await _close(alwaysConfirm: true);
      case 'nav_back':
      case 'back':
        _navBack();
      case 'nav_forward':
        _navForward();
      case 'save':
        if (_c.editable && !_c.busy && _c.dirty && _c.canSaveInPlace) await _c.save();
      case 'undo':
        if (_c.editable && !_c.busy && _c.canUndo) _c.undo();
      case 'redo':
        if (_c.editable && !_c.busy && _c.canRedo) _c.redo();
      case 'export':
        await _export();
      case 'export_package':
        await _exportPackage();
      case 'backups':
        await _backups();
    }
  }

  void _scheduleNativeSync({
    required AppLocalizations l10n,
    required GoldpinsPalette palette,
    required bool inSaveWorkspace,
    required SaveSummary? summary,
    required bool canEdit,
    required bool canSave,
  }) {
    if (!_nativeShell.state.active) return;
    final barTint = inSaveWorkspace ? palette.signalLine : palette.ink;
    final hex = '#${(barTint.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final code = summary != null ? GameTheme.forGame(summary.gameId, summary.generation).code : '';
    final payload = <String, Object?>{
      'mode': inSaveWorkspace ? 'save' : 'hub',
      'destination': _destination.name,
      'workspaceTab': _workspaceTab,
      'saveTitle': summary?.gameName ?? '',
      'gameCode': code,
      'accentHex': hex,
      'isDark': palette.isDark,
      'appearance': widget.localeController?.appearance.name ?? 'system',
      'busy': _c.busy,
      'editable': _c.editable,
      'dirty': _c.dirty,
      'canSave': canSave,
      'canSaveInPlace': _c.canSaveInPlace,
      'canUndo': canEdit && _c.canUndo,
      'canRedo': canEdit && _c.canRedo,
      'canNavBack': _canNavBack,
      'canNavForward': _canNavForward,
      'hasGifts': summary?.hasMysteryGifts ?? false,
      'fromKinkan': false,
      'labels': <String, String>{
        'modules': l10n.navModules,
        'cheats': l10n.navCheats,
        'settings': l10n.navSettings,
        'save': l10n.save,
        'undo': l10n.undo,
        'redo': l10n.redo,
        'back': l10n.back,
        'forward': l10n.forward,
        'closeSave': l10n.closeSave,
        'more': l10n.moreActions,
        'exportCopy': l10n.exportCopy,
        'exportPackage': l10n.exportBackupPackage,
        'backups': l10n.backups,
        'tabBoxes': l10n.workspaceTabBoxes,
        'tabTrainer': l10n.workspaceTabTrainer,
        'tabEncounters': l10n.dbTabEncounters,
        'tabBatch': l10n.dbTabBatch,
        'tabShowdown': l10n.dbTabShowdown,
        'tabGifts': l10n.workspaceTabGifts,
        'tabLibrary': l10n.workspaceTabLibrary,
      },
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nativeShell.syncState(payload);
    });
  }

  Future<String?> _chooseEntry(List<SaveEntryChoice> choices) async =>
      mounted ? showSaveEntryDialog(context, choices) : null;

  void _onSessionChanged() {
    final openNow = _c.isOpen;
    if (openNow && !_wasOpen) {
      _viewingSave = true;
      _resetSaveNav();
    } else if (!openNow) {
      _viewingSave = false;
      _resetSaveNav();
    }
    _wasOpen = openNow;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final tag = AppLocaleController.engineTag(locale);
    if (tag != _language) {
      _language = tag;
      _c.setLanguage(tag);
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_c.dirty) return true;
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final ok = await showGoldpinsDialog<bool>(
      context: context,
      title: l10n.discardTitle,
      content: Text(l10n.discardBody, style: TextStyle(fontSize: 13.5, color: p.inkSecondary, height: 1.4)),
      actions: [
        GoldpinsButton(
          label: l10n.cancel,
          variant: GoldpinsButtonVariant.ghost,
          size: GoldpinsControlSize.sm,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        GoldpinsButton(
          label: l10n.discard,
          variant: GoldpinsButtonVariant.danger,
          size: GoldpinsControlSize.sm,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    return ok ?? false;
  }

  Future<void> _openFile() async {
    if (!await _confirmDiscard()) return;
    if (_c.picksInPlace) {
      await _c.pickAndOpenDocument();
      return _enterOpenedSave();
    }
    try {
      final files = await openFiles(acceptedTypeGroups: anyFileTypeGroups('save'));
      if (files.isEmpty) return;
      if (files.length == 1) {
        final file = files.first;
        final bytes = await file.readAsBytes();
        final path = file.path.startsWith('/') || (Platform.isWindows && file.path.contains(':\\')) ? file.path : null;
        await _c.openBytes(bytes, fileName: file.name, path: path);
      } else {
        final items = <(String, String?, Uint8List)>[];
        for (final file in files) {
          final bytes = await file.readAsBytes();
          final path = file.path.startsWith('/') || (Platform.isWindows && file.path.contains(':\\')) ? file.path : null;
          items.add((file.name, path, bytes));
        }
        await _c.openPickedFiles(items);
      }
      _enterOpenedSave();
    } on Exception catch (e) {
      debugPrint('read failed: ${e.runtimeType}');
      _c.reportError(AppErrorCode.readFile);
    }
  }

  Future<void> _openFolder() async {
    if (!await _confirmDiscard()) return;
    try {
      final dir = await getDirectoryPath();
      if (dir == null || !mounted) return;
      await _c.openFolder(dir);
      _enterOpenedSave();
    } on Exception catch (e) {
      debugPrint('open folder failed: ${e.runtimeType}');
      _c.reportError(AppErrorCode.readFile);
    }
  }

  /// A save that just opened always takes over the window, also when another one was open before.
  void _enterOpenedSave() {
    if (mounted && _c.isOpen && _c.errorCode == null) {
      setState(() {
        _viewingSave = true;
        _resetSaveNav();
      });
    }
  }

  Future<void> _openRecent(RecentSaveEntry e) async {
    if (!await _confirmDiscard()) return;
    await _c.openRecent(e);
    _enterOpenedSave();
  }

  Future<void> _close({bool alwaysConfirm = false}) async {
    if (_c.dirty) {
      final l10n = AppLocalizations.of(context);
      final p = GoldpinsPalette.of(context);
      final choice = await showGoldpinsDialog<String>(
        context: context,
        title: l10n.discardTitle,
        content: Text(l10n.discardBody, style: TextStyle(fontSize: 13.5, color: p.inkSecondary, height: 1.4)),
        actions: [
          GoldpinsButton(
            label: l10n.cancel,
            variant: GoldpinsButtonVariant.ghost,
            size: GoldpinsControlSize.sm,
            onPressed: () => Navigator.of(context).pop('cancel'),
          ),
          GoldpinsButton(
            label: l10n.discard,
            variant: GoldpinsButtonVariant.danger,
            size: GoldpinsControlSize.sm,
            onPressed: () => Navigator.of(context).pop('discard'),
          ),
          if (_c.canSaveInPlace)
            GoldpinsButton(
              label: l10n.save,
              variant: GoldpinsButtonVariant.primary,
              size: GoldpinsControlSize.sm,
              onPressed: () => Navigator.of(context).pop('save'),
            ),
        ],
      );
      if (choice == 'save') {
        await _c.save();
        if (_c.dirty || _c.errorCode != null) return;
      } else if (choice != 'discard') {
        return;
      }
    } else if (alwaysConfirm) {
      final l10n = AppLocalizations.of(context);
      final ok = await showGoldpinsDialog<bool>(
        context: context,
        title: l10n.closeSave,
        content: const SizedBox.shrink(),
        actions: [
          GoldpinsButton(
            label: l10n.cancel,
            variant: GoldpinsButtonVariant.ghost,
            size: GoldpinsControlSize.sm,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GoldpinsButton(
            label: l10n.closeSave,
            variant: GoldpinsButtonVariant.danger,
            size: GoldpinsControlSize.sm,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
      if (ok != true) return;
    }
    await _c.close();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _export() async {
    final bytes = _c.exportBytes;
    if (bytes == null) return;
    final src = _c.source;
    final suggested = src is BundleFolderSource
        ? '${src.displayName}.zip'
        : src?.displayName;
    try {
      if (await exportBytes(suggested, bytes)) _c.reportExported();
    } on Object catch (e) {
      debugPrint('export failed: ${e.runtimeType}');
      _c.reportError(StoreErrorCode.writeFailed);
    }
  }

  Future<void> _exportPackage() async {
    final bytes = _c.backupPackage();
    if (bytes == null) return;
    try {
      if (await exportBytes('${_c.source?.displayName ?? 'save'}.zip', bytes)) _c.reportExported();
    } on Object catch (e) {
      debugPrint('export failed: ${e.runtimeType}');
      _c.reportError(StoreErrorCode.writeFailed);
    }
  }

  Future<void> _backups() async {
    final chosen = await showBackupsDialog(context, _c.backups());
    if (chosen != null) await _c.restoreBackup(chosen);
  }

  Future<void> _showMoreMenu() async {
    final l10n = AppLocalizations.of(context);
    final box = _moreMenuKey.currentContext?.findRenderObject() as RenderBox?;
    final anchor = box != null
        ? box.localToGlobal(Offset(box.size.width - 200, box.size.height + 6))
        : const Offset(200, 54);
    final v = await showGoldpinsMenu<String>(
      context: context,
      anchor: anchor,
      items: [
        if (MediaQuery.sizeOf(context).width < 560) ...[
          GoldpinsMenuItem(
            value: 'undo',
            label: l10n.undo,
            icon: GoldpinsIcons.undo,
            enabled: _c.editable && !_c.busy && _c.canUndo,
          ),
          GoldpinsMenuItem(
            value: 'redo',
            label: l10n.redo,
            icon: GoldpinsIcons.redo,
            enabled: _c.editable && !_c.busy && _c.canRedo,
          ),
          null,
        ],
        GoldpinsMenuItem(value: 'export', label: l10n.exportCopy, icon: GoldpinsIcons.export),
        GoldpinsMenuItem(value: 'export_package', label: l10n.exportBackupPackage, icon: GoldpinsIcons.archive),
        GoldpinsMenuItem(
          value: 'backups',
          label: l10n.backups,
          icon: GoldpinsIcons.history,
          enabled: _c.canSaveInPlace,
        ),
      ],
    );
    if (!mounted || v == null) return;
    switch (v) {
      case 'undo':
        _c.undo();
      case 'redo':
        _c.redo();
      case 'export':
        await _export();
      case 'export_package':
        await _exportPackage();
      case 'backups':
        await _backups();
      case 'close':
        await _close();
    }
  }

  void _selectDestination(AppDestination dest) {
    setState(() {
      _destination = dest;
      _viewingSave = false;
    });
  }

  void _resumeSave() {
    if (_c.isOpen) setState(() => _viewingSave = true);
  }

  String _destinationTitle(AppLocalizations l10n, AppDestination d) => switch (d) {
    AppDestination.modules => l10n.navModules,
    AppDestination.cheats => l10n.navCheats,
    AppDestination.settings => l10n.navSettings,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final base = GoldpinsPalette.of(context);

    final page = ListenableBuilder(
      listenable: Listenable.merge([_c, _nativeShell]),
      builder: (context, _) {
        final inheritedShell = NativeShellScope.of(context);
        final shellState = _nativeShell.state.active ? _nativeShell.state : inheritedShell;
        final nativeChrome = shellState.active;
        final summary = _c.summary;
        final hasOpenSave = _c.isOpen && summary != null && _c.box != null;
        final inSaveWorkspace = hasOpenSave && _viewingSave;
        final p = inSaveWorkspace ? base.withGame(GameTheme.forGame(summary.gameId, summary.generation).color) : base;
        final activeError = _c.engineError ?? _c.errorCode;
        if (activeError != _lastErrorToast) {
          _lastErrorToast = activeError;
          if (activeError != null) {
            final msg = errorMessage(l10n, activeError);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) showGoldpinsToast(context, msg, isError: true);
            });
          }
        }
        final canEdit = inSaveWorkspace && _c.editable && !_c.busy;
        final canSave = canEdit && _c.dirty && _c.canSaveInPlace;
        _scheduleNativeSync(
          l10n: l10n,
          palette: p,
          inSaveWorkspace: inSaveWorkspace,
          summary: summary,
          canEdit: canEdit,
          canSave: canSave,
        );

        return NativeShellScope(
          state: shellState,
          child: GoldpinsTheme(
            palette: p,
            child: CallbackShortcuts(
              bindings: {
                if (canEdit && _c.canUndo) const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _c.undo,
                if (canEdit && _c.canUndo) const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _c.undo,
                if (canEdit && _c.canRedo)
                  const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true): _c.redo,
                if (canEdit && _c.canRedo)
                  const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): _c.redo,
                if (canSave) const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _c.save,
                if (canSave) const SingleActivator(LogicalKeyboardKey.keyS, control: true): _c.save,
                if (inSaveWorkspace && _canNavBack)
                  const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true): _navBack,
                if (inSaveWorkspace && _canNavBack)
                  const SingleActivator(LogicalKeyboardKey.bracketLeft, control: true): _navBack,
                if (inSaveWorkspace && _canNavForward)
                  const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true): _navForward,
                if (inSaveWorkspace && _canNavForward)
                  const SingleActivator(LogicalKeyboardKey.bracketRight, control: true): _navForward,
              },
              child: Focus(
                autofocus: true,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 840;
                    // Fallback non-native shell: short landscape or tablet portrait uses a compact icon rail
                    // instead of a stretched or height-starving bottom nav bar.
                    final useCompactRail = !nativeChrome &&
                        !isWide &&
                        !inSaveWorkspace &&
                        (constraints.maxHeight < 520 || constraints.maxWidth >= 640);
                    final showCompactBottomNav = !nativeChrome && !isWide && !inSaveWorkspace && !useCompactRail;

                    // With the icon rail (save open) or narrow full-width header, the top bar spans the
                    // whole window, so the macOS window buttons sit inside it on the same row as its controls.
                    // In useCompactRail, the rail itself reaches the top-left corner and hosts the traffic lights.
                    final fullWidthBar = (!isWide && !useCompactRail) || inSaveWorkspace;
                    final statuses = <StatusEntry>[
                      if (_c.engineError != null) StatusEntry(errorMessage(l10n, _c.engineError!), NoticeKind.error),
                      if (_c.errorCode != null) StatusEntry(errorMessage(l10n, _c.errorCode!), NoticeKind.error),
                      if (_c.notice != null) StatusEntry(noticeMessage(l10n, _c.notice!), NoticeKind.success),
                      if (inSaveWorkspace && _c.notice == Notice.saved && _c.warnStates)
                        StatusEntry(l10n.statesWarning, NoticeKind.info),
                      if (inSaveWorkspace && summary.issues.contains('bad_checksum'))
                        StatusEntry(l10n.checksumNotice, NoticeKind.locked),
                      if (inSaveWorkspace && !summary.editable) StatusEntry(l10n.readOnlyNotice, NoticeKind.locked),
                      if (inSaveWorkspace && summary.editable && _c.canGrantSaveFolder)
                        StatusEntry(
                          l10n.saveInPlaceNeedsFolder,
                          NoticeKind.info,
                          actionLabel: l10n.grantFolderAccess,
                          onAction: _c.grantSaveFolder,
                        )
                      else if (inSaveWorkspace && summary.editable && !_c.canSaveInPlace)
                        StatusEntry(l10n.saveInPlaceUnavailable, NoticeKind.info),
                    ];
                    final header = nativeChrome
                        ? const <Widget>[]
                        : [
                            _buildTopBar(
                              context,
                              l10n: l10n,
                              p: p,
                              leftInset: fullWidthBar && Platform.isMacOS
                                  ? 92.0
                                  : (!inSaveWorkspace ? GoldpinsMetrics.sidePadFor(context) : 16.0),
                              rightInset: !inSaveWorkspace
                                  ? GoldpinsMetrics.sidePadFor(context)
                                  : (constraints.maxWidth < 560 ? 12.0 : 16.0),
                              inSaveWorkspace: inSaveWorkspace,
                              summary: summary,
                              canEdit: canEdit,
                              canSave: canSave,
                              statuses: statuses,
                            ),
                          ];
                    final sidebar = _AppShellSidebar(
                      compact: inSaveWorkspace || useCompactRail,
                      railWidth: useCompactRail
                          ? (Platform.isMacOS ? 88.0 : (constraints.maxHeight < 520 ? 60.0 : 72.0))
                          : null,
                      topInset: nativeChrome
                          ? 12.0
                          : (fullWidthBar ? 12.0 : (Platform.isMacOS ? 60.0 : 24.0)),
                      destination: _destination,
                      viewingSave: inSaveWorkspace,
                      activeSummary: hasOpenSave ? summary : null,
                      dirty: _c.dirty,
                      onSelect: _selectDestination,
                      onResumeSave: _resumeSave,
                    );

                    Widget contentColumn({required bool withHeader}) => Column(
                      children: [
                        if (withHeader) ...header,
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: GoldpinsPageSwitcher(
                                  child: inSaveWorkspace
                                      ? SaveView(
                                          key: const ValueKey('save-workspace'),
                                          controller: _c,
                                          summary: summary,
                                          box: _c.box!,
                                          workspaceTab: _workspaceTab,
                                          onWorkspaceTabChanged: (v) => _navigateSave(workspaceTab: v),
                                          trainerSection: _trainerSection,
                                          onTrainerSectionChanged: (v) => _navigateSave(trainerSection: v),
                                          canNavBack: _canNavBack,
                                          canNavForward: _canNavForward,
                                          onNavBack: _navBack,
                                          onNavForward: _navForward,
                                          editorTab: _editorTab,
                                          onEditorTabChanged: (t) => _navigateSave(editorTab: t),
                                          onOpenModalEditor: (loc) => _navigateSave(modalEditorLoc: loc, editorTab: 0),
                                        )
                                      : KeyedSubtree(key: ValueKey(_destination), child: _buildHubBody(context)),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                top: 0,
                                child: GoldpinsProgressBar(active: _c.busy),
                              ),
                            ],
                          ),
                        ),
                        if (showCompactBottomNav)
                          _CompactBottomNav(destination: _destination, onSelect: _selectDestination),
                      ],
                    );

                    final Widget shell;
                    if (nativeChrome) {
                      shell = contentColumn(withHeader: true);
                    } else if (useCompactRail) {
                      shell = Row(
                        children: [
                          ColoredBox(
                            color: p.rail,
                            child: SafeArea(top: !Platform.isMacOS, right: false, bottom: false, child: sidebar),
                          ),
                          Expanded(
                            child: SafeArea(
                              top: !Platform.isMacOS,
                              left: false,
                              bottom: false,
                              child: contentColumn(withHeader: true),
                            ),
                          ),
                        ],
                      );
                    } else if (!isWide || inSaveWorkspace) {
                      shell = contentColumn(withHeader: true);
                    } else if (fullWidthBar) {
                      shell = Column(
                        children: [
                          ...header,
                          Expanded(
                            child: Row(
                              children: [
                                sidebar,
                                Expanded(child: contentColumn(withHeader: false)),
                              ],
                            ),
                          ),
                        ],
                      );
                    } else {
                      shell = Row(
                        children: [
                          sidebar,
                          Expanded(child: contentColumn(withHeader: true)),
                        ],
                      );
                    }

                    return ColoredBox(
                      color: p.canvas,
                      child: useCompactRail
                          ? SafeArea(top: false, left: false, right: false, bottom: true, child: shell)
                          : SafeArea(
                              top: !Platform.isMacOS,
                              bottom: !showCompactBottomNav && !nativeChrome,
                              child: shell,
                            ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
    final hover = widget.incoming?.hover;
    if (hover == null) return page;
    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        ValueListenableBuilder<bool>(
          valueListenable: hover,
          builder: (context, active, _) {
            final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
            return IgnorePointer(
              child: AnimatedOpacity(
                opacity: active ? 1 : 0,
                duration: reduced ? Duration.zero : const Duration(milliseconds: 120),
                child: ColoredBox(
                  color: base.canvas.withValues(alpha: 0.86),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(GoldpinsIcons.download, size: 40, color: base.ink),
                        const SizedBox(height: 12),
                        Text(
                          (_viewingSave && _c.isOpen && !(_c.summary?.isPkmSession ?? true) && _c.editable && (_c.summary?.hasBox ?? false))
                              ? l10n.dropToImportPkm
                              : l10n.dropToOpen,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: base.ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildHubBody(BuildContext context) => switch (_destination) {
    AppDestination.modules => ModulesView(
      controller: _c,
      onOpenFile: _openFile,
      onOpenFolder: (Platform.isMacOS || Platform.isWindows || Platform.isLinux) ? _openFolder : null,
      onOpenRecent: _openRecent,
    ),
    AppDestination.cheats => const CheatsView(),
    AppDestination.settings => SettingsView(controller: _c, localeController: widget.localeController),
  };

  Widget _buildTopBar(
    BuildContext context, {
    required AppLocalizations l10n,
    required GoldpinsPalette p,
    required double leftInset,
    required double rightInset,
    required bool inSaveWorkspace,
    required SaveSummary? summary,
    required bool canEdit,
    required bool canSave,
    required List<StatusEntry> statuses,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 560;
    final veryNarrow = width < 380;
    final showNavHistory = (width - leftInset - rightInset) >= 260;
    final navBtnSize = narrow ? GoldpinsControlSize.sm : GoldpinsControlSize.md;
    final navIconSize = narrow ? GoldpinsMetrics.iconSm : GoldpinsMetrics.iconMd;
    final status = StatusIndicator(
      entries: statuses,
      tooltip: l10n.statusDetails,
      size: navBtnSize,
      iconSize: navIconSize,
    );
    return GlassSurface(
      padding: EdgeInsets.fromLTRB(leftInset, 8, rightInset, 8),
      child: SizedBox(
        height: GoldpinsMetrics.controlMd,
        child: Row(
          children: [
            if (inSaveWorkspace && summary != null) ...[
              if (showNavHistory) ...[
                GoldpinsIconButton(
                  tooltip: l10n.back,
                  size: navBtnSize,
                  iconSize: navIconSize,
                  icon: GoldpinsIcons.previous,
                  onPressed: _canNavBack ? _navBack : null,
                ),
                GoldpinsIconButton(
                  tooltip: l10n.forward,
                  size: navBtnSize,
                  iconSize: navIconSize,
                  icon: GoldpinsIcons.next,
                  onPressed: _canNavForward ? _navForward : null,
                ),
                SizedBox(width: narrow ? 4 : 8),
              ],
              Expanded(
                child: Row(
                  children: [
                    if (!veryNarrow)
                      if (GameTheme.forGame(summary.gameId, summary.generation).code case final String code
                          when code.isNotEmpty) ...[
                        CodeChip(code),
                        const SizedBox(width: 8),
                      ],
                    Flexible(
                      child: Text(
                        summary.gameName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, letterSpacing: 0.2, color: p.ink),
                      ),
                    ),
                    if (summary.generation > 0 && !narrow) ...[
                      const SizedBox(width: 8),
                      SilverPill(label: l10n.generationBadge(summary.generation), tone: PillTone.accent),
                    ],
                    if (!narrow && summary.trainerName != null && summary.trainerName!.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          [summary.trainerName!, if (summary.playTime != null) summary.playTime!].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tabular(TextStyle(fontSize: 12, color: p.inkSecondary)),
                        ),
                      ),
                    ],
                    if (!summary.editable) ...[
                      const SizedBox(width: 8),
                      if (narrow)
                        GoldpinsTooltip(
                          message: l10n.readOnlyBadge,
                          child: Semantics(
                            label: l10n.readOnlyBadge,
                            child: Icon(GoldpinsIcons.lock, size: 15, color: p.inkSecondary),
                          ),
                        )
                      else
                        SilverPill(label: l10n.readOnlyBadge, icon: GoldpinsIcons.lock, tone: PillTone.locked),
                    ] else if (_c.dirty) ...[
                      const SizedBox(width: 8),
                      if (narrow)
                        GoldpinsTooltip(
                          message: l10n.unsavedBadge,
                          child: Semantics(
                            label: l10n.unsavedBadge,
                            child: const StatusLed(state: LedState.active, size: 8),
                          ),
                        )
                      else
                        SilverPill(label: l10n.unsavedBadge, led: LedState.active, tone: PillTone.shiny),
                    ],
                  ],
                ),
              ),
              if (statuses.isNotEmpty) ...[status, const SizedBox(width: 4)],
              if (!narrow) ...[
                GoldpinsIconButton(
                  tooltip: l10n.undo,
                  size: GoldpinsControlSize.md,
                  iconSize: GoldpinsMetrics.iconMd,
                  icon: GoldpinsIcons.undo,
                  onPressed: canEdit && _c.canUndo ? _c.undo : null,
                ),
                GoldpinsIconButton(
                  tooltip: l10n.redo,
                  size: GoldpinsControlSize.md,
                  iconSize: GoldpinsMetrics.iconMd,
                  icon: GoldpinsIcons.redo,
                  onPressed: canEdit && _c.canRedo ? _c.redo : null,
                ),
              ],
              if (!narrow) const SizedBox(width: 8) else const SizedBox(width: 4),
              GoldpinsIconButton(
                tooltip: l10n.save,
                size: navBtnSize,
                iconSize: navIconSize,
                icon: GoldpinsIcons.save,
                color: canSave ? p.signalLine : p.inkSecondary,
                onPressed: canSave ? _c.save : null,
              ),
              SizedBox(width: narrow ? 4 : 8),
              GoldpinsIconButton(
                key: _moreMenuKey,
                tooltip: l10n.moreActions,
                size: navBtnSize,
                iconSize: navIconSize,
                icon: GoldpinsIcons.more,
                onPressed: _c.busy ? null : _showMoreMenu,
              ),
              SizedBox(width: narrow ? 2 : 4),
              GoldpinsIconButton(
                tooltip: l10n.closeSave,
                size: navBtnSize,
                iconSize: navIconSize,
                icon: GoldpinsIcons.power,
                color: p.danger,
                onPressed: _c.busy ? null : _close,
              ),
            ] else ...[
              Text(
                _destinationTitle(l10n, _destination).toUpperCase(),
                style: labelStyle(p.ink, size: 13, weight: FontWeight.w700).copyWith(letterSpacing: 2.6),
              ),
              const Spacer(),
              status,
            ],
          ],
        ),
      ),
    );
  }
}

/// Navigation entries shared by the sidebar and the bottom bar: destination, icon, label.
List<(AppDestination, IconData, String)> _navItems(AppLocalizations l10n) => [
  (AppDestination.modules, GoldpinsIcons.modules, l10n.navModules),
  (AppDestination.cheats, GoldpinsIcons.cheats, l10n.navCheats),
  (AppDestination.settings, GoldpinsIcons.settings, l10n.navSettings),
];

/// Light navigation rail; collapses to icons while a save is open.
class _AppShellSidebar extends StatelessWidget {
  const _AppShellSidebar({
    required this.compact,
    this.railWidth,
    required this.topInset,
    required this.destination,
    required this.viewingSave,
    required this.activeSummary,
    required this.dirty,
    required this.onSelect,
    required this.onResumeSave,
  });

  final bool compact;
  final double? railWidth;

  /// Space above the first entry; clears the macOS window buttons when the rail runs to the top edge.
  final double topInset;
  final AppDestination destination;
  final bool viewingSave;
  final SaveSummary? activeSummary;
  final bool dirty;
  final ValueChanged<AppDestination> onSelect;
  final VoidCallback onResumeSave;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return GoldpinsTheme(
      palette: GoldpinsPalette.of(context),
      child: Builder(
        builder: (context) {
          final p = GoldpinsPalette.of(context);
          final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          return AnimatedContainer(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            width: railWidth ?? (compact ? 64 : 224),
            decoration: BoxDecoration(color: p.rail),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: topInset),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
                  child: Column(
                    children: [
                      for (final (dest, icon, label) in _navItems(l10n)) ...[
                        _SidebarItem(
                          compact: compact,
                          icon: icon,
                          label: label,
                          selected: !viewingSave && destination == dest,
                          onTap: () => onSelect(dest),
                        ),
                        const SizedBox(height: 2),
                      ],
                    ],
                  ),
                ),
                if (activeSummary != null) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
                    child: GoldpinsTooltip(
                      message: activeSummary!.gameName,
                      child: TactilePress(
                        onTap: onResumeSave,
                        borderRadius: BorderRadius.zero,
                        pressScale: 0.99,
                        semanticLabel: activeSummary!.gameName,
                        builder: (context, hovered, _, _) => _NavPlate(
                          selected: viewingSave,
                          hovered: hovered,
                          compact: compact,
                          child: compact
                              ? Center(
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Icon(GoldpinsIcons.save, size: 19, color: viewingSave ? p.ink : p.inkSecondary),
                                      Positioned(
                                        right: -4,
                                        bottom: -2,
                                        child: StatusLed(state: dirty ? LedState.active : LedState.ready, size: 6),
                                      ),
                                    ],
                                  ),
                                )
                              : Row(
                                  children: [
                                    Icon(GoldpinsIcons.save, size: 18, color: viewingSave ? p.ink : p.inkSecondary),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        activeSummary!.gameName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.4,
                                          color: p.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    StatusLed(state: dirty ? LedState.active : LedState.ready, size: 7),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.compact,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final bool compact;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final fg = selected ? p.ink : p.inkSecondary;
    final child = TactilePress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      pressScale: 0.99,
      semanticLabel: label,
      builder: (context, hovered, _, _) => _NavPlate(
        selected: selected,
        hovered: hovered,
        compact: compact,
        child: compact
            ? Center(child: Icon(icon, fill: selected ? 1 : 0, size: GoldpinsMetrics.iconMd, color: fg))
            : Row(
                children: [
                  Icon(icon, fill: selected ? 1 : 0, size: GoldpinsMetrics.iconMd, color: fg),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected || hovered ? p.ink : p.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
    return compact ? GoldpinsTooltip(message: label, child: child) : child;
  }
}

class _CompactBottomNav extends StatelessWidget {
  const _CompactBottomNav({required this.destination, required this.onSelect});

  final AppDestination destination;
  final ValueChanged<AppDestination> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    return GoldpinsTheme(
      palette: p,
      child: DecoratedBox(
        decoration: BoxDecoration(color: p.rail),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              for (final (dest, icon, label) in _navItems(l10n))
                Expanded(
                  child: TactilePress(
                    onTap: () => onSelect(dest),
                    borderRadius: BorderRadius.zero,
                    pressScale: 0.98,
                    semanticLabel: label,
                    builder: (context, hovered, _, _) {
                      final active = destination == dest;
                      return Container(
                        height: 54,
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: active ? p.signalLine : const Color(0x00000000), width: 2),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, fill: active ? 1 : 0, size: 20, color: active ? p.ink : p.inkMuted),
                            const SizedBox(height: 3),
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                                color: active ? p.ink : p.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Navigation row: the selected row is a lifted paper plate; hover tints it.
class _NavPlate extends StatelessWidget {
  const _NavPlate({required this.selected, required this.hovered, required this.compact, required this.child});

  final bool selected;
  final bool hovered;
  final bool compact;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return HoverBox(
      state: selected,
      height: GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 36,
      padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
      decoration: BoxDecoration(
        color: selected ? p.surface : (hovered ? p.ink.withValues(alpha: 0.05) : p.ink.withValues(alpha: 0)),
        boxShadow: selected ? p.cardShadow() : null,
      ),
      child: child,
    );
  }
}
