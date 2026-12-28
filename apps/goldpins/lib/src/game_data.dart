// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Move category from the bundled reference data.
enum MoveCategory { status, physical, special }

/// One move's reference numbers. Values are from the newest games; older games may differ.
class MoveData {
  const MoveData({required this.category, this.power, this.accuracy, this.pp, this.priority = 0});
  final MoveCategory category;
  final int? power;
  final int? accuracy;
  final int? pp;
  final int priority;

  bool get damaging => category != MoveCategory.status;
}

/// Reference data that upstream does not carry: move numbers and categories, move and ability
/// descriptions (PokeAPI, imported by tool/sync_pokeapi.dart into assets/data).
class GameData {
  GameData._(this.moves, this._moveText, this._abilityText);

  final Map<int, MoveData> moves;
  final Map<String, String> _moveText;
  final Map<String, String> _abilityText;

  String? moveText(int id) => _moveText['$id'];
  String? abilityText(int id) => _abilityText['$id'];

  static final _cache = <String, Future<GameData>>{};

  /// App language tag as used by the asset files: en, zh, zh_Hant, ja, ….
  static String languageOf(BuildContext context) {
    final l = Localizations.localeOf(context);
    if (l.languageCode == 'zh') return l.scriptCode == 'Hant' || l.countryCode == 'TW' || l.countryCode == 'HK' || l.countryCode == 'MO' ? 'zh_Hant' : 'zh';
    if (l.languageCode == 'es' && l.countryCode == '419') return 'es_419';
    return l.languageCode;
  }

  static Future<GameData> load(String language, {AssetBundle? bundle}) =>
      _cache.putIfAbsent(language, () => _load(language, bundle ?? rootBundle));

  static Future<GameData> _load(String language, AssetBundle bundle) async {
    final raw = jsonDecode(await bundle.loadString('assets/data/moves.json')) as Map<String, dynamic>;
    final moves = <int, MoveData>{
      for (final MapEntry(:key, :value) in raw.entries)
        int.parse(key): () {
          final v = value as List;
          return MoveData(
            category: switch (v[0] as int) {
              2 => MoveCategory.physical,
              3 => MoveCategory.special,
              _ => MoveCategory.status,
            },
            power: v[1] as int?,
            accuracy: v[2] as int?,
            pp: v[3] as int?,
            priority: v[4] as int,
          );
        }(),
    };
    Map<String, dynamic> text;
    try {
      text = jsonDecode(await bundle.loadString('assets/data/text_$language.json')) as Map<String, dynamic>;
    } on FlutterError {
      text = jsonDecode(await bundle.loadString('assets/data/text_en.json')) as Map<String, dynamic>;
    }
    return GameData._(
      moves,
      (text['moves'] as Map).cast<String, String>(),
      (text['abilities'] as Map).cast<String, String>(),
    );
  }
}

/// Stat raised and lowered by a nature, as display indices (0 HP, 1 Atk, 2 Def, 3 SpA, 4 SpD, 5 Spe);
/// null for the neutral natures.
(int up, int down)? natureEffect(int nature) {
  // Nature id = 5 * raised + lowered, over Atk, Def, Spe, SpA, SpD.
  const toDisplay = [1, 2, 5, 3, 4];
  final up = nature ~/ 5, down = nature % 5;
  if (nature < 0 || nature >= 25 || up == down) return null;
  return (toDisplay[up], toDisplay[down]);
}
