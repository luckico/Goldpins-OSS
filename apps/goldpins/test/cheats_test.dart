// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/src/cheats/cheat_library.dart';

import '../../../tool/sync_cheats.dart';

CheatSystem system(String id) => systems.firstWhere((s) => s.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('codes are regrouped per system and unusable ones refused', () {
    expect(convertCode('94000130+FFFB0000+02000000+00000001', system('nds')), [
      '94000130 FFFB0000',
      '02000000 00000001',
    ]);
    expect(convertCode('8202BCF8C350+32024AB0+00FF', system('gba')), ['8202BCF8 C350', '32024AB0 00FF']);
    expect(convertCode('_L 0x20006564 0x26310002', system('psp')), ['0x20006564 0x26310002']);
    expect(convertCode('8009B098+????', system('ps1')), isNull);
    expect(convertCode('94000130+FFFB0000+02000000', system('nds')), isNull);
  });

  test('a cht file keeps headings and counts what it drops', () {
    final r = parseCht('''
cheat0_desc = "Money"
cheat1_desc = "Max"
cheat1_code = "8009C6E4+03E7"
cheat2_desc = "Pick a value"
cheat2_code = "8009C6E4+????"
cheat3_desc = "Trailing heading"
''', system('ps1'));
    expect(r.cheats, [
      {'n': 'Money'},
      {'n': 'Max', 'c': '8009C6E4 03E7'},
    ]);
    expect(r.dropped, 1);
  });

  test('file names give title, region and source', () {
    final n = parseName('Pokemon - Emerald Version (USA, Europe) (Code Breaker).cht');
    expect((n.title, n.region, n.source), ('Pokemon - Emerald Version', 'USA, Europe', 'Code Breaker'));
    expect(n.name, 'Pokemon - Emerald Version (USA, Europe)');
  });

  test('filtering keeps only headings with matches', () {
    const cheats = <Cheat>[
      (name: 'Items', code: null),
      (name: 'All items', code: 'AA'),
      (name: 'Battle', code: null),
      (name: 'No damage', code: 'BB'),
    ];
    expect(filterCheats(cheats, 'damage').map((c) => c.name), ['Battle', 'No damage']);
    expect(filterCheats(cheats, 'items').map((c) => c.name), ['Items', 'All items']);
  });

  test('the bundled pack reads back for every system', () async {
    final library = CheatLibrary();
    for (final s in CheatSystemId.values) {
      final games = await library.games(s);
      expect(games, isNotEmpty);
      for (final g in [games.first, games.last]) {
        final lists = await library.lists(s, g);
        expect(lists.expand((l) => l.cheats).where((c) => c.code != null).length, g.count);
      }
    }
    final platinum = (await library.games(CheatSystemId.nds)).where((g) => g.matches('CPUJ'));
    expect(platinum.map((g) => g.title), contains('Pocket Monsters - Platinum'));
  });

  test('names are translated only when fully understood', () async {
    final t = (await CheatLibrary().translator('zh'))!;
    expect(t.translate('Infinite Health'), '无限体力');
    expect(t.translate('Max Money (Press Select)'), '金钱最大（按 Select）');
    expect(t.translate('Have All TMs'), '拥有全部招式学习器');
    expect(t.translate('Munchlax'), '小卡比兽');
    expect(t.translate('____[>>>General Cheats<<<]____'), '常用金手指');
    expect(t.translate('Infinite Flux Capacitors'), isNull);
    expect(await CheatLibrary().translator('en'), isNull);
    for (final language in CheatLibrary.nameLanguages) {
      final other = (await CheatLibrary().translator(language))!;
      for (final name in [
        'Infinite Health',
        'Max Money (Press Select)',
        'Have All TMs',
        'Pikachu',
        'Miscellaneous Codes',
      ]) {
        expect(other.translate(name), isNotNull, reason: '$name in $language');
      }
    }
    expect((await CheatLibrary().translator('de'))!.translate('Infinite Health'), 'Leben: unbegrenzt');
    expect((await CheatLibrary().translator('zh_Hant'))!.translate('Infinite Health'), '無限體力');
  });
}
