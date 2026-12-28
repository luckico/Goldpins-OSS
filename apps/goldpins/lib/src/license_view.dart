// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'icons.dart';
import 'theme.dart';

/// Listed first; everything else in the registry follows alphabetically.
const _leading = ['Goldpins', 'PKHeX', 'PKHeX sprites', 'PokeAPI', 'PokeAPI sprites', 'libretro-database'];

/// The registry's packages with the full text of their licenses.
Future<Map<String, List<LicenseParagraph>>> _loadLicenses() async {
  final byName = <String, List<LicenseParagraph>>{};
  await for (final entry in LicenseRegistry.licenses) {
    final paragraphs = entry.paragraphs.toList();
    for (final name in entry.packages) {
      final list = byName.putIfAbsent(name, () => []);
      if (list.isNotEmpty) list.add(const LicenseParagraph('———', LicenseParagraph.centeredIndent));
      list.addAll(paragraphs);
    }
  }
  int rank(String name) {
    final i = _leading.indexOf(name);
    return i < 0 ? _leading.length : i;
  }

  final names = byName.keys.toList()
    ..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.toLowerCase().compareTo(b.toLowerCase());
    });
  return {for (final name in names) name: byName[name]!};
}

void showGoldpinsLicenses(BuildContext context) {
  showGoldpinsDialog<void>(context: context, maxWidth: 640, content: const _LicenseBrowser());
}

class _LicenseBrowser extends StatefulWidget {
  const _LicenseBrowser();

  @override
  State<_LicenseBrowser> createState() => _LicenseBrowserState();
}

class _LicenseBrowserState extends State<_LicenseBrowser> {
  final _licenses = _loadLicenses();
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final selected = _selected;
    return SizedBox(
      height: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (selected != null) ...[
                GoldpinsIconButton(
                  icon: GoldpinsIcons.back,
                  tooltip: l10n.back,
                  onPressed: () => setState(() => _selected = null),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  selected ?? l10n.openLicenses,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const GoldpinsDivider(),
          Expanded(
            child: FutureBuilder(
              future: _licenses,
              builder: (context, snapshot) {
                final licenses = snapshot.data;
                if (licenses == null) return const Center(child: GoldpinsSpinner());
                if (selected != null) return _text(licenses[selected]!, p);
                final names = licenses.keys.toList();
                return ListView.builder(
                  key: const PageStorageKey('licenses'),
                  itemCount: names.length,
                  itemBuilder: (context, i) => _row(names[i], p),
                );
              },
            ),
          ),
          const GoldpinsDivider(),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: GoldpinsButton(
              label: l10n.done,
              variant: GoldpinsButtonVariant.primary,
              size: GoldpinsControlSize.sm,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String name, GoldpinsPalette p) => TactilePress(
    onTap: () => setState(() => _selected = name),
    borderRadius: BorderRadius.zero,
    pressScale: 1,
    builder: (context, hovered, _, _) => Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      color: hovered ? p.ink.withValues(alpha: 0.06) : null,
      child: Row(
        children: [
          Expanded(
            child: Text(name, style: TextStyle(fontSize: 13.5, color: p.ink)),
          ),
          Icon(GoldpinsIcons.next, size: 14, color: p.inkMuted),
        ],
      ),
    ),
  );

  Widget _text(List<LicenseParagraph> paragraphs, GoldpinsPalette p) => ListView.builder(
    key: ValueKey(_selected),
    padding: const EdgeInsets.symmetric(vertical: 12),
    itemCount: paragraphs.length,
    itemBuilder: (context, i) {
      final paragraph = paragraphs[i];
      final centered = paragraph.indent == LicenseParagraph.centeredIndent;
      return Padding(
        padding: EdgeInsets.only(left: centered ? 0 : 16.0 * paragraph.indent, bottom: 8),
        child: Text(
          paragraph.text,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: TextStyle(fontSize: 12.5, height: 1.45, color: p.inkSecondary),
        ),
      );
    },
  );
}
