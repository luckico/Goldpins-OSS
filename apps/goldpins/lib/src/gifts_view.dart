// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';
import 'icons.dart';

/// SP-09 / F-25: Mystery Gift Wonder Card album (view, import, receive into box, delete).
class GiftsWorkspaceView extends StatefulWidget {
  const GiftsWorkspaceView({super.key, required this.controller});

  final SessionController controller;

  @override
  State<GiftsWorkspaceView> createState() => _GiftsWorkspaceViewState();
}

class _GiftsWorkspaceViewState extends State<GiftsWorkspaceView> {
  bool _supported = false;
  List<Map<String, Object?>> _gifts = const [];
  bool _loading = true;
  bool _error = false;
  int _rev = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant GiftsWorkspaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_rev != widget.controller.viewRevision) _load(silent: _gifts.isNotEmpty);
  }

  Future<void> _load({bool silent = false}) async {
    _rev = widget.controller.viewRevision;
    if (!silent) setState(() => _loading = true);
    try {
      final res = await widget.controller.getMysteryGifts();
      if (!mounted) return;
      setState(() {
        _supported = res['supported'] == true;
        _gifts = [for (final g in (res['gifts'] as List? ?? const [])) (g as Map).cast<String, Object?>()];
        _loading = false;
        _error = false;
      });
    } on Exception {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _importGift(int index) async {
    const anyFile = XTypeGroup(label: 'Mystery Gift', uniformTypeIdentifiers: ['public.data'], mimeTypes: ['*/*']);
    final file = await openFile(acceptedTypeGroups: const [anyFile]);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    final ext = p.extension(file.name);
    final res = await widget.controller.importMysteryGift(index, bytes, extension: ext);
    if (res != null && mounted) _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pal = GoldpinsPalette.of(context);
    final editable = widget.controller.editable && !widget.controller.busy;

    if (_loading && _gifts.isEmpty) {
      return const Center(child: GoldpinsSpinner(size: 22));
    }
    if (_error && _gifts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(GoldpinsIcons.error, size: GoldpinsMetrics.iconXl, color: pal.danger),
              const SizedBox(height: 12),
              Text(l10n.errorGeneric, textAlign: TextAlign.center, style: TextStyle(color: pal.inkSecondary)),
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
    if (!_supported) {
      return Center(child: Text(l10n.giftsUnsupported, style: TextStyle(color: pal.inkMuted)));
    }

    final firstEmpty = _gifts.indexWhere((g) => g['empty'] == true);

    final compact = GoldpinsMetrics.isCompact(context);
    final padH = compact ? 12.0 : 16.0;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(padH, 12, padH, 8),
          child: InstrumentHeader(
            title: l10n.workspaceTabGifts,
            trailing: editable
                ? GoldpinsButton(
                    label: l10n.importGiftFile,
                    icon: GoldpinsIcons.file,
                    variant: GoldpinsButtonVariant.secondary,
                    size: GoldpinsControlSize.sm,
                    onPressed: () => _importGift(firstEmpty >= 0 ? firstEmpty : 0),
                  )
                : null,
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(padH, 4, padH, 16),
            itemCount: _gifts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final g = _gifts[i];
              final idx = g['index'] as int;
              final empty = g['empty'] == true;
              if (empty) {
                return DecoratedBox(
                  decoration: BoxDecoration(color: pal.field),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 40,
                          child: Text('#${idx + 1}', style: tabular(TextStyle(fontSize: 12, color: pal.inkMuted))),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(l10n.emptySlot, style: TextStyle(fontSize: 13, color: pal.inkMuted))),
                        if (editable)
                          GoldpinsButton(
                            label: l10n.importGiftFile,
                            variant: GoldpinsButtonVariant.ghost,
                            size: GoldpinsControlSize.sm,
                            onPressed: () => _importGift(idx),
                          ),
                      ],
                    ),
                  ),
                );
              }

              final title = (g['title'] as String?)?.isNotEmpty == true
                  ? g['title'] as String
                  : (g['species_name'] as String? ?? g['item_name'] as String? ?? l10n.workspaceTabGifts);
              final isPkm = g['is_pokemon'] == true;

              return SilverCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: g['sprite'] is String
                          ? SpriteImage(g['sprite'] as String, fallback: g['sprite_fallback'] as String?)
                          : Center(child: Icon(GoldpinsIcons.gift, size: GoldpinsMetrics.iconXl, color: pal.accent)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.ink)),
                          const SizedBox(height: 4),
                          Text(
                            '#${g['card_id'] ?? idx} · ${g['gift_type'] ?? ''}',
                            style: tabular(TextStyle(fontSize: 12, color: pal.inkSecondary)),
                          ),
                        ],
                      ),
                    ),
                    if (editable && isPkm)
                      Flexible(
                        flex: 0,
                        child: GoldpinsButton(
                          label: l10n.receiveGift,
                          variant: GoldpinsButtonVariant.secondary,
                          size: GoldpinsControlSize.sm,
                          onPressed: () => widget.controller.receiveMysteryGift(idx),
                        ),
                      ),
                    if (editable) ...[
                      const SizedBox(width: 8),
                      GoldpinsIconButton(
                        tooltip: l10n.delete,
                        size: GoldpinsControlSize.sm,
                        icon: GoldpinsIcons.delete,
                        color: pal.danger,
                        onPressed: () async {
                          final r = await widget.controller.deleteMysteryGift(idx);
                          if (r != null && mounted) _load(silent: true);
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
