// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/records_view.dart';

void main() {
  test('K-28: battle record labels join mode, level, super and stat', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final zh = lookupAppLocalizations(const Locale('zh'));
    expect(battleRecordLabel(en, {'stat': 'bp'}), 'Battle Points');
    expect(battleRecordLabel(en, {'mode': 'multi_link', 'level': 'lv50', 'stat': 'best'}), 'Link multi · Lv. 50 · Best streak');
    expect(battleRecordLabel(zh, {'level': 'open', 'stat': 'cleared'}), '自由等级 · 累计通关');
    expect(battleRecordLabel(en, {'mode': 'single', 'super': true, 'stat': 'current'}), 'Singles · Super · Current streak');
    expect(battleRecordLabel(en, {'mode': 'double', 'stat': 'cp_best'}), 'Doubles · Most Castle Points');
    for (final id in ['dome', 'palace', 'arena', 'factory', 'pike', 'pyramid', 'hall', 'castle', 'arcade']) {
      expect(battleFacilityLabel(en, id), isNot(id));
    }
  });
}
