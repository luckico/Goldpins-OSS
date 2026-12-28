// SPDX-License-Identifier: GPL-3.0-or-later
//
// Converts libretro-database's cheat files at the commit pinned in third_party/cheats.json into the
// offline pack in apps/goldpins/assets/cheats.
//   dart run tool/sync_cheats.dart              downloads the pinned commit
//   dart run tool/sync_cheats.dart <checkout>   uses an existing checkout of that commit
// Data: libretro-database (CC BY-SA 4.0). The pack is converted data under the same license.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// How a system's codes are regrouped: the lengths one line's two hex words may have.
class CheatSystem {
  const CheatSystem(this.id, this.folder, this.widths, {this.hexPrefix = ''});
  final String id;
  final String folder;
  final List<(int, int)> widths;
  final String hexPrefix;
}

const systems = [
  CheatSystem('nds', 'Nintendo - Nintendo DS', [(8, 8)]),
  CheatSystem('gba', 'Nintendo - Game Boy Advance', [(8, 4), (8, 8)]),
  CheatSystem('ps1', 'Sony - PlayStation', [(8, 4)]),
  CheatSystem('psp', 'Sony - PlayStation Portable', [(8, 8)], hexPrefix: '0x'),
];

final _hex = RegExp(r'^[0-9A-F]+$');

/// libretro's `+`-joined code as one `word word` line each; null when it cannot be used as it is
/// (placeholders to fill in, unknown shapes).
List<String>? convertCode(String raw, CheatSystem system) {
  final words = [
    for (final w in raw.toUpperCase().split(RegExp(r'[+\s]+')))
      if (w.isNotEmpty && w != '_L') w.startsWith('0X') ? w.substring(2) : w,
  ];
  if (words.isEmpty || words.any((w) => !_hex.hasMatch(w))) return null;
  final lines = <String>[];
  var i = 0;
  while (i < words.length) {
    var a = words[i];
    String b;
    // Some files join the two words (GBA's 12 or 16 digits).
    final joined = system.widths.where((w) => w.$1 + w.$2 == a.length).firstOrNull;
    if (joined != null) {
      b = a.substring(joined.$1);
      a = a.substring(0, joined.$1);
      i += 1;
    } else {
      if (i + 1 >= words.length) return null;
      b = words[i + 1];
      i += 2;
    }
    if (!system.widths.contains((a.length, b.length))) return null;
    lines.add('${system.hexPrefix}$a ${system.hexPrefix}$b');
  }
  return lines;
}

/// The cheats of one `.cht` file: `{n: name}` for a heading, `{n, c}` for a code. [dropped] counts
/// entries the pack cannot carry.
({List<Map<String, String>> cheats, int dropped}) parseCht(String text, CheatSystem system) {
  final fields = <int, Map<String, String>>{};
  final line = RegExp(r'^cheat(\d+)_(\w+)\s*=\s*"?(.*?)"?\s*$', multiLine: true);
  for (final m in line.allMatches(text)) {
    fields.putIfAbsent(int.parse(m[1]!), () => {})[m[2]!] = m[3]!;
  }
  final cheats = <Map<String, String>>[];
  var dropped = 0;
  for (final i in fields.keys.toList()..sort()) {
    final f = fields[i]!;
    final name = (f['desc'] ?? '').trim();
    final raw = (f['code'] ?? '').trim();
    // RetroArch's own memory cheats have an address instead of a code.
    if (raw.isEmpty && f.containsKey('address')) {
      dropped++;
      continue;
    }
    final lines = raw.isEmpty ? null : convertCode(raw, system);
    final heading = raw.isEmpty || (lines != null && lines.every((l) => RegExp(r'^[0x ]+$').hasMatch(l)));
    if (heading) {
      if (name.isNotEmpty) cheats.add({'n': name});
    } else if (lines == null) {
      dropped++;
    } else {
      cheats.add({'n': name.isEmpty ? lines.first : name, 'c': lines.join('\n')});
    }
  }
  // A heading with nothing under it is noise.
  while (cheats.isNotEmpty && !cheats.last.containsKey('c')) {
    cheats.removeLast();
  }
  return (cheats: cheats, dropped: dropped);
}

const _devices = [
  'Action Replay',
  'Code Breaker',
  'CodeBreaker',
  'GameShark',
  'Game Shark',
  'Xploder',
  'CWCheat',
  'CwCheat',
  'Code Junkies',
  'Miyoo Mini Plus',
  'Game Genie',
];
const _regions = [
  'USA',
  'Europe',
  'Japan',
  'World',
  'Australia',
  'Korea',
  'China',
  'Asia',
  'Germany',
  'France',
  'Spain',
  'Italy',
  'Netherlands',
  'Sweden',
  'UK',
  'Taiwan',
  'Brazil',
  'Russia',
  'Canada',
  'Denmark',
  'Norway',
  'Greece',
  'Ireland',
  'Scandinavia',
];

/// Splits a cheat file name into the game (title, variant), its region and the code device.
({String name, String title, String region, String source}) parseName(String fileName) {
  var name = fileName.endsWith('.cht') ? fileName.substring(0, fileName.length - 4) : fileName;
  var source = '';
  for (final d in _devices) {
    final at = name.indexOf(' ($d');
    if (at < 0) continue;
    final end = name.indexOf(')', at);
    source = name.substring(at + 2, end < 0 ? name.length : end);
    name = (name.substring(0, at) + (end < 0 ? '' : name.substring(end + 1))).trim();
    break;
  }
  final paren = name.indexOf(' (');
  final title = paren < 0 ? name : name.substring(0, paren);
  var region = '';
  for (final m in RegExp(r'\(([^()]*)\)').allMatches(name)) {
    if (m[1]!.split(',').every((r) => _regions.contains(r.trim()))) {
      region = m[1]!;
      break;
    }
  }
  return (name: name, title: title, region: region, source: source);
}

/// Product codes by dump name, from the No-Intro and Redump lists in the same repository.
Map<String, Set<String>> _serials(Directory repo, String folder) {
  final out = <String, Set<String>>{};
  for (final dir in ['metadat/no-intro', 'metadat/redump', 'dat']) {
    final file = File('${repo.path}/$dir/$folder.dat');
    if (!file.existsSync()) continue;
    for (final block in utf8.decode(file.readAsBytesSync(), allowMalformed: true).split('\ngame (')) {
      final name = RegExp(r'\n\s*name "([^"]+)"').firstMatch(block)?[1];
      if (name == null) continue;
      for (final m in RegExp(r'serial "([^"]+)"').allMatches(block)) {
        out.putIfAbsent(name, () => {}).addAll(m[1]!.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty));
      }
    }
  }
  return out;
}

/// Languages with a glossary in tool/cheat_names, and PKHeX's folder for its game names.
/// PKHeX has no Portuguese or Russian names: Pokémon keep their own (null), moves and items stay English.
const nameLanguages = {
  'zh': 'zh-Hans',
  'zh_Hant': 'zh-Hant',
  'ja': 'ja',
  'ko': 'ko',
  'de': 'de',
  'es': 'es',
  'es_419': 'es-419',
  'fr': 'fr',
  'it': 'it',
  'pt': null,
  'ru': null,
};

/// The hand-written glossary plus the Pokémon, move, item, type, nature and ability names PKHeX has.
Map<String, Object?> buildNames(String root, String lang, String? folder) {
  final text = '$root/third_party/PKHeX/PKHeX.Core/Resources/text';
  final glossary = jsonDecode(File('$root/tool/cheat_names/$lang.json').readAsStringSync()) as Map<String, Object?>;
  final terms = <String, String>{};
  List<String> lines(String dir, String file, String code) =>
      const LineSplitter().convert(File('$text/$dir/$file$code.txt').readAsStringSync());
  // Earlier lists win where two share an English name.
  for (final (dir, file) in [
    ('other', 'text_Species_'),
    ('items', 'text_Items_'),
    ('other', 'text_Moves_'),
    ('other', 'text_Abilities_'),
    ('other', 'text_Types_'),
    ('other', 'text_Natures_'),
  ]) {
    if (folder == null && file != 'text_Species_') continue;
    final en = lines(dir == 'other' ? 'other/en' : dir, file, 'en');
    final local = folder == null ? en : lines(dir == 'other' ? 'other/$folder' : dir, file, folder);
    for (var i = 1; i < en.length && i < local.length; i++) {
      if (en[i].length > 1 && !en[i].contains('?'))
        terms.putIfAbsent(en[i].replaceAll('é', 'e').replaceAll('’', "'"), () => local[i]);
    }
  }
  return {
    ...glossary,
    'terms': {...terms, ...glossary['terms']! as Map<String, Object?>},
  };
}

Future<void> _git(List<String> args, String dir) async {
  final r = await Process.run('git', args, workingDirectory: dir);
  if (r.exitCode != 0) throw StateError('git ${args.first} failed: ${r.stderr}');
}

Future<Directory> _download(Map<String, dynamic> pin) async {
  final dir = Directory.systemTemp.createTempSync('goldpins-cheats-');
  await _git(['init', '-q'], dir.path);
  await _git(['remote', 'add', 'origin', pin['repo'] as String], dir.path);
  await _git(['sparse-checkout', 'set', 'cht', 'metadat/no-intro', 'metadat/redump', 'dat'], dir.path);
  await _git(['fetch', '-q', '--depth', '1', '--filter=blob:none', 'origin', pin['commit'] as String], dir.path);
  await _git(['checkout', '-q', 'FETCH_HEAD'], dir.path);
  return dir;
}

Future<void> main(List<String> args) async {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final pin = jsonDecode(File('$root/third_party/cheats.json').readAsStringSync()) as Map<String, dynamic>;
  final repo = args.isEmpty ? await _download(pin) : Directory(args.first);
  final out = Directory('$root/apps/goldpins/assets/cheats')..createSync(recursive: true);
  for (final system in systems) {
    final serials = _serials(repo, system.folder);
    final files =
        Directory('${repo.path}/cht/${system.folder}')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.cht'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    final games = <String, ({String title, String region, List<Map<String, Object>> lists})>{};
    var dropped = 0;
    for (final file in files) {
      final parsed = parseName(file.uri.pathSegments.last);
      final result = parseCht(utf8.decode(file.readAsBytesSync(), allowMalformed: true), system);
      dropped += result.dropped;
      if (result.cheats.isEmpty) continue;
      games.putIfAbsent(parsed.name, () => (title: parsed.title, region: parsed.region, lists: [])).lists.add({
        's': parsed.source,
        'c': result.cheats,
      });
    }
    final data = BytesBuilder();
    final index = <Map<String, Object>>[];
    var total = 0;
    final names = games.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    for (final name in names) {
      final game = games[name]!;
      final count = game.lists.fold(0, (n, l) => n + (l['c'] as List).where((c) => (c as Map).containsKey('c')).length);
      total += count;
      final chunk = gzip.encode(utf8.encode(jsonEncode(game.lists)));
      final ids = serials[name];
      index.add({
        'n': name,
        't': game.title,
        'r': game.region,
        'c': count,
        'o': data.length,
        'l': chunk.length,
        if (ids != null) 'i': ids.toList()..sort(),
      });
      data.add(chunk);
    }
    File('${out.path}/${system.id}.bin').writeAsBytesSync(data.takeBytes());
    File('${out.path}/${system.id}.index.json.gz').writeAsBytesSync(gzip.encode(utf8.encode(jsonEncode(index))));
    stdout.writeln('${system.id}: ${index.length} games, $total codes, $dropped dropped');
  }
  for (final MapEntry(:key, :value) in nameLanguages.entries) {
    final names = buildNames(root, key, value);
    File('${out.path}/names_$key.json.gz').writeAsBytesSync(gzip.encode(utf8.encode(jsonEncode(names))));
  }
  if (args.isEmpty) repo.deleteSync(recursive: true);
}
