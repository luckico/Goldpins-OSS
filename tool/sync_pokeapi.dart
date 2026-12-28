// SPDX-License-Identifier: GPL-3.0-or-later
//
// Imports move data, move and ability descriptions and badge images from PokeAPI at the commits
// pinned in third_party/pokeapi.json, into apps/goldpins/assets/data and assets/badges.
//   dart run tool/sync_pokeapi.dart
// Data: PokeAPI (BSD-3-Clause). Badge images: PokeAPI sprites (CC0 repository; images © The Pokémon Company).
import 'dart:convert';
import 'dart:io';

/// PokeAPI language id per app language, best first.
const languages = <String, List<int>>{
  'en': [9],
  'zh': [12, 4],
  'zh_Hant': [4, 12],
  'ja': [11, 1],
  'ko': [3],
  'de': [6],
  'es': [7, 14],
  'es_419': [14, 7],
  'fr': [5],
  'it': [8],
  'pt': [13],
  'ru': [],
};

/// Badge image ids used by supported games (see the per-game lists in the engine).
const badgeIds = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, //
  25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, //
  43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, //
  70, 71, 72, 73, 74, 75, 76, 77,
];

Future<void> main() async {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final pin = jsonDecode(File('$root/third_party/pokeapi.json').readAsStringSync()) as Map<String, dynamic>;
  final dataCommit = pin['data_commit'] as String;
  final spriteCommit = pin['sprites_commit'] as String;
  final client = HttpClient();

  Future<List<int>> fetch(String url) async {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}: $url');
    return [for (final chunk in await res.toList()) ...chunk];
  }

  Future<List<List<String>>> csv(String name) async {
    final bytes = await fetch('https://raw.githubusercontent.com/PokeAPI/pokeapi/$dataCommit/data/v2/csv/$name.csv');
    return parseCsv(utf8.decode(bytes)).skip(1).where((r) => r.length > 1).toList();
  }

  final outData = Directory('$root/apps/goldpins/assets/data')..createSync(recursive: true);

  // Moves: class (1 status, 2 physical, 3 special), power, accuracy, PP, priority.
  final moves = <String, Object?>{};
  for (final r in await csv('moves')) {
    final id = int.parse(r[0]);
    if (id >= 10000) continue; // Shadow moves and other non-game entries.
    moves['$id'] = [int.parse(r[9]), int.tryParse(r[4]), int.tryParse(r[6]), int.tryParse(r[5]), int.parse(r[7])];
  }
  File('${outData.path}/moves.json').writeAsStringSync(jsonEncode(moves));

  Map<String, Map<String, String>> flavor(List<List<String>> rows) {
    // Latest version group wins for each (entry, language).
    final best = <(int, int), (int, String)>{};
    for (final r in rows) {
      final id = int.parse(r[0]), vg = int.parse(r[1]), lang = int.parse(r[2]);
      if (id >= 10000) continue;
      final prev = best[(id, lang)];
      if (prev == null || vg > prev.$1) best[(id, lang)] = (vg, clean(r[3]));
    }
    final out = <String, Map<String, String>>{};
    for (final MapEntry(key: app, value: ids) in languages.entries) {
      final m = <String, String>{};
      final allIds = {for (final k in best.keys) k.$1};
      for (final id in allIds) {
        for (final lang in [...ids, 9]) {
          final hit = best[(id, lang)];
          if (hit != null) {
            m['$id'] = hit.$2;
            break;
          }
        }
      }
      out[app] = m;
    }
    return out;
  }

  final moveText = flavor(await csv('move_flavor_text'));
  final abilityText = flavor(await csv('ability_flavor_text'));
  for (final app in languages.keys) {
    File('${outData.path}/text_$app.json').writeAsStringSync(
      jsonEncode({'moves': moveText[app], 'abilities': abilityText[app]}),
    );
  }

  // Badges, scaled to 64 px with sips (macOS) to keep the bundle small.
  final outBadges = Directory('$root/apps/goldpins/assets/badges')..createSync(recursive: true);
  for (final id in badgeIds) {
    final bytes = await fetch('https://raw.githubusercontent.com/PokeAPI/sprites/$spriteCommit/sprites/badges/$id.png');
    final f = File('${outBadges.path}/badge_$id.png')..writeAsBytesSync(bytes);
    final r = await Process.run('sips', ['-Z', '64', f.path]);
    if (r.exitCode != 0) stderr.writeln('sips failed for badge $id; kept original size');
  }
  client.close();
  stdout.writeln('PokeAPI data $dataCommit, sprites $spriteCommit: ${moves.length} moves, '
      '${moveText['en']!.length} move texts, ${abilityText['en']!.length} ability texts, ${badgeIds.length} badges');
}

String clean(String s) => s
    .replaceAll(RegExp(r'[\s­　]+'), ' ')
    // Line breaks between Chinese or Japanese characters are not word spaces (Korean keeps its spaces).
    .replaceAllMapped(
      RegExp(r'([　-鿿＀-￯]) (?=[　-鿿＀-￯])'),
      (m) => m[1]!,
    )
    .trim();

/// RFC 4180 CSV: quoted fields may hold commas, quotes ("") and newlines.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else {
      field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}
