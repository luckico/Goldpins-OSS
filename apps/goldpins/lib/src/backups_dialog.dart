// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'locale_controller.dart';
import 'store/safe_write.dart';
import 'theme.dart';
import 'icons.dart';

/// Lists backups of the open save (F-04). Returns the one to restore after confirmation.
Future<SaveBackup?> showBackupsDialog(BuildContext context, List<SaveBackup> backups) async {
  final l10n = AppLocalizations.of(context);
  final p = GoldpinsPalette.of(context);
  final date = DateFormat.yMMMd(AppLocaleController.intlDateLocale(Localizations.localeOf(context))).add_jms();

  final chosen = await showGoldpinsDialog<SaveBackup>(
    context: context,
    title: l10n.backups,
    maxWidth: 440,
    content: backups.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(l10n.noBackups, style: TextStyle(fontSize: 13, color: p.inkSecondary)),
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: backups.length,
              separatorBuilder: (_, _) => const Padding(
                padding: EdgeInsets.symmetric(vertical: 2),
                child: GoldpinsDivider(),
              ),
              itemBuilder: (ctx, i) {
                final b = backups[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Icon(GoldpinsIcons.history, size: GoldpinsMetrics.iconMd, color: p.inkSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          date.format(b.created),
                          style: tabular(TextStyle(fontSize: 13, color: p.ink)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GoldpinsButton(
                        label: l10n.restore,
                        variant: GoldpinsButtonVariant.secondary,
                        size: GoldpinsControlSize.sm,
                        onPressed: () => Navigator.of(ctx).pop(b),
                      ),
                    ],
                  ),
                );
              },
            ),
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
  if (chosen == null || !context.mounted) return null;

  final ok = await showGoldpinsDialog<bool>(
    context: context,
    title: l10n.restore,
    content: Text(l10n.restoreConfirm, style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.4)),
    actions: [
      GoldpinsButton(
        label: l10n.cancel,
        variant: GoldpinsButtonVariant.ghost,
        size: GoldpinsControlSize.sm,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      GoldpinsButton(
        label: l10n.restore,
        variant: GoldpinsButtonVariant.danger,
        size: GoldpinsControlSize.sm,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  return ok == true ? chosen : null;
}
