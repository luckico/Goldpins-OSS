// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../controls.dart';
import '../icons.dart';
import '../theme.dart';
import '../widgets.dart';
import 'cheat_library.dart';
import 'name_translator.dart';
import 'region_names.dart';
import 'system_logo.dart';

/// Browses the bundled cheat codes: system, then game, then its codes. Two panes when there is room.
class CheatsView extends StatefulWidget {
  const CheatsView({super.key, this.library});

  final CheatLibrary? library;

  @override
  State<CheatsView> createState() => _CheatsViewState();
}

/// The same side inset as every other page, so content lines up under the title bar.
double _sidePad(BuildContext context) => GoldpinsMetrics.sidePadFor(context);

String _regionLine(AppLocalizations l10n, CheatGame g) =>
    g.regions.map((r) => regionLabel(l10n, r)).join(l10n.cheatsRegionSeparator);

String _subtitle(AppLocalizations l10n, CheatGame g) =>
    [_regionLine(l10n, g), g.variant].where((s) => s.isNotEmpty).join(' ');

/// One pack per app run, so leaving the page does not read it again.
final _bundled = CheatLibrary();

class _CheatsViewState extends State<CheatsView> {
  late final CheatLibrary _library = widget.library ?? _bundled;
  CheatSystemId _system = CheatSystemId.nds;
  late Future<List<CheatGame>> _games = _library.games(_system);
  String _query = '';
  String? _region;
  CheatGame? _game;
  Future<List<CheatList>>? _lists;

  // Derived from the loaded games; recomputed only when they, the query or the region change.
  List<CheatGame>? _source;
  List<CheatGame> _shown = const [];
  List<String> _regions = const [];
  String _shownFor = '';

  List<CheatGame> _filter(List<CheatGame> all) {
    if (!identical(all, _source)) {
      final counts = <String, int>{};
      for (final g in all) {
        for (final r in g.regions) {
          counts.update(r, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      _regions = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    }
    final key = '$_region\n$_query';
    if (!identical(all, _source) || key != _shownFor) {
      _source = all;
      _shownFor = key;
      _shown = [
        for (final g in all)
          if ((_region == null || g.regions.contains(_region)) && g.matches(_query)) g,
      ];
    }
    return _shown;
  }

  void _selectSystem(CheatSystemId system) => setState(() {
    _system = system;
    _games = _library.games(system);
    _region = null;
    _game = null;
    _lists = null;
  });

  void _selectGame(CheatGame? game) => setState(() {
    _game = game;
    _lists = game == null ? null : _library.lists(_system, game);
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final wide = c.maxWidth >= 760;
      final game = _game;
      if (!wide && game != null) return _detail(game, back: true);
      if (!wide) return _browser();
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 390, child: _browser()),
          Expanded(
            child: game == null ? _message(AppLocalizations.of(context).cheatsPickGame) : _detail(game, back: false),
          ),
        ],
      );
    },
  );

  Widget _message(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: GoldpinsPalette.of(context).inkMuted),
      ),
    ),
  );

  Widget _browser() {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final side = _sidePad(context);
    return FutureBuilder(
      future: _games,
      builder: (context, snapshot) {
        final all = snapshot.connectionState == ConnectionState.done ? snapshot.data : null;
        final shown = all == null ? const <CheatGame>[] : _filter(all);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, GoldpinsMetrics.topPadFor(context), side, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in CheatSystemId.values)
                        GoldpinsChip(
                          label: s.label,
                          leading: SystemLogo(s),
                          selected: s == _system,
                          onSelected: (_) => _selectSystem(s),
                        ),
                    ],
                  ),
                  GoldpinsTextField(
                    hintText: l10n.cheatsSearchGames,
                    prefixIcon: GoldpinsIcons.search,
                    showClear: true,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  GoldpinsSelect<String?>(
                    value: _region,
                    semanticLabel: l10n.cheatsRegionAll,
                    options: [(null, l10n.cheatsRegionAll), for (final r in _regions) (r, regionLabel(l10n, r))],
                    onChanged: (v) => setState(() => _region = v),
                  ),
                  if (all != null)
                    Text(l10n.cheatsGameCount(shown.length), style: TextStyle(fontSize: 12, color: p.inkMuted)),
                ],
              ),
            ),
            Expanded(
              child: snapshot.hasError
                  ? _message(l10n.cheatsLoadFailed)
                  : all == null
                  ? const Center(child: GoldpinsSpinner())
                  : shown.isEmpty
                  ? _message(l10n.cheatsNoResults)
                  : ListView.builder(
                      key: PageStorageKey('cheat-games-${_system.name}'),
                      itemCount: shown.length,
                      // Rows share one height, so a jump through thousands of them costs nothing.
                      prototypeItem: _gameRow(shown.first),
                      itemBuilder: (context, i) => _gameRow(shown[i]),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _gameRow(CheatGame g) {
    final p = GoldpinsPalette.of(context);
    final selected = identical(g, _game);
    final l10n = AppLocalizations.of(context);
    // With one region picked, saying it on every row is noise: the row is then one line.
    final subtitle = _region == null ? _subtitle(l10n, g) : null;
    final side = _sidePad(context);
    return Semantics(
      selected: selected,
      child: TactilePress(
        onTap: () => _selectGame(g),
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        builder: (context, hovered, _, _) => HoverBox(
          state: selected,
          constraints: BoxConstraints(minHeight: GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 0),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
          decoration: BoxDecoration(color: selected ? p.accentSoft : (hovered ? p.field : null)),
        child: Row(
          children: [
            Expanded(
              child: subtitle == null
                  ? Row(
                      children: [
                        Flexible(
                          child: Text(
                            g.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, color: p.ink),
                          ),
                        ),
                        if (g.variant.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130),
                            child: Text(
                              g.variant,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                            ),
                          ),
                        ],
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, color: p.ink),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 8),
            Text('${g.count}', style: monoTabular(TextStyle(fontSize: 12, color: p.inkMuted))),
          ],
        ),
      ),
    ),
    );
  }

  Widget _detail(CheatGame game, {required bool back}) => _GameCheats(
    key: ValueKey('${_system.name}/${game.name}'),
    game: game,
    lists: _lists!,
    library: _library,
    onBack: back ? () => _selectGame(null) : null,
  );
}

class _GameCheats extends StatefulWidget {
  const _GameCheats({super.key, required this.game, required this.lists, required this.library, required this.onBack});

  final CheatLibrary library;

  final CheatGame game;
  final Future<List<CheatList>> lists;
  final VoidCallback? onBack;

  @override
  State<_GameCheats> createState() => _GameCheatsState();
}

class _GameCheatsState extends State<_GameCheats> {
  String _query = '';
  int _source = 0;

  NameTranslator? _translator;
  String? _language;
  final _translated = <String, String?>{};

  String? _translate(String name) => _translated.putIfAbsent(name, () => _translator?.translate(name));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final language = locale.scriptCode == 'Hant'
        ? 'zh_Hant'
        : (locale.countryCode == '419' ? 'es_419' : locale.languageCode);
    if (language == _language) return;
    _language = language;
    widget.library.translator(language).then((t) {
      if (!mounted || _language != language) return;
      setState(() {
        _translator = t;
        _translated.clear();
        _all = null;
      });
    });
  }

  List<Cheat>? _all;
  List<Cheat> _shown = const [];
  String _shownFor = '';

  List<Cheat> _filter(List<Cheat> all) {
    if (!identical(all, _all) || _query != _shownFor) {
      _all = all;
      _shownFor = _query;
      _shown = filterCheats(all, _query, _translate);
    }
    return _shown;
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) showGoldpinsToast(context, AppLocalizations.of(context).cheatsCopied);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    return FutureBuilder(
      future: widget.lists,
      builder: (context, snapshot) {
        final lists = snapshot.data;
        final list = lists == null ? null : lists[_source.clamp(0, lists.length - 1)];
        final shown = list == null ? const <Cheat>[] : _filter(list.cheats);
        final side = _sidePad(context);
        final region = _regionLine(l10n, widget.game);
        String sourceName(int i) => lists![i].source.isEmpty ? l10n.cheatsSourceGeneral : lists[i].source;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, GoldpinsMetrics.topPadFor(context), side, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      if (widget.onBack != null) ...[
                        GoldpinsIconButton(icon: GoldpinsIcons.back, tooltip: l10n.back, onPressed: widget.onBack),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.game.title,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                            ),
                            Text(
                              [region, widget.game.variant].where((s) => s.isNotEmpty).join(' '),
                              style: TextStyle(fontSize: 12, color: p.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (lists != null && lists.length > 1)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < lists.length; i++)
                          GoldpinsChip(
                            label: sourceName(i),
                            selected: i == _source,
                            onSelected: (_) => setState(() => _source = i),
                          ),
                      ],
                    )
                  else if (lists != null)
                    Text(sourceName(0), style: TextStyle(fontSize: 12, color: p.inkMuted)),
                  GoldpinsTextField(
                    hintText: l10n.cheatsSearch,
                    prefixIcon: GoldpinsIcons.search,
                    showClear: true,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: snapshot.hasError
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          l10n.cheatsLoadFailed,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: p.inkMuted),
                        ),
                      ),
                    )
                  : list == null
                  ? const Center(child: GoldpinsSpinner())
                  : shown.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          l10n.cheatsNoResults,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: p.inkMuted),
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: ValueKey(_source),
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _row(shown[i], l10n, p),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _row(Cheat cheat, AppLocalizations l10n, GoldpinsPalette p) {
    final code = cheat.code;
    if (code == null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(_sidePad(context), 16, _sidePad(context), 8),
        child: Text((_translate(cheat.name) ?? cheat.name).toUpperCase(), style: labelStyle(p.inkSecondary)),
      );
    }
    final lines = code.split('\n');
    final translated = _translate(cheat.name);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _sidePad(context), vertical: 4),
      child: SilverCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(translated ?? cheat.name, style: TextStyle(fontSize: 13.5, color: p.ink)),
                  // The English name stays in sight: the translation is by glossary.
                  if (translated != null && translated != cheat.name)
                    Text(cheat.name, style: TextStyle(fontSize: 11.5, color: p.inkSecondary)),
                  const SizedBox(height: 4),
                  Text(
                    [...lines.take(3), if (lines.length > 3) '… +${lines.length - 3}'].join('\n'),
                    style: monoTabular(TextStyle(fontSize: 11.5, color: p.inkMuted, height: 1.35)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GoldpinsIconButton(
              icon: GoldpinsIcons.copy,
              tooltip: l10n.cheatsCopy,
              size: GoldpinsControlSize.sm,
              onPressed: () => _copy(code),
            ),
          ],
        ),
      ),
    );
  }
}
