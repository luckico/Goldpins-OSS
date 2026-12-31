// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart' show SelectableText;
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'direct_update.dart';
import 'direct_update_dialog.dart';
import 'license_view.dart';
import 'controls.dart';
import 'locale_controller.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';

/// Unified Settings & About view (F-31, F-33).
class SettingsView extends StatelessWidget {
  const SettingsView({super.key, required this.controller, this.localeController});

  final SessionController controller;
  final AppLocaleController? localeController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final lc = localeController;
    final commit = controller.engineInfo?.upstreamCommit;
    final shortCommit = commit != null && commit.length > 10 ? commit.substring(0, 10) : commit;

    return DotGridBackdrop(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: ListView(
            padding: GoldpinsMetrics.pagePadding(context),
            children: [
              if (lc != null) ...[
                InstrumentHeader(title: l10n.language),
                const SizedBox(height: GoldpinsMetrics.gapMd),
                SilverCard(
                  padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                  child: ListenableBuilder(
                    listenable: lc,
                    builder: (context, _) {
                      final activeLocale = Localizations.localeOf(context);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 280),
                            child: GoldpinsSelect<String?>(
                              value: lc.localeCode,
                              semanticLabel: l10n.language,
                              options: [
                                (null, l10n.languageSystem),
                                for (final lang in AppLocaleController.supportedLanguages) (lang.code, lang.nativeName),
                              ],
                              onChanged: (code) => lc.setLocale(
                                code == null
                                    ? null
                                    : AppLocaleController.supportedLanguages.firstWhere((l) => l.code == code).locale,
                              ),
                            ),
                          ),
                          if (AppLocaleController.gameDataFallsBackToEnglish(activeLocale)) ...[
                            const SizedBox(height: 8),
                            Text(
                              l10n.languageGameDataEnglishHint,
                              style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: GoldpinsMetrics.gapXl),
                InstrumentHeader(title: l10n.appearance),
                const SizedBox(height: GoldpinsMetrics.gapMd),
                SilverCard(
                  padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                  child: ListenableBuilder(
                    listenable: lc,
                    builder: (context, _) => Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: GoldpinsSelect<AppAppearance>(
                          value: lc.appearance,
                          semanticLabel: l10n.appearance,
                          options: [
                            (AppAppearance.system, l10n.appearanceSystem),
                            (AppAppearance.light, l10n.appearanceLight),
                            (AppAppearance.dark, l10n.appearanceDark),
                          ],
                          onChanged: lc.setAppearance,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: GoldpinsMetrics.gapXl),
              ],

              if (lc != null) ...[
                InstrumentHeader(title: l10n.backups),
                const SizedBox(height: GoldpinsMetrics.gapMd),
                SilverCard(
                  padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                  child: ListenableBuilder(
                    listenable: lc,
                    builder: (context, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 280),
                          child: GoldpinsSelect<int>(
                            value: lc.backupKeep,
                            semanticLabel: l10n.backupKeepLabel,
                            options: [
                              for (final n in AppLocaleController.backupKeepOptions)
                                (n, n == 0 ? l10n.backupKeepAll : l10n.backupKeepCount(n)),
                            ],
                            onChanged: lc.setBackupKeep,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(l10n.backupKeepHint, style: TextStyle(fontSize: 12.5, color: p.inkSecondary)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: GoldpinsMetrics.gapXl),
              ],

              InstrumentHeader(title: l10n.about),
              const SizedBox(height: GoldpinsMetrics.gapMd),
              SilverCard(
                padding: const EdgeInsets.all(GoldpinsMetrics.cardPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(l10n.aboutLegal, style: TextStyle(fontSize: 13, color: p.ink)),
                        ),
                        const SizedBox(width: 12),
                        const SilverPill(label: kAppVersion),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.aboutUnofficial, style: TextStyle(fontSize: 12.5, color: p.inkSecondary)),
                    const SizedBox(height: 4),
                    Text(l10n.aboutCredit, style: TextStyle(fontSize: 12.5, color: p.inkSecondary)),
                    const SizedBox(height: 4),
                    Text(l10n.aboutPokeapi, style: TextStyle(fontSize: 12.5, color: p.inkSecondary)),
                    if (shortCommit != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        l10n.aboutUpstream(shortCommit),
                        style: monoTabular(TextStyle(fontSize: 12, color: p.inkMuted)),
                      ),
                    ],
                    const SizedBox(height: 8),
                    SelectableText(
                      l10n.aboutSource('https://github.com/luckico/Goldpins-OSS'),
                      style: monoTabular(TextStyle(fontSize: 12, color: p.inkMuted)),
                    ),
                    const SizedBox(height: 16),
                    if (kDirectUpdateEnabled && lc != null) ...[
                      ListenableBuilder(
                        listenable: lc,
                        builder: (context, _) => GoldpinsSwitchRow(
                          label: l10n.updateAutoCheck,
                          value: lc.autoCheckUpdates,
                          onChanged: lc.setAutoCheckUpdates,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GoldpinsButton(
                          label: l10n.openLicenses,
                          variant: GoldpinsButtonVariant.secondary,
                          size: GoldpinsControlSize.md,
                          onPressed: () => showGoldpinsLicenses(context),
                        ),
                        if (kDirectUpdateEnabled)
                          GoldpinsButton(
                            label: l10n.updateCheck,
                            variant: GoldpinsButtonVariant.secondary,
                            size: GoldpinsControlSize.md,
                            onPressed: () => showDirectUpdateDialog(context),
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
