// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'icons.dart';
import 'session.dart';
import 'theme.dart';

/// Asks which save to open from a file that holds several (a GameCube memory card, K-24).
Future<String?> showSaveEntryDialog(BuildContext context, List<SaveEntryChoice> choices) {
  final l10n = AppLocalizations.of(context);
  final p = GoldpinsPalette.of(context);
  return showGoldpinsDialog<String>(
    context: context,
    title: l10n.chooseSaveTitle,
    maxWidth: 400,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.chooseSaveMessage, style: TextStyle(fontSize: 13, color: p.inkSecondary, height: 1.4)),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: choices.length,
            itemBuilder: (ctx, i) {
              final c = choices[i];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(GoldpinsIcons.memory, size: GoldpinsMetrics.iconMd, color: p.inkSecondary),
                    const SizedBox(width: 12),
                    Expanded(child: Text(c.title, style: TextStyle(fontSize: 13.5, color: p.ink))),
                    const SizedBox(width: 8),
                    GoldpinsButton(
                      label: l10n.openEntry,
                      variant: GoldpinsButtonVariant.secondary,
                      size: GoldpinsControlSize.sm,
                      onPressed: () => Navigator.of(ctx).pop(c.entry),
                    ),
                  ],
                ),
              );
            },
          ),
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
}
