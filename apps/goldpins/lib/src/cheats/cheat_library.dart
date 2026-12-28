// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'name_translator.dart';

/// Systems in the bundled pack (tool/sync_cheats.dart). The labels are product names, not translated.
enum CheatSystemId {
  nds('NDS'),
  gba('GBA'),
  ps1('PS1'),
  psp('PSP');

  const CheatSystemId(this.label);
  final String label;
}

class CheatGame {
  CheatGame.fromJson(Map<String, Object?> j)
    : name = j['n']! as String,
      title = j['t']! as String,
      region = j['r']! as String,
      count = j['c']! as int,
      offset = j['o']! as int,
      length = j['l']! as int,
      serials = (j['i'] as List?)?.cast<String>() ?? const [];

  /// The upstream dump name: title, region and variant.
  final String name;
  final String title;
  final String region;
  final int count;
  final int offset;
  final int length;
  final List<String> serials;

  /// Each region the dump is for.
  late final List<String> regions = region.isEmpty ? const [] : [for (final r in region.split(',')) r.trim()];

  /// What follows the title besides the region, such as a revision or the hack's name.
  late final String variant = name.substring(title.length).replaceFirst('($region)', '').trim();

  late final String _lower = name.toLowerCase();

  /// Every word of [query] appears in the name, or the query is one of the product codes.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (serials.any((s) => s.toLowerCase().replaceAll('-', '') == q.replaceAll('-', ''))) return true;
    return q.split(RegExp(r'\s+')).every(_lower.contains);
  }
}

/// One entry of a list: a heading when [code] is null.
typedef Cheat = ({String name, String? code});

/// The codes one device's file has for a game; [source] is empty when the file names none.
typedef CheatList = ({String source, List<Cheat> cheats});

/// The bundled cheat pack. Nothing is downloaded.
class CheatLibrary {
  CheatLibrary([AssetBundle? bundle]) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  final _indexes = <CheatSystemId, Future<List<CheatGame>>>{};
  final _data = <CheatSystemId, Future<ByteData>>{};
  final _translators = <String, Future<NameTranslator?>>{};

  Future<List<CheatGame>> games(CheatSystemId system) => _indexes[system] ??= () async {
    final packed = await _loadMaybeGzip('assets/cheats/${system.name}.index.json.gz');
    return compute(_decodeGames, Uint8List.sublistView(packed));
  }();

  /// The app's languages other than English.
  static const nameLanguages = {'zh', 'zh_Hant', 'ja', 'ko', 'de', 'es', 'es_419', 'fr', 'it', 'pt', 'ru'};

  /// Null for a language without a glossary: names stay as upstream wrote them.
  Future<NameTranslator?> translator(String language) => _translators[language] ??= () async {
    if (!nameLanguages.contains(language)) return null;
    final packed = await _loadMaybeGzip('assets/cheats/names_$language.json.gz');
    return NameTranslator(_unpack(Uint8List.sublistView(packed))! as Map<String, Object?>);
  }();

  Future<ByteData> _loadMaybeGzip(String assetPath) async {
    try {
      return await _bundle.load(assetPath);
    } on Object {
      if (assetPath.endsWith('.gz')) {
        return _bundle.load(assetPath.substring(0, assetPath.length - 3));
      }
      rethrow;
    }
  }

  Future<List<CheatList>> lists(CheatSystemId system, CheatGame game) async {
    final data = await (_data[system] ??= _bundle.load('assets/cheats/${system.name}.bin'));
    // Only this game's chunk is copied to the worker.
    return compute(
      _decodeLists,
      Uint8List.fromList(Uint8List.sublistView(data, game.offset, game.offset + game.length)),
    );
  }
}

Object? _unpack(Uint8List packed) {
  final isGzip = packed.length >= 2 && packed[0] == 0x1f && packed[1] == 0x8b;
  return jsonDecode(utf8.decode(isGzip ? gzip.decode(packed) : packed));
}

List<CheatGame> _decodeGames(Uint8List packed) => [
  for (final g in _unpack(packed)! as List) CheatGame.fromJson(g as Map<String, Object?>),
];

List<CheatList> _decodeLists(Uint8List packed) => [
  for (final l in _unpack(packed)! as List)
    (
      source: (l as Map)['s'] as String,
      cheats: [for (final c in l['c'] as List) (name: (c as Map)['n'] as String, code: c['c'] as String?)],
    ),
];

/// The entries matching [query] (name, translated name or code), keeping the headings that still have something under them.
List<Cheat> filterCheats(List<Cheat> cheats, String query, [String? Function(String name)? translate]) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return cheats;
  bool named(Cheat c) =>
      c.name.toLowerCase().contains(q) || (translate?.call(c.name)?.toLowerCase().contains(q) ?? false);
  final out = <Cheat>[];
  Cheat? heading;
  var headingMatches = false;
  for (final c in cheats) {
    if (c.code == null) {
      heading = c;
      headingMatches = named(c);
    } else if (headingMatches || named(c) || c.code!.toLowerCase().contains(q)) {
      if (heading != null) out.add(heading);
      heading = null;
      out.add(c);
    }
  }
  return out;
}
