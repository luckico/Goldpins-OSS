// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'icons.dart';
import 'session.dart';
import 'store/zip_writer.dart';
import 'theme.dart';
import 'widgets.dart';

/// K-31: Pokémon gathered from other files and folders (single Pokémon files, other saves), searchable and
/// copyable into this save; and every box exported as single-Pokémon files in one archive.
///
/// The list lives here, not in the engine, so undo and reopening keep it.
class PokemonLibraryView extends StatefulWidget {
  const PokemonLibraryView({super.key, required this.controller, required this.currentBox, required this.list});

  final SessionController controller;
  final int currentBox;

  /// Kept by the save page so switching tabs keeps what was gathered.
  final PokemonLibraryList list;

  @override
  State<PokemonLibraryView> createState() => _PokemonLibraryViewState();
}

/// Largest file read when gathering a folder; bigger files are not Pokémon or saves.
const _maxFileBytes = 16 * 1024 * 1024;

/// Bytes sent to the engine per call while reading a folder.
const _batchBytes = 8 * 1024 * 1024;

/// Gathered Pokémon, one entry per distinct Pokémon (engine `key`).
class PokemonLibraryList {
  final List<Map<String, Object?>> items = [];
  final Set<String> keys = {};
}

class _PokemonLibraryViewState extends State<PokemonLibraryView> {
  List<Map<String, Object?>> get _items => widget.list.items;
  Set<String> get _keys => widget.list.keys;
  String _query = '';
  bool _shinyOnly = false;
  bool _usableOnly = false;
  bool _reading = false;
  int _filesRead = 0;

  static bool get _canPickFolder => Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  Future<void> _addFiles() async {
    const anyFile = XTypeGroup(label: 'Pokémon', uniformTypeIdentifiers: ['public.data'], mimeTypes: ['*/*']);
    final files = await openFiles(acceptedTypeGroups: const [anyFile]);
    if (files.isEmpty || !mounted) return;
    await _read([
      for (final f in files) (f.name, () => f.readAsBytes()),
    ]);
  }

  Future<void> _addFolder() async {
    final dir = await getDirectoryPath();
    if (dir == null || !mounted) return;
    final entries = <(String, Future<Uint8List> Function())>[];
    try {
      await for (final e in Directory(dir).list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        final len = await e.length();
        if (len == 0 || len > _maxFileBytes) continue;
        entries.add((p.relative(e.path, from: dir), () => e.readAsBytes()));
      }
    } on FileSystemException catch (e) {
      debugPrint('folder listing stopped: ${e.osError?.errorCode}');
    }
    if (!mounted) return;
    await _read(entries);
  }

  Future<void> _read(List<(String, Future<Uint8List> Function())> entries) async {
    setState(() {
      _reading = true;
      _filesRead = 0;
    });
    var added = 0, skipped = 0;
    final batch = <(String, Uint8List)>[];
    var size = 0;
    Future<void> flush() async {
      if (batch.isEmpty) return;
      final res = await widget.controller.libraryRead(List.of(batch));
      batch.clear();
      size = 0;
      skipped += (res['skipped'] as int?) ?? 0;
      for (final i in (res['items'] as List? ?? const [])) {
        final item = (i as Map).cast<String, Object?>();
        if (_keys.add(item['key'] as String)) {
          _items.add(item);
          added++;
        }
      }
    }

    try {
      for (final (name, read) in entries) {
        Uint8List bytes;
        try {
          bytes = await read();
        } on FileSystemException {
          skipped++;
          continue;
        }
        batch.add((name, bytes));
        size += bytes.length;
        if (size >= _batchBytes) await flush();
        if (!mounted) return;
        setState(() => _filesRead++);
      }
      await flush();
    } on Object catch (e) {
      debugPrint('library read failed: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() => _reading = false);
    final l10n = AppLocalizations.of(context);
    showGoldpinsToast(context, l10n.libraryAdded(added, skipped));
  }

  Future<void> _exportBoxes({required bool all}) async {
    final c = widget.controller;
    try {
      final files = await c.exportBoxes(box: all ? null : widget.currentBox);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      if (files.isEmpty) {
        showGoldpinsToast(context, l10n.libraryNothingToExport);
        return;
      }
      final zip = ZipWriter();
      for (final (name, data) in files) {
        zip.add(name, data);
      }
      final base = p.basenameWithoutExtension(c.source?.displayName ?? 'Boxes');
      final loc = await getSaveLocation(suggestedName: all ? '$base.zip' : '$base ${widget.currentBox + 1}.zip');
      if (loc == null) return;
      await XFile.fromData(zip.finish()).saveTo(loc.path);
      c.reportExported();
    } on Object catch (e) {
      debugPrint('box export failed: ${e.runtimeType}');
    }
  }

  bool _matches(Map<String, Object?> e, String q) {
    if (_shinyOnly && e['shiny'] != true) return false;
    if (_usableOnly && e['compatible'] != true) return false;
    if (q.isEmpty) return true;
    for (final k in const ['species_name', 'nickname', 'ot', 'source']) {
      if ((e[k] as String? ?? '').toLowerCase().contains(q)) return true;
    }
    return '${e['species']}' == q;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pal = GoldpinsPalette.of(context);
    final c = widget.controller;
    final editable = c.editable && !c.busy;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final e in _items)
        if (_matches(e, q)) e,
    ];

    final padH = GoldpinsMetrics.isCompact(context) ? 12.0 : 16.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(padH, 12, padH, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GoldpinsButton(
                label: l10n.libraryAddFiles,
                icon: GoldpinsIcons.file,
                size: GoldpinsControlSize.sm,
                onPressed: _reading ? null : _addFiles,
              ),
              if (_canPickFolder)
                GoldpinsButton(
                  label: l10n.libraryAddFolder,
                  icon: GoldpinsIcons.openFolder,
                  size: GoldpinsControlSize.sm,
                  onPressed: _reading ? null : _addFolder,
                ),
              if (_items.isNotEmpty)
                GoldpinsButton(
                  label: l10n.libraryClear,
                  variant: GoldpinsButtonVariant.ghost,
                  size: GoldpinsControlSize.sm,
                  onPressed: _reading
                      ? null
                      : () => setState(() {
                          _items.clear();
                          _keys.clear();
                        }),
                ),
              const SizedBox(width: 8),
              GoldpinsButton(
                label: l10n.libraryExportAllBoxes,
                icon: GoldpinsIcons.export,
                size: GoldpinsControlSize.sm,
                variant: GoldpinsButtonVariant.ghost,
                onPressed: () => _exportBoxes(all: true),
              ),
              GoldpinsButton(
                label: l10n.libraryExportBox(widget.currentBox + 1),
                icon: GoldpinsIcons.export,
                size: GoldpinsControlSize.sm,
                variant: GoldpinsButtonVariant.ghost,
                onPressed: () => _exportBoxes(all: false),
              ),
            ],
          ),
        ),
        if (_items.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(padH, 0, padH, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: GoldpinsTextField(
                    pill: true,
                    showClear: true,
                    hintText: l10n.librarySearchHint,
                    prefixIcon: GoldpinsIcons.search,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                GoldpinsChip(
                  label: l10n.libraryShinyOnly,
                  icon: GoldpinsIcons.shiny,
                  height: GoldpinsMetrics.controlMd,
                  selected: _shinyOnly,
                  onSelected: (v) => setState(() => _shinyOnly = v),
                ),
                GoldpinsChip(
                  label: l10n.libraryUsableOnly,
                  height: GoldpinsMetrics.controlMd,
                  selected: _usableOnly,
                  onSelected: (v) => setState(() => _usableOnly = v),
                ),
                SilverPill(label: '${shown.length} / ${_items.length}'),
              ],
            ),
          ),
        const GoldpinsDivider(),
        Expanded(
          child: _reading && _items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GoldpinsSpinner(size: 22),
                      const SizedBox(height: 10),
                      Text(l10n.libraryReading(_filesRead), style: TextStyle(fontSize: 12, color: pal.inkMuted)),
                    ],
                  ),
                )
              : _items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _canPickFolder ? l10n.libraryEmpty : l10n.libraryEmptyFiles,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: pal.inkMuted),
                    ),
                  ),
                )
              : shown.isEmpty
              ? Center(child: Text(l10n.noResults, style: TextStyle(color: pal.inkMuted)))
              : ListView.separated(
                  padding: EdgeInsets.all(GoldpinsMetrics.isCompact(context) ? 12 : 16),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, i) => _row(context, shown[i], editable),
                ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, Map<String, Object?> e, bool editable) {
    final l10n = AppLocalizations.of(context);
    final pal = GoldpinsPalette.of(context);
    final name = e['species_name'] as String? ?? '';
    final nick = e['nickname'] as String? ?? '';
    final where = e['where'] as String? ?? '';
    final usable = e['compatible'] == true;
    return SilverCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 56, height: 48, child: SpriteImage(e['sprite'] as String? ?? 'b_0', maxScale: 1)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        nick.isNotEmpty && nick != name ? '$nick ($name)' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: pal.ink),
                      ),
                    ),
                    if (e['shiny'] == true) ...[
                      const SizedBox(width: 4),
                      GoldpinsTooltip(
                        message: l10n.shiny,
                        child: Semantics(
                          label: l10n.shiny,
                          child: Icon(GoldpinsIcons.shiny, size: GoldpinsMetrics.iconXs, color: pal.shiny),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      e['egg'] == true ? l10n.egg : l10n.levelShort(e['level'] as int? ?? 0),
                      style: tabular(TextStyle(fontSize: 12, color: pal.inkSecondary)),
                    ),
                  ],
                ),
                Text(
                  [
                    if ((e['ot'] as String? ?? '').isNotEmpty) e['ot'] as String,
                    where.isEmpty ? e['source'] as String? ?? '' : '${e['source']} · $where',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: pal.inkMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GoldpinsButton(
            label: usable ? l10n.libraryAddToBox : l10n.libraryNotUsable,
            icon: usable ? GoldpinsIcons.add : null,
            size: GoldpinsControlSize.sm,
            variant: GoldpinsButtonVariant.secondary,
            onPressed: editable && usable ? () => widget.controller.libraryTake(e['data'] as String) : null,
          ),
        ],
      ),
    );
  }
}
