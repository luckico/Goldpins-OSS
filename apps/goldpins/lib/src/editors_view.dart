// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'form_files.dart';
import 'form_labels.dart';
import 'form_view.dart';
import 'icons.dart';
import 'session.dart';
import 'theme.dart';

/// F-23: the save's game-specific editors (raids, poffins, O-Powers...) and its raw save blocks.
class SaveEditorsSection extends StatefulWidget {
  const SaveEditorsSection({super.key, required this.controller});
  final SessionController controller;

  @override
  State<SaveEditorsSection> createState() => _SaveEditorsSectionState();
}

class _SaveEditorsSectionState extends State<SaveEditorsSection> {
  List<Map<String, Object?>> _editors = const [];
  Choices? _choices;
  String? _selected;
  bool _loading = true;
  bool _error = false;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onSessionChanged);
    _rev = widget.controller.viewRevision;
    _load();
  }

  @override
  void didUpdateWidget(covariant SaveEditorsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onSessionChanged);
      widget.controller.addListener(_onSessionChanged);
      _rev = widget.controller.viewRevision;
      _load();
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
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final list = await widget.controller.listEditors();
      final ch = await widget.controller.choices();
      if (!mounted) return;
      final keep = _selected != null && list.any((e) => e['id'] == _selected);
      setState(() {
        _editors = list;
        _choices = ch;
        _selected = keep ? _selected : (list.isEmpty ? null : list.first['id'] as String);
        _loading = false;
        _error = false;
      });
    } on Object {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  String _title(AppLocalizations l10n, Map<String, Object?> e) =>
      sectionTitle(l10n, e['title'] as String, e['text'] as String?);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOut,
      child: _loading
          ? const KeyedSubtree(key: ValueKey('editors-skeleton'), child: _EditorsSkeleton())
          : KeyedSubtree(key: const ValueKey('editors-ready'), child: _buildReady(context, l10n, p)),
    );
  }

  Widget _buildReady(BuildContext context, AppLocalizations l10n, GoldpinsPalette p) {
    if (_error && _editors.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(GoldpinsIcons.error, size: GoldpinsMetrics.iconXl, color: p.danger),
              const SizedBox(height: 12),
              Text(l10n.errorGeneric, textAlign: TextAlign.center, style: TextStyle(color: p.inkSecondary)),
              const SizedBox(height: 12),
              GoldpinsButton(
                label: l10n.refresh,
                icon: GoldpinsIcons.refresh,
                variant: GoldpinsButtonVariant.secondary,
                size: GoldpinsControlSize.md,
                onPressed: _load,
              ),
            ],
          ),
        ),
      );
    }
    if (_editors.isEmpty) {
      return Center(child: Text(l10n.editorsEmpty, style: TextStyle(color: p.inkMuted)));
    }
    final c = widget.controller;
    final id = _selected!;
    final isBlock = id.startsWith('block:');
    final games = [for (final e in _editors) if (!(e['id'] as String).startsWith('block:')) e];
    final blocks = [for (final e in _editors) if ((e['id'] as String).startsWith('block:')) e];

    final form = EngineFormView(
      key: ValueKey('editor-$id'),
      load: () => c.getEditor(id),
      save: (changes) => c.setEditor(id, changes),
      editable: c.editable && !c.busy,
      choices: _choices,
      hint: isBlock ? l10n.editorsBlocksHint : null,
      revision: c.viewRevision,
      handlers: FormFileHandlers(
        act: (a) => c.editorAction(id, a),
        export: (f) => c.editorExport(id, f),
        import: (f, data) => c.editorImport(id, f, data),
        importImage: (f, rgba, w, h) => c.editorImportImage(id, f, rgba, w, h),
      ),
    );

    if (GoldpinsMetrics.isCompact(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: GoldpinsSelect<String>(
              value: id,
              options: [
                for (final e in games) (e['id'] as String, _title(l10n, e)),
                for (final e in blocks) (e['id'] as String, '${l10n.editorsGroupBlocks} · ${_title(l10n, e)}'),
              ],
              onChanged: (v) => setState(() => _selected = v),
            ),
          ),
          Expanded(child: form),
        ],
      );
    }

    Widget item(Map<String, Object?> e) {
      final eid = e['id'] as String;
      final selected = eid == id;
      return TactilePress(
        onTap: () => setState(() => _selected = eid),
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticLabel: _title(l10n, e),
        builder: (context, hovered, pressed, focused) => HoverBox(
          state: selected,
          constraints: BoxConstraints(minHeight: GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 32),
          alignment: Alignment.centerLeft,
          padding: EdgeInsets.only(left: selected ? 9 : 12, right: 12),
          decoration: BoxDecoration(
            color: selected
                ? p.field
                : (hovered ? p.fieldHover : p.field.withValues(alpha: 0)),
            border: selected ? Border(left: BorderSide(color: p.signalLine, width: 3)) : null,
          ),
          child: Text(
            _title(l10n, e),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: p.ink),
          ),
        ),
      );
    }

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Text(text.toUpperCase(), style: labelStyle(p.inkSecondary, size: 10.5, weight: FontWeight.w600)),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final railWidth = (constraints.maxWidth * 0.27).clamp(132.0, 228.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: p.rail,
              child: SizedBox(
                width: railWidth,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    if (games.isNotEmpty) ...[header(l10n.editorsGroupGame), for (final e in games) item(e)],
                    if (blocks.isNotEmpty) ...[header(l10n.editorsGroupBlocks), for (final e in blocks) item(e)],
                  ],
                ),
              ),
            ),
            Expanded(child: form),
          ],
        );
      },
    );
  }
}

class _EditorsSkeleton extends StatelessWidget {
  const _EditorsSkeleton();

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    if (GoldpinsMetrics.isCompact(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GoldpinsShimmer(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: GoldpinsSkeletonBar(height: GoldpinsMetrics.controlMd),
            ),
          ),
          const Expanded(child: GoldpinsFormSkeleton()),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final railWidth = (constraints.maxWidth * 0.27).clamp(132.0, 228.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GoldpinsShimmer(
              child: Container(
                width: railWidth,
                color: p.rail,
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const GoldpinsSkeletonBar(width: 72, height: 12),
                    const SizedBox(height: 12),
                    for (var i = 0; i < 7; i++) ...[
                      GoldpinsSkeletonBar(height: GoldpinsMetrics.controlSm),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
            const Expanded(child: GoldpinsFormSkeleton()),
          ],
        );
      },
    );
  }
}
